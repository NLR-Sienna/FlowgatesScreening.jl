# execute = false #src
# # Inspect retention, coverage and diagnostics
#
# How do I distinguish exclusions, below-threshold scores, and pairs I can
# export? Produce a local RTS-GMLC UC run, compare retention modes, and
# inspect validation status. The experimental DC screen only evaluates
# the outages and monitors admitted by its settings.
#md # See the [`ScreeningResult`](@ref), [`Coverage`](@ref), and [`ValidationReport`](@ref) reference for fields and getters.
include(joinpath(@__DIR__, "_rts_setup.jl"))

# ## Main: screen twice and compare the results
#
# Build the full `sys` and produce its matching saved `uc` decision result.
# Pass the same two arguments to both screening calls and change only
# `store_all_pairs`. Both calls return a `ScreeningResult`.
#
# Screen the same verified dispatch twice. Selected-only is the default;
# `store_all_pairs=true` retains a summary for each evaluated pair, not a
# per-hour contingency cube. Join either role UUID to `get_branches(screen).uuid`
# for physical terminals. `post_mw` is signed in the monitor's stored
# from-to direction; `loading` is absolute MW divided by the emergency limit.
sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
run_directory = mktempdir()
uc = tutorial_saved_run(sys, run_directory; horizon = Hour(24))
selected = screen_flowgates(sys, uc)
full = screen_flowgates(sys, uc; store_all_pairs = true)
coverage = get_coverage(full)
display(coverage)
table = get_selected_pairs(selected)
display(
    first(table[:, [:outage_uuid, :monitor_uuid, :critical_time, :post_mw, :loading]], 5),
)
display(first(get_exclusions(selected), 5))
scores = get_pair_scores(full)
println("Retained score rows: ", size(scores, 1))
println("Retaining all scores does not change the selection: ",
    isequal(table, get_selected_pairs(full)))
display(first(scores[.!scores.selected, [:outage, :monitor, :loading]], 3))

report = validate_flowgates(sys, selected)
display(report)
display(first(get_dc_checks(report), 5))
display(first(get_modf_checks(report), 5))

# ## Check the result
#
# The coverage and validation summaries from one RTS-GMLC run looked like this:
#
# ```text
# Coverage
#   Hours screened               24 / 24 realized
#   Pairs selected               342 / 6320 evaluated
#   Circuits excluded            outage: 41; monitor: 39
#   Screened timestamps          2020-01-01T00:00:00 to 2020-01-01T23:00:00
#
# ValidationReport
#   Status                       :passed
#   Sampled DC checks            8 / 8 passed
#   Selected-pair MODF checks    342 / 342 passed
# ```
#
# `Retained score rows` should equal the evaluated count in `Pairs selected`.
# `Retaining all scores does not change the selection: true` confirms that
# retention changes which rows you can inspect, not which pairs are selected.
# Each unselected score shown has loading at or below the caution fraction.
# The exclusion table instead lists circuits not evaluated in a role.
#
# The last two tables come from the `ValidationReport`: sampled DC checks
# and MODF coefficient checks. Look for `Status` equal to `:passed` before
# requesting a validated selection.
#
# A below-threshold pair was evaluated; an exclusion was not. An empty
# selection authorizes no export. Only a `:passed` report supplies a
# validated selection, and it does not establish AC security or full N-1
# coverage. Investigate `get_dc_checks` and `get_modf_checks` for failures.
