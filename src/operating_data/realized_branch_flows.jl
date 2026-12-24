"""
    AbstractScreeningInput

Define method-specific operating data. LODF screening uses an internal
snapshot of verified realized DC branch flows.
"""
abstract type AbstractScreeningInput end

struct FlowLayout
    hours::Vector{DateTime}
    buses::Vector{Int}
    arcs::Vector{_Arc}
    reference_buses::Vector{Int}
    base_mva::Float64
    bus_map::Dict{Int, Int}
    direct_arcs::Dict{UUID, _Arc}
    system_digest::String
end

struct RealizedFlows <: AbstractScreeningInput
    layout::FlowLayout
    mw::Matrix{Float64}
    source::Symbol
    verified_origin::Bool
    run_metadata::Dict{String, String}
end

function _check_hourly(hours::AbstractVector{DateTime})
    isempty(hours) && throw(ArgumentError("realized calendar is empty"))
    for i in 2:length(hours)
        hours[i] == hours[i - 1] + Hour(1) ||
            throw(
                ArgumentError("expected one hour after $(hours[i - 1]), found $(hours[i])"),
            )
    end
    return
end

function _realized_flows(
    network::PTDFNetwork,
    hours::AbstractVector{DateTime};
    columns::AbstractVector{_Arc},
    mw::AbstractMatrix,
    source::Symbol,
    verified_origin::Bool = false,
    run_metadata::Dict{String, String} = Dict{String, String}(),
)
    _check_hourly(hours)
    size(mw) == (length(hours), length(columns)) ||
        throw(
            ArgumentError(
                "realized matrix dimensions do not match its hours and directed arcs",
            ),
        )
    index = Dict(arc => i for (i, arc) in pairs(network.arcs))
    normalized = Matrix{Float64}(undef, length(hours), length(index))
    seen = falses(length(index))
    for (j, arc) in pairs(columns)
        column = get(index, arc, 0)
        direction = 1
        if column == 0
            column = get(index, reverse(arc), 0)
            direction = -1
        end
        column != 0 || throw(ArgumentError("unexpected realized arc $arc"))
        for i in eachindex(hours)
            value = mw[i, j]
            value isa Real && isfinite(Float64(value)) ||
                throw(DomainError(value, "nonfinite flow on arc $arc at $(hours[i])"))
            signed = direction * Float64(value)
            if seen[column]
                abs(normalized[i, column] - signed) <= 0.001 ||
                    throw(ArgumentError("conflicting realized arc $arc at $(hours[i])"))
            else
                normalized[i, column] = signed
            end
        end
        seen[column] = true
    end
    missing_column = findfirst(!, seen)
    isnothing(missing_column) ||
        throw(ArgumentError("missing realized arc $(network.arcs[missing_column])"))
    layout = FlowLayout(copy(hours), copy(network.buses), copy(network.arcs),
        copy(network.reference_buses), network.base_mva, copy(network.bus_map),
        copy(network.direct_arcs), network.system_digest)
    return RealizedFlows(layout, normalized, source, verified_origin, copy(run_metadata))
end

function _screened_hours(
    hours::Vector{DateTime},
    windows::AbstractVector{Tuple{DateTime, DateTime}},
)
    isempty(windows) && return collect(eachindex(hours))
    offsets = Dict(time => i for (i, time) in pairs(hours))
    offsets[last(hours) + Hour(1)] = length(hours) + 1
    active = falses(length(hours))
    for (start, stop) in windows
        start < stop ||
            throw(ArgumentError("empty or inverted screening window [$start, $stop)"))
        first_hour = get(offsets, start, 0)
        after_last = get(offsets, stop, 0)
        first_hour > 0 && after_last > 0 ||
            throw(
                ArgumentError(
                    "screening window [$start, $stop) is outside the realized hourly grid",
                ),
            )
        active[first_hour:(after_last - 1)] .= true
    end
    return findall(active)
end
