"""
    get_branches(result::ScreeningResult) -> DataFrame

Return a copy of the circuit inventory, including excluded circuits, with
directed mappings, MW ratings, and role eligibility.
Join `uuid` to `outage_uuid` or `monitor_uuid` in the score tables. The columns
`from_area`, `to_area`, `from_load_zone` and `to_load_zone` reflect physical
terminal direction, with `missing` for unassigned terminals.
"""
get_branches(result::ScreeningResult) = copy(result.branches)

"""
    get_pair_scores(result::ScreeningResult) -> DataFrame

Return a copy of the [pair score table](@ref pair-score-schema), with one row
per evaluated pair. Rows are sorted by descending peak loading, then by
ascending outage and monitor IDs. Throw `ArgumentError` when the run retained
selected pairs only; rerun with `store_all_pairs = true`.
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

Return a copy of the [pair score table](@ref pair-score-schema), restricted to
selected pairs. Rows are sorted by descending peak loading, then by ascending
outage and monitor IDs. This getter works in either retention mode.
"""
get_selected_pairs(result::ScreeningResult) = result.scores[result.scores.selected, :]

"""
    get_exclusions(result::ScreeningResult) -> DataFrame

Return a copy of the circuit exclusions by role and reason. Evaluated pairs
that fall below the selection threshold are not exclusions.
"""
get_exclusions(result::ScreeningResult) = copy(result.exclusions)

"""
    get_coverage(result::ScreeningResult) -> Coverage

Return a copy of the run's coverage counts and screened calendar.
"""
get_coverage(result::ScreeningResult) = deepcopy(result.coverage)

_geography_view(::Nothing) = (; areas = String[], load_zones = String[],
    geographic_uuids = nothing, incomplete_geographic_uuids = UUID[],
    geographic_assignment_digest = nothing)

_geography_view(scope::ResolvedGeography) = (;
    areas = copy(scope.evidence.criteria.areas),
    load_zones = copy(scope.evidence.criteria.load_zones),
    geographic_uuids = copy(scope.matched_uuids),
    incomplete_geographic_uuids = copy(scope.incomplete_uuids),
    geographic_assignment_digest = scope.evidence.digest,
)

_filter_view(f::ResolvedFilter) =
    (; f.selector_name, matched_uuids = copy(f.matched_uuids),
        types = copy(f.types), f.min_kv, allow = copy(f.allow),
        _geography_view(f.geography)...)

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
For each role, `matched_uuids` records native selector matches independently
of `geographic_uuids` (`nothing` for unrestricted geography). Neither is the
final eligible set; see [`get_branches`](@ref) for eligibility.
`incomplete_geographic_uuids` lists physical circuits whose scope match
could not be determined from the available assignments.
"""
get_settings(result::ScreeningResult) = _settings_view(result.settings)

"""
    get_provenance(result::ScreeningResult) -> NamedTuple

Return the source (`:uc` for newly run UC or `:psi_results` for saved results),
`verified_origin`, a copy of the run `metadata`, `system_digest`, and the
screening run `digest`.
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
