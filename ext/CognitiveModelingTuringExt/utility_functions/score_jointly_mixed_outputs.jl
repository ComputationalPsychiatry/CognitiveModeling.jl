### SCORING THE OUTPUTS OF A MIXTURE OF MODELS TOGETHER ###

"""
    JointlyMixedOutputForConditioning(output, to_condition_on)

A [`JointlyMixedOutput`](@ref) as a session keeps it among its distributions for
conditioning: `output`, what a [`ModelSelection`](@ref) whose selected model a fit sums out,
and whose models give more than one output gave for one of them on a timestep, with
`to_condition_on`, whether the output has a value to condition on in the data on that
timestep. A session keeps the outputs of a timestep together, also those without a value to
condition on, so that the vectors of its outputs have the same timesteps, and the outputs of
each timestep are scored together. Used by the methods of
[`initialize_output_distributions_for_conditioning`](@ref) and
[`store_output_distributions_for_conditioning`](@ref) for those outputs.
"""
struct JointlyMixedOutputForConditioning{Toutput<:JointlyMixedOutput}
    output::Toutput
    to_condition_on::Bool
end

"""
    output_for_conditioning(output, to_condition_on)

Return `output`, what a [`ModelSelection`](@ref) whose selected model a fit sums out, and
whose models give more than one output gave for one of them on a timestep, as a session
keeps it for scoring: a [`JointlyMixedOutputForConditioning`](@ref) with `to_condition_on`,
whether it has a value to condition on, or the marker itself for an output that no model
gave on the timestep. Used by the method of
[`store_output_distributions_for_conditioning`](@ref) for those outputs.
"""
function output_for_conditioning(output::JointlyMixedOutput, to_condition_on::Bool)
    return JointlyMixedOutputForConditioning(output, to_condition_on)
end
output_for_conditioning(no_value::AbstractNoValue, to_condition_on::Bool) = no_value

"""
    has_value_to_condition_on(kept_output)

Return whether `kept_output`, an output of a [`ModelSelection`](@ref) on a timestep as a
session keeps it for scoring, has a value to condition on in the data on that timestep,
which a marker for no output never has. Used by [`ProductOfJointlyMixedOutputs`](@ref).
"""
function has_value_to_condition_on(kept_output::JointlyMixedOutputForConditioning)
    return kept_output.to_condition_on
end
has_value_to_condition_on(::AbstractNoValue) = false

#The vector of each output of a mixture of models with more than one output holds what the mixture gave for it as it is kept for scoring, and an output that no model gives on the first timestep has a vector whose type the first one kept sets, as for any outputs
function CognitiveModeling.initialize_output_distributions_for_conditioning(
    distributions_of_timestep::JointlyMixedOutputs
)
    return map(
        output -> if output isa AbstractNoValue
            Vector{Union{}}()
        else
            Vector{JointlyMixedOutputForConditioning{typeof(output)}}()
        end,
        distributions_of_timestep,
    )
end

#The outputs of a timestep of a mixture of models with more than one output are kept together: when any of them has a value to condition on, each is kept, with whether it has one, so that entry t of every vector is from the same timestep, and a timestep without a value to condition on is left out. The outputs of another model on a timestep where it gives none have no values to condition on either, so its vectors stay as they are, as with the method for any outputs
function CognitiveModeling.store_output_distributions_for_conditioning(
    stored_distributions::NamedTuple{names},
    distributions_of_timestep::JointlyMixedOutputs,
    outputs_to_condition_on::NamedTuple,
) where {names}
    whether_to_condition_on = values(NamedTuple{names}(outputs_to_condition_on))
    any(whether_to_condition_on) || return stored_distributions
    return NamedTuple{names}(
        map(
            (vector, output, to_condition_on) ->
                push_value!(vector, output_for_conditioning(output, to_condition_on)),
            values(stored_distributions),
            values(NamedTuple{names}(distributions_of_timestep)),
            whether_to_condition_on,
        ),
    )
end

"""
    ProductOfJointlyMixedOutputs(outputs)

The distribution of the values to condition on of every output of a session of a
[`ModelSelection`](@ref) whose selected model a fit sums out, and whose models give more
than one output, a `NamedTuple` with a vector for each output. `outputs` is a `NamedTuple`
with a vector for each output too, with what the mixture gave for it on each timestep where
any output has a value to condition on, as a [`JointlyMixedOutputForConditioning`](@ref), so
that entry `t` of every vector is from the same timestep. The vectors of values only have
the values that are there, each in the order of its timesteps. The outputs of a timestep are
from the same model: the log density of the values is the sum over the timesteps of the
logarithm of the sum over the models of the weight of the model times the densities under it
of the values that the timestep has. A sample has a model for each timestep, sampled with
the weights, and the values of the timestep from the distributions of that model. Split with
PartitionedDistributions.jl's `pointwise_conditional_logpdfs`, as DynamicPPL.jl's
`pointwise_loglikelihoods` with `factorize = true` splits it, it gives a `NamedTuple` with a
vector for each output, with the log density of each of its values given the values of the
outputs before it on the same timestep, which add up to the log density of all the values.
Used by [`product_of_outputs`](@ref).
"""
struct ProductOfJointlyMixedOutputs{names,Toutputs<:NamedTuple{names}} <:
       Distribution{Distributions.NamedTupleVariate{names},ValueSupport}
    outputs::Toutputs
end

#The outputs of a mixture of models with more than one output are scored together, which the types of their vectors say. Vectors that never got a type have them too, of outputs without values to condition on, which either product scores as zero
function product_of_outputs(
    distributions::NamedTuple{
        names,
        <:Tuple{
            Vararg{
                AbstractVector{<:Union{JointlyMixedOutputForConditioning,AbstractNoValue}}
            },
        },
    },
    values::NamedTuple,
) where {names}
    return ProductOfJointlyMixedOutputs(distributions)
end

"""
    n_timesteps_kept(outputs)

Return how many timesteps a session kept the outputs of, from `outputs`, a tuple with the
vector of each output of a [`ProductOfJointlyMixedOutputs`](@ref), which all have an entry
for each of those timesteps. Used by its methods.
"""
n_timesteps_kept(outputs::Tuple{}) = 0
n_timesteps_kept(outputs::Tuple) = length(first(outputs))

"""
    log_weights_of_timestep(outputs_of_timestep)

Return the logarithms of the weights of the models of a [`ModelSelection`](@ref) whose
selected model a fit sums out on a timestep, from `outputs_of_timestep`, a tuple with each
output of the timestep as a session keeps it for scoring: those of the first output that
isn't a marker for no output, since every output of a timestep has the same weights. Used by
the methods of a [`ProductOfJointlyMixedOutputs`](@ref).
"""
function log_weights_of_timestep(
    outputs_of_timestep::Tuple{JointlyMixedOutputForConditioning,Vararg}
)
    return first(outputs_of_timestep).output.log_weights
end
function log_weights_of_timestep(outputs_of_timestep::Tuple{AbstractNoValue,Vararg})
    return log_weights_of_timestep(Base.tail(outputs_of_timestep))
end

"""
    add_log_densities_of_timestep(log_weights, outputs_of_timestep, values, n_values)

Return `log_weights`, a tuple with a number for each model of a [`ModelSelection`](@ref),
with the log densities under the model of the values to condition on that one timestep has
added to each, as [`add_log_densities`](@ref) adds one. `outputs_of_timestep` is a tuple
with each output of the timestep as a session keeps it for scoring, `values` a tuple with
the vector of the values to condition on of each output, and `n_values` a tuple with how
many of them each output has up to the timestep, which is where the value of the timestep
is in its vector. It goes through the outputs one at a time, and an output without a value
on the timestep adds nothing. Used by the `logpdf` of a
[`ProductOfJointlyMixedOutputs`](@ref).
"""
function add_log_densities_of_timestep(
    log_weights::Tuple, outputs_of_timestep::Tuple{}, values::Tuple{}, n_values::Tuple{}
)
    return log_weights
end
function add_log_densities_of_timestep(
    log_weights::Tuple, outputs_of_timestep::Tuple, values::Tuple, n_values::Tuple
)
    kept_output = first(outputs_of_timestep)
    log_weights_with_output = if has_value_to_condition_on(kept_output)
        add_log_densities(
            log_weights,
            kept_output.output.distributions_of_models,
            first(values)[first(n_values)],
        )
    else
        log_weights
    end
    return add_log_densities_of_timestep(
        log_weights_with_output,
        Base.tail(outputs_of_timestep),
        Base.tail(values),
        Base.tail(n_values),
    )
end

#The log density of the values of a session: for each timestep that was kept, the logarithm of the sum over the models of the weight of the model times the densities under it of the values that the timestep has
function Distributions.logpdf(
    product::ProductOfJointlyMixedOutputs{names}, values::NamedTuple{names}
) where {names}
    outputs = Tuple(product.outputs)
    values_of_outputs = Tuple(values)

    #How many values to condition on each output has up to the timestep, which is where its value of the timestep is in its vector
    n_values = map(Returns(0), outputs)
    log_density = 0.0
    for t in 1:n_timesteps_kept(outputs)
        outputs_of_timestep = map(vector -> vector[t], outputs)
        n_values = map(
            (n, kept_output) -> n + has_value_to_condition_on(kept_output),
            n_values,
            outputs_of_timestep,
        )
        log_density += logsumexp(
            add_log_densities_of_timestep(
                log_weights_of_timestep(outputs_of_timestep),
                outputs_of_timestep,
                values_of_outputs,
                n_values,
            ),
        )
    end
    return log_density
end
function Distributions.loglikelihood(
    product::ProductOfJointlyMixedOutputs{names}, values::NamedTuple{names}
) where {names}
    return logpdf(product, values)
end

#A sample of the values of a session: a model for each timestep that was kept, sampled with the weights, and the values that the timestep has from its distributions
function Base.rand(
    rng::AbstractRNG, product::ProductOfJointlyMixedOutputs{names}
) where {names}
    outputs = Tuple(product.outputs)

    #The number of the model of each timestep
    models_of_timesteps = map(1:n_timesteps_kept(outputs)) do t
        return sample_model_index_from_log_weights(
            rng, log_weights_of_timestep(map(vector -> vector[t], outputs))
        )
    end

    #The values of each output, each from the distribution of the model of its timestep
    return NamedTuple{names}(
        map(
            kept_outputs -> sample_values_of_output(rng, kept_outputs, models_of_timesteps),
            outputs,
        ),
    )
end

"""
    sample_values_of_output(rng, kept_outputs, models_of_timesteps)

Return a sample of the values to condition on of one output of a [`ModelSelection`](@ref)
whose models give more than one output, in a vector: for each timestep where the output has
a value to condition on, in `kept_outputs`, the vector of the output as a session keeps it,
a value sampled with `rng` from the distribution of the model of the timestep, whose number
is in `models_of_timesteps`. Used by `rand` of a [`ProductOfJointlyMixedOutputs`](@ref).
"""
function sample_values_of_output(
    rng::AbstractRNG,
    kept_outputs::AbstractVector,
    models_of_timesteps::AbstractVector{<:Integer},
)
    return [
        apply_to_selected(
            distribution -> rand(rng, distribution),
            kept_outputs[t].output.distributions_of_models,
            models_of_timesteps[t],
        ) for t in eachindex(kept_outputs) if has_value_to_condition_on(kept_outputs[t])
    ]
end

#The log density of each value of a session given the values of the outputs before it on the same timestep, in a vector for each output
function PartitionedDistributions.pointwise_conditional_logpdfs(
    product::ProductOfJointlyMixedOutputs{names}, values::NamedTuple{names}
) where {names}
    outputs = Tuple(product.outputs)
    values_of_outputs = Tuple(values)

    #A vector for each output, with a place for each of its values, of the type of the log density of all of them
    log_density_type = typeof(logpdf(product, values))
    pointwise = map(
        values_of_output -> Vector{log_density_type}(undef, length(values_of_output)),
        values_of_outputs,
    )

    #The values of each timestep that was kept, one output after another
    n_values = map(Returns(0), outputs)
    for t in 1:n_timesteps_kept(outputs)
        outputs_of_timestep = map(vector -> vector[t], outputs)
        n_values = map(
            (n, kept_output) -> n + has_value_to_condition_on(kept_output),
            n_values,
            outputs_of_timestep,
        )
        set_pointwise_log_densities_of_timestep!(
            pointwise,
            log_weights_of_timestep(outputs_of_timestep),
            0.0,
            outputs_of_timestep,
            values_of_outputs,
            n_values,
        )
    end
    return NamedTuple{names}(pointwise)
end

"""
    set_pointwise_log_densities_of_timestep!(pointwise, log_weights, log_density_before,
                                             outputs_of_timestep, values, n_values)

Set the log density of each value to condition on that one timestep has, given the values of
the outputs before it on the timestep, in the vector of its output in the tuple `pointwise`,
at the place of the value in the vector of its output in `values`, which `n_values` gives,
as for [`add_log_densities_of_timestep`](@ref). The log density of a value given those
before it is the log density of the values up to it together minus that of the values before
it, `log_density_before`, which is zero before the first, and `log_weights` has the
logarithm of the weight of each model times the densities under it of the values before. A
value that no model gives has a log density of `-Inf`, and leaves both as they were for the
outputs after it. Used by the method of `pointwise_conditional_logpdfs` of a
[`ProductOfJointlyMixedOutputs`](@ref).
"""
function set_pointwise_log_densities_of_timestep!(
    pointwise::Tuple{},
    log_weights::Tuple,
    log_density_before,
    outputs_of_timestep::Tuple{},
    values::Tuple{},
    n_values::Tuple{},
)
    return nothing
end
function set_pointwise_log_densities_of_timestep!(
    pointwise::Tuple,
    log_weights::Tuple,
    log_density_before,
    outputs_of_timestep::Tuple,
    values::Tuple,
    n_values::Tuple,
)
    kept_output = first(outputs_of_timestep)
    if has_value_to_condition_on(kept_output)
        log_weights_with_output = add_log_densities(
            log_weights,
            kept_output.output.distributions_of_models,
            first(values)[first(n_values)],
        )
        log_density = logsumexp(log_weights_with_output)
        first(pointwise)[first(n_values)] = log_density - log_density_before

        #The outputs after a value that some model gives are given it too
        if log_density != -Inf
            log_weights = log_weights_with_output
            log_density_before = log_density
        end
    end
    return set_pointwise_log_densities_of_timestep!(
        Base.tail(pointwise),
        log_weights,
        log_density_before,
        Base.tail(outputs_of_timestep),
        Base.tail(values),
        Base.tail(n_values),
    )
end
