function _uc_calendar(initial::DateTime; duration::Hour, horizon::Hour, interval::Hour)
    d, h, i = Dates.value(duration), Dates.value(horizon), Dates.value(interval)
    i > 0 && rem(24, i) == 0 || throw(DomainError(interval, "interval must divide 24 hours"))
    h >= i || throw(DomainError(horizon, "horizon must be at least one interval"))
    d > 0 && rem(d, i) == 0 ||
        throw(DomainError(duration, "duration must be a positive multiple of interval"))
    starts = collect(initial:interval:(initial + duration - interval))
    hours = collect(initial:Hour(1):(initial + duration - Hour(1)))
    return (; initial, starts, hours, horizon, interval, horizon_count = h)
end

function _check_forecast(owner, key; calendar::NamedTuple)
    label = "$(PSY.get_name(owner)) / $(key.name)"
    key.resolution == Hour(1) ||
        throw(ArgumentError("$label must have an hourly forecast, got $(key.resolution)"))
    key.interval == calendar.interval ||
        throw(ArgumentError("$label forecast interval $(key.interval) differs from $(calendar.interval)"))
    for start in calendar.starts
        offset = Millisecond(start - key.initial_timestamp)
        stride = Millisecond(key.interval)
        stop = start + calendar.horizon
        if offset < Millisecond(0) || rem(Dates.value(offset), Dates.value(stride)) != 0 ||
           offset >= key.count * stride
            missing_time = _first_missing_time(owner, key; start, stop)
            throw(ArgumentError("$label is missing forecast window [$start, $stop); first missing time $missing_time"))
        end
        key.horizon >= calendar.horizon ||
            throw(ArgumentError("$label fails forecast window [$start, $stop); first missing time $(start + key.horizon)"))
        forecast = PSY.get_time_series(owner, key; start_time = start, len = calendar.horizon_count, count = 1)
        window = IS.get_window(forecast, start; len = calendar.horizon_count)
        times = IS.TimeSeries.timestamp(window)
        times == collect(start:Hour(1):(stop - Hour(1))) ||
            throw(ArgumentError("$label has an inconsistent time grid in [$start, $stop)"))
        values = IS.TimeSeries.values(window)
        all(_finite_forecast_value, values) ||
            throw(DomainError(label, "nonfinite forecast data in [$start, $stop)"))
    end
    return
end

function _first_missing_time(owner, key; start::DateTime, stop::DateTime)
    if key.time_series_type == PSY.DeterministicSingleTimeSeries
        matching = filter(PSY.get_time_series_keys(owner)) do metadata
            metadata isa PSY.StaticTimeSeriesKey && metadata.time_series_type == PSY.SingleTimeSeries &&
                metadata.name == key.name && metadata.resolution == key.resolution &&
                metadata.features == key.features
        end
        if length(matching) == 1
            series = only(matching)
            series_end = series.initial_timestamp + series.length * series.resolution
            series.initial_timestamp <= start < series_end < stop && return series_end
        end
    end
    return start
end

_finite_forecast_value(value::Real) = isfinite(value)
_finite_forecast_value(value) = false

function _required_series(
    sys::PSY.System, template::PSI.ProblemTemplate;
    by_type, calendar,
)
    for owner in Iterators.flatten((
        PSY.get_available_components(PSY.Device, sys),
        PSY.get_available_components(PSY.Service, sys),
    ))
        owner isa PSY.FixedAdmittance && continue
        model = owner isa PSY.Service ? _service_model(template, owner) : by_type[typeof(owner)]
        keys = PSY.get_time_series_keys(owner)
        forecast_type = PSI.get_deterministic_time_series_type(sys)
        forecasts = filter(key -> key isa IS.ForecastKey && key.time_series_type == forecast_type, keys)
        required = Set(key.name for key in forecasts)
        if owner isa Union{PSY.ElectricLoad, PSY.RenewableGen, PSY.HydroGen, PSY.VariableReserve}
            params = PSI.get_time_series_names(model)
            for parameter in (PSI.ActivePowerTimeSeriesParameter, PSI.RequirementTimeSeriesParameter)
                haskey(params, parameter) && push!(required, params[parameter])
            end
        end
        for name in sort!(collect(required))
            matching = filter(k -> k.name == name && k.resolution == Hour(1), forecasts)
            length(matching) == 1 ||
                throw(ArgumentError("$(PSY.get_name(owner)) / $name must have one hourly forecast for $(first(calendar.starts))"))
            _check_forecast(owner, only(matching); calendar)
        end
    end
    return
end
