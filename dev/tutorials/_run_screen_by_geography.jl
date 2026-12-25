# execute = false #src
# # Screen flowgates by area and load zone
#
# Which physical outages and monitors should a regional study evaluate? Start
# with the full RTS-GMLC electrical model and one verified, 24-hour realized
# N-0 dispatch. Compare five candidate scopes without solving UC again.
# This experimental DC screen ranks overload candidates; it is neither an
# AC reliability assessment nor a calculation of interrupted load.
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


# ## Discover actual areas and zones
#
# List the exact topology names PowerSystems loaded and inspect assignments on
# its physical buses. Use sorted names for reproducibility; substitute your own
# exact names from these lists when studying a different region. The study
# below uses populated RTS-GMLC areas and load zones, not names inferred from
# component IDs. A possible candidate needs one terminal satisfying every
# geographical condition, while the voltage floor must pass at both terminals.
function study_names(sys::PSY.System)
    areas = sort!(PSY.get_name.(collect(PSY.get_components(PSY.Area, sys))))
    zones = sort!(PSY.get_name.(collect(PSY.get_components(PSY.LoadZone, sys))))
    length(areas) >= 3 && length(zones) >= 2 ||
        error("The RTS-GMLC examples need at least three areas and two load zones")
    buses = sort!(collect(PSY.get_components(PSY.ACBus, sys)); by = PSY.get_number)
    name(topology::Union{Nothing, PSY.AggregationTopology}) =
        isnothing(topology) ? missing : PSY.get_name(topology)
    @show [
        (PSY.get_number(b), name(PSY.get_area(b)), name(PSY.get_load_zone(b)))
        for b in first(buses, 5)
    ]
    @show areas zones
    return (; area_a = areas[1], area_b = areas[2], area_c = areas[3],
        zone_a = zones[1], zone_b = zones[2])
end

# `get_branches` contains all physical circuits, including excluded ones.
# Eligibility is indicated by an unset reason for the corresponding role.
# Use physical UUIDs for comparisons and `id` for readable component labels.
function eligible_ids(screen::ScreeningResult, reason::Symbol)
    branches = get_branches(screen)
    return Set(branches.uuid[isnothing.(branches[!, reason])])
end

function show_scope(screen::ScreeningResult)
    coverage = get_coverage(screen)
    @show length(eligible_ids(screen, :outage_reason))
    @show length(eligible_ids(screen, :monitor_reason))
    @show get_evaluated_pair_count(coverage) get_selected_pair_count(coverage)
    display(first(get_exclusions(screen), 5))
    return
end

# ## 1. Screen a single area
#
# **Which outages and monitors at 115 kV and above touch my target area?**
#
# ![Six-bus ring: one internal line, outgoing and incoming ties, and three outside lines](../assets/generated_geography_single_area.svg)
#
# **Figure 1.** Area A contains buses 1–2, B contains 3–4, and C contains 5–6.
# Both roles admit **1–2, 2–3, and 5–1**. Arrows show stored terminal orientation,
# not the direction of MW. All six lines remain in the electrical model.
#
# Pass the filter twice to constrain both roles. The inventory identifies
# internal lines, ties (only one in-area terminal), and outside-only lines.
# A circuit touching the area can still fail another eligibility check.
function single_area(
    sys::PSY.System,
    uc::PSI.SimulationProblemResults;
    area_a::AbstractString,
)
    region = CircuitFilter(; areas = [area_a], min_kv = 115)
    screen = screen_flowgates(sys, uc; outages = region, monitors = region)
    branches = get_branches(screen)
    from = isequal.(branches.from_area, area_a)
    to = isequal.(branches.to_area, area_a)
    println("Physical circuits internal to $area_a: ", count(from .& to))
    println("Physical ties touching $area_a: ", count(xor.(from, to)))
    println("Physical circuits outside $area_a: ", count(.!from .& .!to))
    display(first(branches[from .& to, [:id, :from, :to, :from_area, :to_area]], 3))
    display(first(branches[xor.(from, to), [:id, :from_area, :to_area, :outage_reason]], 3))
    display(first(branches[.!from .& .!to, [:id, :from_area, :to_area, :outage_reason]], 3))
    show_scope(screen)
    return
end

# ## 2. Screen multiple areas
#
# **What enters the study when I add a neighboring area?**
#
# ![Six-bus ring: A and B selected, five eligible lines and one outside line](../assets/generated_geography_multiple_areas.svg)
#
# **Figure 2.** With A (1–2) and B (3–4) selected, both roles admit
# **1–2, 2–3, 3–4, 4–6, and 5–1**. Only 5–6 is outside. The 2–3 tie is
# counted once, and outages touching A can pair with monitors touching B.
# Ignoring other exclusions, the figure grows from six to twenty ordered
# pairs; RTS-GMLC counts are obtained below, not assumed from the figure.
function multiple_areas(sys::PSY.System, uc::PSI.SimulationProblemResults;
    area_a::AbstractString, area_b::AbstractString)
    narrow = CircuitFilter(; areas = [area_a], min_kv = 115)
    wide = CircuitFilter(narrow; areas = [area_a, area_b])
    before = screen_flowgates(sys, uc; outages = narrow, monitors = narrow)
    after = screen_flowgates(sys, uc; outages = wide, monitors = wide)
    for role in (:outage_reason, :monitor_reason)
        previous = eligible_ids(before, role)
        expanded = eligible_ids(after, role)
        added = sort!(collect(setdiff(expanded, previous)))
        println("New circuits for $role: ", length(added))
        println("Example physical UUIDs: ", first(added, 5))
    end
    @show get_evaluated_pair_count(get_coverage(before))
    show_scope(after)
    return
end

# ## 3. Use different scopes for outages and monitors
#
# **Which high-voltage contingencies across my target and neighboring areas
# should I check for loading on facilities serving the target area?**
#
# ![Six-bus ring: all six circuits may trip; only the three touching A may be monitored](../assets/generated_geography_roles.svg)
#
# **Figure 3.** At 230 kV throughout, the outage scope includes all six lines;
# the monitor scope at A (1–2) admits only **1–2, 2–3, and 5–1**. Tripping 3–4
# while monitoring 2–3 is eligible; reversing the roles is not. The 15 ordered,
# non-self pairs are not 15 predicted overloads.
#
# Keep outages broader than monitors. Omitting `outages` would broaden the
# study further to all otherwise eligible contingencies. The selected table
# is above the caution fraction; `n1_violations` counts hours exceeding the
# emergency limit, so a selected pair need not have a violation.
function independent_roles(sys::PSY.System, uc::PSI.SimulationProblemResults;
    area_a::AbstractString, area_b::AbstractString, area_c::AbstractString)
    outages = CircuitFilter(; areas = [area_a, area_b, area_c], min_kv = 230)
    monitors = CircuitFilter(; areas = [area_a], min_kv = 115)
    screen = screen_flowgates(sys, uc; outages, monitors)
    settings = get_settings(screen)
    @show settings.outages.areas settings.outages.min_kv
    @show settings.monitors.areas settings.monitors.min_kv
    show_scope(screen)
    pairs = get_selected_pairs(screen)
    if isempty(pairs)
        @info "No pairs met the original caution threshold; illustrating a separate 50% study"
        screen = screen_flowgates(sys, uc; outages, monitors, caution_fraction = 0.5)
        pairs = get_selected_pairs(screen)
    end
    if isempty(pairs)
        @info "No selected pair in this dispatch and scope, even at the illustrative threshold"
        return
    end
    pair = first(pairs)
    branches = get_branches(screen)
    display(
        branches[in.(branches.uuid, Ref((pair.outage_uuid, pair.monitor_uuid))),
            [:uuid, :id, :from_area, :to_area]],
    )
    @show pair.critical_time pair.post_mw pair.loading pair.n1_violations
    return
end

# `post_mw` is signed in the monitor's physical from-to direction. `loading`
# is its magnitude divided by the emergency MW limit at the critical hour.
#
# ## 4. Screen by load zone
#
# **Which circuits touch my selected load zones, and what changes if I also
# require that the qualifying terminal be in my target area?**
#
# ![Six-bus ring: zones X and Y selected; only 2–3 is outside](../assets/generated_geography_load_zones.svg)
#
# **Figure 4.** Bus labels are number / area / zone. X and Y admit everything
# except 2–3. Combining A and X leaves only bus 1, admitting **1–2 and 5–1**.
# Combining B and X admits nothing: 4–6 has B at one end and X at the other,
# which does not satisfy both requirements at one end.
function load_zone_scope(sys::PSY.System, uc::PSI.SimulationProblemResults;
    area_a::AbstractString, zone_a::AbstractString, zone_b::AbstractString)
    region = CircuitFilter(; load_zones = [zone_a, zone_b])
    screen = screen_flowgates(sys, uc; outages = region, monitors = region)
    show_scope(screen)
    branches = get_branches(screen)
    zones = get_load_zones(region)
    touches(zone::Union{Missing, String}) = !ismissing(zone) && zone in zones
    boundary = xor.(touches.(branches.from_load_zone), touches.(branches.to_load_zone))
    println("Eligible monitors at the zone boundary: ",
        count(boundary .& isnothing.(branches.monitor_reason)))
    display(
        first(
            branches[boundary, [:id, :from_load_zone, :to_load_zone, :monitor_reason]],
            5,
        ),
    )
    excluded = get_exclusions(screen)
    display(first(excluded[excluded.reason .== :missing_geographic_assignment, :], 5))

    intersection = CircuitFilter(region; areas = [area_a], load_zones = [zone_a])
    combined = screen_flowgates(sys, uc; outages = intersection, monitors = intersection)
    combined_branches = get_branches(combined)
    display(
        first(
            combined_branches[isnothing.(combined_branches.monitor_reason),
                [:id, :from_area, :from_load_zone, :to_area, :to_load_zone]], 5),
    )
    show_scope(combined)
    return
end

# An empty missing-assignment table means none were flagged at that precedence.
# `outside_geographic_scope` is a definite nonmatch, whereas
# `missing_geographic_assignment` means missing data could change eligibility.
# An unevaluated circuit is not evidence of safe loading or served load.
#
# ## 5. Combine a native selector with geography
#
# **How do I restrict both roles to `PSY.Line` while allowing lower-voltage
# monitors than outages?**
#
# ![Six-bus ring: selector, voltage, and geography eliminate different circuits](../assets/generated_geography_native_selector.svg)
#
# **Figure 5.** A and B are selected; buses 1–4 are 230 kV, 5–6 are 115 kV.
# Only 3–4 is a `MonitoredLine`. Outages admit **1–2 and 2–3**; monitors
# also admit **4–6 and 5–1**. The selector rejects 3–4 and 5–6 is outside
# the region (it can report the earlier voltage exclusion for the outage role).
function native_selector_scope(sys::PSY.System, uc::PSI.SimulationProblemResults;
    area_a::AbstractString, area_b::AbstractString)
    selector = PSY.make_selector(PSY.Line)
    outages = CircuitFilter(; selector, areas = [area_a, area_b], min_kv = 230)
    monitors = CircuitFilter(outages; min_kv = 115)
    println("Replacement keeps the original selector: ",
        get_selector(outages) === get_selector(monitors))
    println("Outage areas: ", get_areas(outages), "; monitor areas: ", get_areas(monitors))
    println("Monitor load zones (empty means unrestricted): ", get_load_zones(monitors))
    println("Original outage floor: ", get_min_kv(outages), " kV; monitor floor: ",
        get_min_kv(monitors), " kV")
    screen = screen_flowgates(sys, uc; outages, monitors)
    settings = get_settings(screen)
    println("Native outage selector matches: ", length(settings.outages.matched_uuids))
    println("Geographical outage matches: ", length(settings.outages.geographic_uuids))
    branches = get_branches(screen)
    println("Eligible monitor types: ",
        unique(branches.type[isnothing.(branches.monitor_reason)]))
    exclusions = get_exclusions(screen)
    for reason in (:not_selected_by_selector, :outside_geographic_scope, :below_min_kv)
        display(first(exclusions[exclusions.reason .== reason, :], 3))
    end
    show_scope(screen)
    return
end

# The replacement leaves the original filter unchanged. Effective settings
# distinguish native selector matches, geographic matches, and the final
# eligible circuits visible in the inventory. A reason is the first failing
# check; a branch can fail more than one check.
#
# ## Main: run the five studies with different Geographic scopes on one saved dispatch
#
# Build the full case and produce one verified UC decision result. Use
# `study_names(sys)` to find exact PowerSystems area and zone names, then
# pass those names as keywords to the study functions. The calls below
# reuse the same dispatch; they do not run UC five times.
sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
run_directory = mktempdir()
uc = tutorial_saved_run(sys, run_directory; horizon = Hour(24))
scope_names = study_names(sys)
area_a = scope_names.area_a
area_b = scope_names.area_b
area_c = scope_names.area_c
zone_a = scope_names.zone_a
zone_b = scope_names.zone_b
@info "1. One area"
single_area(sys, uc; area_a)
@info "2. Multiple areas"
multiple_areas(sys, uc; area_a, area_b)
@info "3. Independent role scopes"
independent_roles(sys, uc; area_a, area_b, area_c)
@info "4. Load zones and the terminal intersection"
load_zone_scope(sys, uc; area_a, zone_a, zone_b)
@info "5. Native selector plus geography"
native_selector_scope(sys, uc; area_a, area_b)

# ## Check the result
#
# Each study prints role eligibility and evaluated/selected pair counts.
# When you add an area in study 2, the added UUIDs identify physical
# circuits admitted to each role. In study 5, look for
# `Replacement keeps the original selector: true` and compare the outage
# and monitor voltage floors. The schematic counts above illustrate the
# rules; they are not RTS-GMLC outputs. If no pairs were evaluated, inspect
# the role exclusions and exact names before broadening the scope.
