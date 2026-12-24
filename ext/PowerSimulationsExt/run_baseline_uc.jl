function _run_metadata(model::PSI.DecisionModel, uc::PSI.SimulationProblemResults)
    template = PSI.get_template(model)
    formulations(models) = join(
        sort!([
            string(PSI.get_component_type(m), "=>", PSI.get_formulation(m))
            for m in values(models)
        ]), "; ")
    starts = PSI.get_timestamps(uc)
    interval = PSI.get_interval(uc)
    duration_hours = ((last(starts) + interval) - first(starts)) ÷ Hour(1)
    horizon_hours = PSI.get_horizon(model) ÷ Hour(1)
    interval_hours = interval ÷ Hour(1)
    metadata = Dict(
        "network" => string(PSI.get_network_formulation(template)),
        "devices" => formulations(PSI.get_device_models(template)),
        "branches" => formulations(PSI.get_branch_models(template)),
        "services" => formulations(PSI.get_service_models(template)),
        "status" => "SUCCESSFULLY_FINALIZED",
        "initial_time" => string(first(starts)),
        "duration" => string(duration_hours, " hours"),
        "horizon" => string(Hour(horizon_hours)),
        "interval" => string(Hour(interval_hours)),
        "duration_hours" => string(duration_hours),
        "horizon_hours" => string(horizon_hours),
        "interval_hours" => string(interval_hours),
    )
    _record_optimizer_metadata!(metadata, model)
    return metadata
end

function _record_optimizer_metadata!(metadata, model::PSI.DecisionModel)
    jump_model = PSI.get_jump_model(model)
    backend = PSI.JuMP.unsafe_backend(jump_model)
    metadata["solver_name"] = PSI.JuMP.solver_name(jump_model)
    optimizer = PSI.get_optimizer(PSI.get_settings(model))
    isnothing(optimizer) && return
    constructor = optimizer.optimizer_constructor
    metadata["optimizer_type"] =
        string(constructor isa Type ? constructor : typeof(constructor))
    for (attr, _) in optimizer.params
        name = if attr isa PSI.MOI.RawOptimizerAttribute
            attr.name in
            ("threads", "random_seed", "seed", "mip_rel_gap", "mip_abs_gap",
                "time_limit", "Threads", "Seed", "MIPGap", "MIPGapAbs", "TimeLimit") ||
                continue
            attr.name
        elseif attr isa Union{PSI.MOI.NumberOfThreads, PSI.MOI.RelativeGapTolerance,
            PSI.MOI.AbsoluteGapTolerance, PSI.MOI.TimeLimitSec}
            string(nameof(typeof(attr)))
        else
            continue
        end
        PSI.MOI.supports(backend, attr) || continue
        value = PSI.MOI.get(backend, attr)
        value isa Real && (metadata["optimizer.$name"] = string(value))
    end
    return
end

function _with_baseline_uc(
    use_results::F, sys::PSY.System;
    template::PSI.ProblemTemplate, calendar, optimizer, network::FGS.PTDFNetwork,
) where {F}
    private_sys = deepcopy(sys)
    by_type = _validate_uc_template(private_sys, template; network)
    private_template = PSI._copy_template_for_build(template)
    # PSI populates branch maps during build; rebuild rather than mutate the caller's PTDF.
    PSI.get_network_model(private_template).PTDF_matrix = nothing
    if isempty(PSY.get_forecast_summary_table(private_sys))
        PSY.transform_single_time_series!(private_sys, calendar.horizon, calendar.interval;
            resolution = Hour(1))
    end
    _required_series(private_sys, private_template; by_type, calendar)
    @info "Running N-0 unit commitment" stage = :baseline_uc initial_time = calendar.initial steps = length(calendar.starts)
    return mktempdir() do directory
        model = PSI.DecisionModel{PSI.UnitCommitmentProblem}(private_template, private_sys;
            name = "UC", optimizer, horizon = calendar.horizon, interval = calendar.interval,
            resolution = Hour(1), initial_time = calendar.initial)
        models = PSI.SimulationModels(; decision_models = [model])
        sequence = PSI.SimulationSequence(; models)
        simulation = PSI.Simulation(; name = "flowgates-uc", sequence, models,
            steps = length(calendar.starts), initial_time = calendar.initial, simulation_folder = directory)
        build_status = PSI.build!(simulation)
        if build_status != PSI.SimulationBuildStatus.BUILT
            @error "N-0 unit commitment build failed" stage = :baseline_uc status = build_status
            throw(ArgumentError("N-0 unit commitment build failed: $build_status"))
        end
        status = PSI.execute!(simulation)
        if status != PSI.RunStatus.SUCCESSFULLY_FINALIZED
            @error "N-0 unit commitment failed" stage = :baseline_uc status
            throw(ArgumentError("N-0 unit commitment failed: $status"))
        end
        results = PSI.SimulationResults(simulation)
        uc = PSI.get_decision_problem_results(results, "UC")
        _write_receipt(uc, model; network)
        input = _read_realized_ptdf_flows(sys, uc; network, source = :uc)
        input.layout.hours == calendar.hours ||
            throw(ArgumentError("baseline UC realized hours differ from the requested calendar"))
        return use_results(input, uc)
    end
end
