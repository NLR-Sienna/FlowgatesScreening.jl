@testset "Independent analytical DC power flows" begin
    sys = build_triangle_case()
    network = FGS._build_network(sys)
    outages = CircuitFilter(; allow = ["Line:direct"])
    screen = FGS._screen_realized(sys, build_triangle_flows(network); network, outages)
    report = validate_flowgates(sys, screen)
    @test get_status(report) == :passed
    checks = get_dc_checks(report)
    passed = checks[checks.status .== :passed, :]
    @test !isempty(passed)
    @test all(row -> row.predicted_mw ≈ row.solved_mw, eachrow(passed))
    @test all(row -> row.base_mw ≈ row.solved_base_mw, eachrow(passed))
    @test all(row -> abs(row.solved_mw) ≈ 100, eachrow(passed))
    @test any(==(:empty), checks.status)
end

@testset "Geographical screening preserves signed hourly predictions" begin
    sys = build_triangle_case()
    add_test_geography!(sys)
    network = FGS._build_network(sys)
    start = DateTime(2026, 1, 1)
    hours = [start, start + Hour(1)]
    input = FGS._realized_flows(network, hours;
        columns = [(10, 70), (10, 30), (70, 30)],
        mw = [200/3 100/3 -100/3; -100/3 -50/3 50/3],
        source = :test, verified_origin = true)
    outages = CircuitFilter(; areas = ["West"])
    monitors = CircuitFilter(; load_zones = ["Peak"])
    for (hour, expected_mw) in zip(hours, (-100.0, 50.0))
        screening_windows = [(hour, hour + Hour(1))]
        reference = FGS._screen_realized(sys, input;
            network, screening_windows, store_all_pairs = true)
        regional = FGS._screen_realized(sys, input;
            network, screening_windows, store_all_pairs = true, outages, monitors)
        target(table::FGS.DataFrame) = only(
            eachrow(
                table[
                    (table.outage .== "Line:direct") .& (table.monitor .== "Line:reverse"),
                    :],
            ),
        )
        base = target(get_pair_scores(reference))
        retained = target(get_pair_scores(regional))
        tol = get_mw_tolerance(get_settings(regional).tolerances)
        @test retained.critical_time == base.critical_time == hour
        @test retained.post_mw ≈ base.post_mw atol = tol
        @test retained.post_mw ≈ expected_mw atol = tol
    end
end
