@testset "Screening configuration" begin
    @test_throws DomainError LODFScreening(denominator_tolerance = Inf)
    @test_throws DomainError Tolerances(mw_tolerance = 0)
    changed = Tolerances(Tolerances(; coefficient_tolerance = 1e-7); mw_tolerance = 0.002)
    @test get_mw_tolerance(changed) ≈ 0.002
    @test get_coefficient_tolerance(changed) ≈ 1e-7
end

@testset "Screening configuration displays" begin
    text = sprint(show, MIME"text/plain"(), LODFScreening(; denominator_tolerance = 1e-5))
    @test occursin(r"Denominator tolerance\s+1.0e-5 \(dimensionless\)", text)

    filter = CircuitFilter(; min_kv = 230, allow = ["Line:direct"], areas = ["Area 1"],
        selector = PSY.make_selector(PSY.Line, "direct"))
    text = sprint(show, MIME"text/plain"(), filter)
    @test occursin(r"Voltage floor\s+230\.0 kV", text)
    @test occursin(r"Selector\s+(?!none\b)\S+", text)
    @test occursin(r"Allowlist\s+1 circuit IDs", text)
    @test occursin(r"Areas\s+\"Area 1\"", text)
    @test occursin(r"Circuit types\s+none",
        sprint(show, MIME"text/plain"(), CircuitFilter(; types = [])))

    text = sprint(show, MIME"text/plain"(), Tolerances(; mw_tolerance = 0.002))
    @test occursin(r"Flow tolerance\s+0\.002 MW", text)
    @test occursin(r"Coefficient tolerance\s+1\.0e-8 \(dimensionless\)", text)
end
