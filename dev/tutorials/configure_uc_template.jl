# execute = false #src
# # Configure your unit commitment template
#
# What must I configure before screening a system that has no saved UC
# results? Build a PTDF template for RTS-GMLC and solve one implemented day
# with HiGHS. The experimental DC screen uses the resulting dispatch to
# rank pairs; it is not an AC security assessment.
include(joinpath(@__DIR__, "_rts_setup.jl"))

# ## Main: prepare hourly inputs and run the template
#
# Use the RTS variant with hourly profiles but no forecast windows. Read a
# load profile's initial timestamp and request a 24-hour window and run.
# Preflight checks every series the chosen template actually consumes. A
# longer lookahead needs values beyond the end of the implemented interval.
sys = PSB.build_system(
    PSB.PSISystems,
    "RTS_GMLC_DA_sys_noForecast";
    skip_serialization = true,
)
load = first(PSY.get_available_components(PSY.PowerLoad, sys))
initial_time =
    only(
        [
        key for key in PSY.get_time_series_keys(load) if key.name == "max_active_power"
    ],
    ).initial_timestamp
inputs = (;
    initial_time,
    duration = Hour(24),
    horizon = Hour(24),
    optimizer = tutorial_optimizer(),
)

# Use the complete device, branch, and reserve formulation list from setup.
# The caller-run screen returns the result, not a modified template or
# altered case; temporary solver output is cleaned up by the workflow.
template = tutorial_template()
println("Thermal unit model: ", PSI.get_model(template, PSY.ThermalStandard))

# The baseline turns the hourly single series into perfect-foresight
# forecast windows on its private system, not on the caller's case.
screen = screen_flowgates(sys; template, inputs...)
coverage = get_coverage(screen)
println("Requested horizon: ", get_provenance(screen).metadata["horizon_hours"], " hours")
println("Realized hours: ", get_realized_hours(coverage))
println("Selected flowgate pairs: ", get_selected_pair_count(coverage))

# ## Check the result
#
# This example requests a one-day lookahead and implements the whole day:
#
# ```text
# Requested horizon: 24 hours
# Realized hours: 24
# ```
#
# `screen` is a `ScreeningResult`; the selected-pair count reports how many
# candidates passed the screening threshold, not how many were validated.
#
# If preflight names a missing formulation, choose an appropriate model for
# that component before retrying. If it names a missing timestamp, check
# hourly resolution and coverage through the end of the final horizon.
