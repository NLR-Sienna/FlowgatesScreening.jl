struct Circuit
    id::String
    uuid::UUID
    type::String
    physical::_Arc
    available::Bool
    arc_index::Union{Nothing, Int}
    orientation::Int8
    normal_mw::Union{Nothing, Float64}
    emergency_mw::Union{Nothing, Float64}
    rating_source::Symbol
    outage_reason::Union{Nothing, Symbol}
    monitor_reason::Union{Nothing, Symbol}
    denominator::Union{Nothing, Float64}
end

_normal_rating(branch::PSY.Line, nameplate) = nameplate
function _normal_rating(branch::PSY.MonitoredLine, nameplate)
    limits = PSY.get_flow_limits(branch)
    return min(nameplate, limits.from_to, limits.to_from)
end

function _ratings(branch::Union{PSY.Line, PSY.MonitoredLine}, settings; base)
    nameplate = PSY.get_rating(branch)
    normal = _normal_rating(branch, nameplate) * base
    emergency = PSY.get_rating_b(branch)
    isfinite(normal) && normal > 0 || return (nothing, nothing, :invalid_normal)
    if isnothing(emergency)
        return if settings.missing_emergency_rating == :normal
            (normal, nameplate * base, :nameplate_fallback)
        else
            (normal, nothing, :missing)
        end
    end
    emergency *= base
    isfinite(emergency) && emergency > 0 || return (normal, nothing, :invalid_emergency)
    return (normal, emergency, :rating_b)
end

function _role_reason(role::ResolvedFilter, branch; min_kv)
    IS.get_uuid(branch) in role.matched_uuids || return :not_selected_by_selector
    string(nameof(typeof(branch))) in role.types || return :not_selected_by_type
    isempty(role.allow) || _circuit_id(branch) in role.allow || return :not_allowlisted
    arc = PSY.get_arc(branch)
    min(PSY.get_base_voltage(PSY.get_from(arc)), PSY.get_base_voltage(PSY.get_to(arc))) >=
    max(min_kv, role.min_kv) || return :below_min_kv
    return nothing
end

function _build_circuits(sys::PSY.System, network::PTDFNetwork; settings)
    bridges = _find_bridges(network)
    inventory =
        sort!(collect(PSY.get_components(PSY.ACTransmission, sys)); by = _circuit_id)
    indices = Dict(arc => i for (i, arc) in pairs(network.arcs))
    counts = Dict{_Arc, Int}()
    for branch in inventory
        PSY.get_available(branch) || continue
        arc = _unordered_arc(_endpoints(branch))
        counts[arc] = get(counts, arc, 0) + 1
    end
    return PSY.with_units_base(sys, PSY.UnitSystem.SYSTEM_BASE) do
        map(inventory) do branch
            _classify_circuit(branch, network; settings, indices, counts, bridges)
        end
    end
end

function _classify_circuit(branch::PSY.ACTransmission, network::PTDFNetwork;
    settings, indices, counts, bridges)
    physical = _endpoints(branch)
    id = _circuit_id(branch)
    uuid = IS.get_uuid(branch)
    type_name = string(nameof(typeof(branch)))
    available = PSY.get_available(branch)
    supported = typeof(branch) in _candidate_types
    arc = get(network.direct_arcs, uuid, nothing)
    index = isnothing(arc) ? nothing : get(indices, arc, nothing)
    orientation = arc == physical ? Int8(1) : arc == reverse(physical) ? Int8(-1) : Int8(0)
    normal, emergency, rating_source = if supported
        _ratings(branch, settings; base = network.base_mva)
    else
        (nothing, nothing, :unsupported)
    end
    endpoints_live =
        PSY.get_available(PSY.get_from(PSY.get_arc(branch))) &&
        PSY.get_available(PSY.get_to(PSY.get_arc(branch)))
    common = if !available || !endpoints_live
        :unavailable
    elseif !supported
        :unsupported_type
    elseif any(bus -> get(network.bus_map, bus, 0) != bus, physical)
        :remapped_terminal
    elseif get(counts, _unordered_arc(physical), 0) > 1
        :parallel_circuit
    elseif isnothing(index) || iszero(orientation)
        :not_direct
    elseif isnothing(normal)
        :invalid_normal_rating
    else
        nothing
    end
    outage_reason = monitor_reason = common
    denominator = nothing
    if isnothing(common)
        denominator = 1 - _transfer_factor(network, arc; outaged = arc)
        outage_reason = if bridges[index]
            :islanding
        elseif !isfinite(denominator) ||
               denominator <= settings.method.denominator_tolerance
            :near_singular
        else
            _role_reason(settings.outages, branch; min_kv = settings.min_kv)
        end
        monitor_reason = if isnothing(emergency)
            if rating_source == :missing
                :missing_emergency_rating
            else
                :invalid_emergency_rating
            end
        else
            _role_reason(settings.monitors, branch; min_kv = settings.min_kv)
        end
    end
    return Circuit(id, uuid, type_name, physical, available, index, orientation, normal,
        emergency, rating_source, outage_reason, monitor_reason, denominator)
end
