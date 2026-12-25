function _print_display_row(io::IO, label::AbstractString, value)
    return println(io, "  ", rpad(label, 28), " ", value)
end

function _print_scope_names(io::IO, label::AbstractString, names::Vector{String})
    isempty(names) && return
    value = length(names) <= 3 ? join(repr.(names), ", ") : "$(length(names)) names"
    return _print_display_row(io, label, value)
end

function Base.show(io::IO, ::MIME"text/plain", method::LODFScreening)
    println(io, "LODFScreening")
    return _print_display_row(io, "Denominator tolerance",
        "$(get_denominator_tolerance(method)) (dimensionless)")
end

function Base.show(io::IO, ::MIME"text/plain", filter::CircuitFilter)
    println(io, "CircuitFilter")
    selector = get_selector(filter)
    _print_display_row(
        io,
        "Selector",
        isnothing(selector) ? "none" : repr(IS.get_name(selector)),
    )
    types = isempty(filter.types) ? "none" : join(nameof.(filter.types), ", ")
    _print_display_row(io, "Circuit types", types)
    _print_display_row(io, "Voltage floor", "$(get_min_kv(filter)) kV")
    allowlist =
        isempty(filter.allow) ? "unrestricted" : "$(length(filter.allow)) circuit IDs"
    _print_display_row(io, "Allowlist", allowlist)
    _print_scope_names(io, "Areas", filter.areas)
    return _print_scope_names(io, "Load zones", filter.load_zones)
end

function Base.show(io::IO, ::MIME"text/plain", tolerances::Tolerances)
    println(io, "Tolerances")
    _print_display_row(io, "Flow tolerance", "$(get_mw_tolerance(tolerances)) MW")
    return _print_display_row(io, "Coefficient tolerance",
        "$(get_coefficient_tolerance(tolerances)) (dimensionless)")
end

function _print_role_settings(io::IO, role::AbstractString; filter::ResolvedFilter)
    isnothing(filter.selector_name) ||
        _print_display_row(io, "$role selector", repr(filter.selector_name))
    types = isempty(filter.types) ? "none" : join(filter.types, ", ")
    _print_display_row(io, "$role circuit types", types)
    isempty(filter.allow) ||
        _print_display_row(io, "$role allowlist", "$(length(filter.allow)) circuit IDs")
    if !isnothing(filter.geography)
        criteria = filter.geography.evidence.criteria
        _print_scope_names(io, "$role areas", criteria.areas)
        _print_scope_names(io, "$role load zones", criteria.load_zones)
    end
    return
end

function _print_screening_settings(io::IO, settings::ScreeningSettings)
    println(io, "\nSettings")
    _print_display_row(io, "Method", nameof(typeof(settings.method)))
    _print_display_row(io, "LODF denominator tolerance",
        get_denominator_tolerance(settings.method))
    _print_display_row(io, "Caution threshold",
        "$(100 * settings.caution_fraction)% of emergency rating (strictly above)")
    _print_display_row(io, "Global voltage floor", "$(settings.min_kv) kV")
    outage_floor = max(settings.min_kv, settings.outages.min_kv)
    monitor_floor = max(settings.min_kv, settings.monitors.min_kv)
    _print_display_row(io, "Effective role floors",
        "outage: $outage_floor kV; monitor: $monitor_floor kV")
    _print_role_settings(io, "Outage"; filter = settings.outages)
    _print_role_settings(io, "Monitor"; filter = settings.monitors)
    windows = length(settings.screening_windows)
    window_summary = windows == 0 ? "all realized hours" : string(windows)
    _print_display_row(io, "Screening windows", window_summary)
    rating_policy = if settings.missing_emergency_rating == :normal
        "use nameplate rating"
    else
        "exclude monitor"
    end
    _print_display_row(io, "Missing emergency rating", rating_policy)
    mw = get_mw_tolerance(settings.tolerances)
    coefficient = get_coefficient_tolerance(settings.tolerances)
    _print_display_row(io, "Diagnostic tolerances", "$mw MW; $coefficient coefficient")
    retention = settings.store_all_pairs ? "all evaluated pairs" : "selected pairs only"
    return _print_display_row(io, "Score retention", retention)
end

function _print_screening_exclusions(io::IO, exclusions::DataFrame)
    println(io, "\nExclusions by reason")
    if isempty(exclusions)
        return print(io, "  None")
    end
    counts = Dict{Tuple{Symbol, Symbol}, Int}()
    for (role, reason) in zip(exclusions.role, exclusions.reason)
        key = (role, reason)
        counts[key] = get(counts, key, 0) + 1
    end
    groups =
        sort!(collect(keys(counts)); by = ((role, reason),) -> (role != :outage, reason))
    print(io, "  ", rpad("Role", 10), rpad("Reason", 32), " Count")
    for (role, reason) in groups
        print(io, "\n  ", rpad(string(role), 10), rpad(string(reason), 32), " ",
            counts[(role, reason)])
    end
    return
end

function _print_coverage_counts(io::IO, coverage::Coverage)
    _print_display_row(io, "Hours screened",
        "$(get_screened_hours(coverage)) / $(get_realized_hours(coverage)) realized")
    _print_display_row(io, "Pairs selected",
        "$(get_selected_pair_count(coverage)) / $(get_evaluated_pair_count(coverage)) evaluated",
    )
    return _print_display_row(io, "Circuits excluded",
        "outage: $(get_excluded_outage_count(coverage)); monitor: $(get_excluded_monitor_count(coverage))",
    )
end

function Base.show(io::IO, ::MIME"text/plain", coverage::Coverage)
    println(io, "Coverage")
    _print_coverage_counts(io, coverage)
    timestamps = coverage.screened_timestamps
    bounds = if isempty(timestamps)
        "none"
    elseif length(timestamps) == 1
        string(only(timestamps))
    else
        "$(first(timestamps)) to $(last(timestamps))"
    end
    return _print_display_row(io, "Screened timestamps", bounds)
end

function Base.show(io::IO, ::MIME"text/plain", result::ScreeningResult)
    println(io, "ScreeningResult")
    _print_screening_settings(io, result.settings)
    println(io, "\nCoverage")
    source = result.input.source
    _print_display_row(io, "Source",
        source == :uc ? "new UC run" : source == :psi_results ? "saved UC results" : source,
    )
    _print_coverage_counts(io, result.coverage)
    return _print_screening_exclusions(io, result.exclusions)
end

function Base.show(io::IO, ::MIME"text/plain", report::ValidationReport)
    println(io, "ValidationReport")
    _print_display_row(io, "Status", repr(get_status(report)))
    dc_status = report.dc_checks.status
    modf_passed = report.modf_checks.passed
    _print_display_row(
        io,
        "Sampled DC checks",
        "$(count(==(:passed), dc_status)) / $(length(dc_status)) passed",
    )
    return _print_display_row(io, "Selected-pair MODF checks",
        "$(count(identity, modf_passed)) / $(length(modf_passed)) passed")
end

function Base.show(io::IO, ::MIME"text/plain", selection::ValidatedSelection)
    println(io, "ValidatedSelection")
    return _print_display_row(io, "Validated pairs", size(selection.pairs, 1))
end

function Base.show(io::IO, ::MIME"text/plain", bundle::FlowgateBundle)
    println(io, "FlowgateBundle")
    _print_display_row(io, "System JSON", get_system_path(bundle))
    return _print_display_row(io, "Manifest rows", size(bundle.manifest, 1))
end
