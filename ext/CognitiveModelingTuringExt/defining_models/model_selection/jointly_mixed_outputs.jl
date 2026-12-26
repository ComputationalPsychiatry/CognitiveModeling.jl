### THE OUTPUTS OF A TIMESTEP THAT ARE MIXED TOGETHER ###

#An output of a mixture with more than one output is neither scored nor sampled on its own, where it could be from another model than the other outputs of its timestep
function Distributions.logpdf(output::JointlyMixedOutput, value)
    return throw_jointly_mixed_output_on_its_own("scored")
end
function Base.rand(rng::AbstractRNG, output::JointlyMixedOutput)
    return throw_jointly_mixed_output_on_its_own("sampled")
end

"""
    throw_jointly_mixed_output_on_its_own(scored_or_sampled)

Throw the informative error for a [`JointlyMixedOutput`](@ref) that is scored or sampled on
its own, as `scored_or_sampled` says.
"""
@noinline function throw_jointly_mixed_output_on_its_own(scored_or_sampled)
    return throw(
        ArgumentError(
            "An output of a ModelSelection which a fit sums out, and whose models give more than one output, can't be $scored_or_sampled on its own: every output of a timestep is from the same model, so the outputs of a timestep are $scored_or_sampled together, as a fitted session does.",
        ),
    )
end

"""
    add_log_densities(log_weights, distributions_of_models, value)

Return `log_weights`, a tuple with a number for each model of a [`ModelSelection`](@ref),
with the log density of `value` under the model's distribution in the tuple
`distributions_of_models` added to each, as [`add_log_density`](@ref) adds it, so that a
model without weight adds nothing. From the logarithms of the weights, the outputs of a
timestep are added one after another, which gives the logarithm of the weight of each model
times the densities of the values under it: the terms of the density of the values together,
and the weights of the models given the values, before they are made to sum to one. Used to
score and to split the outputs of a timestep, to impute those that are missing, and by
[`add_known_value`](@ref).
"""
function add_log_densities(log_weights::Tuple, distributions_of_models::Tuple, value)
    return map(
        (log_weight, distribution) ->
            add_log_density(log_weight, logpdf(distribution, value)),
        log_weights,
        distributions_of_models,
    )
end
"""
    log_weights_given_values(log_weights_before, log_weights)

Return the logarithms of the weights of the models of a [`ModelSelection`](@ref) whose
selected model a fit sums out, given the values of some of its outputs on a timestep, in a
tuple: the logarithm of the probability of each model given the values, from `log_weights`,
the logarithm of each weight before them plus the log density of the values under its model,
as [`add_log_densities`](@ref) gives them, made to sum to 1 in the logarithm. Values that no
model gives leave `log_weights_before`, the logarithms of the weights before them, as they
are, where the probabilities would be zero divided by zero: the log density of such values
is `-Inf` where they are scored. Used by [`distribution_to_impute_from`](@ref).
"""
function log_weights_given_values(log_weights_before::Tuple, log_weights::Tuple)
    log_density_of_values = logsumexp(log_weights)

    #The weights as they are, with the number type of the others, when no model gives the values
    if is_minus_infinity(log_density_of_values)
        return map(
            (log_weight_before, log_weight) -> oftype(log_weight, log_weight_before),
            log_weights_before,
            log_weights,
        )
    end
    return map(log_weight -> log_weight - log_density_of_values, log_weights)
end

"""
    sample_model_index_from_log_weights(rng, log_weights)

Return the number of a model sampled with `rng`, each with the weight whose logarithm is at
its place in the tuple `log_weights`, as [`sample_model_index`](@ref) samples it from the
weights. Used to sample a [`MixtureOfOutputs`](@ref) and a
[`ProductOfJointlyMixedOutputs`](@ref).
"""
function sample_model_index_from_log_weights(rng::AbstractRNG, log_weights::Tuple)
    log_total = logsumexp(log_weights)
    return sample_model_index(
        rng, map(log_weight -> exp(log_weight - log_total), log_weights)
    )
end
