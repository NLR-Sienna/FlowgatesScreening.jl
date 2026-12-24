"""
    AbstractScreeningInput

Define method-specific operating data. LODF screening uses an internal
snapshot of verified realized DC branch flows.
"""
abstract type AbstractScreeningInput end

struct FlowLayout
    hours::Vector{DateTime}
    buses::Vector{Int}
    arcs::Vector{_Arc}
    reference_buses::Vector{Int}
    base_mva::Float64
    bus_map::Dict{Int, Int}
    direct_arcs::Dict{UUID, _Arc}
    system_digest::String
end

struct RealizedFlows <: AbstractScreeningInput
    layout::FlowLayout
    mw::Matrix{Float64}
    source::Symbol
    verified_origin::Bool
    run_metadata::Dict{String, String}
end
