### THE PRIORS OF CORRELATIONS, AND THE DEFAULT PRIORS AND SETTINGS OF A REGRESSION ###

"""
    LKJCholeskyPrior(eta)

The prior of the correlations between the deviations of the coefficients of
[`VaryingEffects`](@ref) of one name in a [`HierarchicalRegressionParameters`](@ref): an
LKJ distribution with the shape `eta` over their correlation matrix, sampled as the
matrix's Cholesky factor, with a row and a column for each coefficient, which the model
counts when it is prepared for the sessions. Each inference backend makes a distribution of
its own from it, such as `LKJCholesky` of Distributions.jl. It is given in the
`correlation_priors` of a `HierarchicalRegressionParameters`, or as the default prior
`correlation` of a [`DefaultRegressionPriors`](@ref). `eta` is kept in a field of the same
name, and must be positive.

With `eta = 1`, every correlation matrix is equally likely, as with the default prior of
brms. For two coefficients, this is flat, a uniform prior of their correlation between -1
and 1, but with more coefficients, each correlation's prior narrows around 0. A larger
`eta` makes weak correlations more likely, and a smaller one strong correlations. Since the
data of a study often say little about the correlations, a weakly informative prior, such as
`eta = 2`, often samples better than `eta = 1`, and is often the better choice.

# Examples
```jldoctest
julia> LKJCholeskyPrior(2.0).eta
2.0
```
"""
struct LKJCholeskyPrior{Teta<:Real}
    eta::Teta

    #Takes the shape, which must be positive
    function LKJCholeskyPrior(eta::Real)
        if !(eta > 0)
            throw(
                ArgumentError(
                    "The shape eta of an LKJCholeskyPrior must be positive, but it is $eta."
                ),
            )
        end
        return new{typeof(eta)}(eta)
    end
end

"""
    CorrelationPriorNotGiven()

The marker of a [`DefaultRegressionPriors`](@ref) that isn't given a default prior of
correlations, `correlation`, which differs from `nothing`, which is given for independent
varying effects. Used by `DefaultRegressionPriors`,
[`with_default_priors_and_settings`](@ref) and [`build_correlated_block`](@ref).
"""
struct CorrelationPriorNotGiven end

"""
    DefaultRegressionPriors(; intercept=nothing, continuous_predictor=nothing,
                            categorical_predictor=nothing, interaction=nothing,
                            varying_intercept=nothing, varying_slope=nothing,
                            correlation)

The priors of the terms of a regression that are given without one, by their kind:
`intercept` for an [`Intercept`](@ref), `continuous_predictor` for a
[`ContinuousPredictor`](@ref), `categorical_predictor` for a [`CategoricalPredictor`](@ref)
and `interaction` for an [`Interaction`](@ref), and for the terms of
[`VaryingEffects`](@ref) the priors of the standard deviations of their deviations,
`varying_intercept` for an `Intercept` and `varying_slope` for a predictor or an
interaction. A [`HierarchicalRegressionParameters`](@ref) takes them for the regressions of
all its parameters, and a [`Regression`](@ref) for its own terms, which then have
its default priors where it gives one, and those of the `HierarchicalRegressionParameters`
where it gives `nothing`. A term without a prior of its own or a default one is an error.
Each prior is kept in a field of the same name.

`correlation` is the default prior of the correlations between the deviations of the
coefficients of `VaryingEffects` of one name, across the regressions of all parameters, as
`HierarchicalRegressionParameters` describes: an [`LKJCholeskyPrior`](@ref), a distribution
that the inference backend takes, or `nothing` for independent deviations. Unless it is
given, varying effects whose coefficients can be correlated need a prior of their own in the
`correlation_priors` of the `HierarchicalRegressionParameters`. Correlations span the
regressions, so only the default priors of the `HierarchicalRegressionParameters` can give
it, and those of a `Regression` that give it are an error.

# Examples
```jldoctest
julia> using CognitiveModeling: Regression

julia> using Distributions: Normal, Exponential

julia> learning_rate = Regression(Intercept(Normal(0, 1)), ContinuousPredictor(:age), VaryingEffects(:participant, Intercept()); default_priors = DefaultRegressionPriors(; continuous_predictor = Normal(0, 0.5)));

julia> parameters_model = HierarchicalRegressionParameters((; learning_rate); default_priors = DefaultRegressionPriors(; continuous_predictor = Normal(0, 1), varying_intercept = Exponential(1)));

julia> terms = parameters_model.parameters.learning_rate.terms;

julia> terms.age.prior == Normal(0, 0.5), terms.participant.terms.intercept.prior == Exponential(1)
(true, true)
```
"""
struct DefaultRegressionPriors{
    Tintercept,
    Tcontinuous_predictor,
    Tcategorical_predictor,
    Tinteraction,
    Tvarying_intercept,
    Tvarying_slope,
    Tcorrelation,
}
    intercept::Tintercept
    continuous_predictor::Tcontinuous_predictor
    categorical_predictor::Tcategorical_predictor
    interaction::Tinteraction
    varying_intercept::Tvarying_intercept
    varying_slope::Tvarying_slope
    correlation::Tcorrelation

    #Takes the prior of each kind of term, with no prior for a kind that isn't given one, and the default prior of correlations, which is marked as not given unless it is
    function DefaultRegressionPriors(;
        intercept=nothing,
        continuous_predictor=nothing,
        categorical_predictor=nothing,
        interaction=nothing,
        varying_intercept=nothing,
        varying_slope=nothing,
        correlation=CorrelationPriorNotGiven(),
    )
        return new{
            typeof(intercept),
            typeof(continuous_predictor),
            typeof(categorical_predictor),
            typeof(interaction),
            typeof(varying_intercept),
            typeof(varying_slope),
            typeof(correlation),
        }(
            intercept,
            continuous_predictor,
            categorical_predictor,
            interaction,
            varying_intercept,
            varying_slope,
            correlation,
        )
    end
end

"""
    DefaultRegressionSettings(; coding=nothing, centered=nothing)

The settings of the terms of a regression that are given without them: `coding`, the coding
of the levels of a [`CategoricalPredictor`](@ref), which is `:dummy`, `:effects` or
`:full_dummy`, and `centered`, whether the deviations of [`VaryingEffects`](@ref) are
sampled from their normal distribution directly. A
[`HierarchicalRegressionParameters`](@ref) takes them for the regressions of all its
parameters, and a [`Regression`](@ref) for its own terms, which then have its
settings where it gives one, and those of the `HierarchicalRegressionParameters` where it
gives `nothing`. A setting that neither gives is `:dummy` for the coding and `false` for
`centered`. A term's own setting is used when it has one. Each setting is kept in a field of
the same name.

# Examples
```jldoctest
julia> using CognitiveModeling: Regression

julia> using Distributions: Normal, Exponential

julia> learning_rate = Regression(Intercept(Normal(0, 1)), CategoricalPredictor(:diagnosis, Normal(0, 1)), VaryingEffects(:participant, Intercept(Exponential(1))); default_settings = DefaultRegressionSettings(; centered = true));

julia> parameters_model = HierarchicalRegressionParameters((; learning_rate); default_settings = DefaultRegressionSettings(; coding = :effects));

julia> terms = parameters_model.parameters.learning_rate.terms;

julia> terms.diagnosis.coding, terms.participant.centered
(:effects, true)
```
"""
struct DefaultRegressionSettings{
    Tcoding<:Union{Nothing,Symbol},Tcentered<:Union{Nothing,Bool}
}
    coding::Tcoding
    centered::Tcentered

    #Takes the coding of categorical predictors and whether varying effects are centered, with nothing for a setting that isn't given, and checks a coding that is. The keyword form below calls this one, which has a type parameter for each setting, so that the compiler knows the type of the settings from the types of the arguments
    function DefaultRegressionSettings(
        coding::Tcoding, centered::Tcentered
    ) where {Tcoding<:Union{Nothing,Symbol},Tcentered<:Union{Nothing,Bool}}
        coding === nothing || check_coding(coding, "a DefaultRegressionSettings")
        return new{Tcoding,Tcentered}(coding, centered)
    end
end
function DefaultRegressionSettings(;
    coding::Union{Nothing,Symbol}=nothing, centered::Union{Nothing,Bool}=nothing
)
    return DefaultRegressionSettings(coding, centered)
end
