#The Distributions.jl part of the code that the test suites share: the methods of the kind of distributions which gives
#those of Distributions.jl, with three of the same form for values that aren't numbers, and the priors of the inference
#cases. It loads with Distributions.jl, so that a suite without Turing.jl can give the models its distributions too
module CommonTestFunctionalityDistributionsExt

using CognitiveModeling
using CommonTestFunctionality
using CommonTestFunctionality:
    SymbolChoiceByHand, ChoiceAndTimeByHand, RewardAndCueByHand, log_density
using Distributions
using Random: Random

## The distributions of Distributions.jl, and three of the same form, for values that aren't numbers ##
CommonTestFunctionality.bernoulli(::DistributionsJl, probability) = Bernoulli(probability)
CommonTestFunctionality.bernoulli_logit(::DistributionsJl, logit) = BernoulliLogit(logit)
function CommonTestFunctionality.normal(::DistributionsJl, mean, standard_deviation)
    return Normal(mean, standard_deviation)
end
function CommonTestFunctionality.categorical(::DistributionsJl, probabilities)
    return Categorical(probabilities)
end
function CommonTestFunctionality.independent_normals(
    ::DistributionsJl, means, standard_deviation
)
    n_means = length(means)
    identity_matrix = [row == column ? 1.0 : 0.0 for row in 1:n_means, column in 1:n_means]
    return MvNormal(means, standard_deviation^2 .* identity_matrix)
end

#A choice of :right with a probability, and :left otherwise
struct SymbolChoiceDistribution{T<:Real} <:
       Distributions.Distribution{Distributions.Univariate,Distributions.ValueSupport}
    probability_right::T
end
function Distributions.logpdf(distribution::SymbolChoiceDistribution, value::Symbol)
    return CommonTestFunctionality.log_density(
        CommonTestFunctionality.SymbolChoiceByHand(distribution.probability_right), value
    )
end
function Base.rand(rng::Random.AbstractRNG, distribution::SymbolChoiceDistribution)
    return rand(
        rng, CommonTestFunctionality.SymbolChoiceByHand(distribution.probability_right)
    )
end
function CommonTestFunctionality.symbol_choice(::DistributionsJl, probability_right)
    return SymbolChoiceDistribution(probability_right)
end

#A NamedTuple of a choice, 1 with a probability and 2 otherwise, and a time from an exponential distribution with a rate
struct ChoiceAndTimeDistribution{T<:Real} <:
       Distributions.Distribution{Distributions.Multivariate,Distributions.ValueSupport}
    probability::T
    rate::T
end
function Distributions.logpdf(distribution::ChoiceAndTimeDistribution, value::NamedTuple)
    return CommonTestFunctionality.log_density(
        CommonTestFunctionality.ChoiceAndTimeByHand(
            distribution.probability, distribution.rate
        ),
        value,
    )
end
function Base.rand(rng::Random.AbstractRNG, distribution::ChoiceAndTimeDistribution)
    return rand(
        rng,
        CommonTestFunctionality.ChoiceAndTimeByHand(
            distribution.probability, distribution.rate
        ),
    )
end
function CommonTestFunctionality.choice_and_time(::DistributionsJl, probability, rate)
    return ChoiceAndTimeDistribution(promote(probability, rate)...)
end

#The distribution of each component on its own, which are independent, so that a response with a missing component is scored by the component that is there, and its missing one imputed from its own distribution, given nothing
function components_of(distribution::ChoiceAndTimeDistribution)
    return (;
        choice=Distributions.Categorical([
            distribution.probability, 1 - distribution.probability
        ]),
        time=Distributions.Exponential(1 / distribution.rate),
    )
end
function CognitiveModeling.marginal_distribution(
    distribution::ChoiceAndTimeDistribution, ::Val{names}
) where {names}
    return Distributions.product_distribution(
        NamedTuple{names}(components_of(distribution))
    )
end
function CognitiveModeling.conditional_distribution(
    distribution::ChoiceAndTimeDistribution, ::Val{name}, known_components::NamedTuple
) where {name}
    return getfield(components_of(distribution), name)
end

#A NamedTuple of a reward, true with a probability, and a cue from a normal distribution
struct RewardAndCueDistribution{T<:Real} <:
       Distributions.Distribution{Distributions.Multivariate,Distributions.ValueSupport}
    probability::T
    cue_mean::T
    cue_noise::T
end
function written_by_hand(distribution::RewardAndCueDistribution)
    return CommonTestFunctionality.RewardAndCueByHand(
        distribution.probability, distribution.cue_mean, distribution.cue_noise
    )
end
function Distributions.logpdf(distribution::RewardAndCueDistribution, value::NamedTuple)
    return CommonTestFunctionality.log_density(written_by_hand(distribution), value)
end
function Base.rand(rng::Random.AbstractRNG, distribution::RewardAndCueDistribution)
    return rand(rng, written_by_hand(distribution))
end
function CommonTestFunctionality.reward_and_cue(
    ::DistributionsJl, probability, cue_mean, cue_noise
)
    return RewardAndCueDistribution(promote(probability, cue_mean, cue_noise)...)
end

## The priors of the inference cases ##
function CommonTestFunctionality.beta(::DistributionsJl, first_shape, second_shape)
    return Beta(first_shape, second_shape)
end
function CommonTestFunctionality.log_normal(::DistributionsJl, mean, standard_deviation)
    return LogNormal(mean, standard_deviation)
end
CommonTestFunctionality.exponential(::DistributionsJl, scale) = Exponential(scale)
function CommonTestFunctionality.product_of(::DistributionsJl, distributions)
    return product_distribution(distributions)
end
function CommonTestFunctionality.dirichlet(::DistributionsJl, concentrations)
    return Dirichlet(concentrations)
end

end
