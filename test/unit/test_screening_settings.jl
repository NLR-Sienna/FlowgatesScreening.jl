@testset "Screening configuration" begin
    @test_throws DomainError LODFScreening(denominator_tolerance = Inf)
    @test_throws DomainError Tolerances(mw_tolerance = 0)
    changed = Tolerances(Tolerances(; coefficient_tolerance = 1e-7); mw_tolerance = 0.002)
    @test get_mw_tolerance(changed) ≈ 0.002
    @test get_coefficient_tolerance(changed) ≈ 1e-7
end
