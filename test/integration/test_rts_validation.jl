function check_rts_validation(sys, screen)
    report = validate_flowgates(sys, screen)
    @test get_status(report) == :passed
    dc = get_dc_checks(report)
    passed = dc[dc.status .== :passed, :]
    @test !isempty(passed)
    tolerance = get_mw_tolerance(Tolerances())
    @test all(row -> isapprox(row.predicted_mw, row.solved_mw; atol = tolerance, rtol = 0),
        eachrow(passed))
    @test all(row -> isapprox(row.base_mw, row.solved_base_mw; atol = tolerance, rtol = 0),
        eachrow(passed))
    modf = get_modf_checks(report)
    @test all(modf.passed)
    @test Set(zip(modf.outage, modf.monitor)) ==
          Set(zip(get_selected_pairs(screen).outage, get_selected_pairs(screen).monitor))
    return validated_selection(report)
end
