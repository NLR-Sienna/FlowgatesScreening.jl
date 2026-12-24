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

function _screen(::LODFScreening, input::RealizedFlows; sys, network, settings)
    input.verified_origin ||
        throw(ArgumentError("realized operating data has no verified origin"))
    input.layout.system_digest == network.system_digest &&
        input.layout.arcs == network.arcs ||
        throw(ArgumentError("realized data layout does not match the screening system"))
    hours = _screened_hours(input.layout.hours, settings.screening_windows)
    @info "Screening realized operating data" stage = :screening realized_hours =
        length(input.layout.hours) screened_hours = length(hours)
    circuits = _build_circuits(sys, network; settings)
    excluded = _circuit_exclusions(circuits)
    for (role, reason) in sort!(collect(Set(zip(excluded.role, excluded.reason))))
        n = count(row -> row.role == role && row.reason == reason, eachrow(excluded))
        @warn "Circuits were not evaluated; see get_exclusions" stage = :screening role reason count =
            n
    end
    n_fallback = count(c -> c.rating_source == :nameplate_fallback, circuits)
    n_fallback > 0 &&
        @warn "Missing B ratings use the nameplate; see get_branches" stage = :screening count =
            n_fallback
    ranking = _rank_pairs(input, circuits; hours, network, settings)
    branches = _branch_inventory(circuits, network)
    coverage = Coverage(length(input.layout.hours), length(hours), ranking.evaluated,
        ranking.selected_count, count(==(:outage), excluded.role),
        count(==(:monitor), excluded.role), input.layout.hours[hours])
    digest =
        _screen_digest(input, settings; branches, ranking.scores, exclusions = excluded,
            coverage, ranking.samples)
    ranking.selected_count == 0 &&
        @warn "No flowgate pairs were selected" stage = :screening evaluated_pairs =
            ranking.evaluated
    @info "Screening finished" stage = :screening evaluated_pairs = ranking.evaluated selected_pairs =
        ranking.selected_count
    return ScreeningResult(input, settings, branches, ranking.scores, excluded, coverage,
        ranking.samples, digest)
end

function _branch_inventory(circuits::Vector{Circuit}, network::PTDFNetwork)
    return DataFrame(;
        id = [c.id for c in circuits], uuid = [string(c.uuid) for c in circuits],
        type = [c.type for c in circuits], from = [c.physical[1] for c in circuits],
        to = [c.physical[2] for c in circuits],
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
