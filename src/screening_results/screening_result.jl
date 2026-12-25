"""
    Coverage

Summarize the operating hours, evaluated pairs, and exclusions of a screening run.

Obtain this value with [`get_coverage`](@ref) and read it through the getters below.

# Fields

 * `realized_hours::Int`: Realized operating hours before applying screening windows; [`get_realized_hours`](@ref).
 * `screened_hours::Int`: Unique realized hours inside the screening windows; [`get_screened_hours`](@ref).
 * `evaluated_pairs::Int`: Distinct ordered outage–monitor pairs evaluated, regardless of score retention; [`get_evaluated_pair_count`](@ref).
 * `selected_pairs::Int`: Evaluated pairs whose peak loading strictly exceeds the caution fraction; [`get_selected_pair_count`](@ref).
 * `excluded_outages::Int`: Circuits excluded from the outage role, not pairs; [`get_excluded_outage_count`](@ref).
 * `excluded_monitors::Int`: Circuits excluded from the monitor role, not pairs; [`get_excluded_monitor_count`](@ref).
 * `screened_timestamps::Vector{DateTime}`: Screened hours in the realized result calendar; [`get_screened_timestamps`](@ref) returns a copy.
"""
struct Coverage
    realized_hours::Int
    screened_hours::Int
    evaluated_pairs::Int
    selected_pairs::Int
    excluded_outages::Int
    excluded_monitors::Int
    screened_timestamps::Vector{DateTime}
end

const _PairScore = NamedTuple{
    (:outage, :monitor, :outage_uuid, :monitor_uuid, :normal_mw, :emergency_mw,
        :critical_time, :post_mw, :loading, :base_violations, :n1_violations, :selected,
    ),
    Tuple{String, String, String, String, Float64, Float64, DateTime, Float64,
        Float64, Int, Int, Bool},
}
const _Sample = NamedTuple{
    (:stratum, :outage, :monitor, :hour, :predicted_mw, :limit_mw),
    Tuple{Symbol, String, String, Int, Float64, Float64},
}

"""
    ScreeningResult

Hold the operating data and ranked evidence for a screening run.

Obtain a result from [`screen_flowgates`](@ref). Use the getters below instead
of accessing fields directly; modifying returned tables does not modify the run.

# Fields

 * `input::I`: Internal operating data. Read source and verification metadata with [`get_provenance`](@ref).
 * `settings::S`: Internal resolved settings. Read the public `NamedTuple` view with [`get_settings`](@ref).
 * `branches::DataFrame`: Physical circuit inventory, ratings, and role eligibility; [`get_branches`](@ref).
 * `scores::DataFrame`: Ranked pair summaries. Use [`get_selected_pairs(::ScreeningResult)`](@ref) for selected pairs or [`get_pair_scores`](@ref) for all evaluated pairs when retained.
 * `exclusions::DataFrame`: Circuits excluded by role and reason; [`get_exclusions`](@ref).
 * `coverage::Coverage`: Run counts and screened calendar; [`get_coverage`](@ref).
 * `samples::Vector{_Sample}`: Internal pair-hour samples used by [`validate_flowgates`](@ref).
 * `digest::String`: Internal evidence digest, available through [`get_provenance`](@ref).

`I` and `S` describe the internal storage types. The getters, not the field
layout or type parameters, are the supported interface.
"""
struct ScreeningResult{I <: AbstractScreeningInput, S <: ScreeningSettings}
    input::I
    settings::S
    branches::DataFrame
    scores::DataFrame
    exclusions::DataFrame
    coverage::Coverage
    samples::Vector{_Sample}
    digest::String
end

function _screen_digest(input::RealizedFlows, settings::ScreeningSettings;
    branches, scores, exclusions, coverage, samples)
    return _digest() do io
        layout = input.layout
        _digest_record!(
            io,
            (layout.system_digest, layout.hours, layout.buses,
                layout.arcs, layout.reference_buses, layout.base_mva,
                sort!(collect(layout.bus_map); by = first),
                sort!(collect(layout.direct_arcs); by = first),
                input.source, input.verified_origin,
                sort!(collect(input.run_metadata); by = first),
                _settings_view(settings), coverage, samples, size(input.mw)),
        )
        for value in input.mw
            write(io, hton(reinterpret(UInt64, value)))
        end
        for table in (branches, scores, exclusions)
            _digest_record!(io, propertynames(table))
            for row in eachrow(table)
                _digest_record!(io, NamedTuple(row))
            end
        end
    end
end

function _screen_digest(result::ScreeningResult)
    return _screen_digest(result.input, result.settings; result.branches, result.scores,
        result.exclusions, result.coverage, result.samples)
end
