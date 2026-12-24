function build_triangle_case()
    sys = PSY.System(100.0)
    buses = map((10, 30, 70)) do label
        bus = PSY.ACBus(;
            number = label,
            name = string(label),
            available = true,
            bustype = label == 10 ? PSY.ACBusTypes.REF : PSY.ACBusTypes.PQ,
            angle = 0.0,
            magnitude = 1.0,
            voltage_limits = (min = 0.9, max = 1.1),
            base_voltage = 230.0,
        )
        PSY.add_component!(sys, bus)
        return bus
    end
    PSY.add_component!(
        sys,
        PSY.Source(; name = "reference source", available = true,
            bus = first(buses), active_power_limits = (min = 0.0, max = 2.0)),
    )
    for (name, from, to) in (("direct", 1, 3), ("forward", 1, 2), ("reverse", 3, 2))
        line = PSY.Line(;
            name,
            available = true,
            active_power_flow = 0.0,
            reactive_power_flow = 0.0,
            arc = PSY.Arc(; from = buses[from], to = buses[to]),
            r = 0.0,
            x = 0.1,
            b = (from = 0.0, to = 0.0),
            rating = 0.6,
            rating_b = 0.8,
            angle_limits = (min = -0.5, max = 0.5),
        )
        PSY.add_component!(sys, line)
    end
    return sys
end
