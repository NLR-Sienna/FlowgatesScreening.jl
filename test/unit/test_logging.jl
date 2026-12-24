@testset "Screening logs grouped exclusions and stage summaries" begin
    sys = build_triangle_case()
    network = FGS._build_network(sys)
    input = build_triangle_flows(network)
    outages = CircuitFilter(; allow = ["Line:direct"])
    result = @test_logs (
        :info, "Screening realized operating data",
    ) (
        :warn, "Circuits were not evaluated; see get_exclusions",
    ) (
        :info, "Screening finished",
    ) FGS._screen_realized(sys, input; network, outages)
    @test get_excluded_outage_count(get_coverage(result)) == 2
end
