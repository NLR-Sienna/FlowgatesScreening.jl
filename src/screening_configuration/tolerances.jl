"""
    Tolerances(; mw_tolerance::Real = 0.001, coefficient_tolerance::Real = 1e-8) -> Tolerances
    Tolerances(old::Tolerances;
        mw_tolerance::Real = old.mw_tolerance,
        coefficient_tolerance::Real = old.coefficient_tolerance,
    ) -> Tolerances

Configure absolute diagnostic tolerances in MW and dimensionless sensitivity
coefficient units, respectively. Neither alters physical limits. Require both
values to be finite and positive, otherwise throw `DomainError`.

In the replacement constructor, omitted keywords inherit the original values.

# Fields

 * `mw_tolerance::Float64`: Absolute flow diagnostic tolerance in MW; [`get_mw_tolerance`](@ref).
 * `coefficient_tolerance::Float64`: Absolute dimensionless coefficient diagnostic tolerance; [`get_coefficient_tolerance`](@ref).
"""
struct Tolerances
    mw_tolerance::Float64
    coefficient_tolerance::Float64

    function Tolerances(; mw_tolerance::Real = 0.001, coefficient_tolerance::Real = 1e-8)
        return new(
            _positive(mw_tolerance, "mw_tolerance"),
            _positive(coefficient_tolerance, "coefficient_tolerance"),
        )
    end
end

function Tolerances(
    old::Tolerances;
    mw_tolerance = old.mw_tolerance,
    coefficient_tolerance = old.coefficient_tolerance,
)
    return Tolerances(; mw_tolerance, coefficient_tolerance)
end

"""
    get_mw_tolerance(tolerances::Tolerances) -> Float64

Return the absolute flow diagnostic tolerance in MW.
"""
get_mw_tolerance(tolerances::Tolerances) = tolerances.mw_tolerance

"""
    get_coefficient_tolerance(tolerances::Tolerances) -> Float64

Return the dimensionless absolute coefficient diagnostic tolerance.
"""
get_coefficient_tolerance(tolerances::Tolerances) = tolerances.coefficient_tolerance
