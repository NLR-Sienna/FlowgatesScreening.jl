const _GeographicCriteria = NamedTuple{
    (:areas, :load_zones), Tuple{Vector{String}, Vector{String}},
}
const _GeographicEvidence = NamedTuple{
    (:criteria, :digest), Tuple{_GeographicCriteria, String},
}
const _BusGeographicMembership = Dict{UUID, Union{Bool, Missing}}

struct ResolvedGeography
    evidence::_GeographicEvidence
    matched_uuids::Vector{UUID}
    incomplete_uuids::Vector{UUID}
end

function _topology_uuids(sys::PSY.System, topology_type::Type{<:PSY.AggregationTopology};
    names::Vector{String}, role::Symbol, dimension::Symbol)
    ids = Set{UUID}()
    unknown = String[]
    for name in names
        topology = PSY.get_component(topology_type, sys, name)
        if isnothing(topology)
            push!(unknown, name)
        else
            push!(ids, IS.get_uuid(topology))
        end
    end
    isempty(unknown) || throw(
        ArgumentError(
            "$role $dimension contains unknown names $(repr(unknown)); check " *
            "the names in the target system and rescreen",
        ),
    )
    return ids
end

_assignment(::Nothing) = nothing
_assignment(topology::PSY.AggregationTopology) =
    (IS.get_uuid(topology), PSY.get_name(topology))

function _dimension_match(
    assignment::Union{Nothing, Tuple{UUID, AbstractString}},
    ids::Set{UUID},
)
    isempty(ids) && return true
    isnothing(assignment) && return missing
    return first(assignment) in ids
end

function _geographic_assignments(
    sys::PSY.System,
    criteria::_GeographicCriteria;
    role::Symbol,
)
    area_ids = _topology_uuids(sys, PSY.Area; names = criteria.areas, role,
        dimension = :areas)
    zone_ids = _topology_uuids(sys, PSY.LoadZone; names = criteria.load_zones, role,
        dimension = :load_zones)
    membership = _BusGeographicMembership()
    buses = sort!(collect(PSY.get_components(PSY.ACBus, sys)); by = IS.get_uuid)
    digest = _digest() do io::IO
        _digest_record!(io, (criteria, sort!(collect(area_ids)), sort!(collect(zone_ids))))
        for bus in buses
            uuid = IS.get_uuid(bus)
            area = isempty(area_ids) ? nothing : _assignment(PSY.get_area(bus))
            zone = isempty(zone_ids) ? nothing : _assignment(PSY.get_load_zone(bus))
            _digest_record!(io, (uuid, area, zone))
            membership[uuid] =
                _dimension_match(area, area_ids) & _dimension_match(zone, zone_ids)
        end
    end
    return (; membership, digest)
end

_terminal_match(::PSY.ACTransmission, ::_BusGeographicMembership) = false
function _terminal_match(branch::Union{PSY.Line, PSY.MonitoredLine},
    membership::_BusGeographicMembership)
    arc = PSY.get_arc(branch)
    return membership[IS.get_uuid(PSY.get_from(arc))] |
           membership[IS.get_uuid(PSY.get_to(arc))]
end

function _resolve_geography(sys::PSY.System, criteria::_GeographicCriteria; role::Symbol)
    isempty(criteria.areas) && isempty(criteria.load_zones) && return nothing
    membership, digest = _geographic_assignments(sys, criteria; role)
    # Keep indeterminate candidates in the native selection so the same rule
    # drives eligibility and the missing-assignment diagnostic.
    selector = PSY.make_selector(
        (branch::PSY.ACTransmission) ->
            !isequal(_terminal_match(branch, membership), false),
        PSY.ACTransmission;
        name = "Geographical circuit scope",
    )
    matched = UUID[]
    incomplete = UUID[]
    for branch in PSY.get_components(selector, sys)
        uuids = ismissing(_terminal_match(branch, membership)) ? incomplete : matched
        push!(uuids, IS.get_uuid(branch))
    end
    return ResolvedGeography((; criteria, digest), sort!(matched), sort!(incomplete))
end

function _check_geography(sys::PSY.System, evidence::Union{Nothing, _GeographicEvidence};
    role::Symbol)
    isnothing(evidence) && return
    _geographic_assignments(sys, evidence.criteria; role).digest == evidence.digest ||
        throw(
            ArgumentError("$role geographical assignments changed; rescreen and validate"),
        )
    return
end

_geographic_reason(::Nothing, ::UUID) = nothing
function _geographic_reason(scope::ResolvedGeography, uuid::UUID)
    insorted(uuid, scope.matched_uuids) && return nothing
    return if insorted(uuid, scope.incomplete_uuids)
        :missing_geographic_assignment
    else
        :outside_geographic_scope
    end
end

_geographic_evidence(::Nothing) = nothing
_geographic_evidence(scope::ResolvedGeography) = scope.evidence
