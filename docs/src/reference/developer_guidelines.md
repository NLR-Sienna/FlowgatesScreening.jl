# Developer Guidelines

To contribute to FlowgatesScreening.jl, see these sections of
[`InfrastructureSystems.jl`](https://github.com/Sienna-Platform/InfrastructureSystems.jl)
documentation in detail:

 1. [Style Guide](https://sienna-platform.github.io/InfrastructureSystems.jl/stable/style/)
 2. [Documentation Best Practices](https://sienna-platform.github.io/InfrastructureSystems.jl/stable/docs_best_practices/explanation/)
 3. [Contributing Guidelines](https://github.com/NLR-Sienna/FlowgatesScreening.jl/blob/main/CONTRIBUTING.md)

Pull requests are always welcome to fix bugs or add additional modeling capabilities.

Run core tests with `julia --project -e 'using Pkg; Pkg.test()'`. The core
runner loads `test/unit/` for contracts and failures and `test/numerical/`
for analytical comparisons. Neither group needs PSI, PSB, or an optimizer.

The RTS integration environment is separate from the core package; initialize it
with `julia --project=test/integration -e 'using Pkg; Pkg.develop(path=pwd()); Pkg.instantiate()'`.
Run `julia --project=test/integration test/integration/runtests.jl` for the
short baseline, screening, validation, native export, and physical regression
checks. Add `--full` to check two input paths on the same rolling dispatch
and solve a downstream native SCUC model. The RTS runner loads
`test/regression/`; core tests never load it. Archive comparisons remain a
test-only benchmark, not an archive replay or integrity test suite.

The Ubuntu RTS job on pushes to `main` publishes an
`rts-extension-coverage` artifact with line coverage for `PowerSimulationsExt`.
When `CODECOV_TOKEN` is configured, it also uploads the same report to Codecov
under the `rts-extension` flag, separate from `unittests`. Pull request runs
and scheduled benchmarks do not generate extension coverage.

The documentation build needs Node.js and the pinned Mermaid CLI. It does
not require Mermaid in the core package's Julia environment.

```sh
npm install --prefix docs --no-save --no-package-lock @mermaid-js/mermaid-cli@11.4.2
julia --project=docs -e 'using Pkg; Pkg.develop(path=pwd()); Pkg.instantiate()'
julia --project=docs docs/test_tutorials.jl
julia --project=docs docs/make.jl
```

The tutorial runner shares one verified 24-hour UC execution across the three
saved-results examples. Running any of those examples on its own creates a
temporary execution instead. The export tutorial keeps a 48-hour lookahead
and screens only the 24-hour implemented interval.

GitHub Actions runs the tutorials and builds the documentation on Ubuntu
before Documenter updates the versioned site on `gh-pages`. Package tests
still run separately on Linux, Windows, and macOS. The Pages
source is **GitHub Actions**, not **Deploy from a branch**: a separate job
publishes the complete `gh-pages` tree on a `main` or version-tag run. To
republish `/dev/`, run **Documentation** manually from `main`. Pull request
previews and their cleanup update `gh-pages`, but those changes reach the
public site only on the next Pages publish.
