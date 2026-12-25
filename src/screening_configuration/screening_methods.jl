"""
    AbstractScreeningMethod

Define numerical method dispatch. The v0.1 implementation is [`LODFScreening`](@ref).
"""
abstract type AbstractScreeningMethod end

"""
    LODFScreening(; denominator_tolerance::Real = 1e-6) -> LODFScreening

Configure line outage distribution factor screening. Exclude outages whose
dimensionless denominator is at or below `denominator_tolerance`. The tolerance
must be finite and positive; otherwise throw `DomainError`.

Construct a new method to change the tolerance.

# Fields

 * `denominator_tolerance::Float64`: Dimensionless cutoff for the outage denominator; [`get_denominator_tolerance`](@ref).
"""
struct LODFScreening <: AbstractScreeningMethod
    denominator_tolerance::Float64

    function LODFScreening(; denominator_tolerance::Real = 1e-6)
        return new(_positive(denominator_tolerance, "denominator_tolerance"))
    end
end

"""
    get_denominator_tolerance(method::LODFScreening) -> Float64

Return the dimensionless minimum outage denominator.
"""
get_denominator_tolerance(method::LODFScreening) = method.denominator_tolerance

function _positive(x::Real, name::AbstractString)
    value = Float64(x)
    isfinite(value) && value > 0 ||
        throw(DomainError(x, "$name must be finite and positive"))
    return value
end
