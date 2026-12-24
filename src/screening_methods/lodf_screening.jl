const _strata = (:above_limit, :near_limit, :below_caution, :reverse_flow)

function _record_sample!(
    samples::Vector{_Sample}, counts::Vector{Int}; stratum::Int, outage::String,
    monitor::String, hour::Int, predicted::Float64, limit::Float64,
)
    counts[stratum] >= 2 && return
    counts[stratum] += 1
    push!(samples, _Sample((_strata[stratum], outage, monitor, hour, predicted, limit)))
    return
end

function _rank_pairs(input::RealizedFlows, circuits::Vector{Circuit};
    hours, network, settings, batch_size::Int = 32)
    batch_size > 0 || throw(DomainError(batch_size, "batch size must be positive"))
    scores = _PairScore[]
    samples = _Sample[]
    sample_counts = zeros(Int, length(_strata))
    outages = filter(c -> isnothing(c.outage_reason), circuits)
    monitors = filter(c -> isnothing(c.monitor_reason), circuits)
    bus_indices = Dict(bus => i for (i, bus) in enumerate(network.buses))
    endpoints = map(outages) do outage
        from, to = network.arcs[outage.arc_index::Int]
        (bus_indices[from], bus_indices[to])
    end
    factors = Matrix{Float64}(undef, length(monitors), min(batch_size, length(outages)))
    evaluated = selected_count = 0
    tolerance = settings.tolerances.mw_tolerance
    for (i, outage) in enumerate(outages)
        slot = mod1(i, batch_size)
        if slot == 1
            stop = min(i + batch_size - 1, length(outages))
            @debug "Computing outage coefficient batch" stage = :screening first_outage = i last_outage =
                stop
            for (j, monitor) in enumerate(monitors)
                row = network.ptdf[network.arcs[monitor.arc_index::Int], :]
                for k in i:stop
                    from, to = endpoints[k]
                    factors[j, k - i + 1] =
                        (row[from] - row[to]) /
                        (outages[k].denominator::Float64)
                end
            end
        end
        oi = outage.arc_index::Int
        for (j, monitor) in enumerate(monitors)
            mi = monitor.arc_index::Int
            oi == mi && continue
            lodf = factors[j, slot]
            normal = monitor.normal_mw::Float64
            limit = monitor.emergency_mw::Float64
            caution = settings.caution_fraction
            peak = -Inf
            peak_flow = 0.0
            critical_hour = first(hours)
            base_violations = n1_violations = 0
            @inbounds for h in hours
                base = input.mw[h, mi]
                post = monitor.orientation * (base + lodf * input.mw[h, oi])
                isfinite(post) ||
                    throw(
                        DomainError(
                            post,
                            "nonfinite prediction for $(outage.id) / $(monitor.id) at $(input.layout.hours[h])",
                        ),
                    )
                loading = abs(post) / limit
                base_violations += abs(base) > normal + tolerance
                n1_violations += abs(post) > limit + tolerance
                if loading > peak
                    peak = loading
                    peak_flow = post
                    critical_hour = h
                end
                stratum = loading > 1 ? 1 : loading >= caution ? 2 : 3
                _record_sample!(samples, sample_counts; stratum, outage = outage.id,
                    monitor = monitor.id, hour = h, predicted = post, limit)
                if post < -tolerance
                    _record_sample!(samples, sample_counts; stratum = 4, outage = outage.id,
                        monitor = monitor.id, hour = h, predicted = post, limit)
                end
            end
            selected = peak > caution
            evaluated += 1
            selected_count += selected
            if selected || settings.store_all_pairs
                push!(
                    scores,
                    _PairScore((outage.id, monitor.id, string(outage.uuid),
                        string(monitor.uuid),
                        normal, limit, input.layout.hours[critical_hour], peak_flow, peak,
                        base_violations, n1_violations, selected)),
                )
            end
        end
    end
    sort!(scores; by = r -> (-r.loading, r.outage, r.monitor))
    return (; scores = DataFrame(scores), samples, evaluated, selected_count)
end
