using Test
import InfrastructureSystems as IS

include("../fixtures/build_rts_uc_template.jl")
include("../fixtures/build_rts_gmlc_case.jl")

const FGS = FlowgatesScreening
const full = "--full" in ARGS

include("test_rts_baseline_uc.jl")
include("test_rts_screening.jl")
include("test_rts_validation.jl")
include("test_rts_system_export.jl")
include("test_rts_geography.jl")
include("../regression/test_rts_screening_regression.jl")
if full
    include("test_rts_scuc_compatibility.jl")
    include("../regression/test_screening_input_equivalence.jl")
end

@testset "RTS-GMLC workflows" begin
    sys, start = build_rts_gmlc_case()
    template = build_rts_uc_template()
    local screen, selection
    @testset "Caller-configured baseline" begin
        check_rts_uc_preflight(sys; start)
        screen = check_rts_baseline_uc(sys; template, start, duration = Hour(24))
    end
    @testset "Screening" begin
        check_rts_screening(screen)
        check_rts_screening_regression(screen)
    end
    @testset "Numerical validation" begin
        selection = check_rts_validation(sys, screen)
    end
    mktempdir() do directory::String
        @testset "Native export and downstream use" begin
            reloaded, manifest = check_rts_system_export(sys, selection; directory)
            if full
                @testset "Native SCUC" begin
                    check_scuc(reloaded, manifest; initial_time = start)
                end
            end
        end
    end
    mktempdir() do directory::String
        @testset "Geographical screening on identical dispatch" begin
            check_rts_geography(sys; start, directory)
        end
    end
    if full
        @testset "The two inputs agree on the same rolling dispatch" begin
            check_rolling_equivalence(sys; template, start)
        end
    end
end
