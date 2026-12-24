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
