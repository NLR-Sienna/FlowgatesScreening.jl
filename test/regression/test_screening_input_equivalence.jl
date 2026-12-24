import TOML

function check_rolling_equivalence(sys; template, start)
    ext = Base.get_extension(FGS, :PowerSimulationsExt)
    network = FGS._build_network(sys)
    calendar = ext._uc_calendar(
        start;
        duration = Hour(48),
        horizon = Hour(48),
        interval = Hour(24),
    )
    settings = FGS._screening_settings(sys; caution_fraction = 0.9)
    return ext._with_baseline_uc(
        sys;
        template,
        calendar,
        optimizer = tutorial_optimizer(),
        network,
    ) do input, uc
        baseline = FGS._screen(settings.method, input; sys, network, settings)
        store = PSI.get_execution_path(uc)
        reopened = PSI.get_decision_problem_results(PSI.SimulationResults(store), "UC")
        saved = screen_flowgates(sys, reopened; caution_fraction = 0.9)
        @test get_screened_timestamps(get_coverage(saved)) ==
              collect(start:Hour(1):(start + Hour(47)))
        @test all(
            getter(get_coverage(saved)) == getter(get_coverage(baseline)) for getter in
            (get_realized_hours, get_screened_hours, get_evaluated_pair_count,
                get_selected_pair_count, get_excluded_outage_count,
                get_excluded_monitor_count,
                get_screened_timestamps)
        )
        @test isequal(get_selected_pairs(saved), get_selected_pairs(baseline))
        @test isequal(saved.samples, baseline.samples)
        all_saved =
            screen_flowgates(sys, reopened; caution_fraction = 0.9, store_all_pairs = true)
        @test isequal(get_selected_pairs(saved), get_selected_pairs(all_saved))
        @test isequal(saved.samples, all_saved.samples)
        receipt = ext._receipt_path(reopened)
        metadata = TOML.parsefile(receipt)
        mv(receipt, receipt * ".disabled")
        @test_throws "missing producer receipt" screen_flowgates(sys, reopened)
        metadata["store_digest"] = "stale"
        open(receipt, "w") do io
            TOML.print(io, metadata)
        end
        @test_throws "store_digest does not match" screen_flowgates(sys, reopened)
        return baseline
    end
end
