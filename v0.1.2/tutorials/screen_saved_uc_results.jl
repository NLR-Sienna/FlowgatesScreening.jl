# execute = false #src
# # Screen a saved UC simulation
#
# How do I screen a saved unit commitment without solving it again? Create
# and reopen one verified 24-hour RTS-GMLC run, then check the result's
# provenance. The experimental DC screen consumes realized branch flows,
# not raw forecasts, and does not modify the saved run.
include(joinpath(@__DIR__, "_rts_setup.jl"))

# ## Main: screen a reopened UC decision result
#
# Create a sample run so you don't need an existing result to follow along.
# `tutorial_saved_run` solves the sample UC, writes its producer receipt,
# and returns the reopened decision result. Julia cleans up the temporary
# directory when the script process or notebook kernel exits.
sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
run_directory = mktempdir()
uc = tutorial_saved_run(sys, run_directory; horizon = Hour(24))

# Pass the original system and the reopened result to `screen_flowgates`.
# This call reads the saved branch flows without solving UC again.
screen = screen_flowgates(sys, uc)
provenance = get_provenance(screen)
coverage = get_coverage(screen)
timestamps = get_screened_timestamps(coverage)
println("Result source: ", provenance.source)
println("Verified producer receipt: ", provenance.verified_origin)
println("Screened hours: ", get_screened_hours(coverage))
println("Screened period: ", first(timestamps), " through ", last(timestamps))
println("Selected flowgate pairs: ", get_selected_pair_count(coverage))

# ## Check the result
#
# Read these values from the `ScreeningResult`'s provenance and coverage:
#
# ```text
# Result source: psi_results
# Verified producer receipt: true
# Screened hours: 24
# ```
#
# ## Use your own saved run
#
# Set `system_path` to the producer's system JSON and `execution_path` to
# the matching execution directory containing `data_store` and the receipt.
# Use the decision name from that run in place of `"UC"` if it differs.
#
# ```julia
# sys = PSY.System(system_path)
# results = PSI.SimulationResults(execution_path)
# uc = PSI.get_decision_problem_results(results, "UC")
# screen = screen_flowgates(sys, uc)
# ```
#
# An independently rebuilt lookalike may have different component identities.
# If the producer receipt is missing or stale, a raw HDF5 result alone cannot
# establish provenance.
