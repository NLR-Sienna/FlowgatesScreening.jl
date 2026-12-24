const _ptdf_tol = 1e-9
const _cache_mib = 16
const _Arc = Tuple{Int, Int}

struct PTDFNetwork
    ptdf::PNM.VirtualPTDF
    buses::Vector{Int}
    arcs::Vector{_Arc}
    reference_buses::Vector{Int}
    base_mva::Float64
    bus_map::Dict{Int, Int}
    direct_arcs::Dict{UUID, _Arc}
    system_digest::String
end

function _endpoints(branch::PSY.ACTransmission)
    arc = PSY.get_arc(branch)
    return PSY.get_number(PSY.get_from(arc)), PSY.get_number(PSY.get_to(arc))
end

_circuit_id(branch) = string(nameof(typeof(branch)), ":", PSY.get_name(branch))
_unordered_arc(arc::_Arc) = minmax(arc...)

function _require_clean_system(sys::PSY.System)
    isempty(PSY.get_supplemental_attributes(PSY.Outage, sys)) ||
        throw(ArgumentError("system already contains outage supplemental attributes"))
    return
end

function _check_static_network(sys::PSY.System)
    for branch in PSY.get_available_components(PSY.DynamicBranch, sys)
        throw(ArgumentError("dynamic branch $(_circuit_id(branch)) is unsupported"))
    end
    for branch in PSY.get_available_components(PSY.ACTransmission, sys)
        branch isa
        Union{PSY.Line, PSY.MonitoredLine, PSY.Transformer2W, PSY.TapTransformer} ||
            throw(
                ArgumentError(
                    "unsupported active AC transmission model $(_circuit_id(branch))",
                ),
            )
    end
    return
end

function _build_network(sys::PSY.System)
    _require_clean_system(sys)
    _check_static_network(sys)
    base = _positive(PSY.get_base_power(sys), "system base MVA")
    ptdf = PSY.with_units_base(sys, PSY.UnitSystem.SYSTEM_BASE) do
        PNM.VirtualPTDF(sys; tol = _ptdf_tol, max_cache_size = _cache_mib)
    end
    arcs = collect(PNM.get_arc_axis(ptdf))
    buses = collect(PNM.get_bus_axis(ptdf))
    references = collect(PNM.get_ref_bus(ptdf))
    length(references) == 1 || throw(ArgumentError("expected one connected AC reference"))
    reductions = PNM.get_network_reduction_data(ptdf)
    PNM.populate_branch_maps_by_type!(reductions)
    bus_map = Dict(bus => bus for bus in buses)
    for (retained, removed) in PNM.get_bus_reduction_map(reductions), bus in removed
        bus_map[bus] = retained
    end
    direct = Dict(
        IS.get_uuid(branch) => arc
        for (arc, branch) in PNM.get_direct_branch_map(reductions)
    )
    mapping = (; buses, arcs, references, base, bus_map, direct)
    system_digest = _system_digest(sys, mapping)
    @debug "Built physical-to-matrix layout" stage = :mapping buses = length(buses) arcs =
        length(arcs)
    return PTDFNetwork(ptdf, buses, arcs, references, base, bus_map, direct, system_digest)
end
