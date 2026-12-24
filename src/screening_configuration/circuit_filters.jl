const _candidate_types = (PSY.Line, PSY.MonitoredLine)

"""
    CircuitFilter(; selector = nothing, types = [PSY.Line, PSY.MonitoredLine],
                  min_kv = 0.0, allow = String[]) -> CircuitFilter
    CircuitFilter(filter::CircuitFilter; selector, types, min_kv, allow) -> CircuitFilter

Restrict one screening role without changing the electrical model. Intersect
matches from a native PowerSystems `selector` with the requested circuit `types`,
an `allow` list of `Type:name` IDs, and a `min_kv` floor at both terminals.

An empty `types` list selects nothing; an empty `allow` list is unrestricted.
The floor must be finite and nonnegative. Only `Line` and `MonitoredLine` are
supported candidate types. Copy input vectors. In the replacement constructor,
omitted keywords inherit the original filter's values.
"""
struct CircuitFilter{S <: Union{Nothing, PSY.ComponentSelector}}
    selector::S
    types::Vector{DataType}
    min_kv::Float64
    allow::Vector{String}

    function CircuitFilter(;
        selector::S = nothing,
        types::AbstractVector = collect(_candidate_types),
        min_kv::Real = 0.0,
        allow::AbstractVector{<:AbstractString} = String[],
    ) where {S <: Union{Nothing, PSY.ComponentSelector}}
        all(t -> t in _candidate_types, types) ||
            throw(ArgumentError("types must contain only PSY.Line or PSY.MonitoredLine"))
        kv = Float64(min_kv)
        isfinite(kv) && kv >= 0 ||
            throw(DomainError(min_kv, "min_kv must be finite and nonnegative (kV)"))
        return new{S}(selector, DataType[types...], kv, String[allow...])
    end
end

function CircuitFilter(
    filter::CircuitFilter;
    selector = filter.selector,
    types = filter.types,
    min_kv = filter.min_kv,
    allow = filter.allow,
)
    return CircuitFilter(; selector, types, min_kv, allow)
end

"""
    get_selector(filter::CircuitFilter) -> Union{Nothing, PSY.ComponentSelector}

Return the native selector, or `nothing` when unconstrained by a selector.
"""
get_selector(filter::CircuitFilter) = filter.selector

"""
    get_types(filter::CircuitFilter) -> Vector{DataType}

Return a copy of the allowed concrete circuit types.
"""
get_types(filter::CircuitFilter) = copy(filter.types)

"""
    get_min_kv(filter::CircuitFilter) -> Float64

Return the minimum voltage in kV at each circuit terminal.
"""
get_min_kv(filter::CircuitFilter) = filter.min_kv

"""
    get_allowlist(filter::CircuitFilter) -> Vector{String}

Return a copy of the allowed circuit IDs; empty means unrestricted.
"""
get_allowlist(filter::CircuitFilter) = copy(filter.allow)
