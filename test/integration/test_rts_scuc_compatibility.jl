import JuMP

function check_scuc(sys, manifest; initial_time)
    template = build_rts_uc_template()
    branches = Dict(
        string(IS.get_uuid(b)) => b for b in PSY.get_components(PSY.ACTransmission, sys)
    )
    for T in (PSY.Line, PSY.MonitoredLine, PSY.Transformer2W, PSY.TapTransformer)
        PSI.set_device_model!(template, T, PSI.SecurityConstrainedStaticBranch)
    end

    model = PSI.DecisionModel{PSI.UnitCommitmentProblem}(template, sys;
        optimizer = tutorial_optimizer(), horizon = Hour(24), resolution = Hour(1),
        initial_time)
    mktempdir() do directory
        @test PSI.build!(model; output_dir = directory) == PSI.ModelBuildStatus.BUILT
        container = PSI.get_optimization_container(model)
        time_steps = PSI.get_time_steps(container)
        @test length(time_steps) == 24
        for T in unique(typeof(branches[row.outage_uuid]) for row in eachrow(manifest))
            ub = PSI.get_constraint(
                container,
                PSI.ConstraintKey(PSI.PostContingencyFlowRateConstraint, T, "ub"),
            )
            lb = PSI.get_constraint(
                container,
                PSI.ConstraintKey(PSI.PostContingencyFlowRateConstraint, T, "lb"),
            )
            flows = PSI.get_expression(container, PSI.PostContingencyBranchFlow(), T)
            expected = Dict(
                (row.attribute_uuid, PSY.get_name(branches[row.monitor_uuid]), t) =>
                    row.emergency_mw / PSY.get_base_power(sys)
                for row in eachrow(manifest) if branches[row.outage_uuid] isa T for
                t in time_steps
            )
            @test Set(keys(ub.data)) == Set(keys(lb.data)) == Set(keys(expected))
            for (key, rating) in expected
                offset = JuMP.constant(flows[key...])
                @test JuMP.normalized_rhs(ub[key...]) + offset ≈ rating atol = 1e-8 rtol = 0
                @test JuMP.normalized_rhs(lb[key...]) + offset ≈ -rating atol = 1e-8 rtol =
                    0
            end
        end
        @test PSI.solve!(model) == PSI.RunStatus.SUCCESSFULLY_FINALIZED
    end
end
