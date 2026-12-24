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

The package docs links become available after the first GitHub Pages deployment
from `main` (`dev`) and the first tagged release deployment (`stable`).

> **Experimental software.** FlowgatesScreening.jl is an experimental NLR
> package built for internal use. Its API, methods and result formats may
> change. Review the assumptions, exclusions and validation results before
> using the output in a study.

FlowgatesScreening.jl is being developed to identify pairs of transmission
circuits where losing one could overload the other. See [issue #1](https://github.com/NLR-Sienna/FlowgatesScreening.jl/issues/1)
for the v0.1 scope and acceptance criteria. The package does not establish
full N-1 or AC security or execute downstream SCUC.

Start with the [RTS-GMLC tutorial](docs/src/tutorials/screen_rts_gmlc.jl) for
a caller-configured UC, or the [saved UC tutorial](docs/src/tutorials/screen_saved_uc_results.jl)
if you already have results and a producer receipt. Run `julia --project -e
'using Pkg; Pkg.test()'` for the solver-independent suite.

FlowgatesScreening.jl is released under the [BSD license](LICENSE).
