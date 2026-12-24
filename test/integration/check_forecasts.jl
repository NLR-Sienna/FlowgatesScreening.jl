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
