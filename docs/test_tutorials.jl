import PowerSystems as PSY
import PowerSimulations as PSI

const TUTORIAL_DIR = joinpath(@__DIR__, "src", "tutorials")
const EXPORT_TUTORIAL = "export_flowgate_system.jl"
const TUTORIAL_FILES = (
    "screen_rts_gmlc.jl",
    "screen_saved_uc_results.jl",
    "configure_uc_template.jl",
    "configure_screening.jl",
    "screen_by_geography.jl",
    "inspect_screening_results.jl",
    EXPORT_TUTORIAL,
)
const SHARED_TUTORIALS = (
    "configure_screening.jl", "screen_by_geography.jl", "inspect_screening_results.jl",
)

function run_tutorial(path::AbstractString; directory::AbstractString)
    @info "Running tutorial script" file = basename(path)
    project = dirname(Base.active_project())
    command = `$(Base.julia_cmd()) --project=$project --startup-file=no $path`
    run(Cmd(command; dir = directory))
end

function run_ci_tutorials(files::Tuple{Vararg{String}})
    mktempdir() do working::String
        for file in files
            run_tutorial(joinpath(TUTORIAL_DIR, file); directory = working)
        end
    end
end

function run_shared_ci_tutorials()
    return _with_tutorial_saved_run() do sys::PSY.System,
    uc::PSI.SimulationProblemResults, directory::String
        execution = PSI.get_execution_path(uc)
        for file in SHARED_TUTORIALS
            @info "Running tutorial against a read-only shared UC execution" file
            scope = Module(gensym(:Tutorial))
            source = joinpath(TUTORIAL_DIR, file)
            run_shared =
                (f::Function) -> f(deepcopy(sys),
                    PSI.get_decision_problem_results(
                        PSI.SimulationResults(execution),
                        "UC",
                    ),
                    directory)
            Core.eval(scope, :(const with_shared_run = $run_shared))
            Core.eval(scope, :(include(path::AbstractString) = Base.include($scope, path)))
            text = read(source, String)
            uses_compatible_run = "_with_tutorial_saved_run() do"
            occursin(uses_compatible_run, text) ||
                error("Confirm the UC study compatibility before sharing $file")
            Base.include_string(
                scope, replace(text, uses_compatible_run => "with_shared_run() do"), source,
            )
        end
    end
end

const ci = get(ENV, "GITHUB_ACTIONS", "") == "true"
length(ARGS) <= 1 || throw(ArgumentError("pass at most one tutorial group"))
const group = isempty(ARGS) ? (ci ? "--all" : "--standalone") : only(ARGS)
group in ("--all", "--standalone", "--independent", "--shared", "--export") ||
    throw(ArgumentError("unknown tutorial group: $group"))

if group != "--standalone"
    ci || throw(ArgumentError("tutorial group $group is only for GitHub Actions"))
    if group in ("--all", "--independent")
        files = filter(TUTORIAL_FILES) do file::String
            file != EXPORT_TUTORIAL && file ∉ SHARED_TUTORIALS
        end
        run_ci_tutorials(files)
    end
    if group in ("--all", "--shared")
        include(joinpath(TUTORIAL_DIR, "_rts_setup.jl"))
        run_shared_ci_tutorials()
    end
    if group in ("--all", "--export")
        run_ci_tutorials((EXPORT_TUTORIAL,))
    end
else
    include(joinpath(@__DIR__, "render_diagrams.jl"))
    include(joinpath(@__DIR__, "make_tutorials.jl"))
    render_diagrams()
    mktempdir() do working::String
        # Literate executes the generated notebook's code cells in order in a
        # fresh module per notebook. The downloaded scripts use clean processes.
        make_tutorials(;
            outputdir = working,
            execute_notebooks = true,
            files = TUTORIAL_FILES,
        )
        for file in TUTORIAL_FILES
            mktempdir() do clean::String
                standalone = joinpath(clean, "_run_$file")
                cp(joinpath(working, "_run_$file"), standalone)
                run_tutorial(standalone; directory = clean)
            end
        end
    end
end
