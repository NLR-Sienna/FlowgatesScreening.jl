struct ResolvedFilter
    selector_name::Union{Nothing, String}
    matched_uuids::Vector{UUID}
    types::Vector{String}
    min_kv::Float64
    allow::Vector{String}
end

struct ScreeningSettings{M <: AbstractScreeningMethod}
    method::M
    caution_fraction::Float64
    screening_windows::Vector{Tuple{DateTime, DateTime}}
    min_kv::Float64
    outages::ResolvedFilter
    monitors::ResolvedFilter
    missing_emergency_rating::Symbol
    tolerances::Tolerances
    store_all_pairs::Bool
end

function _resolve_filter(sys::PSY.System, filter::CircuitFilter)
    inventory = PSY.get_components(PSY.ACTransmission, sys)
    known_ids = Set(_circuit_id(branch) for branch in inventory)
    for id in filter.allow
        id in known_ids || throw(ArgumentError("unknown allowlisted circuit $id"))
    end
    selector = filter.selector
    matches = if isnothing(selector)
        inventory
    else
        PSY.get_components(selector, sys)
    end
    uuids = UUID[]
    for match in matches
        match isa PSY.ACTransmission ||
            throw(
                ArgumentError(
                    "selector matched non-transmission component $(PSY.get_name(match))",
                ),
            )
        push!(uuids, IS.get_uuid(match))
    end
    selector_name = isnothing(selector) ? nothing : String(IS.get_name(selector))
    return ResolvedFilter(selector_name, sort!(unique!(uuids)),
        sort!(unique!(string.(nameof.(filter.types)))), filter.min_kv,
        sort!(unique(copy(filter.allow))))
end

function _screening_settings(
    sys::PSY.System;
    method::AbstractScreeningMethod = LODFScreening(),
    caution_fraction::Real = 0.9,
    screening_windows::AbstractVector{Tuple{DateTime, DateTime}} = Tuple{
        DateTime,
        DateTime,
    }[],
    min_kv::Real = 0.0,
    outages::CircuitFilter = CircuitFilter(),
    monitors::CircuitFilter = CircuitFilter(),
    missing_emergency_rating::Symbol = :normal,
    tolerances::Tolerances = Tolerances(),
    store_all_pairs::Bool = false,
)
    method isa LODFScreening ||
        throw(ArgumentError("unsupported screening method $(typeof(method))"))
    fraction = Float64(caution_fraction)
    isfinite(fraction) && 0 < fraction <= 1 ||
        throw(DomainError(caution_fraction, "caution_fraction must be in (0, 1]"))
    kv = Float64(min_kv)
    isfinite(kv) && kv >= 0 ||
        throw(DomainError(min_kv, "min_kv must be finite and nonnegative"))
    missing_emergency_rating in (:normal, :exclude) ||
        throw(ArgumentError("missing_emergency_rating must be :normal or :exclude"))
    return ScreeningSettings(method, fraction, collect(screening_windows), kv,
        _resolve_filter(sys, outages), _resolve_filter(sys, monitors),
        missing_emergency_rating, tolerances, store_all_pairs)
end
