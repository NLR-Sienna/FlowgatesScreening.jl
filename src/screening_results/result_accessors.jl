"""
    get_branches(result::ScreeningResult) -> DataFrame

Return the circuit inventory with directed mappings, MW ratings and role eligibility.
"""
get_branches(result::ScreeningResult) = copy(result.branches)

"""
    get_pair_scores(result::ScreeningResult) -> DataFrame

Return every evaluated pair ranked by peak loading. Throw `ArgumentError` when
the run retained selected pairs only; rerun with `store_all_pairs = true`.
"""
function get_pair_scores(result::ScreeningResult)
    result.settings.store_all_pairs ||
        throw(
            ArgumentError(
                "full scores were not retained; rerun with store_all_pairs = true",
            ),
        )
    return copy(result.scores)
end

"""
    get_selected_pairs(result::ScreeningResult) -> DataFrame

Return selected pairs ranked by descending peak loading and ascending circuit IDs.
"""
get_selected_pairs(result::ScreeningResult) = result.scores[result.scores.selected, :]

"""
    get_exclusions(result::ScreeningResult) -> DataFrame

Return unevaluated circuits by role with the reason for each exclusion.
"""
get_exclusions(result::ScreeningResult) = copy(result.exclusions)

"""
    get_coverage(result::ScreeningResult) -> Coverage

Return a copy of the run's coverage counts and screened calendar.
"""
get_coverage(result::ScreeningResult) = deepcopy(result.coverage)

_filter_view(f::ResolvedFilter) =
    (; f.selector_name, matched_uuids = copy(f.matched_uuids),
        types = copy(f.types), f.min_kv, allow = copy(f.allow))

_settings_view(s::ScreeningSettings) = (; s.method, s.caution_fraction,
    screening_windows = copy(s.screening_windows), s.min_kv,
    outages = merge(_filter_view(s.outages), (; min_kv = max(s.min_kv, s.outages.min_kv))),
    monitors = merge(
        _filter_view(s.monitors),
        (; min_kv = max(s.min_kv, s.monitors.min_kv)),
    ),
    s.missing_emergency_rating, s.tolerances, s.store_all_pairs)

"""
    get_settings(result::ScreeningResult) -> NamedTuple

Return copied screening settings with effective voltage floors and resolved UUIDs.
"""
get_settings(result::ScreeningResult) = _settings_view(result.settings)

"""
    get_provenance(result::ScreeningResult) -> NamedTuple

Return copied source metadata, verification status, and system and run digests.
"""
function get_provenance(result::ScreeningResult)
    input = result.input
    return (; input.source, input.verified_origin, metadata = copy(input.run_metadata),
        input.layout.system_digest, result.digest)
end

"""
    get_realized_hours(coverage::Coverage) -> Int

Return the number of realized operating hours.
"""
get_realized_hours(c::Coverage) = c.realized_hours

"""
    get_screened_hours(coverage::Coverage) -> Int

Return the number of unique hours screened after applying time windows.
"""
get_screened_hours(c::Coverage) = c.screened_hours

"""
    get_evaluated_pair_count(coverage::Coverage) -> Int

Return the count of distinct ordered pairs evaluated.
"""
get_evaluated_pair_count(c::Coverage) = c.evaluated_pairs

"""
    get_selected_pair_count(coverage::Coverage) -> Int

Return the count of evaluated pairs above the selection threshold.
"""
get_selected_pair_count(c::Coverage) = c.selected_pairs

"""
    get_excluded_outage_count(coverage::Coverage) -> Int

Return the number of circuits excluded as outages.
"""
get_excluded_outage_count(c::Coverage) = c.excluded_outages

"""
    get_excluded_monitor_count(coverage::Coverage) -> Int

Return the number of circuits excluded as monitors.
"""
get_excluded_monitor_count(c::Coverage) = c.excluded_monitors

"""
    get_screened_timestamps(coverage::Coverage) -> Vector{DateTime}

Return an independent copy of the screened timestamps.
"""
get_screened_timestamps(c::Coverage) = copy(c.screened_timestamps)
