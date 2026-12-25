@testset "Native monitor UUIDs round-trip as a set" begin
    outage = PSY.FixedForcedOutage(;
        outage_status = 0.0, monitored_components = Base.UUID.(1:32),
    )
    reloaded = deepcopy(outage)
    sizehint!(PSY.get_monitored_components(reloaded), 2048)
    @test isnothing(FGS._verify_owners([outage], [reloaded]))
    pop!(PSY.get_monitored_components(reloaded))
    @test_throws ArgumentError FGS._verify_owners([outage], [reloaded])
end

@testset "Annotation and export on the analytical triangle" begin
    sys = build_triangle_case()
    start = DateTime(2026, 1, 1)
    owner = only(PSY.get_components(PSY.Source, sys))
    data =
        PSY.TimeSeries.TimeArray(collect(start:Hour(1):(start + Hour(2))), [1.0, 0.9, 0.8])
    PSY.add_time_series!(sys, owner, PSY.SingleTimeSeries(; name = "profile", data))
    PSY.transform_single_time_series!(sys, Hour(2), Hour(1); resolution = Hour(1))
    network = FGS._build_network(sys)
    input = build_triangle_flows(network)
    screen = FGS._screen_realized(
        sys,
        input;
        network,
        outages = CircuitFilter(; allow = ["Line:direct"]),
    )
    check = validate_flowgates(sys, screen)
    valid = validated_selection(check)
    check_text = sprint(show, MIME"text/plain"(), check)
    @test occursin(r"Status\s+:passed", check_text)
    @test occursin(r"Selected-pair MODF checks\s+2 / 2 passed", check_text)
    @test occursin(r"Validated pairs\s+2",
        sprint(show, MIME"text/plain"(), valid))
    annotated = annotate_flowgates(sys, valid)
    @test isempty(PSY.get_supplemental_attributes(PSY.Outage, sys))
    attribute = only(PSY.get_supplemental_attributes(PSY.FixedForcedOutage, annotated))
    @test iszero(PSY.get_outage_status(attribute))
    @test Set(string.(PSY.get_monitored_components(attribute))) ==
          Set(get_selected_pairs(valid).monitor_uuid)

    mktempdir() do directory
        target = joinpath(directory, "bundle with spaces")
        bundle = export_flowgates(sys, valid; directory = target)
        @test isfile(get_system_path(bundle))
        bundle_text = sprint(show, MIME"text/plain"(), bundle)
        @test occursin(get_system_path(bundle), bundle_text)
        @test occursin(r"Manifest rows\s+2", bundle_text)
        @test Set(get_manifest(bundle).monitor_uuid) ==
              Set(get_selected_pairs(valid).monitor_uuid)
        reloaded = PSY.System(get_system_path(bundle); time_series_read_only = true)
        restored = PSY.get_component(PSY.Source, reloaded, PSY.get_name(owner))
        profile = PSY.get_time_series(PSY.SingleTimeSeries, restored, "profile")
        @test PSY.TimeSeries.timestamp(PSY.get_data(profile)) ==
              PSY.TimeSeries.timestamp(data)
        @test PSY.TimeSeries.values(PSY.get_data(profile)) == PSY.TimeSeries.values(data)
        @test_throws ArgumentError export_flowgates(sys, valid; directory = target)
    end

    empty!(get_modf_checks(check))
    @test validated_selection(check) === valid
    check.modf_checks.passed[1] = false
    @test_throws ArgumentError validated_selection(check)
end
