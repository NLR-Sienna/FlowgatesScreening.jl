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

@testset "Structured cost forecast values" begin
    ext = Base.get_extension(FlowgatesScreening, :PowerSimulationsExt)
    @test ext._finite_forecast_value((1.0, 2.0, 3.0))
    @test !ext._finite_forecast_value((1.0, Inf, 3.0))
    @test ext._finite_forecast_value(IS.PiecewiseStepData([0.0, 1.0], [2.0]))
    @test !ext._finite_forecast_value(IS.PiecewiseStepData([0.0, 1.0], [Inf]))
    @test !ext._finite_forecast_value([1.0, 2.0])
end

function check_rts_uc_preflight(sys; start)
    ext = Base.get_extension(FlowgatesScreening, :PowerSimulationsExt)
    network = FGS._build_network(sys)
    filtered = build_rts_uc_template()
    load = first(PSY.get_available_components(PSY.PowerLoad, sys))
    excluded = PSY.get_name(load)
    PSI.get_attributes(PSI.get_model(filtered, PSY.PowerLoad))["filter_function"] =
        device -> PSY.get_name(device) != excluded
    @test_throws "excluded by its device model" ext._validate_uc_template(
        sys,
        filtered;
        network,
    )

    fixture = deepcopy(sys)
    owner = PSY.get_component(PSY.PowerLoad, fixture, excluded)
    template = build_rts_uc_template()
    required_name = PSI.get_time_series_names(PSI.get_model(template, PSY.PowerLoad))[
        PSI.ActivePowerTimeSeriesParameter]
    key = only(filter(PSY.get_time_series_keys(owner)) do key
        key.time_series_type == PSY.SingleTimeSeries && key.name == required_name
    end)
    timestamps = range(key.initial_timestamp; step = key.resolution, length = key.length)
    data = PSY.TimeSeries.TimeArray(collect(timestamps), fill(Inf, key.length))
    PSY.add_time_series!(
        fixture,
        owner,
        PSY.SingleTimeSeries(; name = "unused_diagnostic", data),
    )
    PSY.transform_single_time_series!(fixture, Hour(48), Hour(24); resolution = Hour(1))
    by_type = ext._validate_uc_template(fixture, template; network)
    calendar = ext._uc_calendar(
        start;
        duration = Hour(24),
        horizon = Hour(48),
        interval = Hour(24),
    )
    @test isnothing(ext._required_series(fixture, template; by_type, calendar))

    thermal = first(PSY.get_available_components(PSY.ThermalStandard, fixture))
    bid = IS.PiecewiseStepData([0.0, 1.0], [2.0])
    data = PSY.TimeSeries.TimeArray(collect(timestamps), fill(bid, key.length))
    PSY.add_time_series!(fixture, thermal, PSY.SingleTimeSeries(; name = "bid_curve", data))
    PSY.transform_single_time_series!(fixture, Hour(48), Hour(24); resolution = Hour(1))
    bid_key = only(
        filter(PSY.get_time_series_keys(thermal)) do key
            key.time_series_type == PSY.DeterministicSingleTimeSeries &&
                key.name == "bid_curve"
        end,
    )
    PSY.set_operation_cost!(
        thermal,
        PSY.MarketBidCost(;
            start_up = (hot = 1.0, warm = 1.0, cold = 1.0), shut_down = 0.0,
            incremental_offer_curves = bid_key),
    )
    @test isnothing(ext._required_series(fixture, template; by_type, calendar))
    PSY.remove_time_series!(
        fixture,
        PSY.DeterministicSingleTimeSeries,
        thermal,
        "bid_curve",
    )
    @test_throws "bid_curve must have one hourly forecast" ext._required_series(fixture,
        template;
        by_type, calendar)
end

function check_rts_baseline_uc(sys; template, start, duration)
    @test_throws ArgumentError screen_flowgates(sys;
        template = PSI.ProblemTemplate(PSI.PTDFPowerModel),
        initial_time = start, duration, optimizer = HiGHS.Optimizer)
    original_model = PSI.get_model(template, PSY.ThermalStandard)
    forecast_before = PSY.get_forecast_summary_table(sys)
    units_before = PSY.get_units_base(sys)
    network = FGS._build_network(sys)
    network_model = PSI.get_network_model(template)
    network_model.PTDF_matrix = network.ptdf
    screen = screen_flowgates(sys; template, initial_time = start, duration,
        optimizer = tutorial_optimizer(), caution_fraction = 0.9)
    @test PSI.get_PTDF_matrix(network_model) === network.ptdf
    @test get_realized_hours(get_coverage(screen)) == Dates.value(duration)
    @test get_screened_timestamps(get_coverage(screen)) ==
          collect(start:Hour(1):(start + duration - Hour(1)))
    provenance = get_provenance(screen)
    @test provenance.verified_origin
    @test occursin("HiGHS", provenance.metadata["optimizer_type"])
    @test provenance.metadata["optimizer.threads"] == "1"
    @test provenance.metadata["optimizer.mip_rel_gap"] == "0.01"
    @test provenance.metadata["horizon_hours"] == "48"
    @test PSI.get_model(template, PSY.ThermalStandard) === original_model
    @test isequal(PSY.get_forecast_summary_table(sys), forecast_before)
    @test PSY.get_units_base(sys) == units_before
    return screen
end
