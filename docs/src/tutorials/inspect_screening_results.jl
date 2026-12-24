# execute = false #src
# # Inspect retention, coverage and diagnostics
#
# How do I distinguish exclusions, below-threshold scores, and pairs I can
# export? Produce a local RTS-GMLC UC run, compare retention modes, and
# inspect validation status. The experimental DC screen only evaluates
# the outages and monitors admitted by its settings.
include(joinpath(@__DIR__, "_rts_setup.jl"))

# Screen the same verified dispatch twice. Selected-only is the default;
# `store_all_pairs=true` retains a summary for each evaluated pair, not a
# per-hour contingency cube. Join either role UUID to `get_branches(screen).uuid`
# for physical terminals. `post_mw` is signed in the monitor's stored
# from-to direction; `loading` is absolute MW divided by the emergency limit.
_with_tutorial_saved_run() do sys::PSY.System, uc::PSI.SimulationProblemResults, _::String
    selected = screen_flowgates(sys, uc)
    full = screen_flowgates(sys, uc; store_all_pairs = true)
    coverage = get_coverage(full)
    println("Pairs evaluated: ", get_evaluated_pair_count(coverage))
    println("Pairs selected: ", get_selected_pair_count(coverage))
    println("Outage exclusions: ", get_excluded_outage_count(coverage))
    println("Monitor exclusions: ", get_excluded_monitor_count(coverage))
    table = get_selected_pairs(selected)
    display(
        first(
            table[:, [:outage_uuid, :monitor_uuid, :critical_time, :post_mw, :loading]],
            5,
        ),
    )
    display(first(get_exclusions(selected), 5))
    scores = get_pair_scores(full)
    println("Retaining all scores does not change the selection: ",
        isequal(table, get_selected_pairs(full)))
    display(first(scores[.!scores.selected, [:outage, :monitor, :loading]], 3))

    report = validate_flowgates(sys, selected)
    println("Validation status: ", get_status(report))
    display(first(get_dc_checks(report), 5))
    display(first(get_modf_checks(report), 5))
end

# A below-threshold pair was evaluated; an exclusion was not. An empty
# selection authorizes no export. Only a `:passed` report supplies a
# validated selection, and it does not establish AC security or full N-1
# coverage. Investigate `get_dc_checks` and `get_modf_checks` for failures.
