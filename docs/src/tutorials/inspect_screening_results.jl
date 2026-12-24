# execute = false #src
# # Inspect retention, coverage and diagnostics
#
# Selected-only is the default. To inspect below-threshold pairs, keep all
# summaries on a second screen of the same dispatch; no new solver is needed.
include(joinpath(@__DIR__, "_rts_setup.jl"))

sys = tutorial_case()
mktempdir() do directory
    uc = tutorial_saved_run(sys, directory)
    selected = screen_flowgates(sys, uc)
    full = screen_flowgates(sys, uc; store_all_pairs = true)
    @assert isequal(get_selected_pairs(selected), get_selected_pairs(full))
    @assert size(get_pair_scores(full), 1) == get_evaluated_pair_count(get_coverage(full))
    @assert size(get_exclusions(selected), 1) ==
            get_excluded_outage_count(get_coverage(selected)) +
            get_excluded_monitor_count(get_coverage(selected))
    table = get_selected_pairs(selected)
    empty!(table)
    @assert !isempty(get_selected_pairs(selected))
    try
        get_pair_scores(selected)
        error("expected the ranking to require opt-in")
    catch err
        err isa ArgumentError || rethrow()
    end

    report = validate_flowgates(sys, selected)
    @assert get_status(report) == :passed
    @assert size(get_modf_checks(report), 1) ==
            get_selected_pair_count(get_coverage(selected))
    @assert :passed in get_dc_checks(report).status
    empty_scope = screen_flowgates(sys, uc; outages = CircuitFilter(; types = []))
    empty_report = validate_flowgates(sys, empty_scope)
    @assert get_status(empty_report) == :empty_selection
    try
        validated_selection(empty_report)
        error("expected empty selection to block export")
    catch err
        err isa ArgumentError || rethrow()
    end
end
