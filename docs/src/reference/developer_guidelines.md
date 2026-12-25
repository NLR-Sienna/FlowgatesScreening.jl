# Developer Guidelines

To contribute to FlowgatesScreening.jl, see these sections of
[`InfrastructureSystems.jl`](https://github.com/Sienna-Platform/InfrastructureSystems.jl)
documentation in detail:

 1. [Style Guide](https://sienna-platform.github.io/InfrastructureSystems.jl/stable/style/)
 2. [Documentation Best Practices](https://sienna-platform.github.io/InfrastructureSystems.jl/stable/docs_best_practices/explanation/)
 3. [Contributing Guidelines](https://github.com/NLR-Sienna/FlowgatesScreening.jl/blob/main/CONTRIBUTING.md)

Pull requests are always welcome to fix bugs or add additional modeling capabilities.

## Tests

Both suites use the dependencies in `test/Project.toml`. From the repository
root, run core tests with `julia --project -e 'using Pkg; Pkg.test()'`.
This installs the shared test dependencies but runs only the unit and
analytical numerical tests, without loading PowerSimulations or running an
optimizer.

To run the short RTS baseline, screening, validation, export, and regression
checks, activate the test project directly. Use the same Julia version for
environment setup and the test run:

```sh
julia --project=test -e 'using Pkg; Pkg.develop(path="."); Pkg.instantiate()'
julia --project=test test/integration/runtests.jl
```

Add `--full` after the script path to compare two input paths on the same
rolling dispatch and solve a downstream security-constrained unit commitment
(SCUC) model. Archive comparisons remain a test-only benchmark, not an archive
replay or integrity test suite.

For interactive development, start `julia --project=test` and load
`using Revise` before `using FlowgatesScreening`. Revise picks up most method
edits in the running REPL; changes to struct layouts may still require a restart.

The Ubuntu RTS job on pushes to `main` publishes an
`rts-extension-coverage` artifact with line coverage for `PowerSimulationsExt`.
When `CODECOV_TOKEN` is configured, it also uploads the same report to Codecov
under the `rts-extension` flag, separate from `unittests`. Pull request runs
and scheduled benchmarks do not generate extension coverage.

## Documentation

The documentation build needs Node.js and the pinned Mermaid CLI. It does
not require Mermaid in the core package's Julia environment.

```sh
npm install --prefix docs --no-save --no-package-lock @mermaid-js/mermaid-cli@11.4.2
julia --project=docs -e 'using Pkg; Pkg.develop(path=pwd()); Pkg.instantiate()'
julia --project=docs docs/test_tutorials.jl
julia --project=docs docs/make.jl
```

On pull requests and pushes, GitHub Actions builds the site in parallel with
three tutorial jobs: independent tutorials (including the saved-results
producer), tutorials sharing a verified 24-hour UC run, and the native export
and SCUC tutorial. Each shared tutorial receives a fresh system copy and
reopens the saved execution read-only. Deployment waits for the build and
all tutorial jobs to pass. Scheduled and manual runs use one `--standalone`
tutorial job alongside the build.

Locally, or with `--standalone` in CI, the runner tests each
generated Julia download in a clean process and executes each generated
notebook's code cells in order in a fresh module. Both downloads inline the
canonical setup. The export tutorial screens one 24-hour implemented interval
from a saved baseline with a 24-hour lookahead.

To measure RTS geographical resolution and screening on one unchanged dispatch,
add `--benchmark-geography` to the RTS integration command. It reports warm
timings and allocated bytes separately from the solve and network setup.
The separate PSB `PSITestSystems` case `c_sys5` has neither bus areas nor
load zones and is used to verify the unknown-topology preflight.

GitHub Actions runs the tutorials and builds the documentation on Ubuntu
before Documenter updates the versioned site on `gh-pages`. Package tests
still run separately on Linux, Windows, and macOS. The Pages
source is **GitHub Actions**, not **Deploy from a branch**: a separate job
publishes the complete `gh-pages` tree on a `main` or version-tag run. To
republish `/dev/`, run **Documentation** manually from `main`. Pull request
previews and their cleanup update `gh-pages`, but those changes reach the
public site only on the next Pages publish.
