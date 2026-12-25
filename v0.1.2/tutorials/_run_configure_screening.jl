# execute = false #src
# # Configure screening roles and tolerances
#
# How can I trip higher-voltage lines while monitoring a wider voltage
# range? Use the public RTS-GMLC dispatch below to compare the role filters
# and read back the effective settings. This experimental DC screen ranks
# candidate pairs; it does not certify their reliability.
#md # See the [`CircuitFilter`](@ref) and [`Tolerances`](@ref) reference for field types and getters.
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


# ## Main: construct the role filters and screen
#
# The selector identifies `PSY.Line` components by type. The role floor
# must pass at both terminals. A replacement filter keeps the selector but
# changes only the voltage floor, without modifying the original.
outages = CircuitFilter(;
    selector = PSY.make_selector(PSY.Line),
    types = [PSY.Line],
    min_kv = 115,
)
monitors = CircuitFilter(outages; min_kv = 69)

# Keep the default LODF denominator guard. Adjust the validation tolerance
# in MW independently of the selection threshold (90% of the emergency
# rating by default). This does not alter the UC run or the voltage floors.
method = LODFScreening()
tolerances = Tolerances(Tolerances(); mw_tolerance = 0.002)

# `display` shows the configured values even when this code runs as a script.
display(outages)
display(monitors)
display(method)
display(tolerances)

# Create the full case and its matching saved UC result in a temporary
# directory that Julia cleans up at exit. Pass
# the filters and tolerances as keywords and read them back from the returned
# `ScreeningResult` with `get_settings`.
sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
run_directory = mktempdir()
uc = tutorial_saved_run(sys, run_directory; horizon = Hour(24))
screen = screen_flowgates(sys, uc; method, outages, monitors, tolerances)
display(screen)
effective = get_settings(screen)
println("Native outage selector matches: ", length(effective.outages.matched_uuids))
println("Native monitor selector matches: ", length(effective.monitors.matched_uuids))
println("Evaluated pairs: ", get_evaluated_pair_count(get_coverage(screen)))
display(first(get_exclusions(screen), 5))

# ## Check the result
#
# The configuration values display like this:
#
# ```text
# CircuitFilter
#   Selector                     "Line"
#   Circuit types                Line
#   Voltage floor                115.0 kV
#   Allowlist                    unrestricted
#
# CircuitFilter
#   Selector                     "Line"
#   Circuit types                Line
#   Voltage floor                69.0 kV
#   Allowlist                    unrestricted
#
# LODFScreening
#   Denominator tolerance        1.0e-6 (dimensionless)
#
# Tolerances
#   Flow tolerance               0.002 MW
#   Coefficient tolerance        1.0e-8 (dimensionless)
# ```
#
# Compare the two filter displays: the selector is unchanged, but the outage
# floor is 115 kV and the monitor floor is 69 kV. The result display includes
# the effective settings and the reasons circuits were not evaluated. Excerpt
# from one RTS-GMLC run:
#
# ```text
# ScreeningResult
#
# Settings
#   Method                       LODFScreening
#   [...]
#   Caution threshold            90.0% of emergency rating (strictly above)
#   [...]
#   Effective role floors        outage: 115.0 kV; monitor: 69.0 kV
#   [...]
#
# Exclusions by reason
#   Role      Reason                           Count
#   outage    islanding                        2
#   outage    parallel_circuit                 24
#   outage    unsupported_type                 15
#   monitor   parallel_circuit                 24
#   monitor   unsupported_type                 15
# ```
#
# Matching native UUIDs do not imply equal role eligibility: voltage,
# rating, and electrical checks still apply. Read `get_exclusions` if one
# role contributes no circuits; an excluded circuit was not evaluated.
