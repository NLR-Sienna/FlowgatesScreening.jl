# execute = false #src
# # Screen a saved UC simulation
#
# The helper makes a temporary PSI run and writes a producer receipt from the
# built model. The receipt binds the network layout to that saved execution.
include(joinpath(@__DIR__, "_rts_setup.jl"))

sys = tutorial_case()
mktempdir() do directory
    uc = tutorial_saved_run(sys, directory)
    executions = readdir(directory)
    screen = screen_flowgates(sys, uc)
    @assert readdir(directory) == executions
    provenance = get_provenance(screen)
    @assert provenance.source == :psi_results
    @assert provenance.verified_origin
    @assert provenance.metadata["horizon_hours"] == "48"
    @assert occursin("HiGHS", provenance.metadata["optimizer_type"])
    @assert provenance.metadata["optimizer.threads"] == "1"
    initial_time = PSY.get_forecast_initial_timestamp(sys)
    @assert get_screened_timestamps(get_coverage(screen)) ==
            collect(initial_time:Hour(1):(initial_time + Hour(23)))
    @assert all(isfinite, get_selected_pairs(screen).post_mw)
end
