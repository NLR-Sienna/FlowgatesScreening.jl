include("../fixtures/build_triangle_case.jl")

@testset "Two UC intervals need 72 hourly values" begin
    ext = Base.get_extension(FlowgatesScreening, :PowerSimulationsExt)
    start = DateTime(2020, 1, 1)
    calendar = ext._uc_calendar(
        start;
        duration = Hour(48),
        horizon = Hour(48),
        interval = Hour(24),
    )
    for n in (71, 72)
        sys = build_triangle_case()
        owner = only(PSY.get_components(PSY.Source, sys))
        data =
            PSY.TimeSeries.TimeArray(collect(start:Hour(1):(start + Hour(n - 1))), ones(n))
        PSY.add_time_series!(
            sys,
            owner,
            PSY.SingleTimeSeries(; name = "test_forecast", data),
        )
        PSY.transform_single_time_series!(sys, Hour(48), Hour(24); resolution = Hour(1))
        key = only(
            filter(k -> k.time_series_type == PSY.DeterministicSingleTimeSeries,
                PSY.get_time_series_keys(owner)),
        )
        if n == 71
            @test_throws "first missing time 2020-01-03T23:00:00" ext._check_forecast(
                owner,
                key;
                calendar,
            )
        else
            @test isnothing(ext._check_forecast(owner, key; calendar))
        end
    end
end

function check_rts_baseline_uc(sys; template, start, duration)
    @test_throws ArgumentError screen_flowgates(sys;
        template = PSI.ProblemTemplate(PSI.PTDFPowerModel),
        initial_time = start, duration, optimizer = HiGHS.Optimizer)
    original_model = PSI.get_model(template, PSY.ThermalStandard)
    forecast_before = PSY.get_forecast_summary_table(sys)
    units_before = PSY.get_units_base(sys)
    screen = screen_flowgates(sys; template, initial_time = start, duration,
        optimizer = tutorial_optimizer(), caution_fraction = 0.9)
    @test get_realized_hours(get_coverage(screen)) == Dates.value(duration)
    @test get_screened_timestamps(get_coverage(screen)) ==
          collect(start:Hour(1):(start + duration - Hour(1)))
    @test get_provenance(screen).verified_origin
    @test PSI.get_model(template, PSY.ThermalStandard) === original_model
    @test isequal(PSY.get_forecast_summary_table(sys), forecast_before)
    @test PSY.get_units_base(sys) == units_before
    return screen
end
