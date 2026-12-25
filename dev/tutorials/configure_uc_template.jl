# execute = false #src
# # Configure your unit commitment template
#
# Create the network model first, then choose the device, branch and reserve
# formulations for this case. Screening does not fill in missing formulations.
# The example uses one HiGHS thread and a 1% relative MIP gap; choose solver
# settings appropriate for your own dispatch study.
include(joinpath(@__DIR__, "_rts_setup.jl"))

sys = PSB.build_system(
    PSB.PSISystems,
    "RTS_GMLC_DA_sys_noForecast";
    skip_serialization = true,
)
load = first(PSY.get_available_components(PSY.PowerLoad, sys))
initial_time =
    only(
        filter(k -> k.name == "max_active_power", PSY.get_time_series_keys(load)),
    ).initial_timestamp
inputs = (;
    initial_time,
    duration = Hour(24),
    horizon = Hour(24),
    optimizer = tutorial_optimizer(),
)
incomplete = PSI.ProblemTemplate(PSI.NetworkModel(PSI.PTDFPowerModel))
try
    screen_flowgates(sys; template = incomplete, inputs...)
    error("expected the incomplete template to be rejected")
catch err
    err isa ArgumentError && occursin("missing a device model", sprint(showerror, err)) ||
        rethrow()
end

template = tutorial_template()
thermal = PSI.get_model(template, PSY.ThermalStandard)
reserve_models = copy(PSI.get_service_models(template))
# The baseline turns the hourly single series into perfect-foresight
# forecast windows on its private system, not on the caller's case.
screen = screen_flowgates(sys; template, inputs...)
@assert PSI.get_model(template, PSY.ThermalStandard) === thermal
@assert PSI.get_service_models(template) == reserve_models
@assert get_realized_hours(get_coverage(screen)) == 24
@assert get_provenance(screen).metadata["horizon_hours"] == "24"
@assert isempty(PSY.get_forecast_summary_table(sys))
