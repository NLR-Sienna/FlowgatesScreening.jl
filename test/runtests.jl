using Test
using Dates
using FlowgatesScreening
import Aqua
import PowerSystems as PSY

const FGS = FlowgatesScreening
include("fixtures/build_triangle_case.jl")
include("fixtures/build_triangle_flows.jl")

@testset "FlowgatesScreening" begin
    Aqua.test_all(FlowgatesScreening)
    @testset "Unit" begin
        include("unit/test_screening_settings.jl")
        include("unit/test_circuit_filters.jl")
        include("unit/test_geographic_diagrams.jl")
        include("unit/test_input_validation.jl")
        include("unit/test_result_accessors.jl")
        include("unit/test_logging.jl")
        include("unit/test_system_export.jl")
    end
    @testset "Numerical" begin
        include("numerical/test_lodf_calculation.jl")
        include("numerical/test_otdf_coefficients.jl")
        include("numerical/test_outage_power_flows.jl")
    end
end
