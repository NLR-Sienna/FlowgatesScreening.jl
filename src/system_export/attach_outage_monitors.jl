function _attach_outages(sys::PSY.System, pairs::DataFrame)
    _require_clean_system(sys)
    copy_system = deepcopy(sys)
    groups = Dict{UUID, Set{UUID}}()
    for pair in eachrow(pairs)
        owner = UUID(pair.outage_uuid)
        monitor = UUID(pair.monitor_uuid)
        owner != monitor || throw(ArgumentError("an outage cannot monitor itself"))
        monitors = get!(Set{UUID}, groups, owner)
        monitor in monitors && throw(
            ArgumentError("duplicate validated pair $(pair.outage) / $(pair.monitor)"),
        )
        push!(monitors, monitor)
    end
    attributes = Dict{UUID, PSY.FixedForcedOutage}()
    for owner in sort!(collect(keys(groups)))
        branch = PSY.get_component(copy_system, owner)
        branch isa Union{PSY.Line, PSY.MonitoredLine} ||
            throw(ArgumentError("outage $owner no longer identifies a supported branch"))
        for uuid in groups[owner]
            PSY.get_component(copy_system, uuid) isa Union{PSY.Line, PSY.MonitoredLine} ||
                throw(
                    ArgumentError("monitor $uuid no longer identifies a supported branch"),
                )
        end
        attribute = PSY.FixedForcedOutage(;
            outage_status = 0.0,
            monitored_components = groups[owner],
        )
        PSY.add_supplemental_attribute!(copy_system, branch, attribute)
        attributes[owner] = attribute
    end
    return copy_system, attributes
end

"""
    annotate_flowgates(sys::PSY.System, selection::ValidatedSelection) -> PSY.System

Attach inactive native `FixedForcedOutage` attributes to a private system copy.
Reject altered selections, mismatched systems, and pre-existing outage data.
"""
function annotate_flowgates(sys::PSY.System, selection::ValidatedSelection)
    _check_seal(selection)
    _check_scope_evidence(sys, selection.geography)
    network = _build_network(sys)
    network.system_digest == selection.system_digest ||
        throw(
            ArgumentError(
                "system differs from the validated system; rescreen and validate",
            ),
        )
    annotated, _ = _attach_outages(sys, selection.pairs)
    return annotated
end
