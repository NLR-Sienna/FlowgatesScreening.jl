tutorials = joinpath(@__DIR__, "src", "tutorials")
project = Base.active_project()
saved_tutorials = (
    "configure_screening.jl",
    "inspect_screening_results.jl",
    "screen_saved_uc_results.jl",
)
for file in readdir(tutorials)
    endswith(file, ".jl") && !startswith(file, "_") || continue
    file in saved_tutorials && continue
    @info "Running tutorial" file
    run(`$(Base.julia_cmd()) --project=$(dirname(project)) --startup-file=no $(joinpath(tutorials, file))`)
end

include(joinpath(tutorials, "_rts_setup.jl"))
@info "Preparing one saved UC run for the results tutorials"
_with_tutorial_saved_run() do sys, uc, directory
    shared_run = (sys, uc, directory)
    for file in saved_tutorials
        @info "Running tutorial with shared UC results" file
        scope = Module(gensym(:Tutorial))
        Core.eval(scope, :(const TUTORIAL_SHARED_RUN = $shared_run))
        Core.eval(scope, :(include(path) = Base.include($scope, path)))
        Base.include(scope, joinpath(tutorials, file))
    end
end
