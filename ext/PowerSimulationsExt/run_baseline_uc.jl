function _run_metadata(template::PSI.ProblemTemplate)
    formulations(models) = join(sort!([string(PSI.get_component_type(m), "=>", PSI.get_formulation(m))
                                       for m in values(models)]), "; ")
    return Dict(
        "network" => string(PSI.get_network_formulation(template)),
        "devices" => formulations(PSI.get_device_models(template)),
        "branches" => formulations(PSI.get_branch_models(template)),
        "services" => formulations(PSI.get_service_models(template)),
        "status" => "SUCCESSFULLY_FINALIZED",
    )
end

function _with_baseline_uc(
    use_results::F, sys::PSY.System;
    template::PSI.ProblemTemplate, calendar, optimizer, network::FGS.PTDFNetwork,
) where {F}
    private_sys = deepcopy(sys)
    private_template = deepcopy(template)
    by_type = _validate_uc_template(private_sys, private_template; network)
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
        metadata = _run_metadata(PSI.get_template(model))
        metadata["duration"] = string(length(calendar.hours), " hours")
        metadata["horizon"] = string(calendar.horizon)
        metadata["interval"] = string(calendar.interval)
        metadata["initial_time"] = string(calendar.initial)
        metadata["optimizer_type"] = string(typeof(optimizer))
        _write_receipt(uc, model; network, metadata)
        input = _read_realized_ptdf_flows(sys, uc; network, source = :uc)
        input.layout.hours == calendar.hours ||
            throw(ArgumentError("baseline UC realized hours differ from the requested calendar"))
        return use_results(input, uc)
    end
end
