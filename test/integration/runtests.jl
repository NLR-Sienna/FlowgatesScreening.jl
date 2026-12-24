using Test
import TOML

include(joinpath(@__DIR__, "..", "..", "docs", "src", "tutorials", "_rts_setup.jl"))
include("check_scuc.jl")
include("check_forecasts.jl")

const FGS = FlowgatesScreening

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

@testset "RTS-GMLC caller-configured baseline" begin
    sys = tutorial_case()
    start = PSY.get_forecast_initial_timestamp(sys)
    @test_throws ArgumentError screen_flowgates(sys;
        template = PSI.ProblemTemplate(PSI.PTDFPowerModel),
        initial_time = start, duration = Hour(24), optimizer = HiGHS.Optimizer)
    template = tutorial_template()
    full = "--full" in ARGS
    original_model = PSI.get_model(template, PSY.ThermalStandard)
    forecast_before = PSY.get_forecast_summary_table(sys)
    units_before = PSY.get_units_base(sys)
    duration = Hour(24)
    screen = screen_flowgates(sys; template, initial_time = start, duration,
        optimizer = tutorial_optimizer(), caution_fraction = 0.9)
    @test get_realized_hours(get_coverage(screen)) == Dates.value(duration)
    @test get_screened_timestamps(get_coverage(screen)) ==
          collect(start:Hour(1):(start + duration - Hour(1)))
    @test get_provenance(screen).verified_origin
    @test !isempty(get_selected_pairs(screen))
    report = validate_flowgates(sys, screen)
    @test get_status(report) == :passed
    mktempdir() do directory
        bundle = export_flowgates(
            sys,
            validated_selection(report);
            directory = joinpath(directory, "bundle"),
        )
        @test isfile(get_system_path(bundle))
        @test length(get_manifest(bundle).outage) ==
              get_selected_pair_count(get_coverage(screen))
        if full
            @testset "Native SCUC consumes the exported pairs" begin
                check_scuc(bundle; initial_time = start)
            end
        end
    end
    if full
        @testset "The two inputs agree on the same rolling dispatch" begin
            check_rolling_equivalence(sys; template, start)
        end
    end
    @test PSI.get_model(template, PSY.ThermalStandard) === original_model
    @test isequal(PSY.get_forecast_summary_table(sys), forecast_before)
    @test PSY.get_units_base(sys) == units_before
    @test isempty(PSY.get_supplemental_attributes(PSY.Outage, sys))
end
