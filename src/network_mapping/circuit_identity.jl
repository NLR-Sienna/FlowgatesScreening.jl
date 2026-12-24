const _Arc = Tuple{Int, Int}

function _endpoints(branch::PSY.ACTransmission)
    arc = PSY.get_arc(branch)
    return PSY.get_number(PSY.get_from(arc)), PSY.get_number(PSY.get_to(arc))
end

_circuit_id(branch) = string(nameof(typeof(branch)), ":", PSY.get_name(branch))
_unordered_arc(arc::_Arc) = minmax(arc...)

function _direct_circuit_arcs(reductions)
    return Dict(
        IS.get_uuid(branch) => arc
        for (arc, branch) in PNM.get_direct_branch_map(reductions)
    )
end

function _physical_arc_counts(inventory)
    counts = Dict{_Arc, Int}()
    for branch in inventory
        PSY.get_available(branch) || continue
        arc = _unordered_arc(_endpoints(branch))
        counts[arc] = get(counts, arc, 0) + 1
    end
    return counts
end

function _circuit_mapping(physical::_Arc, arc; indices, bus_map, counts)
    index = isnothing(arc) ? nothing : get(indices, arc, nothing)
    orientation = arc == physical ? Int8(1) : arc == reverse(physical) ? Int8(-1) : Int8(0)
    reason = if any(bus -> get(bus_map, bus, 0) != bus, physical)
        :remapped_terminal
    elseif get(counts, _unordered_arc(physical), 0) > 1
        :parallel_circuit
    elseif isnothing(index) || iszero(orientation)
        :not_direct
    else
        nothing
    end
    return (; index, orientation, reason)
end
