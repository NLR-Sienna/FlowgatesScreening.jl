@testset "Analytical triangle screening" begin
    sys = build_triangle_case()
    network = FGS._build_network(sys)
    hours = [DateTime(2026, 1, 1), DateTime(2026, 1, 1, 1)]
    input = FGS._realized_flows(network, hours; columns = [(10, 70), (10, 30), (70, 30)],
        mw = [200/3 100/3 -100/3; 60 30 -30],
        source = :test, verified_origin = true)
    outages = CircuitFilter(; allow = ["Line:direct"])
    monitors = CircuitFilter(; allow = ["Line:reverse"])
    screen = FGS._screen_realized(sys, input; network, outages, monitors)
    full =
        FGS._screen_realized(sys, input; network, outages, monitors, store_all_pairs = true)
    pairs = get_selected_pairs(screen)
    @test isequal(pairs, get_pair_scores(full))
    @test_throws ArgumentError get_pair_scores(screen)
    @test only(pairs.post_mw) ≈ -100 atol = 1e-5
    @test only(pairs.loading) ≈ 1.25
    @test only(pairs.normal_mw) ≈ 60
    @test only(pairs.emergency_mw) ≈ 80
    @test only(pairs.critical_time) == first(hours)
    @test only(pairs.base_violations) == 0
    @test only(pairs.n1_violations) == 2
    @test get_evaluated_pair_count(get_coverage(screen)) == 1
    @test get_screened_timestamps(get_coverage(screen)) == hours
    @test isequal(screen.samples, full.samples)
    empty!(pairs)
    @test size(get_selected_pairs(screen), 1) == 1

    above_caution = nextfloat(0.9) * 80
    boundary =
        FGS._realized_flows(network, hours; columns = [(10, 70), (10, 30), (70, 30)],
            mw = [0 0 -72; 0 0 -above_caution], source = :test, verified_origin = true)
    equal_only = FGS._screen_realized(sys, boundary; network, outages, monitors,
        screening_windows = [(first(hours), last(hours))], store_all_pairs = true)
    above_only = FGS._screen_realized(sys, boundary; network, outages, monitors,
        screening_windows = [(last(hours), last(hours) + Hour(1))],
        store_all_pairs = true)
    @test only(get_pair_scores(equal_only).loading) == 0.9
    @test isempty(get_selected_pairs(equal_only))
    @test only(get_selected_pairs(above_only).loading) == nextfloat(0.9)

    settings = FGS._screening_settings(sys; store_all_pairs = true)
    circuits = FGS._build_circuits(sys, network; settings)
    one = FGS._rank_pairs(input, circuits; hours = 1:2, network, settings, batch_size = 1)
    two = FGS._rank_pairs(input, circuits; hours = 1:2, network, settings, batch_size = 2)
    @test isequal(one, two)
    selected_settings = FGS._screening_settings(sys)
    streamed = FGS._rank_pairs(input, circuits; hours = 1:2, network,
        settings = selected_settings, batch_size = 3)
    @test streamed.evaluated == one.evaluated
    @test isequal(streamed.scores, one.scores[one.scores.selected, :])
    @test isequal(streamed.samples, one.samples)
end
