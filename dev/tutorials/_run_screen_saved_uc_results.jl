# execute = false #src
# # Screen a saved UC simulation
#
# How do I screen a saved unit commitment without solving it again? Create
# and reopen one verified 24-hour RTS-GMLC run, then check the result's
# provenance. The experimental DC screen consumes realized branch flows,
# not raw forecasts, and does not modify the saved run.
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


# ## Main: screen a reopened UC decision result
#
# Create a sample run so you don't need an existing result to follow along.
# `tutorial_saved_run` solves the sample UC, writes its producer receipt,
# and returns the reopened decision result. Julia cleans up the temporary
# directory when the script process or notebook kernel exits.
sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
run_directory = mktempdir()
uc = tutorial_saved_run(sys, run_directory; horizon = Hour(24))

# Pass the original system and the reopened result to `screen_flowgates`.
# This call reads the saved branch flows without solving UC again.
screen = screen_flowgates(sys, uc)
provenance = get_provenance(screen)
coverage = get_coverage(screen)
timestamps = get_screened_timestamps(coverage)
println("Result source: ", provenance.source)
println("Verified producer receipt: ", provenance.verified_origin)
println("Screened hours: ", get_screened_hours(coverage))
println("Screened period: ", first(timestamps), " through ", last(timestamps))
println("Selected flowgate pairs: ", get_selected_pair_count(coverage))

# ## Check the result
#
# Read these values from the `ScreeningResult`'s provenance and coverage:
#
# ```text
# Result source: psi_results
# Verified producer receipt: true
# Screened hours: 24
# ```
#
# ## Use your own saved run
#
# Set `system_path` to the producer's system JSON and `execution_path` to
# the matching execution directory containing `data_store` and the receipt.
# Use the decision name from that run in place of `"UC"` if it differs.
#
# ```julia
# sys = PSY.System(system_path)
# results = PSI.SimulationResults(execution_path)
# uc = PSI.get_decision_problem_results(results, "UC")
# screen = screen_flowgates(sys, uc)
# ```
#
# An independently rebuilt lookalike may have different component identities.
# If the producer receipt is missing or stale, a raw HDF5 result alone cannot
# establish provenance.
