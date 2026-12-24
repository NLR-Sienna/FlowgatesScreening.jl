function render_diagrams()
    cli = joinpath(@__DIR__, "node_modules", "@mermaid-js", "mermaid-cli", "src", "cli.js")
    isfile(cli) || error(
        "Install the pinned Mermaid CLI with: npm install --prefix docs --no-save --no-package-lock @mermaid-js/mermaid-cli@11.4.2",
    )
    source = joinpath(@__DIR__, "diagrams")
    assets = joinpath(@__DIR__, "src", "assets")
    mkpath(assets)
    for file in readdir(source)
        endswith(file, ".mmd") || continue
        input = joinpath(source, file)
        output = joinpath(assets, "generated_$(splitext(file)[1]).svg")
        run(`node $cli --input $input --output $output --backgroundColor white`)
        isfile(output) &&
            occursin(r"<svg\b[^>]*background-color:\s*white;", read(output, String)) ||
            error("Mermaid did not render $file on an opaque background")
    end
end
