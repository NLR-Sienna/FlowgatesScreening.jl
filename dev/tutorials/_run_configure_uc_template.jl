# execute = false #src
# # Configure your unit commitment template
#
# What must I configure before screening a system that has no saved UC
# results? Build a PTDF template for RTS-GMLC and solve one implemented day
# with HiGHS. The experimental DC screen uses the resulting dispatch to
# rank pairs; it is not an AC security assessment.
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


# ## Main: prepare hourly inputs and run the template
#
# Use the RTS variant with hourly profiles but no forecast windows. Read a
# load profile's initial timestamp and request a 24-hour window and run.
# Preflight checks every series the chosen template actually consumes. A
# longer lookahead needs values beyond the end of the implemented interval.
sys = PSB.build_system(
    PSB.PSISystems,
    "RTS_GMLC_DA_sys_noForecast";
    skip_serialization = true,
)
load = first(PSY.get_available_components(PSY.PowerLoad, sys))
initial_time =
    only(
        [
        key for key in PSY.get_time_series_keys(load) if key.name == "max_active_power"
    ],
    ).initial_timestamp
inputs = (;
    initial_time,
    duration = Hour(24),
    horizon = Hour(24),
    optimizer = tutorial_optimizer(),
)

# Use the complete device, branch, and reserve formulation list from setup.
# The caller-run screen returns the result, not a modified template or
# altered case; temporary solver output is cleaned up by the workflow.
template = tutorial_template()
println("Thermal unit model: ", PSI.get_model(template, PSY.ThermalStandard))

# The baseline turns the hourly single series into perfect-foresight
# forecast windows on its private system, not on the caller's case.
screen = screen_flowgates(sys; template, inputs...)
coverage = get_coverage(screen)
println("Requested horizon: ", get_provenance(screen).metadata["horizon_hours"], " hours")
println("Realized hours: ", get_realized_hours(coverage))
println("Selected flowgate pairs: ", get_selected_pair_count(coverage))

# ## Check the result
#
# This example requests a one-day lookahead and implements the whole day:
#
# ```text
# Requested horizon: 24 hours
# Realized hours: 24
# ```
#
# `screen` is a `ScreeningResult`; the selected-pair count reports how many
# candidates passed the screening threshold, not how many were validated.
#
# If preflight names a missing formulation, choose an appropriate model for
# that component before retrying. If it names a missing timestamp, check
# hourly resolution and coverage through the end of the final horizon.
