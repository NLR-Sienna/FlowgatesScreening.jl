# execute = false #src
# # Screen RTS-GMLC from a new UC run
#
# How do I start from a public power system and find flowgate candidates?
# Run one 48-hour intact (N-0) unit commitment (UC) solve with a 24-hour implemented
# interval on RTS-GMLC. The experimental DC screen uses only those 24 hours.
include(joinpath(@__DIR__, "_rts_setup.jl"))

# ## Main: run UC, screen, and validate
#
# The case owns the full network, devices, and forecasts. The supplied
# template and solver determine the intact dispatch. Start at the first
# forecast timestamp. `screen_flowgates` returns a `ScreeningResult` containing
# coverage, ranked pair summaries and circuit-level exclusion diagnostics.
sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
initial_time = PSY.get_forecast_initial_timestamp(sys)
screen = screen_flowgates(sys; template = tutorial_template(), initial_time,
    duration = Hour(24), horizon = Hour(48), optimizer = tutorial_optimizer())
coverage = get_coverage(screen)
println("UC lookahead: ", get_provenance(screen).metadata["horizon_hours"], " hours")
println("Hours screened: ", get_screened_hours(coverage))
println("Pairs selected: ", get_selected_pair_count(coverage))
display(first(get_selected_pairs(screen)[:, [:outage, :monitor, :post_mw, :loading]], 5))

# Positive `post_mw` follows the monitor's physical from-to direction;
# `loading` is the predicted magnitude divided by the emergency MW limit.
# With the default caution fraction, `loading > 0.90` selects a candidate;
# `loading > 1.0` means the prediction exceeds that limit. A selected pair
# need not exceed the limit.
# If there are no selected pairs, inspect coverage and exclusions before
# adjusting the study. Empty or failed validation cannot authorize export.

# Validate the electrical evidence before using the selected pairs.
report = validate_flowgates(sys, screen)
println("Validation status: ", get_status(report))
display(first(get_dc_checks(report), 5))

# ## Check the result
#
# Compare your output with this excerpt from an example run. The pair count
# and displayed row are observations, not pass criteria.
#
# ```text
# UC lookahead: 48 hours
# Hours screened: 24
# Pairs selected: 416
#
# outage    monitor     post_mw   loading
# Line:C35  Line:CB-1  -883.038    1.76608
#
# Validation status: passed
# ```
#
# In that row, an outage of `Line:C35` predicts about 883 MW on `Line:CB-1`
# opposite its stored direction, or about 177% of its emergency limit.
#
# A passing report authorizes export of the selected pairs, not a claim of
# exhaustive N-1 or AC safety. The standalone export tutorial shows how to
# persist the native JSON bundle and use it in SCUC.
