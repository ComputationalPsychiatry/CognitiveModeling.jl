## The terms of a regression with their default priors and settings ##

"""
    with_default_priors_and_settings(parameter_regression, model_default_priors,
                                     model_default_settings, parameter_name, model_name)

Return `parameter_regression`, the [`Regression`](@ref) of the parameter
`parameter_name`, with the terms without a prior given the default prior of their kind, and
those without a coding or a choice of centering the default settings: those of the
regression where it gives them, and otherwise those of the
[`HierarchicalRegressionParameters`](@ref), `model_default_priors` and
`model_default_settings`, as [`merge_default_priors`](@ref) and
[`merge_default_settings`](@ref) merge them. A term without a prior is an error.
`model_name` is what the errors call the model that has the regression, such as
`"HierarchicalRegressionParameters"`. Used by the constructor of
`HierarchicalRegressionParameters`.
"""
function with_default_priors_and_settings(
    parameter_regression::Regression,
    model_default_priors::DefaultRegressionPriors,
    model_default_settings::DefaultRegressionSettings,
    parameter_name::Symbol,
    model_name::String,
)
    #Correlations span the regressions, so only the model gives their default prior
    own_correlation = parameter_regression.default_priors.correlation
    if !(own_correlation isa CorrelationPriorNotGiven)
        throw(
            ArgumentError(
                "The default priors of the regression of $parameter_name give the correlations the prior $(repr(own_correlation)), but correlations are between the varying effects of one name in all the regressions, so their default prior is given to the $model_name, as in default_priors = DefaultRegressionPriors(; correlation = LKJCholeskyPrior(1.0)), and the prior of the varying effects of one name in its correlation_priors.",
            ),
        )
    end
    default_priors = merge_default_priors(
        model_default_priors, parameter_regression.default_priors
    )
    default_settings = merge_default_settings(
        model_default_settings, parameter_regression.default_settings
    )
    description = "the regression of $parameter_name"

    #The terms without a prior take the default prior of their kind, and those without a coding or a choice of centering the default ones
    terms = map(values(parameter_regression.terms)) do term
        with_prior = with_default_prior(term, default_priors)
        return with_default_settings(with_prior, default_settings, description)
    end

    #Every coefficient needs a prior
    foreach(term -> check_has_prior(term, description, model_name), terms)
    return Regression(
        parameter_regression, NamedTuple{keys(parameter_regression.terms)}(terms)
    )
end

"""
    merge_default_priors(model_default_priors, own_default_priors)

Return the default priors of one regression: each of its own, those of its
[`Regression`](@ref), that is given, and where it gives `nothing`, the one of the
[`HierarchicalRegressionParameters`](@ref), whose default prior of correlations it has.
Used by [`with_default_priors_and_settings`](@ref).
"""
function merge_default_priors(
    model_default_priors::DefaultRegressionPriors,
    own_default_priors::DefaultRegressionPriors,
)

    #Some keeps a prior that neither gives as nothing, where something would throw
    own_or_model(field) = something(
        getfield(own_default_priors, field), Some(getfield(model_default_priors, field))
    )
    return DefaultRegressionPriors(;
        intercept=own_or_model(:intercept),
        continuous_predictor=own_or_model(:continuous_predictor),
        categorical_predictor=own_or_model(:categorical_predictor),
        interaction=own_or_model(:interaction),
        varying_intercept=own_or_model(:varying_intercept),
        varying_slope=own_or_model(:varying_slope),
        correlation=model_default_priors.correlation,
    )
end
"""
    merge_default_settings(model_default_settings, own_default_settings)

Return the default settings of one regression: each of its own, those of its
[`Regression`](@ref), that is given, and where it gives `nothing`, the one of the
[`HierarchicalRegressionParameters`](@ref), and where neither gives one, the coding `:dummy`
and non-centered deviations. Used by [`with_default_priors_and_settings`](@ref).
"""
function merge_default_settings(
    model_default_settings::DefaultRegressionSettings,
    own_default_settings::DefaultRegressionSettings,
)
    return DefaultRegressionSettings(;
        coding=something(
            own_default_settings.coding, model_default_settings.coding, :dummy
        ),
        centered=something(
            own_default_settings.centered, model_default_settings.centered, false
        ),
    )
end

"""
    with_default_prior(term, default_priors)

Return `term`, a term given to a [`Regression`](@ref), with the prior of its kind
in `default_priors`, a [`DefaultRegressionPriors`](@ref), when it has no prior, and
[`VaryingEffects`](@ref) with the prior of the standard deviation of each of their terms
that has none. Terms with a prior are returned as they are. Used by
[`with_default_priors_and_settings`](@ref).
"""
function with_default_prior(
    term::Union{Intercept,ContinuousPredictor,CategoricalPredictor,Interaction},
    default_priors::DefaultRegressionPriors,
)
    term.prior === nothing || return term
    return with_prior(term, getfield(default_priors, default_prior_field(term)))
end
function with_default_prior(
    varying_effects::VaryingEffects, default_priors::DefaultRegressionPriors
)
    terms = map(values(varying_effects.terms)) do term
        term.prior === nothing || return term
        return with_prior(term, getfield(default_priors, varying_default_prior_field(term)))
    end
    return VaryingEffects(
        varying_effects.columns,
        terms...;
        group_by=varying_effects.group_by,
        centered=varying_effects.centered,
        name=varying_effects.name,
    )
end

"""
    with_default_settings(term, default_settings, description)

Return `term`, a term of `description`, such as `"the regression of learning_rate"`, with
the settings in `default_settings`, a [`DefaultRegressionSettings`](@ref) which gives each,
that it was given without: the coding of a [`CategoricalPredictor`](@ref), also of one that
an [`Interaction`](@ref) was given itself, and for [`VaryingEffects`](@ref) whether they are
centered and the coding of their categorical predictors. A term's own settings are kept,
and anything else is returned as it is. A reference level is an error when the default
coding is `:full_dummy`, which has none. Used by
[`with_default_priors_and_settings`](@ref).
"""
with_default_settings(term, ::DefaultRegressionSettings, description::String) = term
function with_default_settings(
    predictor::CategoricalPredictor,
    default_settings::DefaultRegressionSettings,
    description::String,
)
    predictor.coding === nothing || return predictor

    #The coding with a coefficient for every level has no reference level
    if default_settings.coding === :full_dummy && predictor.reference_level !== nothing
        throw(
            ArgumentError(
                "The categorical predictor $(predictor.name) of $description has the reference level $(repr(predictor.reference_level)), but it takes the coding :full_dummy from the DefaultRegressionSettings, which has a coefficient for every level and no reference level. Give the predictor a coding of its own, such as coding = :dummy.",
            ),
        )
    end
    return CategoricalPredictor(
        predictor.columns,
        predictor.prior;
        reference_level=predictor.reference_level,
        coding=default_settings.coding,
        name=predictor.name,
        preprocessing=predictor.preprocessing,
    )
end
function with_default_settings(
    interaction::Interaction,
    default_settings::DefaultRegressionSettings,
    description::String,
)
    predictors = map(
        predictor -> with_default_settings(predictor, default_settings, description),
        interaction.predictors,
    )
    return Interaction(predictors, interaction.prior; name=interaction.name)
end
function with_default_settings(
    varying_effects::VaryingEffects,
    default_settings::DefaultRegressionSettings,
    description::String,
)
    terms = map(
        term -> with_default_settings(term, default_settings, description),
        values(varying_effects.terms),
    )
    return VaryingEffects(
        varying_effects.columns,
        terms...;
        group_by=varying_effects.group_by,
        centered=something(varying_effects.centered, default_settings.centered),
        name=varying_effects.name,
    )
end

"""
    default_prior_field(term)

Return the name of the field of a [`DefaultRegressionPriors`](@ref) with the default prior
of `term`, a term of a [`Regression`](@ref) other than [`VaryingEffects`](@ref),
such as `:continuous_predictor` for a [`ContinuousPredictor`](@ref). Used by
[`with_default_prior`](@ref) and [`check_has_prior`](@ref).
"""
default_prior_field(::Intercept) = :intercept
default_prior_field(::ContinuousPredictor) = :continuous_predictor
default_prior_field(::CategoricalPredictor) = :categorical_predictor
default_prior_field(::Interaction) = :interaction

"""
    varying_default_prior_field(term)

Return the name of the field of a [`DefaultRegressionPriors`](@ref) with the default prior
of the standard deviation of `term`, a term of [`VaryingEffects`](@ref):
`:varying_intercept` for an [`Intercept`](@ref), and `:varying_slope` for a predictor or an
[`Interaction`](@ref). Used by [`with_default_prior`](@ref) and [`check_has_prior`](@ref).
"""
varying_default_prior_field(::Intercept) = :varying_intercept
function varying_default_prior_field(
    ::Union{ContinuousPredictor,CategoricalPredictor,Interaction}
)
    return :varying_slope
end

"""
    check_has_prior(term, description, model_name)

Throw an informative error if `term`, a term of `description`, such as
`"the regression of learning_rate"`, after it was given the default priors, has no prior,
or if a term of [`VaryingEffects`](@ref) has none, naming the field of
[`DefaultRegressionPriors`](@ref) that would give it one, and the model that takes the
default priors, `model_name`. Used by [`with_default_priors_and_settings`](@ref).
"""
function check_has_prior(
    term::Union{Intercept,ContinuousPredictor,CategoricalPredictor,Interaction},
    description::String,
    model_name::String,
)
    term.prior === nothing || return nothing
    field = default_prior_field(term)
    return throw(
        ArgumentError(
            "The term $(term.name) of $description has no prior. Give it one, as in ContinuousPredictor(:age, Normal(0, 1)), or give default_priors = DefaultRegressionPriors(; $field = Normal(0, 1)) to the $model_name, or to the Regression, for every term of its kind without one.",
        ),
    )
end
function check_has_prior(
    varying_effects::VaryingEffects, description::String, model_name::String
)
    for term in values(varying_effects.terms)
        term.prior === nothing || continue
        field = varying_default_prior_field(term)
        throw(
            ArgumentError(
                "The term $(term.name) of the varying effects $(varying_effects.name) of $description has no prior. Give it the prior of the standard deviation of its deviations, as in Intercept(Exponential(1)), or give default_priors = DefaultRegressionPriors(; $field = Exponential(1)) to the $model_name, or to the Regression, for every term of its kind without one.",
            ),
        )
    end
    return nothing
end

"""
    with_prior(term, prior)

Return `term` with `prior` as its prior, and its other settings as they are. Used by
[`with_default_prior`](@ref) and the StatsModels.jl extension.
"""
with_prior(term::Intercept, prior) = Intercept(prior; name=term.name)
function with_prior(term::ContinuousPredictor, prior)
    return ContinuousPredictor(
        term.columns, prior; name=term.name, preprocessing=term.preprocessing
    )
end
function with_prior(term::CategoricalPredictor, prior)
    return CategoricalPredictor(
        term.columns,
        prior;
        reference_level=term.reference_level,
        coding=term.coding,
        name=term.name,
        preprocessing=term.preprocessing,
    )
end
function with_prior(term::Interaction, prior)
    return Interaction(term.predictors, prior; name=term.name)
end
