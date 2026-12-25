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
# ## Set up a local Julia environment
#
# Use Julia 1.10 or newer. From a checkout use the `docs` environment,
# which constrains compatible dependency versions:
#
# ```sh
# julia --project=docs -e 'using Pkg; Pkg.develop(path=pwd()); Pkg.instantiate()'
# ```
#
# For a standalone download, open `julia --project=.` in a new directory and
# run the following in the REPL once. Use the same package revision as the
# documentation if following a versioned release.
#
# ```julia
# using Pkg
# Pkg.Registry.add("General")
# Pkg.Registry.add(url = "https://github.com/NREL/JuliaRegistry.git")
# Pkg.add(url = "https://github.com/NLR-Sienna/FlowgatesScreening.jl")
# Pkg.add([
#     PackageSpec(name = "PowerSystems", version = "~5.12.5"),
#     PackageSpec(name = "PowerSimulations", version = "~0.38.5"),
#     PackageSpec(name = "PowerSystemCaseBuilder", version = "~2.6.1"),
#     PackageSpec(name = "HydroPowerSimulations", version = "~0.19.1"),
#     PackageSpec(name = "StorageSystemsSimulations", version = "~0.20.0"),
#     PackageSpec(name = "InfrastructureSystems", version = "~3.6.3"),
#     PackageSpec(name = "OrderedCollections", version = "1"),
#     PackageSpec(name = "HiGHS", version = "1"),
# ])
# ```
#
# OrderedCollections 1.x is needed when building PSI 0.38.5 models. Select a
# Jupyter Julia kernel using that project for the notebook, then run cells
# from top to bottom. For a script, run `julia --project=. downloaded_file.jl`
# using its actual filename. The first run may download public RTS-GMLC data;
# UC outputs for these examples live in temporary directories.
#
# ## Shared setup: imports, template, and solver
#
# PowerSystemCaseBuilder loads `RTS_GMLC_DA_sys`, the public day-ahead RTS-GMLC
# benchmark with transmission, device, and hourly forecast data. The system
# is the full electrical case, not a regional subset. The functions in this
# section prepare inputs; the **Main** section below shows what to run.
using Dates
using FlowgatesScreening
import HiGHS
import HydroPowerSimulations as HPS
import PowerSimulations as PSI
import PowerSystemCaseBuilder as PSB
import PowerSystems as PSY
import StorageSystemsSimulations as SSS

# A PSI `ProblemTemplate` specifies how to model the study: a PTDF network,
# device commitment or dispatch, static transmission limits, and reserve
# services. No default template can infer these choices for an arbitrary system.
function tutorial_template()
    template = PSI.ProblemTemplate(PSI.NetworkModel(PSI.PTDFPowerModel))
    for (device, formulation) in (
        (PSY.ThermalStandard, PSI.ThermalBasicUnitCommitment),
        (PSY.RenewableDispatch, PSI.RenewableFullDispatch),
        (PSY.RenewableNonDispatch, PSI.FixedOutput),
        (PSY.PowerLoad, PSI.StaticPowerLoad),
        (PSY.InterruptiblePowerLoad, PSI.PowerLoadInterruption),
        (PSY.HydroDispatch, HPS.HydroDispatchRunOfRiver),
        (PSY.HydroReservoir, HPS.HydroEnergyModelReservoir),
        (PSY.HydroTurbine, HPS.HydroTurbineEnergyDispatch),
        (PSY.SynchronousCondenser, PSI.SynchronousCondenserBasicDispatch),
        (PSY.EnergyReservoirStorage, SSS.StorageDispatchWithReserves),
        (PSY.Line, PSI.StaticBranch),
        (PSY.MonitoredLine, PSI.StaticBranch),
        (PSY.Transformer2W, PSI.StaticBranch),
        (PSY.TapTransformer, PSI.StaticBranch),
        (PSY.TwoTerminalGenericHVDCLine, PSI.HVDCTwoTerminalDispatch),
    )
        PSI.set_device_model!(template, device, formulation)
    end
    PSI.set_service_model!(template, PSY.VariableReserve{PSY.ReserveUp}, PSI.RangeReserve)
    PSI.set_service_model!(template, PSY.VariableReserve{PSY.ReserveDown}, PSI.RangeReserve)
    return template
end

# HiGHS solves the mixed-integer UC; one thread and a 1% relative MIP gap
# keep this demonstration modest. Screening uses the dispatch that was
# actually implemented, not every hour in every lookahead window.
tutorial_optimizer() = PSI.optimizer_with_attributes(
    HiGHS.Optimizer, "threads" => 1, "mip_rel_gap" => 0.01,
)

# Build and execute a disk-backed PSI run. Write its producer receipt while
# the model is available so the saved flows can be matched to the layout.
# Reopen the `UC` decision result, the object passed to `screen_flowgates`.
function tutorial_saved_run(
    sys::PSY.System, directory::AbstractString;
    steps::Int = 1,
    template::PSI.ProblemTemplate = tutorial_template(),
    horizon::Hour = Hour(48),
)
    model = PSI.DecisionModel{PSI.UnitCommitmentProblem}(template, deepcopy(sys);
        name = "UC", optimizer = tutorial_optimizer(), horizon,
        resolution = Hour(1),
        interval = Hour(24))
    models = PSI.SimulationModels(; decision_models = [model])
    sequence = PSI.SimulationSequence(; models)
    sim = PSI.Simulation(; name = "tutorial", models, sequence, steps,
        initial_time = PSY.get_forecast_initial_timestamp(sys),
        simulation_folder = directory)
    build_status = PSI.build!(sim)
    build_status == PSI.SimulationBuildStatus.BUILT ||
        error("Could not build the tutorial UC simulation: $build_status")
    run_status = PSI.execute!(sim)
    run_status == PSI.RunStatus.SUCCESSFULLY_FINALIZED ||
        error("Tutorial UC did not finish successfully: $run_status")
    FlowgatesScreening.write_producer_receipt(sim; problem = "UC")
    return PSI.get_decision_problem_results(
        PSI.SimulationResults(directory, "tutorial", 1),
        "UC",
    )
end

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
