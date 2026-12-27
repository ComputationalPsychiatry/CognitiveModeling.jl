### SCORING THE VALUES TO CONDITION ON ###

"""
    distributions_typed_when_empty(distributions)

Return the vector of the distributions of one output to condition on as it is, or an empty
vector of `Normal`s for an output the model gave on no timestep and the data has on none,
whose vector never got a type. Either scores an empty vector of values to condition on as
zero, where a `Vector{Union{}}` can't be made into a product distribution at all. Used by
[`product_of_outputs`](@ref), before the values to condition on are scored.
"""
distributions_typed_when_empty(distributions::AbstractVector) = distributions
distributions_typed_when_empty(::Vector{Union{}}) = Normal{Float64}[]

#Distributions.jl's product_distribution scores a vector of numbers under distributions of numbers. Distributions of arrays it makes into a distribution over one array with one more dimension, which a vector of arrays isn't, and distributions of other values, such as the NamedTuples of a choice and a response time that the models of SequentialSamplingModels.jl give, it doesn't take. So every other output is scored by a product of its own. Which one is chosen is in the type of the values, so it costs nothing when a model runs
"""
    product_of_distributions(distributions, values)

Return the distribution of `values`, the values of one output to condition on, each under
its distribution in `distributions`: Distributions.jl's `product_distribution` when the
values are numbers, and a [`ProductOfValuesOfAnyType`](@ref) otherwise, such as for arrays
or `NamedTuple`s. Used by [`product_of_outputs`](@ref).
"""
function product_of_distributions(distributions, ::AbstractVector{<:Real})
    return product_distribution(distributions)
end
function product_of_distributions(distributions, ::AbstractVector)
    return ProductOfValuesOfAnyType(distributions)
end

"""
    ProductOfValuesOfAnyType(distributions)

The distribution of a vector of values, each from its own distribution in `distributions`,
for values that Distributions.jl's `product_distribution` doesn't score as a vector, such
as arrays and `NamedTuple`s. The log density of the values is the sum of that of each. Used
by [`product_of_distributions`](@ref).
"""
struct ProductOfValuesOfAnyType{Tdistributions<:AbstractVector} <:
       Distribution{Multivariate,ValueSupport}
    distributions::Tdistributions
end
Base.length(product::ProductOfValuesOfAnyType) = length(product.distributions)
function Distributions.logpdf(product::ProductOfValuesOfAnyType, values::AbstractVector)
    return sum(map(logpdf, product.distributions, values); init=0.0)
end
#DynamicPPL.jl scores an observed value with loglikelihood, whose method for a multivariate distribution takes a vector of vectors for several samples, and has none for values of other types, so it is the log density of the whole vector here
function Distributions.loglikelihood(
    product::ProductOfValuesOfAnyType, values::AbstractVector
)
    return logpdf(product, values)
end
function Base.rand(rng::AbstractRNG, product::ProductOfValuesOfAnyType)
    return map(distribution -> rand(rng, distribution), product.distributions)
end

#The outputs of a session are scored in one statement, which DynamicPPL.jl's pointwise_loglikelihoods with factorize = true splits with PartitionedDistributions.jl. Its product of a NamedTuple of distributions splits each with internal functions that only take numbers and arrays of numbers, so the outputs are in a product of their own, which splits each output with the products' own methods
"""
    ProductOfOutputs(products)

The distribution of the values to condition on of every output of a session, a `NamedTuple`
with a vector for each output, from `products`, a `NamedTuple` with the product of
distributions of each output, as [`product_of_distributions`](@ref) makes it. The log
density of the values is the sum of that of each output. Split with
PartitionedDistributions.jl's `pointwise_conditional_logpdfs`, as DynamicPPL.jl's
`pointwise_loglikelihoods` with `factorize = true` splits it, it gives a `NamedTuple` with a
vector for each output, with the log density of each of its values, from
[`pointwise_logpdfs_of_output`](@ref). Made by [`product_of_outputs`](@ref).
"""
struct ProductOfOutputs{names,Tproducts<:NamedTuple{names}} <:
       Distribution{Distributions.NamedTupleVariate{names},ValueSupport}
    products::Tproducts
end
function Distributions.logpdf(
    product::ProductOfOutputs{names}, values::NamedTuple{names}
) where {names}
    return sum(map(logpdf, Tuple(product.products), Tuple(values)); init=0.0)
end
#The log density of the values of every output together, as for ProductOfValuesOfAnyType
function Distributions.loglikelihood(
    product::ProductOfOutputs{names}, values::NamedTuple{names}
) where {names}
    return logpdf(product, values)
end
function Base.rand(rng::AbstractRNG, product::ProductOfOutputs{names}) where {names}
    return NamedTuple{names}(map(output -> rand(rng, output), Tuple(product.products)))
end
function PartitionedDistributions.pointwise_conditional_logpdfs(
    product::ProductOfOutputs{names}, values::NamedTuple{names}
) where {names}
    return NamedTuple{names}(
        map(pointwise_logpdfs_of_output, Tuple(product.products), Tuple(values))
    )
end

"""
    product_of_outputs(distributions, values)

Return the [`ProductOfOutputs`](@ref) of `values`, the values to condition on of every
output of a session, a `NamedTuple` with a vector for each output, each value under its
distribution in `distributions`, a `NamedTuple` with a vector for each output too, with the
product of distributions of each output that [`product_of_distributions`](@ref) chooses. The
outputs of a [`ModelSelection`](@ref) whose selected model a fit sums out, and whose models
give more than one output, which a session keeps as
[`JointlyMixedOutputForConditioning`](@ref), have a [`ProductOfJointlyMixedOutputs`](@ref)
instead, which scores the outputs of each timestep together. Which of the two is in the
types of the vectors, so that the compiler knows it. Used by
[`turing_run_all_timesteps`](@ref).
"""
function product_of_outputs(distributions::NamedTuple, values::NamedTuple)
    return ProductOfOutputs(
        map(
            product_of_distributions,
            map(distributions_typed_when_empty, distributions),
            values,
        ),
    )
end

"""
    pointwise_logpdfs_of_output(product, values)

Return the log density of each of `values`, the values to condition on of one output, under
its distribution in `product`, the product of distributions of the output, as
[`product_of_distributions`](@ref) makes it: for a [`ProductOfValuesOfAnyType`](@ref), the
log density of each value under its own distribution, and for a product of
Distributions.jl, what PartitionedDistributions.jl's `pointwise_conditional_logpdfs` gives,
the log density of each of its numbers. Used by [`ProductOfOutputs`](@ref).
"""
function pointwise_logpdfs_of_output(product::ProductOfValuesOfAnyType, values)
    return map(logpdf, product.distributions, values)
end
function pointwise_logpdfs_of_output(product, values)
    return PartitionedDistributions.pointwise_conditional_logpdfs(product, values)
end

"""
    initialize_distributions_for_conditioning(session_info, timestep_values)
    store_distributions_for_conditioning(session_info, stored_distributions,
                                         timestep_values)

Keep the distributions that the values to condition on of a session are scored against: the
cognitive model's for the actions, and the environment's for the observations when the
environment runs, in a `NamedTuple` with `actions` and `observations`, each as
[`initialize_output_distributions_for_conditioning`](@ref) and
[`store_output_distributions_for_conditioning`](@ref) make them from the values of a
timestep, which [`output_distributions_to_score`](@ref) gives as a vector for each name to
condition on. A [`Deterministic`](@ref) is kept as the point mass which scores it, see
[`scorable_distribution`](@ref). Used by [`turing_run_all_timesteps`](@ref).
"""
function initialize_distributions_for_conditioning(
    session_info::SessionInfo, timestep_values
)
    return (;
        actions=initialize_output_distributions_for_conditioning(
            scorable_distribution_of_each(
                select_names(
                    timestep_values.action_distribution,
                    action_names_to_condition_on(session_info),
                ),
            ),
            session_info.n_timesteps,
        ),
        observations=initialize_output_distributions_for_conditioning(
            scorable_distribution_of_each(
                select_names(
                    observation_distribution_of(session_info, timestep_values),
                    observation_names_to_condition_on(session_info),
                ),
            ),
            session_info.n_timesteps,
        ),
    )
end

function store_distributions_for_conditioning(
    session_info::SessionInfo, stored_distributions, timestep_values
)
    return (;
        actions=store_output_distributions_for_conditioning(
            stored_distributions.actions,
            scorable_distribution_of_each(
                select_names(
                    timestep_values.action_distribution,
                    action_names_to_condition_on(session_info),
                ),
            ),
            timestep_values.actions_to_condition_on_at_timestep,
        ),
        observations=store_output_distributions_for_conditioning(
            stored_distributions.observations,
            scorable_distribution_of_each(
                select_names(
                    observation_distribution_of(session_info, timestep_values),
                    observation_names_to_condition_on(session_info),
                ),
            ),
            observations_to_condition_on_at_timestep_of(session_info, timestep_values),
        ),
    )
end

"""
    observation_distribution_of(session_info, timestep_values)
    observations_to_condition_on_at_timestep_of(session_info, timestep_values)

Return the distributions the environment gave for the observations of a timestep, and which
observations to condition on at it, from the environment's part of the values of the
timestep, or an empty `NamedTuple` for a session without an environment, whose observations
aren't scored. Used by [`initialize_distributions_for_conditioning`](@ref) and
[`store_distributions_for_conditioning`](@ref).
"""
observation_distribution_of(::SessionInfo{<:Any,NoEnvironment}, timestep_values) = (;)
function observation_distribution_of(
    ::SessionInfo{<:Any,<:AbstractTimestepModel}, timestep_values
)
    return timestep_values.environment.observation_distribution
end
function observations_to_condition_on_at_timestep_of(
    ::SessionInfo{<:Any,NoEnvironment}, timestep_values
)
    return (;)
end
function observations_to_condition_on_at_timestep_of(
    ::SessionInfo{<:Any,<:AbstractTimestepModel}, timestep_values
)
    return timestep_values.environment.observations_to_condition_on_at_timestep
end

"""
    scorable_distribution(distribution)
    scorable_distribution_of_each(distributions)

Return what a value to condition on is scored against: `distribution` as it is, or the
[`point_mass`](@ref) at the value of a [`Deterministic`](@ref), which gives a log density of
0 to that value and `-Inf` to any other. Only a [`PointMassValue`](@ref) can be scored so,
which is a number, a `Bool`, an array of them, or a `NamedTuple` of those, and a
`Deterministic` with another value is an error, which asks for a distribution. A marker for
no output is kept, since it is only there on timesteps where the data has no value to
condition on, which [`find_outputs_to_condition_on`](@ref) checks. The second form maps over
a `NamedTuple` of distributions. Used by [`initialize_distributions_for_conditioning`](@ref)
and [`store_distributions_for_conditioning`](@ref).
"""
scorable_distribution(distribution) = distribution
function scorable_distribution(deterministic::Deterministic{<:PointMassValue})
    return point_mass(deterministic.value)
end
function scorable_distribution(deterministic::Deterministic)
    return throw(
        ArgumentError(
            "A value in the data is scored against what the model gave for it, which is Deterministic($(repr(deterministic.value))), of type $(typeof(deterministic.value)). Only a number, a Bool, an array of them, or a NamedTuple of those can be scored as a point mass. Give a distribution for an output that has values in the data, or leave it out of the data.",
        ),
    )
end
function scorable_distribution_of_each(distributions::NamedTuple)
    return map(scorable_distribution, distributions)
end
