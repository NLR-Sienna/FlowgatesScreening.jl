# execute = false #src
# # Inspect retention, coverage and diagnostics
#
# How do I distinguish exclusions, below-threshold scores, and pairs I can
# export? Produce a local RTS-GMLC UC run, compare retention modes, and
# inspect validation status. The experimental DC screen only evaluates
# the outages and monitors admitted by its settings.
#md # See the [`ScreeningResult`](@ref), [`Coverage`](@ref), and [`ValidationReport`](@ref) reference for fields and getters.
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


# ## Main: screen twice and compare the results
#
# Build the full `sys` and produce its matching saved `uc` decision result.
# Pass the same two arguments to both screening calls and change only
# `store_all_pairs`. Both calls return a `ScreeningResult`.
#
# Screen the same verified dispatch twice. Selected-only is the default;
# `store_all_pairs=true` retains a summary for each evaluated pair, not a
# per-hour contingency cube. Join either role UUID to `get_branches(screen).uuid`
# for physical terminals. `post_mw` is signed in the monitor's stored
# from-to direction; `loading` is absolute MW divided by the emergency limit.
sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
run_directory = mktempdir()
uc = tutorial_saved_run(sys, run_directory; horizon = Hour(24))
selected = screen_flowgates(sys, uc)
full = screen_flowgates(sys, uc; store_all_pairs = true)
coverage = get_coverage(full)
display(coverage)
table = get_selected_pairs(selected)
display(
    first(table[:, [:outage_uuid, :monitor_uuid, :critical_time, :post_mw, :loading]], 5),
)
display(first(get_exclusions(selected), 5))
scores = get_pair_scores(full)
println("Retained score rows: ", size(scores, 1))
println("Retaining all scores does not change the selection: ",
    isequal(table, get_selected_pairs(full)))
display(first(scores[.!scores.selected, [:outage, :monitor, :loading]], 3))

report = validate_flowgates(sys, selected)
display(report)
display(first(get_dc_checks(report), 5))
display(first(get_modf_checks(report), 5))

# ## Check the result
#
# The coverage and validation summaries from one RTS-GMLC run looked like this:
#
# ```text
# Coverage
#   Hours screened               24 / 24 realized
#   Pairs selected               342 / 6320 evaluated
#   Circuits excluded            outage: 41; monitor: 39
#   Screened timestamps          2020-01-01T00:00:00 to 2020-01-01T23:00:00
#
# ValidationReport
#   Status                       :passed
#   Sampled DC checks            8 / 8 passed
#   Selected-pair MODF checks    342 / 342 passed
# ```
#
# `Retained score rows` should equal the evaluated count in `Pairs selected`.
# `Retaining all scores does not change the selection: true` confirms that
# retention changes which rows you can inspect, not which pairs are selected.
# Each unselected score shown has loading at or below the caution fraction.
# The exclusion table instead lists circuits not evaluated in a role.
#
# The last two tables come from the `ValidationReport`: sampled DC checks
# and MODF coefficient checks. Look for `Status` equal to `:passed` before
# requesting a validated selection.
#
# A below-threshold pair was evaluated; an exclusion was not. An empty
# selection authorizes no export. Only a `:passed` report supplies a
# validated selection, and it does not establish AC security or full N-1
# coverage. Investigate `get_dc_checks` and `get_modf_checks` for failures.
