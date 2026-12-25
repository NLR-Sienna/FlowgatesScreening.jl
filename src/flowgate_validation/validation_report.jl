"""
    ValidatedSelection

Bind a selected pair table to the validated source system and passing evidence.

Obtain this handle through [`validated_selection`](@ref), not by constructing it
directly or reading a CSV. Pass it to [`annotate_flowgates`](@ref) or
[`export_flowgates`](@ref).

# Fields

 * `pairs::DataFrame`: Validated selected pairs; [`get_selected_pairs(::ValidatedSelection)`](@ref) returns a copy.
 * `system_digest::String`, `screen_digest::String`, `checks_digest::String`: Internal bindings to the source system, screen, and validation checks.
 * `geography::_RoleGeographicEvidence`: Internal evidence for the geographic scope.
 * `seal::String`: Internal integrity check for the selection.
"""
struct ValidatedSelection
    pairs::DataFrame
    system_digest::String
    screen_digest::String
    checks_digest::String
    geography::_RoleGeographicEvidence
    seal::String

    function ValidatedSelection(pairs::DataFrame, ::Val{:checked};
        system_digest::String, screen_digest::String, checks_digest::String,
        geography::_RoleGeographicEvidence)
        evidence = deepcopy(geography)
        seal =
            _selection_seal(pairs, (system_digest, screen_digest, checks_digest, evidence))
        return new(copy(pairs), system_digest, screen_digest, checks_digest, evidence, seal)
    end
end

"""
    ValidationReport

Describe the outcome of sampled DC checks and all selected-pair MODF checks.

Obtain this report from [`validate_flowgates`](@ref). Only `:passed` allows
extraction of a validated selection. A passing report does not establish
exhaustive N-1 or AC security.

# Fields

 * `status::Symbol`: Overall validation status; [`get_status`](@ref).
 * `dc_checks::DataFrame`: Sampled comparisons against independent DC power flows; [`get_dc_checks`](@ref).
 * `modf_checks::DataFrame`: Native MODF coefficient comparisons for selected pairs; [`get_modf_checks`](@ref).
 * `selection::Union{Nothing, ValidatedSelection}`: Internally stored selection for a passing report; use [`validated_selection`](@ref) to verify and obtain it.
 * `screen_digest::String`: Internal binding to the screening result.
"""
struct ValidationReport
    screen_digest::String
    status::Symbol
    dc_checks::DataFrame
    modf_checks::DataFrame
    selection::Union{Nothing, ValidatedSelection}
end

"""
    get_status(report::ValidationReport) -> Symbol

Return `:passed` when all required checks pass, `:empty_selection` when no
pairs were selected, `:incomplete` when required evidence is unavailable, or
`:failed` when a required check fails, for example because a DC solve fails
or a coefficient comparison exceeds tolerance.
"""
get_status(report::ValidationReport) = report.status

"""
    get_dc_checks(report::ValidationReport) -> DataFrame

Return a copy of the sampled DC check table. Rows identify the check stratum
and outcome and, when available, the pair and timestamp, signed flows and
errors in MW, and predicted and solved violation flags. Unavailable values
are `missing`; inspect `status` and `reason` before interpreting the numbers.
"""
get_dc_checks(report::ValidationReport) = copy(report.dc_checks)

"""
    get_modf_checks(report::ValidationReport) -> DataFrame

Return a copy of the MODF check table, with one row per selected pair. The
maximum absolute coefficient error is dimensionless and can be `missing`
when the comparison could not be made. Inspect `passed` and `reason` for
the outcome.
"""
get_modf_checks(report::ValidationReport) = copy(report.modf_checks)

"""
    get_selected_pairs(selection::ValidatedSelection) -> DataFrame

Return an independent copy of the validated pair table.
"""
get_selected_pairs(selection::ValidatedSelection) = copy(selection.pairs)

function _selection_seal(pairs::DataFrame, digests::Tuple)
    return _digest() do io
        _digest_record!(io, digests)
        _write_table!(io, pairs)
    end
end

function _checks_digest(dc::DataFrame, modf::DataFrame)
    return _digest() do io
        _write_table!(io, dc)
        _write_table!(io, modf)
    end
end

function _write_table!(io::IO, table::DataFrame)
    _digest_record!(io, propertynames(table))
    for row in eachrow(table)
        _digest_record!(io, NamedTuple(row))
    end
    return
end

function _check_seal(selection::ValidatedSelection)
    digests = (selection.system_digest, selection.screen_digest, selection.checks_digest,
        selection.geography)
    _selection_seal(selection.pairs, digests) == selection.seal ||
        throw(ArgumentError("validated selection was modified; rescreen and validate"))
    return
end

"""
    validated_selection(report::ValidationReport) -> ValidatedSelection

Return the sealed selection only when the evidence is intact and the report
passed. Throw `ArgumentError` for any other status or altered evidence.
"""
function validated_selection(report::ValidationReport)
    report.status == :passed && !isnothing(report.selection) ||
        throw(ArgumentError("validation status $(report.status) does not authorize export"))
    selection = report.selection
    report.screen_digest == selection.screen_digest &&
        _checks_digest(report.dc_checks, report.modf_checks) == selection.checks_digest ||
        throw(ArgumentError("validation evidence was modified; rescreen and validate"))
    _check_seal(selection)
    return selection
end
