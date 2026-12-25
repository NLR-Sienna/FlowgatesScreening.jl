# Public API Reference

![LODFScreening specializes the method abstraction. Results contain coverage and feed validation, then a passing selection can create a bundle.](../assets/generated_types.svg)

*Figure: Methods and inputs are extensible; result coverage, selectors, and
validation evidence are composed values, not subtypes.*

```@docs
FlowgatesScreening
```

## [Configuration](@id screening-configuration)

Load PowerSystems and PowerSimulations (PSI) before calling
[`screen_flowgates`](@ref). Both workflows use the full electrical system
and an intact dispatch, not results from a security-constrained run.

| Applies to               | Input or option                              | Default and contract                                                                                                                                                                                                                                                                                                                                           |
|:------------------------ |:-------------------------------------------- |:-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Both                     | `sys::PowerSystems.System`                   | Required. Use the full network; role filters do not remove circuits from it.                                                                                                                                                                                                                                                                                   |
| New unit commitment (UC) | `template::PSI.ProblemTemplate`, `optimizer` | Both required. Use `PSI.PTDFPowerModel` without radial or degree-two reduction, network subsystem filtering, network balance slacks, or a contingency matrix. Configure devices, branches, and services for the study; see [Configure UC](../tutorials/generated_configure_uc_template.md).                                                                    |
| New UC                   | `initial_time::DateTime`, `duration::Hour`   | Both required. Start the first UC window at `initial_time`; `duration` is the total implemented time and must be a positive multiple of `interval`. Supply hourly data for the required series through the final lookahead.                                                                                                                                    |
| New UC                   | `horizon::Hour`, `interval::Hour`            | `Hour(48)` and `Hour(24)`. The lookahead must be at least one interval. The interval must be a positive divisor of 24 hours. Only implemented hours are eligible for screening.                                                                                                                                                                                |
| Saved UC                 | `uc_results::PSI.SimulationProblemResults`   | Required second positional argument. Use a successfully finalized, disk-backed UC decision result with hourly realized `PTDFBranchFlow__*` expressions, no post-contingency flow expressions, and a matching producer receipt and system. No optimizer is needed for this call; see [Use saved UC results](../tutorials/generated_screen_saved_uc_results.md). |
| Both                     | `method`                                     | [`LODFScreening()`](@ref LODFScreening), the only supported method.                                                                                                                                                                                                                                                                                            |
| Both                     | `caution_fraction::Real`                     | `0.90`; finite and in `(0, 1]`. Select a pair only when its peak `loading` is strictly greater than this fraction.                                                                                                                                                                                                                                             |
| Both                     | `screening_windows`                          | An empty vector of `(DateTime, DateTime)` tuples screens all realized hours. Each `(start, stop)` is half-open (`start` included, `stop` excluded). Both endpoints must lie on the realized hourly grid; `stop` can also be one hour after its last timestamp. Overlapping windows count each hour once.                                                       |
| Both                     | `min_kv::Real`, `outages`, `monitors`        | `0.0` kV and a default [`CircuitFilter`](@ref) for each role. Each terminal must meet the greater of the global and role voltage floors. Use `areas` and `load_zones` to scope the roles independently; see [geographic eligibility](@ref geographic-eligibility).                                                                                             |
| Both                     | `missing_emergency_rating`                   | `:normal` uses the nameplate rating if Rate B is absent, not the effective normal limit of a `MonitoredLine`. Use `:exclude` to exclude that monitor instead. A supplied nonpositive or nonfinite Rate B is invalid under either policy.                                                                                                                       |
| Both                     | `tolerances`, `store_all_pairs::Bool`        | [`Tolerances()`](@ref Tolerances) controls the absolute MW and coefficient checks, not pair selection. `false` retains only selected scores; use `true` to retain one summary per evaluated pair, not a table of all pair-hours.                                                                                                                               |

```@docs
AbstractScreeningMethod
LODFScreening
get_denominator_tolerance
CircuitFilter
get_selector
get_types
get_min_kv
get_allowlist
get_areas
get_load_zones
Tolerances
get_mw_tolerance
get_coefficient_tolerance
```

### REPL display examples

Enter a value without a trailing semicolon, or call `display(value)`, to
see its plain-text summary. For example:

```text
julia> LODFScreening(; denominator_tolerance = 1e-5)
LODFScreening
  Denominator tolerance        1.0e-5 (dimensionless)

julia> CircuitFilter(; min_kv = 230, areas = ["Area 1"])
CircuitFilter
  Selector                     none
  Circuit types                Line, MonitoredLine
  Voltage floor                230.0 kV
  Allowlist                    unrestricted
  Areas                        "Area 1"

julia> Tolerances(; mw_tolerance = 0.002)
Tolerances
  Flow tolerance               0.002 MW
  Coefficient tolerance        1.0e-8 (dimensionless)
```

## Screening results

Display a [`ScreeningResult`](@ref) in the Julia REPL to see its settings,
coverage, and counts of excluded circuits by role and reason. A circuit
excluded in both roles counts once in each role. Use the getters below
to inspect the full tables.

For example, the coverage section of `display(result)` can look like this:

```text
Coverage
  Source                       saved UC results
  Hours screened               24 / 24 realized
  Pairs selected               12 / 1248 evaluated
  Circuits excluded            outage: 18; monitor: 3
```

Display the coverage separately to see the first and last screened timestamps.
They are bounds, not a guarantee that every intervening hour was screened.

```text
julia> get_coverage(result)
Coverage
  Hours screened               24 / 24 realized
  Pairs selected               12 / 1248 evaluated
  Circuits excluded            outage: 18; monitor: 3
  Screened timestamps          2026-01-01T00:00:00 to 2026-01-01T23:00:00
```

### [Pair score schema](@id pair-score-schema)

[`get_selected_pairs(::ScreeningResult)`](@ref) returns one row per selected ordered outage–monitor
pair. [`get_pair_scores`](@ref) uses the same schema but throws `ArgumentError`
unless `store_all_pairs = true`. Both sort by descending peak loading,
then ascending outage and monitor IDs.

| Fields                                             | Type                  | Interpretation                                                                                                                                                                                                            |
|:-------------------------------------------------- |:--------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `outage`, `monitor`, `outage_uuid`, `monitor_uuid` | `String`              | Physical circuit IDs (`Type:name`) and serialized UUIDs. Join either UUID column to `uuid` in [`get_branches`](@ref).                                                                                                     |
| `normal_mw`, `emergency_mw`                        | `Float64`             | Effective monitor limits in MW on the study system base. Check the inventory's `rating_source` to distinguish Rate B from the nameplate fallback.                                                                         |
| `critical_time`, `post_mw`                         | `DateTime`, `Float64` | First screened timestamp at peak loading, and signed predicted MW at that hour. Positive MW follows the monitor's physical from-to direction. Timestamps follow the realized result calendar, with no time zone attached. |
| `loading`                                          | `Float64`             | Peak `abs(post_mw) / emergency_mw` (dimensionless); `1.0` is the emergency limit.                                                                                                                                         |
| `base_violations`, `n1_violations`                 | `Int`                 | Counts of screened hours with intact or predicted post-outage flow magnitude strictly above the respective limit plus `mw_tolerance`. Zero means no such hours for an evaluated pair.                                     |
| `selected`                                         | `Bool`                | Whether the peak exceeds `caution_fraction`; this is not a violation or validation flag.                                                                                                                                  |

The circuit inventory includes excluded circuits. A role's `outage_reason` or
`monitor_reason` is `nothing` when that circuit is eligible in that role.
Unassigned terminal areas and load zones are `missing`; unavailable limits
are `nothing`, not zero. [`get_exclusions`](@ref) lists unevaluated circuits by
role, not below-threshold pairs. [`get_coverage`](@ref) counts all evaluated
pairs even when their scores were not retained.

```@docs
AbstractScreeningInput
screen_flowgates
ScreeningResult
get_branches
get_pair_scores
get_selected_pairs(::ScreeningResult)
get_exclusions
get_settings
get_provenance
Coverage
get_coverage
get_realized_hours
get_screened_hours
get_evaluated_pair_count
get_selected_pair_count
get_excluded_outage_count
get_excluded_monitor_count
get_screened_timestamps
```

## Validation

```@docs
validate_flowgates
ValidationReport
get_status
get_dc_checks
get_modf_checks
validated_selection
ValidatedSelection
get_selected_pairs(::ValidatedSelection)
```

A passing report and its selection can look like this:

```text
julia> report
ValidationReport
  Status                       :passed
  Sampled DC checks            4 / 4 passed
  Selected-pair MODF checks    12 / 12 passed

julia> validated_selection(report)
ValidatedSelection
  Validated pairs              12
```

## Export

```@docs
annotate_flowgates
export_flowgates
FlowgateBundle
get_system_path
get_manifest
```

After a successful export:

```text
julia> bundle
FlowgateBundle
  System JSON                  /tmp/flowgate-export/system.json
  Manifest rows                12
```
