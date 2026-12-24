module PowerSimulationsExt

using Dates: DateTime, Hour, Millisecond
import Dates
import SHA
import TOML
import FlowgatesScreening as FGS
import PowerSimulations as PSI
import PowerSystems as PSY
import PowerNetworkMatrices as PNM
import InfrastructureSystems as IS

include("validate_uc_template.jl")
include("check_forecast_coverage.jl")
include("producer_receipt.jl")
include("read_realized_ptdf_flows.jl")
include("run_baseline_uc.jl")

function FGS.screen_flowgates(sys::PSY.System, uc::PSI.SimulationProblemResults; kwargs...)
    settings = FGS._screening_settings(sys; kwargs...)
    network = FGS._build_network(sys)
    input = _read_realized_ptdf_flows(sys, uc; network, source = :psi_results)
    return FGS._screen(settings.method, input; sys, network, settings)
end

function FGS.screen_flowgates(
    sys::PSY.System;
    template::PSI.ProblemTemplate,
    initial_time::DateTime,
    duration::Hour,
    optimizer,
    horizon::Hour = Hour(48),
    interval::Hour = Hour(24),
    kwargs...,
)
    settings = FGS._screening_settings(sys; kwargs...)
    calendar = _uc_calendar(initial_time; duration, horizon, interval)
    FGS._screened_hours(calendar.hours, settings.screening_windows)
    network = FGS._build_network(sys)
    return _with_baseline_uc(sys; template, calendar, optimizer, network) do input, _
        FGS._screen(settings.method, input; sys, network, settings)
    end
end

end
