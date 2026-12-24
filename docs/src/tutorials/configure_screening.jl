# execute = false #src
# # Configure screening roles and tolerances
#
# Compose a native PowerSystems selector with independent voltage filters.
# Construct replacement settings instead of mutating the original.
include(joinpath(@__DIR__, "_rts_setup.jl"))

sys = tutorial_case()
outages = CircuitFilter(;
    selector = PSY.make_selector(PSY.Line),
    types = [PSY.Line],
    min_kv = 115,
)
monitors = CircuitFilter(outages; min_kv = 69)
method = LODFScreening()
tolerances = Tolerances(Tolerances(); mw_tolerance = 0.002)
@assert get_min_kv(outages) == 115
@assert get_min_kv(monitors) == 69
@assert get_types(monitors) == [PSY.Line] && isempty(get_allowlist(monitors))
@assert get_selector(monitors) === get_selector(outages)
@assert get_denominator_tolerance(method) == 1e-6
@assert get_mw_tolerance(tolerances) == 0.002 &&
        get_coefficient_tolerance(tolerances) == 1e-8
try
    CircuitFilter(outages; min_kv = -1)
    error("expected the negative voltage floor to fail")
catch err
    err isa DomainError || rethrow()
end

mktempdir() do directory
    uc = tutorial_saved_run(sys, directory)
    screen = screen_flowgates(sys, uc; method, outages, monitors, tolerances)
    effective = get_settings(screen)
    @assert effective.outages.min_kv == 115 && effective.monitors.min_kv == 69
    @assert effective.monitors.matched_uuids == effective.outages.matched_uuids
end
