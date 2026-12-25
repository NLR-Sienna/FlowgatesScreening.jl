# Run and troubleshoot screening

 1. For a new UC run, use the [template tutorial](../tutorials/generated_configure_uc_template.md)
    to configure PTDF, devices and reserve services. Use hourly forecasts
    through the end of the last lookahead, not just the end of the last
    implemented interval. Two 24-hour intervals with a 48-hour horizon require
    72 hourly values on each required forecast. Preflight checks the series
    bound to the configured formulations and supported costs, not unrelated
    time series attached to the system. An available device excluded by a
    template subsystem or device filter is an error.
 2. For saved results, use the [producer receipt workflow](../tutorials/generated_screen_saved_uc_results.md).
 3. Use separate [role filters](../tutorials/generated_configure_screening.md)
    for outages and monitors. Use the [geographical screening tutorial](../tutorials/generated_screen_by_geography.md)
    to scope either role by area or load zone without removing circuits.
    Inspect exclusions separately from the pairs
    that were evaluated below threshold.
 4. [Check the evidence](../tutorials/generated_inspect_screening_results.md)
    before annotating. Follow the [native system export tutorial](../tutorials/generated_export_flowgate_system.md)
    to write `system.json`, reload the bundle, and verify the post-contingency
    constraints in PowerSimulations. Keep the JSON and its time-series sidecars
    together; the CSV manifest is for audit, not a model input.

![The caller uses PSI for dispatch, screening for selections, PowerFlows for checks and PowerSystems for export.](../assets/generated_workflow.svg)

*Figure: Input or build a dispatch, verify selected pairs and stage a native
system copy only after validation.*

Use a supported PTDF model without radial or degree-two reduction. A
parallel equivalent is not an individual circuit flow; inspect the
exclusions rather than interpreting it as a result for each member.

## Read the workflow diagram step by step

Read the sequence diagram from top to bottom. Its numbers match the steps
below. Solid arrows show requests or calls; dashed arrows show results
passed back. **`alt`** means *alternative*: at step 1, take either
**Read saved dispatch** or **Run baseline**, not both. **`opt`** means
*optional*: at step 4, a passing report makes export possible, but the
caller must still request it. A passing report does not write files by itself.

### 1. Choose a dispatch path (`alt`)

In the calls below, `sys` is the full `PowerSystems.System`, and `PSI` is
short for PowerSimulations.

  - **Read saved dispatch.** Open the execution with
    `PSI.SimulationResults(execution_path)` and call
    `PSI.get_decision_problem_results(results, problem_name)` to obtain a
    `PSI.SimulationProblemResults`. Pass it to `screen_flowgates(sys, uc; screening...)`
    as `uc`. The producer previously called
    `FlowgatesScreening.write_producer_receipt(sim; problem = problem_name)`,
    which returns the receipt path as a `String`. Screening finds and verifies
    that receipt beside the execution; it is not a separate argument.
  - **Run baseline.** Call
    `screen_flowgates(sys; template, initial_time, duration, optimizer, horizon = Hour(48), interval = Hour(24), screening...)`.
    Supply a `PSI.ProblemTemplate`, a `DateTime` start, a total implemented
    `Hour` duration, and a solver. Screening builds a PSI simulation from
    private copies of the system and template, then calls `PSI.build!(simulation)`
    and `PSI.execute!(simulation)`. It checks their build and run statuses
    before opening the `UC` decision result. The caller receives a screening
    result, not the simulation or its temporary output directory.

Both paths read implemented hours through
`PSI.read_realized_expressions(uc, keys; table_format = PSI.TableFormat.WIDE)`,
where `keys` are the stored `PTDFBranchFlow__*` expression names. PSI returns
tables keyed by expression name, with a `DateTime` column and branch MW
columns. Screening aligns their signs to its network mapping. See the
[Configuration](@ref screening-configuration) for
the keywords represented by `screening...`.

### 2. Inspect the screening result

[`screen_flowgates`](@ref) returns a [`ScreeningResult`](@ref). Read its data
through the getters: [`get_selected_pairs(result)`](@ref get_selected_pairs(::ScreeningResult))
returns the selected-pair table, and [`get_coverage(result)`](@ref get_coverage)
returns a [`Coverage`](@ref) value for inspecting counts and screened hours.
See the [pair score schema](@ref pair-score-schema) for columns and units.

### 3. Validate the predictions

Call [`validate_flowgates(sys, result)`](@ref validate_flowgates) with the
same study system and its `ScreeningResult`. Screening calls PowerFlows'
`solve_power_flow!(data)` internally on prepared DC power-flow data for
sampled intact and branch-removal cases, holding the injections fixed. It
reads the convergence flags and signed flows from `data`. It also compares
the sensitivity coefficients for each selected pair with native multiple
outage distribution factor (MODF) coefficients from PowerNetworkMatrices.

The return value is a `ValidationReport` with `screen_digest` (source
screen fingerprint), `status::Symbol`, `dc_checks::DataFrame`,
`modf_checks::DataFrame`, and `selection`, which is a `ValidatedSelection`
only on `:passed` and `nothing` otherwise. Use [`get_status`](@ref),
[`get_dc_checks`](@ref), and [`get_modf_checks`](@ref) to read the report.
Passing these checks does not establish full N-1 or AC security.

### 4. Export only if needed (`opt`)

If the report passed, call [`validated_selection(report)`](@ref validated_selection).
It returns a `ValidatedSelection` with `pairs::DataFrame`, `system_digest`,
`screen_digest`, `checks_digest`, `geography`, and `seal`. The last five
fields bind the pair table to the system, screen, validation evidence, and
applicable geographic assignments; do not construct or edit the handle.

Call [`export_flowgates(sys, selection; directory)`](@ref export_flowgates).
Use a directory path that does not yet exist, with an existing parent.
Export calls `annotate_flowgates(sys, selection)` to create a separate
`PowerSystems.System` with native outage attributes. It writes that copy
with `PowerSystems.to_json(annotated, path; runchecks = true)` and reloads it
with `PowerSystems.System(path; time_series_read_only = true)`. It verifies
the staged files before publishing the bundle, without changing `sys`.

The return value is a `FlowgateBundle` with `system_path::String` (absolute
path to `system.json`) and `manifest::DataFrame` (verified outage and
monitor IDs and UUIDs, attribute UUID, outage status, and emergency MW
limit). Use [`get_system_path`](@ref) and [`get_manifest`](@ref) to read
them. Keep the JSON and its sidecars together.

## Diagnose a blocked screen or export

Start with [`get_coverage`](@ref) for scope and [`get_status`](@ref) for
validation. See the [public reference](../reference/public.md) for input
requirements and result fields.

| Symptom                                                     | Check                                                                                                                                                                           | Action                                                                                                                                                                                                                                                                                       |
|:----------------------------------------------------------- |:------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |:-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Saved UC has a missing or mismatched producer receipt       | Check the decision problem name, execution directory, matching system, and any receipt field named in the error.                                                                | Reopen the matching execution with its original receipt. If the receipt was never written and the finalized producer with its built model is still available, write the receipt there. Otherwise, rerun UC to produce fresh results and a receipt; screening does not do this automatically. |
| No pairs evaluated                                          | Check [`get_exclusions`](@ref) and the `outage_reason` and `monitor_reason` columns in [`get_branches`](@ref). Both roles need eligible circuits that can form a distinct pair. | Correct inputs or widen the intended role scope. For geography, `:outside_geographic_scope` is a definite nonmatch; `:missing_geographic_assignment` means completing an assignment could make a terminal qualify. Check exact names and both terminal assignments before widening a scope.  |
| Pairs evaluated, but none selected                          | Check `caution_fraction` in [`get_settings`](@ref). Only peaks strictly above it are selected. Validation returns `:empty_selection`.                                           | If needed, rescreen with `store_all_pairs = true` and inspect [`get_pair_scores`](@ref). Do not infer that excluded circuits are safe or treat an empty selection as exportable.                                                                                                             |
| Validation is `:incomplete`                                 | Check `status` and `reason` in [`get_dc_checks`](@ref), and `reason` in [`get_modf_checks`](@ref), for missing evidence such as `:missing_coefficients`.                        | Resolve the missing evidence and validate again. Rescreen first if an input or setting changed.                                                                                                                                                                                              |
| Validation is `:failed`                                     | Look for a failed DC solve, a base or post-outage flow mismatch, or `:coefficient_mismatch`. Inspect the signed MW and coefficient errors.                                      | Diagnose the solve or mismatch before revalidating. Do not bypass the diagnostic by changing the log level or treating a failed check as missing evidence.                                                                                                                                   |
| Validation or export rejects changed geographic assignments | An assignment used by an active area or load-zone filter has changed since screening.                                                                                           | Rescreen and revalidate before exporting. An assignment-only change does not require rerunning UC if the electrical layout and saved execution still match.                                                                                                                                  |

Only `:passed` authorizes annotation and export. See
[Validation evidence](../explanation/validation.md) for the scope of the checks.

Screening uses the caller's Julia logger. Warnings count exclusions by role
and reason; see [Screening exclusions](@ref) for how to interpret each reason
and identify the circuits. Start Julia with `JULIA_DEBUG=FlowgatesScreening`
in its environment to see matrix mapping and batch diagnostics.
