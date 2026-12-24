@testset "Result accessors and stale evidence" begin
    sys = build_triangle_case()
    network = FGS._build_network(sys)
    input = build_triangle_flows(network)
    outages = CircuitFilter(; allow = ["Line:direct"])
    screen = FGS._screen_realized(sys, input; network, outages)
    full =
        FGS._screen_realized(sys, input; network, outages, store_all_pairs = true)
    @test_throws ArgumentError get_pair_scores(screen)
    @test isequal(get_selected_pairs(screen), get_selected_pairs(full))
    selected_count = get_selected_pair_count(get_coverage(screen))
    @test selected_count > 0
    empty!(get_selected_pairs(screen))
    @test size(get_selected_pairs(screen), 1) == selected_count

    empty_screen =
        FGS._screen_realized(sys, input; network, outages = CircuitFilter(; types = []))
    empty_report = validate_flowgates(sys, empty_screen)
    @test get_status(empty_report) == :empty_selection
    @test_throws ArgumentError validated_selection(empty_report)

    screen.scores.post_mw[1] *= -1
    @test_throws ArgumentError validate_flowgates(sys, screen)
end
