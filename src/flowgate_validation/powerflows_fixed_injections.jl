function _fixed_injections(input::RealizedFlows, hour::Int)
    layout = input.layout
    buses = Dict(bus => 0.0 for bus in layout.buses)
    for (i, (from, to)) in pairs(layout.arcs)
        p = input.mw[hour, i] / layout.base_mva
        buses[from] += p
        buses[to] -= p
    end
    return buses
end

function _dc_flows(
    sys::PSY.System, input::RealizedFlows;
    outage::Union{Nothing, Circuit} = nothing, hours::Vector{Int},
)
    return mktempdir() do directory
        path = joinpath(directory, "network.json")
        # A time-series-free fast copy is read-only in PSY; reload it before removal.
        PSY.to_json(PSY.fast_deepcopy_system(sys), path)
        copy_system = PSY.System(path; time_series_in_memory = true)
        _solve_dc!(copy_system, input; outage, hours)
    end
end

function _solve_dc!(copy_system::PSY.System, input::RealizedFlows;
    outage::Union{Nothing, Circuit}, hours::Vector{Int})
    if !isnothing(outage)
        branch = PSY.get_component(copy_system, outage.uuid)
        PSY.remove_component!(copy_system, branch)
    end
    layout = input.layout
    return PSY.with_units_base(copy_system, PSY.UnitSystem.SYSTEM_BASE) do
        data = PF.PowerFlowData(PF.DCPowerFlow(; time_steps = length(hours)), copy_system)
        matrix = PF.get_metadata_matrix(data)
        buses = PF.get_bus_axis(data)
        arcs = PF.get_arc_axis(data)
        removed = isnothing(outage) ? nothing : layout.arcs[outage.arc_index::Int]
        Set(buses) == Set(layout.buses) &&
            PNM.get_ref_bus(matrix) == layout.reference_buses ||
            return (
                status = :incomplete,
                reason = :dc_bus_or_reference_mismatch,
                values = nothing,
            )
        remaining = Set(_unordered_arc(arc) for arc in layout.arcs if arc != removed)
        Set(_unordered_arc(arc) for arc in arcs) == remaining &&
            length(arcs) == length(remaining) ||
            return (status = :incomplete, reason = :dc_arc_mismatch, values = nothing)
        reduced = PNM.get_network_reduction_data(matrix)
        bus_map = Dict(bus => bus for bus in buses)
        for (retained, removed_buses) in PNM.get_bus_reduction_map(reduced),
            bus in removed_buses

            bus_map[bus] = retained
        end
        bus_map == layout.bus_map ||
            return (
                status = :incomplete,
                reason = :dc_bus_reduction_mismatch,
                values = nothing,
            )
        for (t, h) in pairs(hours)
            _set_fixed_injections!(data, _fixed_injections(input, h); buses, t)
        end
        try
            PF.solve_power_flow!(data)
        catch err
            err isa LinearAlgebra.SingularException || rethrow()
            return (status = :failed, reason = :singular_dc_system, values = nothing)
        end
        power = PF.get_arc_active_power_flow_from_to(data)
        all(PF.get_converged(data)) && all(isfinite, power) ||
            return (status = :failed, reason = :dc_solve_failed, values = nothing)
        values = Dict(arc => power[i, :] .* layout.base_mva for (i, arc) in pairs(arcs))
        return (; status = :passed, reason = :none, values)
    end
end

function _set_fixed_injections!(data, net; buses, t)
    injections = PF.get_bus_active_power_injections(data)
    withdrawals = PF.get_bus_active_power_withdrawals(data)
    hvdc = PF.get_bus_hvdc_net_power(data)
    for (i, bus) in pairs(buses)
        adjustment = net[bus] - hvdc[i, t]
        injections[i, t] = max(adjustment, 0)
        withdrawals[i, t] = max(-adjustment, 0)
    end
    return
end
