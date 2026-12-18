### A DETERMINISTIC OUTPUT AS A DISTRIBUTION ###

"""
    NumberOrArray
    PointMassValue

The types of the values that [`point_mass`](@ref) takes. A `NumberOrArray` is a number or a
`Bool`, or an array of them, and a `PointMassValue` is one of those, or a `NamedTuple` whose
values are. Used by [`scorable_distribution`](@ref), [`can_be_mixed`](@ref) and
[`distribution_to_mix`](@ref) for the value of a [`Deterministic`](@ref).
"""
const NumberOrArray = Union{Real,AbstractArray{<:Real}}
const PointMassValue = Union{
    NumberOrArray,NamedTuple{<:Any,<:Tuple{NumberOrArray,Vararg{NumberOrArray}}}
}

#Distributions.jl has a point mass for a number, its Dirac, which can be made at an array too, but then compares each number of a value with the whole array, which gives a wrong log density without an error. Its product of a Dirac for each number scores an array right, but Enzyme.jl throws an IllegalTypeAnalysisException on a session with it
"""
    PointMass(value)

The distribution that always gives `value`, an array of numbers or a `NamedTuple`, with a
log density of 0 at `value` and of `-Inf` at any other, also at an array of another size. It
is a distribution of the form of `value`, such as one of vectors, so that a
[`ModelSelection`](@ref) can mix it with others of that form. Used by
[`point_mass`](@ref).
"""
struct PointMass{Tform<:VariateForm,Tvalue} <: Distribution{Tform,Discrete}
    value::Tvalue

    #Takes the value, whose type has the form of the distribution
    function PointMass(value::AbstractArray{<:Real,N}) where {N}
        return new{ArrayLikeVariate{N},typeof(value)}(value)
    end
    function PointMass(value::NamedTuple{names}) where {names}
        return new{Distributions.NamedTupleVariate{names},typeof(value)}(value)
    end
end

#An array is scored against the array as a whole, and a NamedTuple by its names, in any order
function Distributions.logpdf(
    distribution::PointMass{ArrayLikeVariate{N}}, value::AbstractArray{<:Real,N}
) where {N}
    return distribution.value == value ? 0.0 : -Inf
end
function Distributions.logpdf(
    distribution::PointMass{Distributions.NamedTupleVariate{names}}, value::NamedTuple
) where {names}
    return distribution.value == NamedTuple{names}(value) ? 0.0 : -Inf
end

#A sample is the value itself
Base.rand(::AbstractRNG, distribution::PointMass) = distribution.value

#The size of a value, which a mixture of distributions of arrays reads
Base.size(distribution::PointMass{<:ArrayLikeVariate}) = size(distribution.value)
Base.length(distribution::PointMass{Multivariate}) = length(distribution.value)

"""
    point_mass(value)

Return the distribution that always gives `value`, a [`PointMassValue`](@ref), with a log
density of 0 at `value` and of `-Inf` at any other: the `Dirac` of Distributions.jl for a
number or a `Bool`, and a [`PointMass`](@ref) for an array or a `NamedTuple`. Used by
[`scorable_distribution`](@ref) and [`distribution_to_mix`](@ref).
"""
point_mass(value::Real) = Dirac(value)
point_mass(value::Union{AbstractArray{<:Real},NamedTuple}) = PointMass(value)
