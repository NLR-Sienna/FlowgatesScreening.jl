function check_rts_screening_regression(screen)
    pairs = get_selected_pairs(screen)
    @test all(pair -> pair.outage_uuid != pair.monitor_uuid, eachrow(pairs))
    @test all(isfinite, pairs.post_mw)
    @test pairs.loading ≈ abs.(pairs.post_mw) ./ pairs.emergency_mw
    coverage = get_coverage(screen)
    @info "RTS-GMLC screening reference metrics" case = "RTS_GMLC_DA_sys" julia =
        VERSION psi = Base.pkgversion(PSI) psy = Base.pkgversion(PSY) psb =
        Base.pkgversion(PSB) evaluated = get_evaluated_pair_count(coverage) selected =
        get_selected_pair_count(coverage) peak_loading = maximum(pairs.loading)
end
