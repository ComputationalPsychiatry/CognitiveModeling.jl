## The parameter model, and its preparation for the sessions ##

"""
    HierarchicalRegressionParameters(parameters; default_priors=DefaultRegressionPriors(),
                                     default_settings=DefaultRegressionSettings(),
                                     correlation_priors=(;),
                                     drop_missing_predictor_rows=false)
    HierarchicalRegressionParameters(regressions...; <keyword arguments>)

The parameter model of a full model which gives each parameter of every session by a
regression on columns of the table that the sessions were split from, such as the age and
the diagnosis of a participant, with varying effects, which are also called random effects.
`parameters` is a `NamedTuple` with a [`Regression`](@ref) for each parameter that
is fitted, which has the terms of its regression and their priors, or with the several
regressions that give the parameter together, as a [`CombinedRegressions`](@ref), or in an
array, a `Tuple` or a `NamedTuple` for one without a transformation. The second form takes
regressions that have a name, such as those written as a formula, whose left-hand side is
the name of the parameter. Useful for estimating the effect of a predictor on a parameter,
or the difference between groups, together with the parameters of the sessions.

# Keyword arguments
- `default_priors=DefaultRegressionPriors()`: the priors of the terms of every regression
  that are given without one, by their kind, as a [`DefaultRegressionPriors`](@ref). The
  default priors of a `Regression` are used instead, where it gives them.
- `default_settings=DefaultRegressionSettings()`: the coding of the categorical predictors
  and whether varying effects are centered, for the terms of every regression that are
  given without them, as a [`DefaultRegressionSettings`](@ref). The default settings of a
  `Regression` are used instead, where it gives them.
- `correlation_priors::NamedTuple=(;)`: the prior of the correlations between the deviations
  of the varying effects of each name, under the name, such as
  `(; participant = LKJCholeskyPrior(2.0), session = nothing)`: an
  [`LKJCholeskyPrior`](@ref), a distribution that the inference backend takes, or `nothing`
  for independent deviations. Varying effects whose name it doesn't give have the default
  prior `correlation` of `default_priors`.
- `drop_missing_predictor_rows::Bool=false`: whether a full model leaves out the sessions
  without a value of a column that the regressions read, as described below.

# Sessions without a predictor
A regression needs the value of every column that it reads in every session: its predictors,
and the columns of the levels and the groups of its varying effects. A session has no value
of a column when the column is `missing` in every one of its rows. By default that is an
error, which names the column, how many sessions have no value of it, and the first of them.
With `drop_missing_predictor_rows = true`, a full model leaves those sessions out before
anything is prepared for them, as a regression of data leaves out the rows with a missing
predictor, and says which with an info message. The sessions that are left are numbered in
their own order, and keep their data identifiers. The data of a
[`DistributionFamily`](@ref) isn't a predictor: a session without it has its value sampled.

# Correlated varying effects
The deviations of the coefficients of [`VaryingEffects`](@ref) of one name, such as
`participant`, are correlated with each other across the regressions of all parameters:
intercepts with slopes, and the varying effects of one parameter with those of another.
Their correlation matrix has the prior that `correlation_priors` gives under their name, or
else the default prior of correlations in `default_priors`, and varying effects whose
coefficients can be correlated need one of them, as every coefficient needs a prior. An
[`LKJCholeskyPrior`](@ref) with `eta = 1`, the default of brms, makes every correlation
matrix equally likely, and a larger `eta`, such as 2, makes weak correlations more likely,
which often samples better. Giving the varying effects of one parameter a name of their own
keeps them apart from the others. The varying effects of one name must be over the same
columns, and grouped by the same columns, with a correlation matrix for each group when they
are grouped. Centered varying effects aren't correlated, and a prior of their correlations
in `correlation_priors` is an error. The correlation matrix is a variable of its own, named
after the varying effects under `varying_effects`, as in
`varying_effects.participant.correlation`, and the variables of each coefficient keep their
names.

The regressions are kept in the field `parameters`, each with its terms given their default
priors and settings and those of a parameter with several in a `CombinedRegressions`, and
the default priors and settings, `correlation_priors` and `drop_missing_predictor_rows` in
fields of the same name.

A full model builds the design of every regression once, before it is made, from the table
that [`MultipleSessionsInfo`](@ref) keeps, so sessions that were prepared one at a time can
only have an intercept. The field `designs` is `nothing` until then, and afterwards has,
for each parameter, the design of its regression, or those of the regressions of a
`CombinedRegressions` in a `Tuple` or a `NamedTuple`, each with:
- `coefficient_priors` and `design_columns`: the prior of each coefficient of the intercept,
  the predictors and the interactions, and the values it is multiplied by, one for every
  session, under the name of the coefficient: 1 for the intercept, the values of a
  continuous predictor, and those of the coefficients of a categorical predictor and of an
  interaction, as [`CategoricalPredictor`](@ref) and [`Interaction`](@ref) describe them.
- `reference_levels`: the reference level of each categorical predictor, which is `nothing`
  with the coding `:full_dummy`, and under the name of an interaction those of the
  categorical predictors it was given themselves, in a `NamedTuple`.
- `levels_of_predictors`: the levels of each categorical predictor, in the order of their
  first session, in the same places. A design for the sessions of another table keeps them,
  with the reference levels, so that the coefficients stay those of the model.
- `varying_effects`: for the varying effects of each column, the prior of the standard
  deviation of the deviations of each of their coefficients, `coefficient_sd_priors`, which
  is a `NamedTuple` with the prior under the symbol name of each group when the levels are
  grouped, the values that the deviations are multiplied by, `design_columns`, the
  `reference_levels` and the `levels_of_predictors` of their predictors, whether they are
  `centered`, and `levels`. These
  have the level of every session, `level_of_each_unit`, the number of levels,
  `n_levels`, the symbol name of each level, `level_symbol_names`, and `groups`, which is
  `nothing` without groups and otherwise has the group of every level,
  `group_of_each_level`, the number of groups, `n_groups`, and the symbol name of each
  group, `group_symbol_names`. `new_levels` is `nothing`, except for the sessions of
  another table with levels that the model doesn't have, such as a new participant: it then
  has their `n_levels`, their `level_symbol_names` and their `groups` in the same way, and
  their sessions have the numbers after those of the model's levels. `correlated_rows` is
  `nothing` for independent varying effects, and otherwise has the rows of their
  coefficients among those of the correlated varying effects of their name.

The field `correlations` is `nothing` until then as well, and afterwards has, under the name
of each of the correlated varying effects, their prior, `prior`, which is a `NamedTuple`
with the prior under the symbol name of each group when the levels are grouped, the number
of their coefficients, `n_coefficients`, the regression and the name of each coefficient, in
the order of the rows and columns of the correlation matrix, `coefficient_paths`, the names
of the coefficients of each regression, as the names of a `NamedTuple` without values,
`coefficients_of_regressions`, the place of each regression among the parameters,
`places_of_regressions`, the rows of each regression's coefficients, `rows`, and their
`levels`. A regression has the name of its parameter there, and one of several the name that
its variables are under, such as `Symbol("expected_rewards.regressions[1]")`.

# Examples
```julia
using Turing
using LogExpFunctions: logistic

parameters_model = HierarchicalRegressionParameters(
    (;
        learning_rate = Regression(
            Intercept(Normal(0, 1)),
            ContinuousPredictor(:age, Normal(0, 0.5)),
            CategoricalPredictor(:diagnosis, Normal(0, 1); reference_level = "control"),
            CategoricalPredictor(:condition, Normal(0, 1)),
            Interaction((:diagnosis, :condition), Normal(0, 0.5)),
            VaryingEffects(
                :participant,
                Intercept(),
                CategoricalPredictor(:condition);
                group_by = :diagnosis,
            ),
            VaryingEffects((:id, :block), Intercept(); name = :session);
            transformation = logistic,
        ),
        inverse_temperature = Regression(
            Intercept(Normal(0, 1)),
            VaryingEffects((:id, :block), Intercept(); name = :session);
            transformation = exp,
            #Its own default prior of a varying intercept, used instead of the one below
            default_priors = DefaultRegressionPriors(;
                varying_intercept = Exponential(0.5)
            ),
        ),
    );
    default_priors = DefaultRegressionPriors(;
        varying_intercept = Exponential(1),
        varying_slope = Exponential(0.5),
        correlation = LKJCholeskyPrior(2.0),
    ),
    #The varying effects of the sessions are independent
    correlation_priors = (; session = nothing),
)
```
"""
struct HierarchicalRegressionParameters{
    Tparameters<:NamedTuple,
    Tdesigns<:Union{Nothing,NamedTuple},
    Tdefault_priors<:DefaultRegressionPriors,
    Tdefault_settings<:DefaultRegressionSettings,
    Tcorrelation_priors<:NamedTuple,
    Tcorrelations<:Union{Nothing,NamedTuple},
} <: AbstractParametersModel
    parameters::Tparameters
    designs::Tdesigns
    default_priors::Tdefault_priors
    default_settings::Tdefault_settings
    correlation_priors::Tcorrelation_priors
    correlations::Tcorrelations
    drop_missing_predictor_rows::Bool

    #Takes a regression for each parameter, or several which are combined, and gives the terms of each regression their default priors and settings, and the priors of the correlations of varying effects by their names. The designs of the regressions and the correlated varying effects aren't built yet. model_name is what the errors call the model that has the regressions, which another model that keeps its regressions in this one gives as its own name
    function HierarchicalRegressionParameters(
        parameters::NamedTuple,
        model_name::String="HierarchicalRegressionParameters";
        default_priors::DefaultRegressionPriors=DefaultRegressionPriors(),
        default_settings::DefaultRegressionSettings=DefaultRegressionSettings(),
        correlation_priors::NamedTuple=(;),
        drop_missing_predictor_rows::Bool=false,
    )
        #The regression of each parameter, or the combination of several
        parameter_names = keys(parameters)
        regressions_of_parameters = NamedTuple{parameter_names}(
            map(regression_of_parameter, parameter_names, values(parameters))
        )

        #Every regression, whichever parameter it belongs to, with the defaults of its terms
        (; regressions) = flatten_regressions(regressions_of_parameters)
        regression_names = keys(regressions)
        regressions_with_defaults = NamedTuple{regression_names}(
            map(
                (name, regression) -> with_default_priors_and_settings(
                    regression, default_priors, default_settings, name, model_name
                ),
                regression_names,
                values(regressions),
            ),
        )

        #The priors of correlations are given under the names of varying effects of the regressions
        check_correlation_priors(correlation_priors, regressions_with_defaults)

        #The regressions of each parameter again, with their defaults
        with_defaults = map(
            with_regressions,
            regressions_of_parameters,
            regroup_by_parameter(regressions_of_parameters, regressions_with_defaults),
        )
        return new{
            typeof(with_defaults),
            Nothing,
            typeof(default_priors),
            typeof(default_settings),
            typeof(correlation_priors),
            Nothing,
        }(
            with_defaults,
            nothing,
            default_priors,
            default_settings,
            correlation_priors,
            nothing,
            drop_missing_predictor_rows,
        )
    end

    #The same model with the designs of its regressions and its correlated varying effects, for the sessions it is prepared for, and with its regressions as they are prepared for them, with the values that their distribution families are conditioned on
    function HierarchicalRegressionParameters(
        parameters_model::HierarchicalRegressionParameters,
        parameters::NamedTuple,
        designs::NamedTuple,
        correlations::NamedTuple,
    )
        return new{
            typeof(parameters),
            typeof(designs),
            typeof(parameters_model.default_priors),
            typeof(parameters_model.default_settings),
            typeof(parameters_model.correlation_priors),
            typeof(correlations),
        }(
            parameters,
            designs,
            parameters_model.default_priors,
            parameters_model.default_settings,
            parameters_model.correlation_priors,
            correlations,
            parameters_model.drop_missing_predictor_rows,
        )
    end
end

#Regressions that have names are given for the parameters of those names, such as regressions written as formulas
function HierarchicalRegressionParameters(
    regression::Union{Regression,CombinedRegressions},
    regressions::Union{Regression,CombinedRegressions}...;
    keyword_arguments...,
)
    return HierarchicalRegressionParameters(
        collect_regressions_by_name((regression, regressions...)); keyword_arguments...
    )
end

"""
    PreparedHierarchicalRegressionParameters

A [`HierarchicalRegressionParameters`](@ref) that was prepared for the sessions, which has
the designs of its regressions and its correlated varying effects. The functions that run
the model take it.
"""
const PreparedHierarchicalRegressionParameters = HierarchicalRegressionParameters{
    <:NamedTuple,<:NamedTuple,<:Any,<:Any,<:Any,<:NamedTuple
}

"""
    UnpreparedHierarchicalRegressionParameters

A [`HierarchicalRegressionParameters`](@ref) as it is made, before it is prepared for the
sessions, without the designs of its regressions. The functions that run the model refuse
it.
"""
const UnpreparedHierarchicalRegressionParameters = HierarchicalRegressionParameters{
    <:NamedTuple,Nothing
}

#It gives the parameters it has regressions for
function parameter_names(parameters_model::HierarchicalRegressionParameters)
    return keys(parameters_model.parameters)
end
#A transformation that is a model of the inference backend samples the values of the sessions in its own way, by their place, so such a model only takes its own sessions in their order
function takes_other_sessions(parameters_model::HierarchicalRegressionParameters)
    return !any(has_regression_submodel, values(parameters_model.parameters))
end

"""
    has_regression_submodel(regression)

Return whether `regression`, the [`Regression`](@ref) or the [`CombinedRegressions`](@ref)
of a parameter, has a [`RegressionSubmodel`](@ref) as a transformation, its own or that of
one of the regressions of a combination. Used by [`takes_other_sessions`](@ref).
"""
function has_regression_submodel(regression::Regression)
    return regression.transformation isa RegressionSubmodel
end
function has_regression_submodel(combined_regressions::CombinedRegressions)
    return combined_regressions.transformation isa RegressionSubmodel ||
           any(has_regression_submodel, values(combined_regressions.regressions))
end

#The design of every regression is built once, when a full model is prepared, and kept in the field for the designs, with the correlated varying effects, whose coefficients come from the designs. The values that distribution families are conditioned on are read then too, and kept in the families
function prepare_parameters_model(
    parameters_model::HierarchicalRegressionParameters, sessions_info::MultipleSessionsInfo
)
    return prepare_regressions(parameters_model, sessions_info, nothing)
end

#For the sessions of another table, the design of every regression keeps the levels that it has in the model, of its categorical predictors and of its varying effects, so that the sessions get the coefficients and the deviations that were estimated for their levels
function prepare_parameters_model(
    parameters_model::HierarchicalRegressionParameters,
    sessions_info::MultipleSessionsInfo,
    prepared_before::HierarchicalRegressionParameters,
)
    #The levels to keep are in the designs that the model was prepared with
    designs_before = prepared_before.designs
    if designs_before === nothing
        throw(
            ArgumentError(
                "A HierarchicalRegressionParameters is prepared for the sessions of another table with the model as it was prepared for the sessions of the first, whose levels it keeps, but it was given one that wasn't prepared, which has no designs.",
            ),
        )
    end
    return prepare_regressions(
        parameters_model,
        sessions_info,
        flatten_by_regression(parameters_model.parameters, designs_before),
    )
end

"""
    flatten_by_regression(parameters, values_of_parameters)

Return `values_of_parameters`, a `NamedTuple` with something of the regressions of each
parameter in `parameters` under the name of the parameter, such as the designs of a prepared
[`HierarchicalRegressionParameters`](@ref), by regression: that of every regression under
its name, as [`flatten_regressions`](@ref) names them, which is what
[`regroup_by_parameter`](@ref) makes it from. Used by [`prepare_parameters_model`](@ref) for
the sessions of another table.
"""
function flatten_by_regression(parameters::NamedTuple, values_of_parameters::NamedTuple)
    names = Symbol[]
    values_of_regressions = Any[]
    for (parameter_name, regression) in pairs(parameters)
        places = places_of_regressions(Val(parameter_name), regression)
        value = getproperty(values_of_parameters, parameter_name)
        if regression isa CombinedRegressions
            append!(names, map(name_of_place, values(places)))
            append!(values_of_regressions, values(value))
        else
            push!(names, name_of_place(places))
            push!(values_of_regressions, value)
        end
    end
    return NamedTuple{Tuple(names)}(Tuple(values_of_regressions))
end

"""
    prepare_regressions(parameters_model, sessions_info, designs_of_fit)

Return `parameters_model`, a [`HierarchicalRegressionParameters`](@ref), prepared for the
sessions in `sessions_info`: with the design of every regression, from
[`build_regression_design`](@ref), the correlated varying effects, and the values of the
data of its distribution families. `designs_of_fit` is `nothing`, or, for the sessions of
another table than the model was made with, a `NamedTuple` with the design that each
regression has in the model under its name, whose levels the designs keep. Used by
[`prepare_parameters_model`](@ref).
"""
function prepare_regressions(
    parameters_model::HierarchicalRegressionParameters,
    sessions_info::MultipleSessionsInfo,
    designs_of_fit::Union{Nothing,NamedTuple},
)

    #A regression needs the value of every column that it reads in every session
    check_predictors_of_every_session(parameters_model, sessions_info)

    #The design of every regression for the sessions, under the name of the regression. A regression of a parameter has a row of its design for each session
    (; regressions) = flatten_regressions(parameters_model.parameters)
    names = keys(regressions)
    units = SessionsAsUnits(sessions_info, "HierarchicalRegressionParameters")
    designs = NamedTuple{names}(
        map(names, values(regressions)) do name, regression
            design_of_fit = if designs_of_fit === nothing
                nothing
            else
                getproperty(designs_of_fit, name)
            end
            return build_regression_design(units, regression, name, design_of_fit)
        end,
    )

    #For the sessions of another table, the levels that the model doesn't have are named
    designs_of_fit === nothing || inform_of_new_levels(designs)

    #The varying effects that are correlated across the regressions, and the designs by parameter again, each with the rows of its coefficients among the correlated ones
    correlations = build_correlated_varying_effects(
        parameters_model, designs, units.model_name
    )
    designs_of_parameters = regroup_by_parameter(
        parameters_model.parameters, with_correlated_rows(designs, correlations)
    )

    #Each regression with the values that its distribution family is conditioned on
    names_of_parameters = keys(parameters_model.parameters)
    parameters = NamedTuple{names_of_parameters}(
        map(
            (name, regression) -> with_data_values(sessions_info, regression, name),
            names_of_parameters,
            values(parameters_model.parameters),
        ),
    )
    return HierarchicalRegressionParameters(
        parameters_model, parameters, designs_of_parameters, correlations
    )
end
