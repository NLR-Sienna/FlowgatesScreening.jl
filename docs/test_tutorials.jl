tutorials = joinpath(@__DIR__, "src", "tutorials")
project = Base.active_project()
for file in readdir(tutorials)
    endswith(file, ".jl") && !startswith(file, "_") || continue
    @info "Running tutorial" file
    run(`$(Base.julia_cmd()) --project=$(dirname(project)) --startup-file=no $(joinpath(tutorials, file))`)
end
