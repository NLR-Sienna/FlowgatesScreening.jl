# execute = false #src
# # Screen a saved UC simulation
#
# How do I screen a saved unit commitment without solving it again? Create
# and reopen one verified 24-hour RTS-GMLC run, then check the result's
# provenance. The experimental DC screen consumes realized branch flows,
# not raw forecasts, and does not modify the saved run.
include(joinpath(@__DIR__, "_rts_setup.jl"))

# The setup builds and solves the producer model, writes a receipt before
# releasing the model, and reopens its disk-backed `UC` decision result.
# The receipt binds the results to the electrical layout of `sys`.
_with_tutorial_saved_run() do sys::PSY.System, uc::PSI.SimulationProblemResults, _::String
    screen = screen_flowgates(sys, uc)
    provenance = get_provenance(screen)
    coverage = get_coverage(screen)
    timestamps = get_screened_timestamps(coverage)
    println("Result source: ", provenance.source)
    println("Verified producer receipt: ", provenance.verified_origin)
    println("Screened hours: ", get_screened_hours(coverage))
    println("Screened period: ", first(timestamps), " through ", last(timestamps))
    println("Selected flowgate pairs: ", get_selected_pair_count(coverage))
end

# For an existing run, keep the producer receipt beside its corresponding
# execution, reopen it with `PSI.SimulationResults`, and use
# `PSI.get_decision_problem_results(results, "UC")` (substitute the actual
# decision name). Supply the matching system; an independently rebuilt
# lookalike may have different component identities. If the producer receipt
# is missing or stale, a raw HDF5 result alone cannot establish provenance.
