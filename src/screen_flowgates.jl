"""
    screen_flowgates(sys, uc_results; screening...) -> ScreeningResult
    screen_flowgates(sys; template, initial_time, duration, optimizer,
                    horizon = Hour(48), interval = Hour(24), screening...) -> ScreeningResult

Screen flowgate pairs from existing realized PSI results or a caller-configured
N-0 unit commitment. Both methods require loading PowerSimulations.
"""
function screen_flowgates end

"""
    FlowgatesScreening.write_producer_receipt(sim; problem) -> String

Record the verified layout of a finalized, disk-backed PSI decision problem
next to its results. Call this from the producer process while the built model
is available. A saved results file alone does not establish PTDF provenance.
"""
function write_producer_receipt end

function _screen_realized(sys::PSY.System, input::RealizedFlows;
    network::PTDFNetwork = _build_network(sys), kwargs...)
    settings = _screening_settings(sys; kwargs...)
    return _screen(settings.method, input; sys, network, settings)
end

_topology_name(::Nothing) = missing
_topology_name(topology::PSY.AggregationTopology) = String(PSY.get_name(topology))

function _branch_inventory(circuits::Vector{Circuit}, network::PTDFNetwork; sys::PSY.System)
    geography = Dict(
        PSY.get_number(bus) =>
            (_topology_name(PSY.get_area(bus)), _topology_name(PSY.get_load_zone(bus)))
        for bus in PSY.get_components(PSY.ACBus, sys)
    )
    return DataFrame(;
        id = [c.id for c in circuits], uuid = [string(c.uuid) for c in circuits],
        type = [c.type for c in circuits], from = [c.physical[1] for c in circuits],
        to = [c.physical[2] for c in circuits],
        from_area = Union{Missing, String}[geography[c.physical[1]][1] for c in circuits],
        to_area = Union{Missing, String}[geography[c.physical[2]][1] for c in circuits],
        from_load_zone =
        Union{Missing, String}[geography[c.physical[1]][2] for c in circuits],
        to_load_zone =
        Union{Missing, String}[geography[c.physical[2]][2] for c in circuits],
        matrix_arc = [
            isnothing(c.arc_index) ? nothing : network.arcs[c.arc_index] for c in circuits
        ],
        orientation = [c.orientation for c in circuits],
        available = [c.available for c in circuits],
        base_mva = fill(network.base_mva, length(circuits)),
        normal_mw = [c.normal_mw for c in circuits],
        emergency_mw = [c.emergency_mw for c in circuits],
        rating_source = [c.rating_source for c in circuits],
        outage_reason = [c.outage_reason for c in circuits],
        monitor_reason = [c.monitor_reason for c in circuits],
    )
end

function _circuit_exclusions(circuits::Vector{Circuit})
    Row = NamedTuple{(:id, :role, :reason, :status), Tuple{String, Symbol, Symbol, Symbol}}
    rows = Row[]
    for circuit in circuits
        for (role, reason) in
            ((:monitor, circuit.monitor_reason), (:outage, circuit.outage_reason))
            isnothing(reason) ||
                push!(rows, Row((circuit.id, role, reason, :not_evaluated)))
        end
    end
    return DataFrame(rows)
end
