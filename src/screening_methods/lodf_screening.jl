@inline function _signed_post_outage_mw(base::Float64, outage_mw::Float64;
    lodf::Float64, orientation::Int8)
    return orientation * (base + lodf * outage_mw)
end

function _screen(::LODFScreening, input::RealizedFlows;
    sys::PSY.System, network::PTDFNetwork, settings::ScreeningSettings)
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
    branches = _branch_inventory(circuits, network; sys)
    coverage = _screening_coverage(input, ranking; hours, excluded)
    for (role, n_excluded) in
        ((:outage, coverage.excluded_outages), (:monitor, coverage.excluded_monitors))
        n_excluded == length(circuits) &&
            @warn "No eligible circuits for screening role" stage = :screening role
    end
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
