@testset "Screening configuration" begin
    @test_throws DomainError LODFScreening(denominator_tolerance = Inf)
    @test_throws DomainError Tolerances(mw_tolerance = 0)
    @test_throws DomainError CircuitFilter(min_kv = -1)
    @test_throws ArgumentError CircuitFilter(types = [PSY.ACBus])

    allow = ["Line:direct"]
    types = DataType[PSY.Line]
    selector = PSY.make_selector(PSY.Line)
    outages = CircuitFilter(; selector, types, allow, min_kv = 115)
    empty!(allow)
    empty!(types)
    empty!(get_allowlist(outages))
    empty!(get_types(outages))
    monitors = CircuitFilter(outages; min_kv = 69)
    @test get_selector(monitors) === selector
    @test get_types(monitors) == [PSY.Line]
    @test get_allowlist(monitors) == ["Line:direct"]
    @test get_min_kv(outages) ≈ 115
    @test get_min_kv(monitors) ≈ 69

    changed = Tolerances(Tolerances(; coefficient_tolerance = 1e-7); mw_tolerance = 0.002)
    @test get_mw_tolerance(changed) ≈ 0.002
    @test get_coefficient_tolerance(changed) ≈ 1e-7
end
