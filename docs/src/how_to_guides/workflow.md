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
    A missing receipt is an error; screening does not rerun UC to replace it.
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

Screening uses the caller's Julia logger. Warnings count exclusions by role
and reason; see [Screening exclusions](@ref) for how to interpret each reason
and identify the circuits. Start Julia with `JULIA_DEBUG=FlowgatesScreening`
in its environment to see matrix mapping and batch diagnostics. A failed validation report or
stale producer receipt must be resolved before exporting, not bypassed by
changing the log level.
