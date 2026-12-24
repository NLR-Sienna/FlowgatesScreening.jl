# FlowgatesScreening.jl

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
