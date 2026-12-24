## The terms of a regression with their default priors and settings, by name ##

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

"""
    collect_terms_by_name(terms, description)

Return `terms`, the terms given to a [`Regression`](@ref) or to
[`VaryingEffects`](@ref), as a `NamedTuple` with each term under its name, after checking
that each is an [`AbstractRegressionTerm`](@ref), that their names differ, that there is one
[`Intercept`](@ref) at most, and that each [`Interaction`](@ref) multiplies predictors among
them, or ones it was given themselves. `description` says what was given the terms, such as
`"a Regression"`, for the errors. Used by the constructors of `Regression`
and `VaryingEffects`.
"""
function collect_terms_by_name(terms::Tuple, description::String)

    #Each term must be one of the kinds of terms
    for term in terms
        if !(term isa AbstractRegressionTerm)
            throw(
                ArgumentError(
                    "The terms given to $description include $(repr(term)), which isn't a term of a regression. The terms are an Intercept, ContinuousPredictors, CategoricalPredictors, Interactions and VaryingEffects, such as ContinuousPredictor(:age, Normal(0, 1)).",
                ),
            )
        end
    end

    #Every term needs a name of its own, and there is one intercept at most
    names = map(term -> term.name, terms)
    check_unique_term_names(names, description)
    if count(term -> term isa Intercept, terms) > 1
        throw(
            ArgumentError(
                "The terms of $description include more than one Intercept, but a regression has one intercept at most.",
            ),
        )
    end
    terms_by_name = NamedTuple{names}(terms)

    #An interaction multiplies predictors among the terms
    for term in terms
        term isa Interaction && check_interaction_terms(term, terms_by_name, description)
    end
    return terms_by_name
end

"""
    check_unique_term_names(term_names, description)

Throw an informative error if two terms in `term_names`, the names of the terms given to
`description`, such as `"a Regression"`, are the same. Used by
[`collect_terms_by_name`](@ref).
"""
function check_unique_term_names(term_names, description::String)
    allunique(term_names) && return nothing
    repeated_names = unique(name for name in term_names if count(==(name), term_names) > 1)
    return throw(
        ArgumentError(
            "The terms of $description must each have a name of their own, but more than one is named $(join(repeated_names, ", ")). A term is named after its column or columns, and an interaction after its predictors, unless it is given another name, as in ContinuousPredictor(:age; name = :years).",
        ),
    )
end

"""
    check_interaction_terms(interaction, terms_by_name, description)

Throw an informative error if `interaction`, an [`Interaction`](@ref), multiplies a
predictor given by its name that isn't in `terms_by_name`, the terms given to `description`
under their names, or that isn't a [`ContinuousPredictor`](@ref) or a
[`CategoricalPredictor`](@ref) there. A predictor that the interaction was given itself
needs no term. Used by [`collect_terms_by_name`](@ref).
"""
function check_interaction_terms(
    interaction::Interaction, terms_by_name::NamedTuple, description::String
)
    for name in interaction.predictors
        name isa Symbol || continue
        if !haskey(terms_by_name, name)
            throw(
                ArgumentError(
                    "The interaction $(interaction.name) of $description multiplies $name, which isn't one of its terms. Its terms are $(keys(terms_by_name)). A predictor without a term of its own is given to the interaction itself, as in Interaction((ContinuousPredictor(:age), :diagnosis)).",
                ),
            )
        end
        term = getproperty(terms_by_name, name)
        if !(term isa Union{ContinuousPredictor,CategoricalPredictor})
            throw(
                ArgumentError(
                    "The interaction $(interaction.name) of $description multiplies $name, which is of type $(nameof(typeof(term))), but an interaction multiplies ContinuousPredictors and CategoricalPredictors.",
                ),
            )
        end
    end
    return nothing
end

"""
    describe_columns(columns)

Return how `columns`, a tuple of names, is named in an error message: as `the column age`
for one, and as `the columns (:diagnosis, :site)` for several. Used by the errors and the
warnings about the columns of a predictor, of varying effects and of groups.
"""
describe_columns(columns::Tuple{Symbol}) = "the column $(only(columns))"
describe_columns(columns::Tuple{Vararg{Symbol}}) = "the columns $columns"

"""
    select_terms(predicate, terms)

Return the terms in `terms`, a `NamedTuple` with each term under its name, for which
`predicate` is `true`, in a `NamedTuple` of the same form. Used by
[`build_regression_design`](@ref).
"""
function select_terms(predicate, terms::NamedTuple)
    names = Tuple(name for (name, term) in pairs(terms) if predicate(term))
    return NamedTuple{names}(map(name -> getproperty(terms, name), names))
end
