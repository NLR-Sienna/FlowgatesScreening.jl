function _empty_dc_table()
    return DataFrame(; stratum = Symbol[], status = Symbol[],
        outage = Union{Missing, String}[],
        monitor = Union{Missing, String}[], time = Union{Missing, DateTime}[],
        predicted_mw = Union{Missing, Float64}[], solved_mw = Union{Missing, Float64}[],
        signed_error_mw = Union{Missing, Float64}[], limit_mw = Union{Missing, Float64}[],
        predicted_violation = Union{Missing, Bool}[],
        solved_violation = Union{Missing, Bool}[],
        base_mw = Union{Missing, Float64}[], solved_base_mw = Union{Missing, Float64}[],
        reason = Symbol[])
end

function _empty_modf_table()
    return DataFrame(; outage = String[], monitor = String[],
        max_coefficient_error = Union{Missing, Float64}[], passed = Bool[],
        reason = Symbol[])
end

"""
    validate_flowgates(sys::PSY.System, result::ScreeningResult) -> ValidationReport

Compare deterministic sampled pair-hours with independent DC solves and every
selected coefficient row with native MODF. Reject changed inputs or stale
results. These checks do not establish exhaustive N-1 or AC security.
"""
function validate_flowgates(sys::PSY.System, result::ScreeningResult)
    _screen_digest(result) == result.digest ||
        throw(ArgumentError("screening result was modified; rescreen before validation"))
    _check_scope_evidence(sys, _scope_evidence(result.settings))
    network = _build_network(sys)
    network.system_digest == result.input.layout.system_digest ||
        throw(ArgumentError("screening system differs from the current system"))
    return _validate(result.settings.method, result; sys, network)
end

function _validate(::LODFScreening, result::ScreeningResult;
    sys::PSY.System, network::PTDFNetwork)
    selected = get_selected_pairs(result)
    dc = _empty_dc_table()
    modf = _empty_modf_table()
    if isempty(selected)
        @warn "No selected pairs to validate" stage = :validation
        return ValidationReport(result.digest, :empty_selection, dc, modf, nothing)
    end
    @info "Validating selected flowgates" stage = :validation selected_pairs =
        size(selected, 1)
    circuits = _build_circuits(sys, network; settings = result.settings)
    by_id = Dict(c.id => c for c in circuits)
    _dc_checks!(dc, result; sys, by_id)
    _modf_checks!(modf, selected; sys, by_id, network, result.settings.tolerances)
    expected_dc_count = length(result.samples)
    status = if :failed in dc.status || :coefficient_mismatch in modf.reason
        :failed
    elseif :incomplete in dc.status ||
           count(==(:passed), dc.status) != expected_dc_count ||
           expected_dc_count == 0 || count(identity, modf.passed) != size(selected, 1)
        :incomplete
    else
        :passed
    end
    selection = if status == :passed
        @info "Flowgate validation passed" stage = :validation dc_samples =
            expected_dc_count modf_rows = size(modf, 1)
        ValidatedSelection(selected, Val(:checked);
            system_digest = network.system_digest,
            screen_digest = result.digest, checks_digest = _checks_digest(dc, modf),
            geography = _scope_evidence(result.settings))
    else
        @error "Required flowgate checks did not pass; inspect validation diagnostics" stage =
            :validation status
        nothing
    end
    return ValidationReport(result.digest, status, dc, modf, selection)
end

function _dc_checks!(table::DataFrame, result::ScreeningResult; sys, by_id)
    input = result.input
    tolerance = result.settings.tolerances.mw_tolerance
    base_hours = sort!(unique([sample.hour for sample in result.samples]))
    base = _dc_flows(sys, input; hours = base_hours)
    grouped = Dict{String, Vector{Int}}()
    for sample in result.samples
        push!(get!(Vector{Int}, grouped, sample.outage), sample.hour)
    end
    solves = Dict{String, Tuple{Vector{Int}, NamedTuple}}()
    for (id, hours) in grouped
        sort!(unique!(hours))
        solves[id] = (hours, _dc_flows(sys, input; outage = by_id[id], hours))
    end
    for sample in result.samples
        monitor = by_id[sample.monitor]
        hours, check = solves[sample.outage]
        status, reason = check.status, check.reason
        predicted_violation = abs(sample.predicted_mw) > sample.limit_mw + tolerance
        actual = error_mw = actual_violation = missing
        base_mw = monitor.orientation * input.mw[sample.hour, monitor.arc_index::Int]
        solved_base_mw = missing
        if status == :passed
            step = searchsortedfirst(hours, sample.hour)
            actual = _directed_flow(check.values, monitor.physical; step)
            actual_violation = abs(actual) > sample.limit_mw + tolerance
            error_mw = actual - sample.predicted_mw
            if abs(error_mw) > tolerance || predicted_violation != actual_violation
                status, reason = :failed, :prediction_mismatch
            end
        end
        if base.status == :passed
            step = searchsortedfirst(base_hours, sample.hour)
            solved_base_mw = _directed_flow(base.values, monitor.physical; step)
            if abs(solved_base_mw - base_mw) > tolerance
                status, reason = :failed, :base_flow_mismatch
            end
        elseif status == :passed
            status, reason = base.status, base.reason
        end
        push!(
            table,
            (sample.stratum, status, sample.outage, sample.monitor,
                input.layout.hours[sample.hour], sample.predicted_mw, actual, error_mw,
                sample.limit_mw, predicted_violation, actual_violation, base_mw,
                solved_base_mw, reason),
        )
    end
    for stratum in _strata
        stratum in table.stratum && continue
        push!(
            table,
            (stratum, :empty, missing, missing, missing, missing, missing,
                missing, missing, missing, missing, missing, missing, :no_pair_hours),
        )
    end

    sort!(table, [:stratum, :outage, :monitor, :time])
    return
end

function _directed_flow(values, arc::_Arc; step::Int)
    return haskey(values, arc) ? values[arc][step] : -values[reverse(arc)][step]
end

function _modf_checks!(table::DataFrame, pairs::DataFrame; sys, by_id, network, tolerances)
    annotated, attributes = _attach_outages(sys, pairs)
    matrix = PNM.VirtualMODF(annotated; tol = _ptdf_tol, max_cache_size = 1)
    registered = PNM.get_registered_contingencies(matrix)
    registrations_match =
        Set(keys(registered)) == Set(IS.get_uuid(a) for a in values(attributes))
    axes_match =
        PNM.get_bus_axis(matrix) == network.buses &&
        PNM.get_ref_bus(matrix) == network.reference_buses
    matrix_arcs = Set(PNM.get_arc_axis(matrix))
    for pair in eachrow(pairs)
        outage = by_id[pair.outage]
        monitor = by_id[pair.monitor]
        outaged = network.arcs[outage.arc_index::Int]
        monitored = network.arcs[monitor.arc_index::Int]
        if !(registrations_match && axes_match && monitored in matrix_arcs)
            push!(table, (pair.outage, pair.monitor, missing, false, :missing_coefficients))
            continue
        end
        lodf = _transfer_factor(network, monitored; outaged) / (outage.denominator::Float64)
        row = matrix[monitored, attributes[outage.uuid]]
        if length(row) != length(network.buses)
            push!(table, (pair.outage, pair.monitor, missing, false, :missing_coefficients))
            continue
        end
        expected = network.ptdf[monitored, :] + lodf * network.ptdf[outaged, :]
        err = maximum(abs, expected - row)
        pass = isfinite(err) && err <= tolerances.coefficient_tolerance
        push!(
            table,
            (pair.outage, pair.monitor, err, pass, pass ? :none : :coefficient_mismatch),
        )
    end
    sort!(table, [:outage, :monitor])
    return
end
