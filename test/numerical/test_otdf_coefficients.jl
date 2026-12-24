@testset "Registered MODF coefficients on the analytical triangle" begin
    sys = build_triangle_case()
    network = FGS._build_network(sys)
    outages = CircuitFilter(; allow = ["Line:direct"])
    monitors = CircuitFilter(; allow = ["Line:reverse"])
    screen = FGS._screen_realized(
        sys, build_triangle_flows(network); network, outages, monitors,
    )
    annotated, attributes = FGS._attach_outages(sys, get_selected_pairs(screen))
    matrix = FGS.PNM.VirtualMODF(annotated; tol = FGS._ptdf_tol, max_cache_size = 1)
    attribute = only(values(attributes))
    @test Set(keys(FGS.PNM.get_registered_contingencies(matrix))) ==
          Set([FGS.IS.get_uuid(attribute)])
    row = matrix[(70, 30), attribute]
    # With the direct line open, an injection at 70 uses the 70-to-30 branch.
    expected = [bus == 70 ? 1.0 : 0.0 for bus in FGS.PNM.get_bus_axis(matrix)]
    @test row ≈ expected atol = 1e-9
end
