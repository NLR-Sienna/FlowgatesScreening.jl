function build_rts_gmlc_case()
    sys = tutorial_case()
    return (; sys, start = PSY.get_forecast_initial_timestamp(sys))
end
