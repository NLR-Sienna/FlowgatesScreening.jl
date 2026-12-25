function build_rts_gmlc_case()
    sys = PSB.build_system(PSB.PSISystems, "RTS_GMLC_DA_sys"; skip_serialization = true)
    return (; sys, start = PSY.get_forecast_initial_timestamp(sys))
end
