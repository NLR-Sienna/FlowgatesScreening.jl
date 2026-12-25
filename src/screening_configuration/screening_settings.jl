struct ResolvedFilter
    selector_name::Union{Nothing, String}
    matched_uuids::Vector{UUID}
    types::Vector{String}
    min_kv::Float64
    allow::Vector{String}
    geography::Union{Nothing, ResolvedGeography}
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

_transmission_uuid(branch::PSY.ACTransmission) = IS.get_uuid(branch)
function _transmission_uuid(component::PSY.Component)
    throw(
        ArgumentError(
            "selector matched non-transmission component $(PSY.get_name(component))",
        ),
    )
end

function _resolve_filter(sys::PSY.System, filter::CircuitFilter;
    geography::Union{Nothing, ResolvedGeography})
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
        push!(uuids, _transmission_uuid(match))
    end
    selector_name = isnothing(selector) ? nothing : String(IS.get_name(selector))
    return ResolvedFilter(selector_name, sort!(unique!(uuids)),
        sort!(unique!(string.(nameof.(filter.types)))), filter.min_kv,
        sort!(unique(copy(filter.allow))), geography)
end

_geographic_criteria(filter::CircuitFilter) =
    (; areas = get_areas(filter), load_zones = get_load_zones(filter))

const _RoleGeographicEvidence = NamedTuple{
    (:outages, :monitors),
    Tuple{Union{Nothing, _GeographicEvidence},
        Union{Nothing, _GeographicEvidence}},
}

_scope_evidence(settings::ScreeningSettings) = _RoleGeographicEvidence((
    _geographic_evidence(settings.outages.geography),
    _geographic_evidence(settings.monitors.geography),
))

function _check_scope_evidence(sys::PSY.System, evidence::_RoleGeographicEvidence)
    _check_geography(sys, evidence.outages; role = :outage)
    evidence.outages == evidence.monitors ||
        _check_geography(sys, evidence.monitors; role = :monitor)
    return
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
    outage_criteria = _geographic_criteria(outages)
    monitor_criteria = _geographic_criteria(monitors)
    outage_geography = _resolve_geography(sys, outage_criteria; role = :outage)
    monitor_geography = if outage_criteria == monitor_criteria
        outage_geography
    else
        _resolve_geography(sys, monitor_criteria; role = :monitor)
    end
    return ScreeningSettings(method, fraction, collect(screening_windows), kv,
        _resolve_filter(sys, outages; geography = outage_geography),
        _resolve_filter(sys, monitors; geography = monitor_geography),
        missing_emergency_rating, tolerances, store_all_pairs)
end
