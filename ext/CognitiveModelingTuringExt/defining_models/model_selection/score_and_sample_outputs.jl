### SCORING AND SAMPLING WHAT THE MODELS GIVE TOGETHER FOR AN OUTPUT ###

"""
    add_log_density(log_weight, log_density)

Return `log_weight`, the logarithm of the weight of a model of a [`ModelSelection`](@ref)
whose selected model a fit sums out, plus `log_density`, the log density of a value under
the model's distribution, or `log_weight` itself when it is `-Inf`, for a model without
weight, such as one whose parameters are invalid, whose density then adds nothing, also
when it isn't a number. The result has the number type of the sum. Used wherever the
weights of the models and the densities of values under them are added.
"""
function add_log_density(log_weight, log_density)
    sum_of_logs = log_weight + log_density
    return ifelse(
        is_minus_infinity(log_weight), oftype(sum_of_logs, log_weight), sum_of_logs
    )
end

"""
    is_minus_infinity(log_number)

Return whether `log_number`, the logarithm of a weight or of a density, is `-Inf`, from its
value alone, also for a number that carries derivatives, such as a dual number of
ForwardDiff.jl, whose `==` compares the derivatives too. Used by [`add_log_density`](@ref)
and wherever the weights of the models of a [`ModelSelection`](@ref) are checked for zero.
"""
is_minus_infinity(log_number) = isinf(log_number) & (log_number < 0)

"""
    log_density_of_mixture(mixture, value)

Return the log density of `value` under `mixture`, a [`MixtureOfOutputs`](@ref): the
logarithm of the sum of the densities of the models' distributions, each times its weight,
from the logarithms of the weights, as [`add_log_density`](@ref) adds them. Used by its
methods of `logpdf`.
"""
function log_density_of_mixture(mixture::MixtureOfOutputs, value)
    return logsumexp(
        map(
            (log_weight, distribution) ->
                add_log_density(log_weight, logpdf(distribution, value)),
            mixture.log_weights,
            mixture.distributions_of_models,
        ),
    )
end

#A number under a mixture of distributions of numbers, an array under one of distributions of arrays, and any other value, such as a NamedTuple of a choice and a response time, under the mixture of distributions which score it
function Distributions.logpdf(mixture::MixtureOfOutputs{Univariate}, value::Real)
    return log_density_of_mixture(mixture, value)
end
function Distributions.logpdf(
    mixture::MixtureOfOutputs{ArrayLikeVariate{N}}, value::AbstractArray{<:Real,N}
) where {N}
    return log_density_of_mixture(mixture, value)
end
function Distributions.logpdf(mixture::MixtureOfOutputs, value)
    return log_density_of_mixture(mixture, value)
end

#A sample from the distribution of one of the models, chosen with the weights
function Base.rand(rng::AbstractRNG, mixture::MixtureOfOutputs)
    return apply_to_selected(
        distribution -> rand(rng, distribution),
        mixture.distributions_of_models,
        sample_model_index_from_log_weights(rng, mixture.log_weights),
    )
end

"""
    apply_to_selected(apply, distributions_of_models, index)

Return `apply` of the element of the tuple `distributions_of_models` at `index`, going
through the tuple one element at a time, so that the compiler knows the types of what it can
return. Used to score and to sample the distribution of the selected model of a
[`SelectedOutput`](@ref), and to sample one of the distributions of a
[`MixtureOfOutputs`](@ref).
"""
function apply_to_selected(
    apply::F, distributions_of_models::Tuple{Any}, index::Integer
) where {F}
    return apply(first(distributions_of_models))
end
function apply_to_selected(
    apply::F, distributions_of_models::Tuple, index::Integer
) where {F}
    index == 1 && return apply(first(distributions_of_models))
    return apply_to_selected(apply, Base.tail(distributions_of_models), index - 1)
end

#The log density and the samples of the distribution of the selected model, with the same methods as for a mixture
function Distributions.logpdf(selected::SelectedOutput{Univariate}, value::Real)
    return apply_to_selected(
        distribution -> logpdf(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
function Distributions.logpdf(
    selected::SelectedOutput{ArrayLikeVariate{N}}, value::AbstractArray{<:Real,N}
) where {N}
    return apply_to_selected(
        distribution -> logpdf(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
function Distributions.logpdf(selected::SelectedOutput, value)
    return apply_to_selected(
        distribution -> logpdf(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
function Base.rand(rng::AbstractRNG, selected::SelectedOutput)
    return apply_to_selected(
        distribution -> rand(rng, distribution),
        selected.distributions_of_models,
        selected.index,
    )
end

#The size of a value is that of the values of the models' distributions, which are of one form
function Base.size(mixture::MixtureOfOutputs{<:ArrayLikeVariate})
    return size(first(mixture.distributions_of_models))
end
function Base.size(selected::SelectedOutput{<:ArrayLikeVariate})
    return size(first(selected.distributions_of_models))
end
function Base.length(mixture::MixtureOfOutputs{Multivariate})
    return length(first(mixture.distributions_of_models))
end
function Base.length(selected::SelectedOutput{Multivariate})
    return length(first(selected.distributions_of_models))
end

#The smallest and the largest value, which Turing.jl reads for a missing output that it samples as a latent variable: over the distribution of every model of a mixture, and of the distribution of the selected model
function Base.minimum(mixture::MixtureOfOutputs{Univariate})
    return minimum(map(minimum, mixture.distributions_of_models))
end
function Base.maximum(mixture::MixtureOfOutputs{Univariate})
    return maximum(map(maximum, mixture.distributions_of_models))
end
function Distributions.insupport(mixture::MixtureOfOutputs{Univariate}, value::Real)
    return any(
        distribution -> insupport(distribution, value), mixture.distributions_of_models
    )
end
function Base.minimum(selected::SelectedOutput{Univariate})
    return apply_to_selected(minimum, selected.distributions_of_models, selected.index)
end
function Base.maximum(selected::SelectedOutput{Univariate})
    return apply_to_selected(maximum, selected.distributions_of_models, selected.index)
end
function Distributions.insupport(selected::SelectedOutput{Univariate}, value::Real)
    return apply_to_selected(
        distribution -> insupport(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
