### THE COMPONENTS OF A VALUE, SUCH AS THE CHOICE AND THE RESPONSE TIME OF A RESPONSE ###

"""
    log_density_of_value_to_condition_on(distribution, value)

Return the log density of `value`, a value to condition on, under `distribution`, what the
model gave for it: that of the value itself, and for a
[`ComponentsToConditionOn`](@ref), which has the components of a value that are in the
data, that of those components under their marginal distribution, from
[`marginal_distribution`](@ref), as for the elements in the data of a
[`VectorWithMissingElements`](@ref) with a missing element. Used to score the values to
condition on of a session, by
[`ProductOfValuesOfAnyType`](@ref) and by [`add_log_densities`](@ref).
"""
log_density_of_value_to_condition_on(distribution, value) = logpdf(distribution, value)
function log_density_of_value_to_condition_on(distribution, value::ComponentsToConditionOn)
    return logpdf(
        marginal_distribution(distribution, components_argument(value)), value.values
    )
end

#A vector that a session keeps by its elements is scored as the vector when every element is in the data, and otherwise its elements in the data are, under their marginal distribution
function log_density_of_value_to_condition_on(
    distribution, value::VectorWithMissingElements
)
    if isempty(value.missing_indices)
        return logpdf(distribution, value.values_in_data)
    end
    return logpdf(
        marginal_distribution(distribution, value.indices_in_data), value.values_in_data
    )
end

#DynamicPPL.jl's check of a model, which sample runs first, looks for NaN in every value that is conditioned on, with isnan for a value that isn't an array or a NamedTuple, so the components of a value that are in the data say whether any of their numbers is NaN
function Base.isnan(components_to_condition_on::ComponentsToConditionOn)
    return any(
        component -> component isa Number && isnan(component),
        Tuple(components_to_condition_on.values),
    )
end
function Base.isnan(vector::VectorWithMissingElements)
    return any(element -> element isa Number && isnan(element), vector.values_in_data)
end

"""
    log_density_of_known_components(distribution, known_components)

Return the log density of the components of a value in `known_components` under their
marginal distribution, from [`marginal_distribution`](@ref) of `distribution`: a
`NamedTuple` of named components, or a `Pair` of the numbers of components and their values,
as [`conditional_distribution`](@ref) takes them. Without known components it is zero. Used
by the method of `conditional_distribution` of a [`MixtureOfOutputs`](@ref), which weighs
its models by the known components.
"""
#Zero as false, which adds nothing to a number of any type
log_density_of_known_components(distribution, ::NamedTuple{()}) = false
function log_density_of_known_components(
    distribution, known_components::NamedTuple{names}
) where {names}
    return logpdf(marginal_distribution(distribution, Val(names)), known_components)
end
function log_density_of_known_components(distribution, known_components::Pair)
    isempty(first(known_components)) && return false
    return logpdf(
        marginal_distribution(distribution, first(known_components)), last(known_components)
    )
end

"""
    PARTITIONED_DISTRIBUTIONS_INSTEAD

The sentence which the error for a distribution of `NamedTuple`s without the distributions
of the components of its values adds: that a package of distributions can instead add
methods of PartitionedDistributions.jl's marginal and conditional, which a fit with
Turing.jl uses for such a distribution without a method of its own. Used by the methods of
[`CognitiveModeling.fallback_marginal_distribution`](@ref) and
[`CognitiveModeling.fallback_conditional_distribution`](@ref) for distributions of
`NamedTuple`s, when they throw the error of [`throw_no_method_for_components`](@ref).
"""
const PARTITIONED_DISTRIBUTIONS_INSTEAD = "A package of distributions can instead add methods of PartitionedDistributions.jl's marginal and conditional for it, which a fit with Turing.jl uses for a distribution of NamedTuples without a method of its own."

#Distributions whose values are NamedTuples, such as Distributions.jl's product of named components, have their components through the marginal and the conditional of PartitionedDistributions.jl, when it has methods for them, which it has for no other distributions of NamedTuples
function CognitiveModeling.fallback_marginal_distribution(
    distribution::Distribution{<:Distributions.NamedTupleVariate}, components::Val{names}
) where {names}
    if !hasmethod(
        PartitionedDistributions.marginal, Tuple{typeof(distribution),typeof(names)}
    )
        return throw_no_method_for_components(
            :marginal, distribution, (components,), PARTITIONED_DISTRIBUTIONS_INSTEAD
        )
    end
    return marginal_through_partitioned_distributions(distribution, components)
end

#PartitionedDistributions.jl's marginal of Distributions.jl's product of named components reads the names from the value of the tuple, so the compiler doesn't know the names of what it returns, and a session that scores or imputes a component looks up what to call on every timestep. The product of the components with the names in the type is the same distribution
"""
    marginal_through_partitioned_distributions(distribution, ::Val{names})

Return the marginal distribution of the components `names` of the values of
`distribution`, a distribution of `NamedTuple`s, from PartitionedDistributions.jl's
marginal with the names in a tuple, which for Distributions.jl's product of named
components is the product of those components, made here with the names in its type, so
that the compiler knows them. Used by the method of
[`CognitiveModeling.fallback_marginal_distribution`](@ref) for distributions of
`NamedTuple`s, and by [`conditional_through_partitioned_distributions`](@ref).
"""
function marginal_through_partitioned_distributions(
    distribution, ::Val{names}
) where {names}
    return PartitionedDistributions.marginal(distribution, names)
end
function marginal_through_partitioned_distributions(
    distribution::Distributions.ProductNamedTupleDistribution, ::Val{names}
) where {names}
    return Distributions.product_distribution(NamedTuple{names}(distribution.dists))
end
function CognitiveModeling.fallback_conditional_distribution(
    distribution::Distribution{<:Distributions.NamedTupleVariate},
    component::Val,
    known_components::NamedTuple,
)
    return conditional_through_partitioned_distributions(
        distribution, component, known_components
    )
end

"""
    conditional_through_partitioned_distributions(distribution, ::Val{name},
                                                  known_components)

Return the distribution of the component `name` of the values of `distribution` given
`known_components`, a `NamedTuple`, through PartitionedDistributions.jl, whose conditional
takes a whole value: without known components, its marginal of the component, and
otherwise the conditional of the component in its marginal of the component and the known
ones, as [`conditional_in_marginal`](@ref) gives it. Without the methods of
PartitionedDistributions.jl that it needs, it throws the error of
[`throw_no_method_for_components`](@ref). Used by the method of
[`CognitiveModeling.fallback_conditional_distribution`](@ref) for distributions of
`NamedTuple`s.
"""
function conditional_through_partitioned_distributions(
    distribution, component::Val{name}, known_components::NamedTuple{()}
) where {name}
    if !hasmethod(PartitionedDistributions.marginal, Tuple{typeof(distribution),Symbol})
        return throw_no_method_for_components(
            :conditional,
            distribution,
            (component, known_components),
            PARTITIONED_DISTRIBUTIONS_INSTEAD,
        )
    end
    return marginal_of_component(distribution, Val(name))
end
function conditional_through_partitioned_distributions(
    distribution, component::Val{name}, known_components::NamedTuple{known_names}
) where {name,known_names}
    names = (name, known_names...)
    if !hasmethod(
        PartitionedDistributions.marginal, Tuple{typeof(distribution),typeof(names)}
    )
        return throw_no_method_for_components(
            :conditional,
            distribution,
            (component, known_components),
            PARTITIONED_DISTRIBUTIONS_INSTEAD,
        )
    end
    return conditional_in_marginal(
        marginal_through_partitioned_distributions(distribution, Val(names)),
        Val(name),
        known_components,
        distribution,
    )
end

"""
    conditional_in_marginal(marginal, ::Val{name}, known_components, distribution)

Return the distribution of the component `name` given `known_components`, a `NamedTuple`,
from `marginal`, the marginal distribution of the component and the known ones, which
PartitionedDistributions.jl gave for `distribution`: its conditional of the component, at
a value with the known components and `missing` for the component itself, which the
conditional doesn't read. The components of Distributions.jl's product of named components
are independent, so the known ones change nothing, and its distribution of the component is
its marginal, without a value whose support it would check. Without the method of
PartitionedDistributions.jl that it needs, it throws the error of
[`throw_no_method_for_components`](@ref) for `distribution`. Used by
[`conditional_through_partitioned_distributions`](@ref).
"""
function conditional_in_marginal(
    marginal::Distributions.ProductNamedTupleDistribution,
    ::Val{name},
    known_components::NamedTuple,
    distribution,
) where {name}
    return marginal_of_component(marginal, Val(name))
end
function conditional_in_marginal(
    marginal, ::Val{name}, known_components::NamedTuple{known_names}, distribution
) where {name,known_names}
    value = NamedTuple{(name, known_names...)}((missing, values(known_components)...))
    if !applicable(PartitionedDistributions.conditional, marginal, value, name)
        return throw_no_method_for_components(
            :conditional,
            distribution,
            (Val(name), known_components),
            PARTITIONED_DISTRIBUTIONS_INSTEAD,
        )
    end
    return PartitionedDistributions.conditional(marginal, value, name)
end

"""
    marginal_of_component(distribution, ::Val{name})

Return the distribution of the component `name` of the values of `distribution` on its own,
a distribution of its values rather than of `NamedTuple`s: PartitionedDistributions.jl's
marginal of the component, which for Distributions.jl's product of named components is the
distribution of the component, read here with the name known to the compiler. Used by
[`conditional_through_partitioned_distributions`](@ref) and
[`conditional_in_marginal`](@ref).
"""
function marginal_of_component(distribution, ::Val{name}) where {name}
    return PartitionedDistributions.marginal(distribution, name)
end
function marginal_of_component(
    distribution::Distributions.ProductNamedTupleDistribution, ::Val{name}
) where {name}
    return getfield(distribution.dists, name)
end

### THE COMPONENTS BY NUMBER OF A DISTRIBUTION OF VECTORS ###

"""
    PARTITIONED_DISTRIBUTIONS_BY_NUMBER_INSTEAD

The sentence which the error for a distribution of vectors of Distributions.jl without the
distributions of the components of its values adds: that a package of distributions can
instead add methods of PartitionedDistributions.jl's marginal and conditional, which a fit
with Turing.jl uses for such a distribution without a method of its own. Used by the methods
of [`CognitiveModeling.fallback_marginal_distribution`](@ref) and
[`CognitiveModeling.fallback_conditional_distribution`](@ref) for distributions of vectors,
when they throw the error of [`throw_no_method_for_components`](@ref).
"""
const PARTITIONED_DISTRIBUTIONS_BY_NUMBER_INSTEAD = "A package of distributions can instead add methods of PartitionedDistributions.jl's marginal and conditional for it, which a fit with Turing.jl uses for a distribution of vectors of Distributions.jl without a method of its own."

#PartitionedDistributions.jl's marginal and conditional have a method for every distribution of arrays, which calls a function of its own for the kind of distribution, so whether it has the components of a distribution is asked of that function, which isn't among its exported names
"""
    has_components_by_number(distribution)

Return whether PartitionedDistributions.jl has the marginal distribution of some of the
components of `distribution`, a distribution of vectors of Distributions.jl, by their
numbers. Used by the methods of
[`CognitiveModeling.fallback_marginal_distribution`](@ref) and
[`CognitiveModeling.fallback_conditional_distribution`](@ref) for distributions of vectors.
"""
function has_components_by_number(distribution::Distributions.MultivariateDistribution)
    return hasmethod(
        PartitionedDistributions._marginal_impl, Tuple{typeof(distribution),Vector{Int}}
    )
end

#Distributions.jl's distributions of vectors, such as a multivariate normal or a product of distributions of numbers, have the components of their values by number through the marginal and the conditional of PartitionedDistributions.jl, when it has methods for them
function CognitiveModeling.fallback_marginal_distribution(
    distribution::Distributions.MultivariateDistribution,
    components::AbstractVector{<:Integer},
)
    if !has_components_by_number(distribution)
        return throw_no_method_for_components(
            :marginal,
            distribution,
            (components,),
            PARTITIONED_DISTRIBUTIONS_BY_NUMBER_INSTEAD,
        )
    end
    return PartitionedDistributions.marginal(distribution, components)
end

#PartitionedDistributions.jl's conditional takes a whole value, so the component given the known ones is its conditional in the marginal of the component and the known ones, at a vector with the values of the known ones after a first element that it doesn't read, which is one of them, so that it is a value of the distribution. Without known components, it is the marginal of the component
function CognitiveModeling.fallback_conditional_distribution(
    distribution::Distributions.MultivariateDistribution,
    component::Integer,
    known_components::Pair{<:AbstractVector{<:Integer},<:AbstractVector},
)
    if !has_components_by_number(distribution)
        return throw_no_method_for_components(
            :conditional,
            distribution,
            (component, known_components),
            PARTITIONED_DISTRIBUTIONS_BY_NUMBER_INSTEAD,
        )
    end
    known_indices, known_values = known_components
    if isempty(known_indices)
        return PartitionedDistributions.marginal(distribution, component)
    end
    joint = PartitionedDistributions.marginal(distribution, vcat(component, known_indices))
    return PartitionedDistributions.conditional(
        joint, vcat(first(known_values), known_values), 1
    )
end
