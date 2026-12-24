# execute = false #src
# # Screen RTS-GMLC from a new UC run
#
# How do I start from a public power system and find flowgate candidates?
# Run one 48-hour N-0 UC solve with a 24-hour implemented
# interval on RTS-GMLC. The experimental DC screen uses only those 24 hours.
include(joinpath(@__DIR__, "_rts_setup.jl"))

# The case owns the full network, devices, and forecasts. The supplied
# template and solver determine the intact dispatch. The screen returns
# coverage, ranked pair summaries and circuit-level exclusion diagnostics.
sys = tutorial_case()
initial_time = PSY.get_forecast_initial_timestamp(sys)
screen = screen_flowgates(sys; template = tutorial_template(), initial_time,
    duration = Hour(24), horizon = Hour(48), optimizer = tutorial_optimizer())
coverage = get_coverage(screen)
println("UC lookahead: ", get_provenance(screen).metadata["horizon_hours"], " hours")
println("Hours screened: ", get_screened_hours(coverage))
println("Pairs selected: ", get_selected_pair_count(coverage))
display(first(get_selected_pairs(screen)[:, [:outage, :monitor, :post_mw, :loading]], 5))

# Positive `post_mw` follows the monitor's physical from-to direction;
# `loading=1` means the predicted magnitude equals the emergency MW limit.
# If there are no selected pairs, inspect coverage and exclusions before
# adjusting the study. Empty or failed validation cannot authorize export.

# Validate the electrical evidence before using the selected pairs.
report = validate_flowgates(sys, screen)
println("Validation status: ", get_status(report))
display(first(get_dc_checks(report), 5))

# A passing report authorizes export of the selected pairs, not a claim of
# exhaustive N-1 or AC safety. The standalone export tutorial shows how to
# persist the native JSON bundle and use it in SCUC.
