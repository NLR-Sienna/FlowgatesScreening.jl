using Documenter
import DataStructures: OrderedDict
using FlowgatesScreening
using DocumenterInterLinks

links = InterLinks(
    "PowerSystems" => "https://sienna-platform.github.io/PowerSystems.jl/stable/",
    "PowerNetworkMatrices" => "https://sienna-platform.github.io/PowerNetworkMatrices.jl/stable/",
    "PowerFlows" => "https://sienna-platform.github.io/PowerFlows.jl/stable/",
    "PowerSimulations" => "https://sienna-platform.github.io/PowerSimulations.jl/stable/",
)

include(joinpath(@__DIR__, "make_tutorials.jl"))
include(joinpath(@__DIR__, "render_diagrams.jl"))
render_diagrams()
make_tutorials()

pages = OrderedDict(
    "Welcome Page" => "index.md",
    "Getting started" => "getting_started.md",
    "Tutorials" => [
        "Screen RTS-GMLC" => "tutorials/generated_screen_rts_gmlc.md",
        "Use saved UC results" => "tutorials/generated_screen_saved_uc_results.md",
        "Configure UC" => "tutorials/generated_configure_uc_template.md",
        "Configure screening" => "tutorials/generated_configure_screening.md",
        "Screen by area and load zone" => "tutorials/generated_screen_by_geography.md",
        "Inspect results" => "tutorials/generated_inspect_screening_results.md",
        "Export a Sienna system for SCUC" => "tutorials/generated_export_flowgate_system.md",
    ],
    "How to..." => ["Run and troubleshoot screening" => "how_to_guides/workflow.md"],
    "Explanation" => [
        "LODF screening" => "explanation/lodf.md",
        "Validation evidence" => "explanation/validation.md",
    ],
    "Reference" => Any[
        "Glossary" => "reference/glossary.md",
        "Public API" => "reference/public.md",
        "Developers" => [
            "Developer Guidelines" => "reference/developer_guidelines.md",
            "Internals" => "reference/internal.md"],
        "Roadmap" => "reference/roadmap.md",
    ],
)

makedocs(;
    modules = [FlowgatesScreening],
    checkdocs = :exports,
    format = Documenter.HTML(;
        prettyurls = haskey(ENV, "GITHUB_ACTIONS"),
        size_threshold = nothing),
    sitename = "FlowgatesScreening.jl",
    authors = "NLR Sienna contributors",
    pages = Any[p for p in pages],
    draft = false,
    plugins = [links],
)
