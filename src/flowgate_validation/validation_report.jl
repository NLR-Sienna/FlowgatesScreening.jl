"""
    ValidatedSelection

Bind a selected pair table to the validated source system and passing evidence.
Obtain this handle through [`validated_selection`](@ref), not from a CSV.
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
Only `:passed` authorizes annotation and export.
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

Return `:passed`, `:empty_selection`, `:incomplete`, or `:failed`.
"""
get_status(report::ValidationReport) = report.status

"""
    get_dc_checks(report::ValidationReport) -> DataFrame

Return copied sampled DC comparisons, with signed flows and errors in MW.
"""
get_dc_checks(report::ValidationReport) = copy(report.dc_checks)

"""
    get_modf_checks(report::ValidationReport) -> DataFrame

Return copied maximum absolute dimensionless coefficient errors by pair.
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
