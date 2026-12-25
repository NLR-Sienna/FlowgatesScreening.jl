# execute = false #src
# # Configure screening roles and tolerances
#
# How can I trip higher-voltage lines while monitoring a wider voltage
# range? Use the public RTS-GMLC dispatch below to compare the role filters
# and read back the effective settings. This experimental DC screen ranks
# candidate pairs; it does not certify their reliability.
#md # See the [`CircuitFilter`](@ref) and [`Tolerances`](@ref) reference for field types and getters.
include(joinpath(@__DIR__, "_rts_setup.jl"))

# ## Main: construct the role filters and screen
#
# The selector identifies `PSY.Line` components by type. The role floor
# must pass at both terminals. A replacement filter keeps the selector but
# changes only the voltage floor, without modifying the original.
outages = CircuitFilter(;
    selector = PSY.make_selector(PSY.Line),
    types = [PSY.Line],
    min_kv = 115,
)
monitors = CircuitFilter(outages; min_kv = 69)

# Keep the default LODF denominator guard. Adjust the validation tolerance
# in MW independently of the selection threshold (90% of the emergency
# rating by default). This does not alter the UC run or the voltage floors.
method = LODFScreening()
tolerances = Tolerances(Tolerances(); mw_tolerance = 0.002)

# `display` shows the configured values even when this code runs as a script.
display(outages)
display(monitors)
display(method)
display(tolerances)

# Create the full case and its matching saved UC result in a temporary
# directory that Julia cleans up at exit. Pass
# the filters and tolerances as keywords and read them back from the returned
# `ScreeningResult` with `get_settings`.
sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
run_directory = mktempdir()
uc = tutorial_saved_run(sys, run_directory; horizon = Hour(24))
screen = screen_flowgates(sys, uc; method, outages, monitors, tolerances)
display(screen)
effective = get_settings(screen)
println("Native outage selector matches: ", length(effective.outages.matched_uuids))
println("Native monitor selector matches: ", length(effective.monitors.matched_uuids))
println("Evaluated pairs: ", get_evaluated_pair_count(get_coverage(screen)))
display(first(get_exclusions(screen), 5))

# ## Check the result
#
# The configuration values display like this:
#
# ```text
# CircuitFilter
#   Selector                     "Line"
#   Circuit types                Line
#   Voltage floor                115.0 kV
#   Allowlist                    unrestricted
#
# CircuitFilter
#   Selector                     "Line"
#   Circuit types                Line
#   Voltage floor                69.0 kV
#   Allowlist                    unrestricted
#
# LODFScreening
#   Denominator tolerance        1.0e-6 (dimensionless)
#
# Tolerances
#   Flow tolerance               0.002 MW
#   Coefficient tolerance        1.0e-8 (dimensionless)
# ```
#
# Compare the two filter displays: the selector is unchanged, but the outage
# floor is 115 kV and the monitor floor is 69 kV. The result display includes
# the effective settings and the reasons circuits were not evaluated. Excerpt
# from one RTS-GMLC run:
#
# ```text
# ScreeningResult
#
# Settings
#   Method                       LODFScreening
#   [...]
#   Caution threshold            90.0% of emergency rating (strictly above)
#   [...]
#   Effective role floors        outage: 115.0 kV; monitor: 69.0 kV
#   [...]
#
# Exclusions by reason
#   Role      Reason                           Count
#   outage    islanding                        2
#   outage    parallel_circuit                 24
#   outage    unsupported_type                 15
#   monitor   parallel_circuit                 24
#   monitor   unsupported_type                 15
# ```
#
# Matching native UUIDs do not imply equal role eligibility: voltage,
# rating, and electrical checks still apply. Read `get_exclusions` if one
# role contributes no circuits; an excluded circuit was not evaluated.
