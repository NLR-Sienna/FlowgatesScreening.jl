const _candidate_types = (PSY.Line, PSY.MonitoredLine)

"""
    CircuitFilter(;
        selector::Union{Nothing, PSY.ComponentSelector} = nothing,
        types::AbstractVector = [PSY.Line, PSY.MonitoredLine],
        min_kv::Real = 0.0,
        allow::AbstractVector{<:AbstractString} = String[],
        areas::AbstractVector{<:AbstractString} = String[],
        load_zones::AbstractVector{<:AbstractString} = String[],
    ) -> CircuitFilter
    CircuitFilter(filter::CircuitFilter;
        selector::Union{Nothing, PSY.ComponentSelector} = filter.selector,
        types::AbstractVector = filter.types,
        min_kv::Real = filter.min_kv,
        allow::AbstractVector{<:AbstractString} = filter.allow,
        areas::AbstractVector{<:AbstractString} = filter.areas,
        load_zones::AbstractVector{<:AbstractString} = filter.load_zones,
    ) -> CircuitFilter

Restrict one screening role without changing the electrical model. Intersect
matches from a native PowerSystems `selector` with the requested circuit `types`,
an `allow` list of `Type:name` IDs, and a `min_kv` floor at both terminals.
A circuit qualifies geographically when at least one physical terminal
matches every active geographical dimension. Names are exact PowerSystems
names, resolved against the study system before the screen or UC solve.

An empty `types` list selects nothing; an empty `allow` list is unrestricted.
The floor must be finite and nonnegative. Only `Line` and `MonitoredLine` are
supported candidate types. Copy input vectors. In the replacement constructor,
omitted keywords inherit the original filter's values.

## Keyword arguments

 * `areas::AbstractVector{<:AbstractString}`: Exact area names. An empty list
   leaves the area unrestricted.
 * `load_zones::AbstractVector{<:AbstractString}`: Exact load-zone names. An
   empty list leaves the load zone unrestricted.

Each list admits any of its names. Lists are sorted and deduplicated; blank
names are invalid. Pass the same filter to both `outages` and `monitors`
to apply the scope to both roles.

# Fields

 * `selector::S`: Native `PSY.ComponentSelector` or `nothing`; [`get_selector`](@ref) returns it as-is.
 * `types::Vector{DataType}`: Allowed concrete circuit types; [`get_types`](@ref).
 * `min_kv::Float64`: Role voltage floor in kV, applied to both terminals; [`get_min_kv`](@ref).
 * `allow::Vector{String}`: Allowed physical circuit IDs (`Type:name`); [`get_allowlist`](@ref).
 * `areas::Vector{String}`: Allowed area names; [`get_areas`](@ref).
 * `load_zones::Vector{String}`: Allowed load-zone names; [`get_load_zones`](@ref).

Use the getters to read the filter. The vector getters return copies.

## See also

[`get_settings`](@ref) for the resolved criteria and effective voltage floors.
"""
struct CircuitFilter{S <: Union{Nothing, PSY.ComponentSelector}}
    selector::S
    types::Vector{DataType}
    min_kv::Float64
    allow::Vector{String}
    areas::Vector{String}
    load_zones::Vector{String}

    function CircuitFilter(;
        selector::S = nothing,
        types::AbstractVector = collect(_candidate_types),
        min_kv::Real = 0.0,
        allow::AbstractVector{<:AbstractString} = String[],
        areas::AbstractVector{<:AbstractString} = String[],
        load_zones::AbstractVector{<:AbstractString} = String[],
    ) where {S <: Union{Nothing, PSY.ComponentSelector}}
        all(t -> t in _candidate_types, types) ||
            throw(ArgumentError("types must contain only PSY.Line or PSY.MonitoredLine"))
        kv = Float64(min_kv)
        isfinite(kv) && kv >= 0 ||
            throw(DomainError(min_kv, "min_kv must be finite and nonnegative (kV)"))
        return new{S}(selector, DataType[types...], kv, String[allow...],
            _normalize_geographic_names(areas, :areas),
            _normalize_geographic_names(load_zones, :load_zones))
    end
end

function CircuitFilter(
    filter::CircuitFilter;
    selector::Union{Nothing, PSY.ComponentSelector} = filter.selector,
    types::AbstractVector = filter.types,
    min_kv::Real = filter.min_kv,
    allow::AbstractVector{<:AbstractString} = filter.allow,
    areas::AbstractVector{<:AbstractString} = filter.areas,
    load_zones::AbstractVector{<:AbstractString} = filter.load_zones,
)
    return CircuitFilter(; selector, types, min_kv, allow, areas, load_zones)
end

function _normalize_geographic_names(
    names::AbstractVector{<:AbstractString},
    dimension::Symbol,
)
    any(name -> isempty(strip(name)), names) &&
        throw(ArgumentError("$dimension must not contain blank names"))
    return sort!(unique!(String[name for name in names]))
end

"""
    get_selector(filter::CircuitFilter) -> Union{Nothing, PSY.ComponentSelector}

Return the native selector as-is, or `nothing` when no selector constrains the role.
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

"""
    get_areas(filter::CircuitFilter) -> Vector{String}

Return a copy of the exact area names; empty means unrestricted by area.
"""
get_areas(filter::CircuitFilter) = copy(filter.areas)

"""
    get_load_zones(filter::CircuitFilter) -> Vector{String}

Return a copy of the exact load-zone names; empty means unrestricted by load zone.
"""
get_load_zones(filter::CircuitFilter) = copy(filter.load_zones)
