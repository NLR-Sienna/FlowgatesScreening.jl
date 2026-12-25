# # Export a Sienna system for security-constrained operations
#
# **How do I turn a screening result into a PowerSystems JSON system that
# PowerSimulations can use for security-constrained unit commitment (SCUC)?**
#
# This example runs a 24-hour N-0 study on RTS-GMLC, validates the selected
# flowgates, exports the full system, and verifies that a downstream SCUC
# builds a pair of post-contingency limits for every exported pair and hour.
# The bundle remains in a new `flowgate-export-*` directory under your current
# working directory. The UC and SCUC scratch data are temporary.
#md # See the [`ValidatedSelection`](@ref) and [`FlowgateBundle`](@ref) reference for fields and getters.
#
# From a configured checkout run
# `julia --project=docs docs/src/tutorials/export_flowgate_system.jl`.
include(joinpath(@__DIR__, "_rts_setup.jl"))
import InfrastructureSystems as IS

# ## Reload the JSON and check its associations
#
# Open `system.json` with `PSY.System`. Ship the whole bundle: the JSON can
# reference adjacent PowerSystems files, including the time-series store.
# `flowgate_manifest.csv` records the physical outage and monitor UUIDs, the
# supplemental attribute UUID, and the emergency limit in MW. It is an audit
# table, not an input to the SCUC solver. The associations actually consumed
# by PowerSimulations are `FixedForcedOutage` attributes in the native system.
function show_native_outages(sys::PSY.System, bundle::FlowgateBundle)
    manifest = get_manifest(bundle)
    expected = Set(
        (row.outage_uuid, row.attribute_uuid, row.monitor_uuid)
        for row in eachrow(manifest)
    )
    actual = Set(
        (string(IS.get_uuid(owner)), string(IS.get_uuid(outage)), string(monitor))
        for (owner, outage) in PSY.get_component_supplemental_attribute_pairs(
            PSY.ACTransmission, PSY.FixedForcedOutage, sys,
        ) for monitor in PSY.get_monitored_components(outage)
    )
    println("Reloaded physical outage/monitor pairs: ", length(actual))
    println("Reloaded associations match the manifest: ", actual == expected)
    display(first(manifest, 5))
    return
end

# ## Build and run SCUC with the reloaded system
#
# Reuse the PTDF template's device and reserve choices, but replace the static
# AC branch formulations with `SecurityConstrainedStaticBranch`. Merely
# loading a JSON containing outages does not make a plain UC security-constrained.
# Inspect both directional constraint containers to confirm the model consumed
# the associations. The keys are outage attribute UUID, monitor name, and hour.
function run_exported_scuc(sys::PSY.System, bundle::FlowgateBundle)
    template = tutorial_template()
    for branch_type in (PSY.Line, PSY.MonitoredLine, PSY.Transformer2W, PSY.TapTransformer)
        PSI.set_device_model!(template, branch_type, PSI.SecurityConstrainedStaticBranch)
    end
    model = PSI.DecisionModel{PSI.UnitCommitmentProblem}(template, sys;
        optimizer = tutorial_optimizer(), horizon = Hour(24), resolution = Hour(1),
        initial_time = PSY.get_forecast_initial_timestamp(sys))
    manifest = get_manifest(bundle)
    branches = Dict(
        string(IS.get_uuid(branch)) => branch
        for branch in PSY.get_components(PSY.ACTransmission, sys)
    )
    directory = mktempdir()
    build_status = PSI.build!(model; output_dir = directory)
    build_status == PSI.ModelBuildStatus.BUILT ||
        error("Could not build the tutorial SCUC: $build_status")
    container = PSI.get_optimization_container(model)
    hours = PSI.get_time_steps(container)
    println("Modeled hours: ", length(hours))
    owner_types = unique(typeof(branches[row.outage_uuid]) for row in eachrow(manifest))
    for branch_type in owner_types
        expected = Set(
            (row.attribute_uuid, PSY.get_name(branches[row.monitor_uuid]), hour)
            for row in eachrow(manifest)
            if typeof(branches[row.outage_uuid]) === branch_type for hour in hours
        )
        for direction in ("ub", "lb")
            key = PSI.ConstraintKey(PSI.PostContingencyFlowRateConstraint,
                branch_type, direction)
            limits = PSI.get_constraint(container, key)
            matches =
                length(limits) == length(expected) &&
                all(haskey(limits, index) for index in expected)
            println("$branch_type $direction limits: ", length(limits),
                " (match the expected outage/monitor/hour keys: $matches)")
        end
    end
    status = PSI.solve!(model)
    println("SCUC solve status: ", status)
    status == PSI.RunStatus.SUCCESSFULLY_FINALIZED ||
        error("Tutorial SCUC did not finish successfully: $status")
end

# ## Main: export the passing selection and run SCUC
#
# Build the full `sys` and produce its saved `uc` decision result.
# Screen those inputs, then pass the `ScreeningResult` into validation.
# Validation returns a report, not an annotated system.
# Export takes a `ValidatedSelection` and a new path under an existing parent.
# It annotates and verifies a separate system without opening lines or
# attaching attributes to `sys`.
sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
run_directory = mktempdir()
uc = tutorial_saved_run(sys, run_directory; horizon = Hour(24))
screen = screen_flowgates(sys, uc)
report = validate_flowgates(sys, screen)
status = get_status(report)
println("Validation status: ", status)
if status != :passed
    display(get_dc_checks(report))
    display(get_modf_checks(report))
    error(
        "Cannot export: validation status is $status; inspect the screening and validation evidence",
    )
end
selection = validated_selection(report)
display(selection)
root = mktempdir(pwd(); prefix = "flowgate-export-", cleanup = false)
bundle = export_flowgates(sys, selection; directory = joinpath(root, "bundle"))
display(bundle)
system_path = get_system_path(bundle)
reloaded = PSY.System(system_path)
println("The reloaded system retains its identity: ",
    IS.get_uuid(reloaded) == IS.get_uuid(sys))
println("Outage attributes on the original system: ",
    length(PSY.get_supplemental_attributes(PSY.FixedForcedOutage, sys)))
show_native_outages(reloaded, bundle)
run_exported_scuc(reloaded, bundle)

# ## Check the result
#
# The `ValidatedSelection` and `FlowgateBundle` displays should show the
# same pair and manifest row counts. `System JSON` points to the published
# file. For example, one RTS-GMLC run displayed the following (the path
# varies by run):
#
# ```text
# ValidatedSelection
#   Validated pairs              345
#
# FlowgateBundle
#   System JSON                  <export directory>/bundle/system.json
#   Manifest rows                345
# ```
#
# Check these lines before reusing the bundle:
#
# ```text
# Validation status: passed
# The reloaded system retains its identity: true
# Outage attributes on the original system: 0
# Reloaded associations match the manifest: true
# Modeled hours: 24
# ```
#
# Both constraint directions should report matching outage/monitor/hour
# keys, and `SCUC solve status` should be `SUCCESSFULLY_FINALIZED`.
#
# ## Interpret and reuse the bundle
#
# For SCED, load the same bundle into your dispatch study and configure a
# compatible PTDF security-constrained branch formulation. Your dispatch
# template, commitment assumptions, time series, and solver still need to
# match that study. As above, inspect the post-contingency constraints after
# building; seeing the attributes in JSON alone is not a model check.
#
# An empty selection, failed check, or stale assignment does not authorize
# export. Rescreen and revalidate after relevant changes to the study system.
# This example verifies the exported pairs in a DC model; it does not prove
# full N-1 coverage, AC feasibility, or reliability compliance. Keep the
# bundle together for reuse; remove your `flowgate-export-*` directory when
# you no longer need it.
