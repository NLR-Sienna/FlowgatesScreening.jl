# execute = false #src
# # Screen RTS-GMLC and export a verified bundle
#
# Load the public day-ahead RTS-GMLC case. Run one 48-hour N-0 UC solve with
# a 24-hour implemented interval. Only those 24 hours are screened.
include(joinpath(@__DIR__, "_rts_setup.jl"))
import InfrastructureSystems as IS

sys = tutorial_case()
initial_time = PSY.get_forecast_initial_timestamp(sys)
screen = screen_flowgates(sys; template = tutorial_template(), initial_time,
    duration = Hour(24), horizon = Hour(48), optimizer = tutorial_optimizer())
@assert get_provenance(screen).metadata["horizon_hours"] == "48"
@assert get_screened_timestamps(get_coverage(screen)) ==
        collect(initial_time:Hour(1):(initial_time + Hour(23)))

# Check physical output before making a copy or exporting. The input stays
# free of outage attributes.
report = validate_flowgates(sys, screen)
@assert get_status(report) == :passed
selection = validated_selection(report)
annotated = annotate_flowgates(sys, selection)
@assert isempty(PSY.get_supplemental_attributes(PSY.Outage, sys))

mktempdir() do directory
    bundle =
        export_flowgates(sys, selection; directory = joinpath(directory, "flowgate system"))
    reloaded = PSY.System(get_system_path(bundle))
    expected = Dict{String, Set{String}}()
    for row in eachrow(get_manifest(bundle))
        @assert iszero(row.outage_status)
        push!(get!(Set{String}, expected, row.attribute_uuid), row.monitor_uuid)
    end
    mappings(system) = Dict(
        string(IS.get_uuid(a)) => Set(string.(PSY.get_monitored_components(a)))
        for a in PSY.get_supplemental_attributes(PSY.FixedForcedOutage, system)
    )
    @assert mappings(reloaded) == expected
    @assert Set(values(mappings(annotated))) == Set(values(expected))
end
