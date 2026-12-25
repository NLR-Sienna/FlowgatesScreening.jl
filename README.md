# FlowgatesScreening.jl

| **Documentation** | **Build Status** |
|:---:|:---:|
| [![][docs-sienna-img]][docs-sienna-url] [![][docs-stable-img]][docs-stable-url] [![][docs-dev-img]][docs-dev-url] | [![Main - core CI][ci-img]][ci-url] [![Core test coverage][coverage-img]][coverage-url] |

[docs-sienna-img]: https://img.shields.io/badge/Central_Sienna_docs-blue.svg
[docs-sienna-url]: https://sienna-platform.github.io/Sienna/SiennaDocs/docs/build/index/
[docs-stable-img]: https://img.shields.io/badge/docs-stable-blue.svg
[docs-stable-url]: https://nlr-sienna.github.io/FlowgatesScreening.jl/stable/
[docs-dev-img]: https://img.shields.io/badge/docs-dev-blue.svg
[docs-dev-url]: https://nlr-sienna.github.io/FlowgatesScreening.jl/dev/
[ci-img]: https://github.com/NLR-Sienna/FlowgatesScreening.jl/actions/workflows/main-tests.yml/badge.svg?branch=main
[ci-url]: https://github.com/NLR-Sienna/FlowgatesScreening.jl/actions/workflows/main-tests.yml
[coverage-img]: https://codecov.io/gh/NLR-Sienna/FlowgatesScreening.jl/branch/main/graph/badge.svg
[coverage-url]: https://app.codecov.io/gh/NLR-Sienna/FlowgatesScreening.jl

> **Experimental software.** FlowgatesScreening.jl is an experimental NLR
> package built for internal use. Its API, methods and result formats may
> change. Review the assumptions, exclusions and validation results before
> using the output in a study.

`FlowgatesScreening.jl` is a Julia package for screening transmission
contingencies in power system operations studies. It identifies pairs of
circuits where the loss of one could overload the other. The objectives of
the package are to:

- Rank outage–monitor pairs using line outage distribution factors (LODFs)
  and hourly flows from a base dispatch.
- Validate selected pairs against independent DC power flow solves and
  network sensitivity checks.
- Export validated pairs as native PowerSystems outage attributes for use in
  downstream security-constrained unit commitment (SCUC) studies.

The package screens active-power loading under single-circuit outages. It
does not establish full N-1 or AC security or run downstream SCUC.

## Installation

Use Julia 1.10 or later. To install the package from a local checkout, run
the following in the Julia REPL from the repository root:

```julia
import Pkg
Pkg.develop(path=pwd())
```

## Usage

Start with the [Getting started guide](https://nlr-sienna.github.io/FlowgatesScreening.jl/dev/getting_started/)
to set up the tutorial environment and run your first screen.

`FlowgatesScreening.jl` uses [PowerSystems.jl](https://github.com/Sienna-Platform/PowerSystems.jl)
for network data and loads its [PowerSimulations.jl](https://github.com/Sienna-Platform/PowerSimulations.jl)
extension when both packages are loaded. The extension supports two
workflows, with scripts you can run from a checkout:

- **Run a base-case unit commitment (UC).** The [RTS-GMLC script](docs/src/tutorials/screen_rts_gmlc.jl)
  shows how to supply a PowerSimulations problem template and optimizer.
- **Screen saved UC results.** The [saved UC script](docs/src/tutorials/screen_saved_uc_results.jl)
  shows how to use finalized results and a producer receipt without rerunning UC.

See the [LODF explanation](https://nlr-sienna.github.io/FlowgatesScreening.jl/dev/explanation/lodf/) for the method and a
worked three-bus example.

## Development

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidelines and
[issue #1](https://github.com/NLR-Sienna/FlowgatesScreening.jl/issues/1) for
the v0.1 scope. Run the core tests, which do not run a solver, from the
repository root:

```sh
julia --project -e 'using Pkg; Pkg.test()'
```

For RTS integration tests, see the [test commands](docs/src/reference/developer_guidelines.md#tests).

## License

`FlowgatesScreening.jl` is released under the [BSD license](LICENSE).
