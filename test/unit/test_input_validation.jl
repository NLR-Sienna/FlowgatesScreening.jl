@testset "Realized branch flows" begin
    sys = build_triangle_case()
    network = FGS._build_network(sys)
    @test sort(network.buses) == [10, 30, 70]
    @test network.reference_buses == [10]
    hours = [DateTime(2026, 1, 1), DateTime(2026, 1, 1, 1)]
    input = FGS._realized_flows(network, hours; columns = [(30, 70), (10, 70), (10, 30)],
        mw = [100/3 200/3 100/3; 30 60 30], source = :test)
    by_arc = Dict(arc => input.mw[:, i] for (i, arc) in pairs(input.layout.arcs))
    for (arc, expected) in [((10, 30), [100 / 3, 30]), ((10, 70), [200 / 3, 60]),
        ((70, 30), [-100 / 3, -30])]
        value = haskey(by_arc, arc) ? by_arc[arc] : -by_arc[reverse(arc)]
        @test value ≈ expected
    end
    @test_throws ArgumentError FGS._realized_flows(network, hours[[1, 1]];
        columns = network.arcs, mw = zeros(2, 3), source = :test)
    @test_throws ArgumentError FGS._realized_flows(network, hours;
        columns = network.arcs[1:2], mw = zeros(2, 2), source = :test)
    @test_throws DomainError FGS._realized_flows(network, hours;
        columns = network.arcs, mw = fill(NaN, 2, 3), source = :test)

    @test isequal(
        FGS._screened_hours(hours, [(hours[1], hours[2]), (hours[1], hours[2] + Hour(1))]),
        [1, 2],
    )
    @test_throws ArgumentError FGS._screened_hours(
        hours,
        [(hours[1] + Minute(30), hours[2])],
    )
end
