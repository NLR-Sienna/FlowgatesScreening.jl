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
    report_text = sprint(show, MIME"text/plain"(), empty_report)
    @test occursin(r"Status\s+:empty_selection", report_text)
    @test occursin(r"Sampled DC checks\s+0 / 0 passed", report_text)

    screen.scores.post_mw[1] *= -1
    @test_throws ArgumentError validate_flowgates(sys, screen)
end

@testset "Screening result display" begin
    sys = build_triangle_case()
    network = FGS._build_network(sys)
    input = build_triangle_flows(network)
    screen =
        FGS._screen_realized(sys, input; network, min_kv = 100, caution_fraction = 0.95,
            outages = CircuitFilter(; allow = ["Line:direct"]),
            monitors = CircuitFilter(; min_kv = 240))
    text = sprint(show, MIME"text/plain"(), screen)
    @test startswith(text, "ScreeningResult\n")
    @test occursin(r"Caution threshold\s+95\.0%", text)
    @test occursin(r"Effective role floors\s+outage: 100\.0 kV; monitor: 240\.0 kV", text)
    @test occursin(r"Pairs selected\s+0 / 0 evaluated", text)
    @test occursin(r"Score retention\s+selected pairs only", text)
    @test occursin(r"(?m)^\s*outage\s+not_allowlisted\s+2$", text)
    @test occursin(r"(?m)^\s*monitor\s+below_min_kv\s+3$", text)
    @test !occursin(r"(?m)^\s*(outage|monitor)\s+\w+\s+0$", text)

    full = FGS._screen_realized(sys, input; network, store_all_pairs = true)
    text = sprint(show, MIME"text/plain"(), full)
    @test occursin(r"Score retention\s+all evaluated pairs", text)
    @test occursin(r"Exclusions by reason\s+None", text)
    coverage_text = sprint(show, MIME"text/plain"(), get_coverage(full))
    @test occursin(r"Hours screened\s+1 / 1 realized", coverage_text)
    @test occursin(r"Pairs selected\s+4 / 6 evaluated", coverage_text)
    @test occursin(r"Screened timestamps\s+2026-01-01T00:00:00$", chomp(coverage_text))
end
