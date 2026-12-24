# FlowgatesScreening.jl

> **Experimental software.** FlowgatesScreening.jl is an experimental NLR
> package built for internal use. Its API, methods and result formats may
> change. Review the assumptions, exclusions and validation results before
> using the output in a study.

```@meta
CurrentModule = FlowgatesScreening
```

Screen pairs of transmission circuits for possible thermal overloads after
the loss of one circuit. Use a saved UC run with a producer receipt or supply
your own template and optimizer to run a baseline UC. Only a passing
validation report permits annotation and export to a native PowerSystems
bundle. This is not a full N-1 or AC-security determination.

![Saved or newly run UC leads to screening. Passing validation permits export.](assets/generated_welcome.svg)

*Figure: Choose an input and validate the selected pairs before export.*
