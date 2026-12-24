@testset "Circuit filters" begin
    @test_throws DomainError CircuitFilter(min_kv = -1)
    @test_throws ArgumentError CircuitFilter(types = [PSY.ACBus])

    allow = ["Line:direct"]
    types = DataType[PSY.Line]
    selector = PSY.make_selector(PSY.Line, "direct")
    outages = CircuitFilter(; selector, types, allow, min_kv = 115)
    empty!(allow)
    empty!(types)
    empty!(get_allowlist(outages))
    empty!(get_types(outages))
    monitors = CircuitFilter(outages; min_kv = 231)
    @test get_selector(monitors) === selector
    @test get_types(monitors) == [PSY.Line]
    @test get_allowlist(monitors) == ["Line:direct"]
    @test get_min_kv(outages) ≈ 115
    @test get_min_kv(monitors) ≈ 231

    sys = build_triangle_case()
    network = FGS._build_network(sys)
    settings = FGS._screening_settings(sys; outages, monitors)
    circuits = Dict(c.id => c for c in FGS._build_circuits(sys, network; settings))
    @test isnothing(circuits["Line:direct"].outage_reason)
    @test circuits["Line:direct"].monitor_reason == :below_min_kv
    @test circuits["Line:forward"].outage_reason == :not_selected_by_selector
    @test_throws "non-transmission" FGS._screening_settings(sys;
        outages = CircuitFilter(; selector = PSY.make_selector(PSY.ACBus)))
end

@testset "Geographical filter configuration" begin
    areas = [SubString("West", 1), SubString("East", 1), SubString("West", 1)]
    zones = ["Peak"]
    filter = CircuitFilter(; areas, load_zones = zones)
    empty!(areas)
    empty!(zones)
    @test get_areas(filter) == ["East", "West"]
    @test get_load_zones(filter) == ["Peak"]
    empty!(get_areas(filter))
    empty!(get_load_zones(filter))
    replacement = CircuitFilter(filter; min_kv = 230, areas = String[])
    @test isempty(get_areas(replacement))
    @test get_load_zones(replacement) == ["Peak"]
    @test get_areas(filter) == ["East", "West"]
    @test_throws ArgumentError CircuitFilter(; areas = [" "])
    @test_throws ArgumentError CircuitFilter(; load_zones = [""])
end

function add_test_geography!(sys::PSY.System)
    west, east, empty_area = (PSY.Area(name) for name in ("West", "East", "Empty"))
    peak, valley = (PSY.LoadZone(name, 0.0, 0.0) for name in ("Peak", "Valley"))
    for topology in (west, east, empty_area, peak, valley)
        PSY.add_component!(sys, topology)
    end
    PSY.set_area!(PSY.get_bus(sys, 10), west)
    PSY.set_area!(PSY.get_bus(sys, 30), east)
    PSY.set_load_zone!(PSY.get_bus(sys, 10), valley)
    PSY.set_load_zone!(PSY.get_bus(sys, 30), peak)
    PSY.set_load_zone!(PSY.get_bus(sys, 70), valley)
    return (; west, east, empty_area, peak, valley)
end

@testset "Physical geography, audit and validation" begin
    sys = build_triangle_case()
    geo = add_test_geography!(sys)
    network = FGS._build_network(sys)
    input = build_triangle_flows(network)
    run_screen(; outages::CircuitFilter = CircuitFilter(),
        monitors::CircuitFilter = CircuitFilter()) =
        FGS._screen_realized(sys, input; network, store_all_pairs = true, outages, monitors)
    west = CircuitFilter(; areas = ["West"])
    peak = CircuitFilter(; load_zones = ["Peak"])
    @test_throws "outage" run_screen(; outages = CircuitFilter(; areas = ["west"]))
    @test_throws "load_zones" run_screen(;
        monitors = CircuitFilter(; load_zones = ["missing"]),
    )
    @test_throws "unknown" run_screen(; outages = CircuitFilter(; areas = [" West"]))

    baseline = run_screen()
    unrestricted = CircuitFilter(; areas = String[], load_zones = String[])
    @test isequal(
        get_pair_scores(baseline),
        get_pair_scores(run_screen(; outages = unrestricted)),
    )
    @test isnothing(get_settings(baseline).monitors.geographic_uuids)
    screen = run_screen(; outages = west, monitors = peak)
    branches = get_branches(screen)
    @test branches.id[isnothing.(branches.outage_reason)] == ["Line:direct", "Line:forward"]
    @test branches.id[isnothing.(branches.monitor_reason)] ==
          ["Line:forward", "Line:reverse"]
    @test branches.outage_reason[branches.id .== "Line:reverse"] ==
          [:missing_geographic_assignment]
    @test branches.monitor_reason[branches.id .== "Line:direct"] ==
          [:outside_geographic_scope]
    @test isequal(branches.from_area, ["West", "West", missing])
    @test isequal(branches.to_area, [missing, "East", "East"])
    @test all((name::Symbol) -> eltype(branches[!, name]) === Union{Missing, String},
        (:from_area, :to_area, :from_load_zone, :to_load_zone))
    @test branches.from_load_zone == fill("Valley", 3)
    @test branches.to_load_zone == ["Valley", "Peak", "Peak"]
    @test get_evaluated_pair_count(get_coverage(screen)) == 3
    full = get_pair_scores(baseline)
    @test isequal(
        get_pair_scores(screen),
        full[
            in.(
                full.outage,
                Ref(Set(["Line:direct", "Line:forward"])),
            ) .& in.(full.monitor, Ref(Set(["Line:forward", "Line:reverse"]))),
            :,
        ],
    )
    @test isequal(screen.input.mw, baseline.input.mw)
    @test get_provenance(screen).system_digest == get_provenance(baseline).system_digest

    # The assigned West terminal is not Peak; the unset area of the other
    # Valley terminal cannot turn a known zone mismatch into a possible match.
    split = run_screen(; outages = CircuitFilter(west; load_zones = ["Peak"]))
    @test get_branches(split).outage_reason == fill(:outside_geographic_scope, 3)
    @test get_evaluated_pair_count(get_coverage(split)) == 0
    @test get_status(validate_flowgates(sys, split)) == :empty_selection
    empty_scope = run_screen(; monitors = CircuitFilter(; areas = ["Empty"]))
    @test isempty(get_settings(empty_scope).monitors.geographic_uuids)
    @test get_evaluated_pair_count(get_coverage(empty_scope)) == 0
    @test isempty(get_selected_pairs(empty_scope))

    reordered = run_screen(; outages = CircuitFilter(; areas = ["West", "East", "West"]))
    canonical = run_screen(; outages = CircuitFilter(; areas = ["East", "West"]))
    @test get_settings(reordered) == get_settings(canonical)
    @test get_provenance(reordered).digest == get_provenance(canonical).digest
    settings = get_settings(screen)
    empty!(settings.outages.areas)
    empty!(settings.outages.geographic_uuids)
    @test get_settings(screen).outages.areas == ["West"]
    @test length(get_settings(screen).outages.geographic_uuids) == 2

    valid = validated_selection(validate_flowgates(sys, screen))
    @test !isempty(get_selected_pairs(valid))
    changed = deepcopy(valid)
    empty!(changed.geography.outages.criteria.areas)
    @test_throws "modified" annotate_flowgates(sys, changed)

    area_only = run_screen(; outages = west)
    PSY.set_load_zone!(PSY.get_bus(sys, 10), geo.peak)
    @test get_status(validate_flowgates(sys, area_only)) == :passed
    @test_throws "monitor geographical assignments changed" validate_flowgates(sys, screen)
    PSY.set_load_zone!(PSY.get_bus(sys, 10), geo.valley)
    PSY.set_area!(PSY.get_bus(sys, 70), geo.east)
    @test_throws "rescreen" validate_flowgates(sys, screen)
    @test_throws "rescreen" annotate_flowgates(sys, valid)
    mktempdir() do directory::String
        @test_throws "rescreen" export_flowgates(
            sys,
            valid;
            directory = joinpath(directory, "stale"),
        )
        @test isempty(readdir(directory))
    end
    @test get_status(validate_flowgates(sys, baseline)) == :passed
    @test get_provenance(run_screen()).system_digest ==
          get_provenance(baseline).system_digest
end
