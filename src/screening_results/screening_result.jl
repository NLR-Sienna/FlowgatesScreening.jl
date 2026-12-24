"""
    Coverage

Report realized and screened hours, evaluated and selected pairs, and counts of
excluded circuits by role. Read the screened calendar with
[`get_screened_timestamps`](@ref). Excluded role counts are not pair counts.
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

Own the operating data and ranked evidence for a screening run. Use the
accessors to obtain copies; modifying returned tables does not modify the run.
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
