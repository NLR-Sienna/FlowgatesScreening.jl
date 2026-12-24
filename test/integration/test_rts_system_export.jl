function check_rts_system_export(sys, selection; directory)
    bundle = export_flowgates(sys, selection; directory = joinpath(directory, "bundle"))
    @test isfile(get_system_path(bundle))
    reloaded = PSY.System(get_system_path(bundle))
    @test IS.get_uuid(reloaded) == IS.get_uuid(sys)
    @test isequal(
        PSY.get_forecast_summary_table(reloaded),
        PSY.get_forecast_summary_table(sys),
    )
    @test isempty(PSY.get_supplemental_attributes(PSY.Outage, sys))

    manifest = get_manifest(bundle)
    selected = get_selected_pairs(selection)
    @test size(manifest, 1) == size(selected, 1)
    @test Set(zip(manifest.outage_uuid, manifest.monitor_uuid)) ==
          Set(zip(selected.outage_uuid, selected.monitor_uuid))
    @test all(iszero, manifest.outage_status)
    expected_monitors = Dict{String, Set{String}}()
    owners = Dict(
        string(IS.get_uuid(a)) => string(IS.get_uuid(branch)) for (branch, a) in
        PSY.get_component_supplemental_attribute_pairs(
            PSY.ACTransmission, PSY.FixedForcedOutage, reloaded,
        )
    )
    for row in eachrow(manifest)
        @test owners[row.attribute_uuid] == row.outage_uuid
        push!(get!(Set{String}, expected_monitors, row.attribute_uuid), row.monitor_uuid)
    end
    @test Dict(
        string(IS.get_uuid(a)) => Set(string.(PSY.get_monitored_components(a))) for a in
        PSY.get_supplemental_attributes(PSY.FixedForcedOutage, reloaded)
    ) == expected_monitors
    return (; reloaded, manifest)
end
