_assigned_name(::Nothing) = nothing
_assigned_name(topology::PSY.AggregationTopology) = PSY.get_name(topology)

function physical_membership(sys::PSY.System, area::AbstractString;
    zone::Union{Nothing, AbstractString} = nothing)
    members = Dict{String, Bool}()
    ties = Set{String}()
    terminal(bus::PSY.ACBus) =
        _assigned_name(PSY.get_area(bus)) == area &&
        (isnothing(zone) || _assigned_name(PSY.get_load_zone(bus)) == zone)
    for branch in PSY.get_components(PSY.ACTransmission, sys)
        arc = PSY.get_arc(branch)
        from = terminal(PSY.get_from(arc))
        to = terminal(PSY.get_to(arc))
        uuid = string(IS.get_uuid(branch))
        members[uuid] = from || to
        from != to && push!(ties, uuid)
    end
    return (; members, ties)
end

function physical_inventory(sys::PSY.System)
    return Dict(
        T => Set(IS.get_uuid(c) for c in PSY.get_components(T, sys))
        for T in PSY.get_existing_component_types(sys)
    )
end

function geography_at_from(sys::PSY.System, uuid::AbstractString)
    branch = PSY.get_component(sys, Base.UUID(uuid))
    bus = PSY.get_from(PSY.get_arc(branch))
    return (;
        area = PSY.get_name(PSY.get_area(bus)),
        zone = PSY.get_name(PSY.get_load_zone(bus)),
    )
end

@testset "PSB five-bus case without topology assignments" begin
    sys = PSB.build_system(PSB.PSITestSystems, "c_sys5"; skip_serialization = true)
    @test isempty(PSY.get_components(PSY.Area, sys))
    @test isempty(PSY.get_components(PSY.LoadZone, sys))
    settings = FGS._screening_settings(sys)
    @test isnothing(settings.outages.geography) && isnothing(settings.monitors.geography)
    @test_throws "outage areas" FGS._screening_settings(
        sys; outages = CircuitFilter(; areas = ["A"]))
    @test_throws "monitor load_zones" FGS._screening_settings(
        sys; monitors = CircuitFilter(; load_zones = ["X"]))
end

function check_rts_geography(sys::PSY.System; start::DateTime, directory::AbstractString)
    @test length(PSY.get_components(PSY.Area, sys)) >= 3
    @test length(PSY.get_components(PSY.LoadZone, sys)) >= 2
    before = physical_inventory(sys)
    assignments(system::PSY.System) = Dict(
        IS.get_uuid(b) =>
            (_assigned_name(PSY.get_area(b)), _assigned_name(PSY.get_load_zone(b)))
        for b in PSY.get_components(PSY.ACBus, system)
    )
    before_assignments = assignments(sys)

    uc = tutorial_saved_run(sys, directory)
    full = screen_flowgates(sys, uc; store_all_pairs = true)
    full_selected = get_selected_pairs(full)
    @test !isempty(full_selected)
    peak = first(full_selected)
    outage_area = geography_at_from(sys, peak.outage_uuid).area
    monitor_area, monitor_zone = geography_at_from(sys, peak.monitor_uuid)
    outages = CircuitFilter(; areas = [outage_area])
    monitors = CircuitFilter(; areas = [monitor_area], load_zones = [monitor_zone])
    regional = screen_flowgates(sys, uc; outages, monitors, store_all_pairs = true)
    selected_only = screen_flowgates(sys, uc; outages, monitors)
    @test isequal(regional.input.mw, full.input.mw)
    @test regional.input.layout.arcs == full.input.layout.arcs
    @test regional.input.layout.bus_map == full.input.layout.bus_map
    @test regional.input.layout.direct_arcs == full.input.layout.direct_arcs
    @test get_provenance(regional).system_digest == get_provenance(full).system_digest

    out_scope = physical_membership(sys, outage_area)
    mon_scope = physical_membership(sys, monitor_area; zone = monitor_zone)
    inventory = get_branches(full)
    eligible_out = Set(
        row.uuid for row in eachrow(inventory)
        if isnothing(row.outage_reason) && out_scope.members[row.uuid]
    )
    eligible_mon = Set(
        row.uuid for row in eachrow(inventory)
        if isnothing(row.monitor_reason) && mon_scope.members[row.uuid]
    )
    branches = get_branches(regional)
    @test Set(branches.uuid[isnothing.(branches.outage_reason)]) == eligible_out
    @test Set(branches.uuid[isnothing.(branches.monitor_reason)]) == eligible_mon
    @test !isempty(intersect(eligible_out, out_scope.ties)) ||
          !isempty(intersect(eligible_mon, mon_scope.ties))
    @test :outside_geographic_scope in branches.outage_reason
    expected = Set((o, m) for o in eligible_out for m in eligible_mon if o != m)
    rows = get_pair_scores(regional)
    @test Set(zip(rows.outage_uuid, rows.monitor_uuid)) == expected
    @test size(rows, 1) == length(expected) ==
          get_evaluated_pair_count(get_coverage(regional)) <
          get_evaluated_pair_count(get_coverage(full))
    scores = get_pair_scores(full)
    reference = scores[map(in(expected), zip(scores.outage_uuid, scores.monitor_uuid)), :]
    tol = get_settings(regional).tolerances
    mw_error = maximum(abs.(rows.post_mw .- reference.post_mw))
    loading_error = maximum(abs.(rows.loading .- reference.loading))
    @test mw_error <= get_mw_tolerance(tol)
    @test all(
        abs.(rows.loading .- reference.loading) .<=
        get_mw_tolerance(tol) ./ rows.emergency_mw,
    )
    for name in (:outage_uuid, :monitor_uuid, :critical_time, :base_violations,
        :n1_violations, :selected)
        @test rows[!, name] == reference[!, name]
    end
    @test isequal(get_selected_pairs(selected_only), reference[reference.selected, :])
    @test !isempty(get_selected_pairs(selected_only))

    template = build_rts_uc_template()
    initial_time = start
    duration = Hour(24)
    @test_throws "outage areas" screen_flowgates(sys; template, initial_time,
        duration, optimizer = nothing, outages = CircuitFilter(; areas = ["absent"]))
    caller_run = screen_flowgates(sys; template, initial_time, duration,
        optimizer = tutorial_optimizer(), outages, monitors)
    @test get_settings(caller_run) == get_settings(selected_only)
    @test isapprox(caller_run.input.mw, selected_only.input.mw;
        atol = get_mw_tolerance(tol), rtol = 0)
    @test isequal(get_selected_pairs(caller_run), get_selected_pairs(selected_only))

    selection = validated_selection(validate_flowgates(sys, selected_only))
    annotated = annotate_flowgates(sys, selection)
    reloaded, _ = check_rts_system_export(sys, selection; directory)
    for candidate in (sys, annotated, reloaded)
        @test physical_inventory(candidate) == before
        @test assignments(candidate) == before_assignments
    end

    @info "RTS geographical numerical regression" outage_area monitor_area monitor_zone eligible_outages =
        length(eligible_out) eligible_monitors = length(eligible_mon) evaluated_pairs =
        length(expected) unrestricted_pairs = size(scores, 1) selected_pairs =
        size(get_selected_pairs(selected_only), 1) unrestricted_selected =
        size(full_selected, 1) unrestricted_outages =
        count(isnothing, inventory.outage_reason) unrestricted_monitors =
        count(isnothing, inventory.monitor_reason) mw_error loading_error
    if "--benchmark-geography" in ARGS
        measure_rts_geography(sys, full.input; outages, monitors)
    end
end

function measure_rts_geography(sys::PSY.System, input::FGS.RealizedFlows;
    outages::CircuitFilter, monitors::CircuitFilter)
    network = FGS._build_network(sys)
    choices = (
        (; phase = :unrestricted_resolution, run = () -> FGS._screening_settings(sys)),
        (;
            phase = :geographic_resolution,
            run = () ->
                FGS._resolve_geography(
                    sys,
                    FGS._geographic_criteria(outages);
                    role = :outage,
                ),
        ),
        (;
            phase = :regional_resolution,
            run = () -> FGS._screening_settings(sys; outages, monitors),
        ),
        (;
            phase = :unrestricted_screen,
            run = () -> FGS._screen_realized(sys, input; network),
        ),
        (;
            phase = :regional_screen,
            run = () ->
                FGS._screen_realized(sys, input; network, outages, monitors),
        ),
    )
    for (; phase, run) in choices
        run()
        GC.gc()
        samples = [@timed run() for _ in 1:5]
        seconds = sort!([s.time for s in samples])
        bytes = sort!([s.bytes for s in samples])
        @info "RTS geography warm benchmark" phase repetitions = length(samples) julia =
            VERSION threads = Threads.nthreads() median_seconds = seconds[3] seconds_range =
            extrema(seconds) median_bytes = bytes[3] allocated_bytes_range = extrema(bytes)
    end
end
