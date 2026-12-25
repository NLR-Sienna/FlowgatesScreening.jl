# Getting started

Use Julia 1.10 or later. In a checkout of this repository, activate the
documentation environment and develop the package from that checkout:

```sh
julia --project=docs -e 'using Pkg; Pkg.develop(path=pwd()); Pkg.instantiate()'
julia --project=docs docs/src/tutorials/screen_rts_gmlc.jl
```

Check that the run reports a 48-hour lookahead, 24 hours screened, and
`Validation status: passed`. The validation applies to the selected pairs;
it does not establish full N-1 or AC security.

The tutorials use public RTS-GMLC data, PowerSimulations and HiGHS. Importing
the core package alone does not load a UC optimizer. PSI 0.38.5 needs
OrderedCollections 1.x to build the UC model. The docs and test
environments constrain that dependency; use the same constraint when
building a PSI 0.38.5 model in your own environment. See the [RTS-GMLC
tutorial](tutorials/generated_screen_rts_gmlc.md) for the complete example.
The [saved UC tutorial](tutorials/generated_screen_saved_uc_results.md)
shows how to prepare a receipt while the producing model is available.
Use [the geographical screening tutorial](tutorials/generated_screen_by_geography.md)
to limit outages or monitors to a study region while keeping the full network.
Each tutorial also has standalone Julia and notebook downloads with its
setup included.
