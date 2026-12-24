using Documenter

deploydocs(
    repo = "github.com/NLR-Sienna/FlowgatesScreening.jl",
    target = "build",
    root = @__DIR__,
    branch = "gh-pages",
    devbranch = "main",
    devurl = "dev",
    push_preview = true,
    versions = ["stable" => "v^", "v#.#"],
)
