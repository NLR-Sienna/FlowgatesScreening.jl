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
end
