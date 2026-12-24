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

@testset "Validation and annotation on the analytical triangle" begin
    sys = build_triangle_case()
    start = DateTime(2026, 1, 1)
    owner = only(PSY.get_components(PSY.Source, sys))
    data =
        PSY.TimeSeries.TimeArray(collect(start:Hour(1):(start + Hour(2))), [1.0, 0.9, 0.8])
    PSY.add_time_series!(sys, owner, PSY.SingleTimeSeries(; name = "profile", data))
    PSY.transform_single_time_series!(sys, Hour(2), Hour(1); resolution = Hour(1))
    network = FGS._build_network(sys)
    input = FGS._realized_flows(network, [start];
        columns = [(10, 70), (10, 30), (70, 30)],
        mw = reshape([200 / 3, 100 / 3, -100 / 3], 1, 3),
        source = :test, verified_origin = true)
    screen = FGS._screen_realized(
        sys,
        input;
        network,
        outages = CircuitFilter(; allow = ["Line:direct"]),
    )
    check = validate_flowgates(sys, screen)
    @test get_status(check) == :passed
    dc = get_dc_checks(check)
    @test all(
        row -> row.predicted_mw ≈ row.solved_mw,
        eachrow(dc[dc.status .== :passed, :]),
    )
    @test all(
        row -> row.base_mw ≈ row.solved_base_mw,
        eachrow(dc[dc.status .== :passed, :]),
    )
    @test size(get_modf_checks(check), 1) == size(get_selected_pairs(screen), 1)

    valid = validated_selection(check)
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

    empty_screen =
        FGS._screen_realized(sys, input; network, outages = CircuitFilter(; types = []))
    empty_report = validate_flowgates(sys, empty_screen)
    @test get_status(empty_report) == :empty_selection
    @test_throws ArgumentError validated_selection(empty_report)

    screen.scores.post_mw[1] *= -1
    @test_throws ArgumentError validate_flowgates(sys, screen)
    check.modf_checks.passed[1] = false
    @test_throws ArgumentError validated_selection(check)
end
