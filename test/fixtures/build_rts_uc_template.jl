# Reuse the explicit device, service and optimizer policies exercised by the tutorials.
include(joinpath(@__DIR__, "..", "..", "docs", "src", "tutorials", "_rts_setup.jl"))

build_rts_uc_template() = tutorial_template()
