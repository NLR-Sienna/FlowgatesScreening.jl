function _find_bridges(network::PTDFNetwork)
    neighbors = Dict(bus => Tuple{Int, Int}[] for bus in network.buses)
    for (i, (from, to)) in pairs(network.arcs)
        push!(neighbors[from], (to, i))
        push!(neighbors[to], (from, i))
    end
    visited = Dict{Int, Int}()
    bridges = falses(length(network.arcs))
    function walk!(bus, incoming)
        time = visited[bus] = length(visited) + 1
        low = time
        for (next, edge) in neighbors[bus]
            edge == incoming && continue
            if haskey(visited, next)
                low = min(low, visited[next])
            else
                child_low = walk!(next, edge)
                bridges[edge] = child_low > time
                low = min(low, child_low)
            end
        end
        return low
    end
    walk!(only(network.reference_buses), 0)
    length(visited) == length(network.buses) ||
        throw(ArgumentError("AC matrix arcs do not form a connected network"))
    return bridges
end

function _transfer_factor(network::PTDFNetwork, monitored::_Arc; outaged::_Arc)
    from, to = outaged
    return network.ptdf[monitored, from] - network.ptdf[monitored, to]
end
