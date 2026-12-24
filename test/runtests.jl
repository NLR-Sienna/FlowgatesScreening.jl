using Test
using Dates
using FlowgatesScreening
import Aqua
import PowerSystems as PSY

const FGS = FlowgatesScreening
include("fixtures/build_triangle_case.jl")

@testset "FlowgatesScreening" begin
    Aqua.test_all(FlowgatesScreening)
    include("test_screening_configuration.jl")
    include("test_realized_flows.jl")
    include("test_lodf_screening.jl")
    include("test_flowgate_validation.jl")
end
