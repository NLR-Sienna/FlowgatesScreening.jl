function build_geographic_ring(; reverse_ties::Bool = false, mixed::Bool = false)
    sys = PSY.System(100.0)
    areas = [PSY.Area(name) for name in ("A", "B", "C")]
    zones = [PSY.LoadZone(name, 0.0, 0.0) for name in ("X", "Y", "Z")]
    for topology in (areas..., zones...)
        PSY.add_component!(sys, topology)
    end
    buses = map(1:6) do i::Int
        bus = PSY.ACBus(; number = i, name = string(i), available = true,
            bustype = i == 1 ? PSY.ACBusTypes.REF : PSY.ACBusTypes.PQ,
            angle = 0.0, magnitude = 1.0, voltage_limits = (min = 0.9, max = 1.1),
            # Keep real PSY lines within the endpoint voltage check while straddling the outage floor.
            base_voltage = mixed && i >= 5 ? 229.0 : 230.0,
            area = areas[cld(i, 2)], load_zone = zones[(1, 3, 3, 2, 1, 1)[i]])
        PSY.add_component!(sys, bus)
        return bus
    end
    PSY.add_component!(
        sys,
        PSY.Source(; name = "reference", available = true,
            bus = first(buses), active_power_limits = (min = 0.0, max = 2.0)),
    )
    for (f, t) in ((1, 2), (2, 3), (3, 4), (4, 6), (5, 6), (5, 1))
        name = "$f-$t"
        if reverse_ties && name in ("2-3", "5-1")
            f, t = t, f
        end
        fields = (; name, available = true, active_power_flow = 0.0,
            reactive_power_flow = 0.0, arc = PSY.Arc(; from = buses[f], to = buses[t]),
            r = 0.0, x = 0.1, b = (from = 0.0, to = 0.0), rating = 0.6,
            rating_b = 0.8, angle_limits = (min = -0.5, max = 0.5))
        branch = if mixed && name == "3-4"
            PSY.MonitoredLine(; fields..., flow_limits = (from_to = 0.6, to_from = 0.6))
        else
            PSY.Line(; fields...)
        end
        PSY.add_component!(sys, branch)
    end
    return sys
end

function screen_ring(
    sys::PSY.System,
    outages::CircuitFilter;
    monitors::CircuitFilter = outages,
)
    network = FGS._build_network(sys)
    input = FGS._realized_flows(network, [DateTime(2026, 1, 1)];
        columns = network.arcs, mw = zeros(1, length(network.arcs)),
        source = :test, verified_origin = true)
    return FGS._screen_realized(
        sys,
        input;
        network,
        outages,
        monitors,
        store_all_pairs = true,
    )
end

function check_diagram_candidates(screen::ScreeningResult;
    outages::Vector{String}, monitors::Vector{String} = outages)
    rows = get_branches(screen)
    @test rows.id[isnothing.(rows.outage_reason)] == sort!(["Line:$id" for id in outages])
    @test rows.id[isnothing.(rows.monitor_reason)] == sort!(["Line:$id" for id in monitors])
    @test length(unique(rows.uuid)) == 6
    @test get_evaluated_pair_count(get_coverage(screen)) ==
          length(outages) * length(monitors) - length(intersect(outages, monitors))
end

@testset "Six-bus tutorial figures" begin
    sys = build_geographic_ring()
    a = CircuitFilter(; areas = ["A"])
    ab = CircuitFilter(; areas = ["B", "A", "B"])
    abc = CircuitFilter(; areas = ["A", "B", "C"], min_kv = 230)
    xy = CircuitFilter(; load_zones = ["X", "Y"])
    for system in (sys, build_geographic_ring(; reverse_ties = true))
        check_diagram_candidates(screen_ring(system, a); outages = ["1-2", "2-3", "5-1"])
    end
    check_diagram_candidates(screen_ring(sys, ab);
        outages = ["1-2", "2-3", "3-4", "4-6", "5-1"])
    check_diagram_candidates(screen_ring(sys, abc; monitors = a);
        outages = ["1-2", "2-3", "3-4", "4-6", "5-1", "5-6"],
        monitors = ["1-2", "2-3", "5-1"])
    check_diagram_candidates(screen_ring(sys, xy);
        outages = ["1-2", "3-4", "4-6", "5-1", "5-6"])
    check_diagram_candidates(screen_ring(sys, CircuitFilter(a; load_zones = ["X"]));
        outages = ["1-2", "5-1"])
    check_diagram_candidates(
        screen_ring(sys, CircuitFilter(; areas = ["B"], load_zones = ["X"]));
        outages = String[])

    mixed = build_geographic_ring(; mixed = true)
    selector = PSY.make_selector(PSY.Line)
    high = CircuitFilter(ab; selector, min_kv = 230)
    low = CircuitFilter(high; min_kv = 115)
    screen = screen_ring(mixed, high; monitors = low)
    check_diagram_candidates(screen;
        outages = ["1-2", "2-3"], monitors = ["1-2", "2-3", "4-6", "5-1"])
    branches = get_branches(screen)
    @test branches.outage_reason[branches.id .== "Line:5-1"] == [:below_min_kv]
    @test branches.outage_reason[branches.id .== "Line:5-6"] == [:below_min_kv]
    @test branches.monitor_reason[branches.id .== "Line:5-6"] == [:outside_geographic_scope]
    @test branches.monitor_reason[branches.id .== "MonitoredLine:3-4"] ==
          [:not_selected_by_selector]
    predicate = PSY.make_selector((line::PSY.Line) -> PSY.get_name(line) != "2-3", PSY.Line)
    exact = CircuitFilter(low; selector = predicate, allow = ["Line:1-2", "Line:2-3"])
    check_diagram_candidates(screen_ring(mixed, exact); outages = ["1-2"])
    empty_types = screen_ring(mixed, CircuitFilter(exact; types = []))
    @test get_evaluated_pair_count(get_coverage(empty_types)) == 0
    @test :not_selected_by_type in get_branches(empty_types).outage_reason
end
