### A DOWNSTREAM MODEL THAT REGRESSES DATA ON WHAT THE SESSIONS DID ###

"""
    NAME_OF_REGRESSION_DOWNSTREAM_MODEL

The name that the errors of the functions which a [`RegressionDownstreamModel`](@ref)
shares with [`HierarchicalRegressionParameters`](@ref) call the model.
"""
const NAME_OF_REGRESSION_DOWNSTREAM_MODEL = "RegressionDownstreamModel"

#The regressions are kept as HierarchicalRegressionParameters keeps the regressions of parameters, and prepared and run with the same functions: their terms, priors, designs, varying effects and their correlations are those of a regression of a parameter. What differs is that a design has a row for each timestep of each session, that a predictor can be what the sessions give when the model runs, and that the outcome of a regression is the distribution of a measurement in the data
"""
    RegressionDownstreamModel(regressions...; <keyword arguments>)
    RegressionDownstreamModel(regressions::NamedTuple; <keyword arguments>)

A downstream model which regresses measurements in the data on what the sessions did. Each
[`Regression`](@ref CognitiveModeling.Regression) gives the distribution of one
measurement, with a row for each timestep of each session, or, for those given as
`per_session`, with a row for each session. The regressions are fitted with the parameters
of the sessions, in one model, so the uncertainty of what the cognitive model did is in
their coefficients.

A regression is written as for a [`HierarchicalRegressionParameters`](@ref), with terms or
with a formula, and is named after its measurement: the name on the left of a formula, its
`name`, or the name that it has in a `NamedTuple`. Its `transformation` is a
[`DistributionFamily`](@ref), which gives the distribution of the measurement from the
outcome of the regression, as
`DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1)))` does for a
normal distribution around the outcome. The measurement is the column of the table with the
name of the regression, the column that the family names as its `data`, or a vector that it
has as its `data`, with a value for every timestep of every session. A timestep without a
measurement, where the column has one of the family's `missing_data_values`, by default
`missing`, has no row in the regression, with a warning unless `impute_missing_data` is
`false`, and has one, with its measurement sampled, when it is `true`.

A predictor is a column of the table that the sessions were split from, with the value of
the timestep's row, or what the sessions give when the model runs, named as the cognitive
model names it: a state after the timestep, an observation that it received or an action
that it gave on it, or a parameter of the session.
- A [`ContinuousPredictor`](@ref) can be any of them, or what its function makes of
  several, as in `ContinuousPredictor((:reward, :expected_reward), Normal(0, 1);
  name = :surprise, preprocessing = (rewards, expected_rewards) ->
  abs.(rewards .- expected_rewards))`.
- A [`CategoricalPredictor`](@ref) can be what the sessions give, with the levels that it
  is given as `levels`, also with a preprocessing or of several columns, of the table and
  of the sessions. Without them, a predictor of one column has the possible values of its
  [`Domain`](@ref) as its levels, in their order, when the cognitive model gives them, as
  `state_domains` gives those of a state.
- A state or a parameter of the environment model is a predictor under its name with the
  prefix `environment__`, as in `ContinuousPredictor(:environment__volatility,
  Normal(0, 1))`, continuous or categorical as one of the cognitive model. When a state of
  it is read, the sessions of the full model include their environment, as
  [`SessionInfo`](@ref) describes for sessions that save the trajectories of their
  environment, and the environment model then needs its parameters.
- The levels of [`VaryingEffects`](@ref) and their groups are read from columns of the
  table.
- The states of a submodel are under the name of the submodel, in a `NamedTuple`, which
  the `preprocessing` of a predictor takes its part of, as in
  `ContinuousPredictor(:perception, Normal(0, 1); name = :expected_reward,
  preprocessing = states -> map(state -> state.expected_reward, states))`.
- The state of one of the models of a [`ModelSelection`](@ref) whose selected model the
  fit sums out can't be a predictor.

A regression needs a value of every predictor in every row that it has, and a row without
one is left out, with a warning unless `drop_missing_predictor_rows` is `true`, or is an
error when it is `false`. The sessions of the full model save the states, the observations
and the actions that the regressions read, and the states of the environment model, with a
warning when they weren't made to.

The variables of each regression are named under its name, as those of the regression of a
parameter are, and the full model has them under `downstream_model`, as in
`downstream_model.rating.coef`. The model returns the values of each measurement under its
name, for the rows of its regression, in the order of the sessions and of their timesteps.

For the sessions of a new table, from [`condition_sessions`](@ref), the model keeps the
levels of its categorical predictors and the levels and the groups of its varying effects,
as a [`HierarchicalRegressionParameters`](@ref) does: the table can have fewer of them, in
any order, and a level of varying effects that the model doesn't have gets deviations of its
own.

# Keyword arguments
- `per_session=(;)`: the regressions with a row for each session, where those given first
  have a row for each timestep: a `Regression`, several in a tuple, or a `NamedTuple` of
  them under the names of their measurements. The measurement of such a regression has one
  value in each session, and so has each column of the table that it reads. A parameter of
  the session is a predictor as it is. A state, an observation or an action is the vector
  of its values over the timesteps of the session, which the `preprocessing` of its
  predictor makes a number of, as in `ContinuousPredictor(:expected_reward, Normal(0, 1);
  preprocessing = trajectories -> last.(trajectories))` for its value after the last
  timestep. A measurement that such a regression samples is named after its session, as in
  `downstream_model.symptoms.sessions[3].imputed`.
- `default_priors=DefaultRegressionPriors()`: the priors of the terms that have none of
  their own, as for [`HierarchicalRegressionParameters`](@ref).
- `default_settings=DefaultRegressionSettings()`: the settings of the terms that have none.
- `correlation_priors=(;)`: the priors of the correlations of varying effects, under their
  names.
- `impute_missing_data=nothing`: whether a timestep without a measurement has a row in the
  regression, with its measurement sampled from the regression, in a variable of its own
  which is named after its session and its timestep, as in
  `downstream_model.rating.sessions[3].timesteps[2].imputed`. With `true`, every timestep
  has a row, and every session in a regression with a row for each session, and the
  measurements of a new table are predicted by giving the table with the measurement
  missing, as [`sampled_downstream_values`](@ref) describes. With `false`, a timestep
  without a measurement has no row, and by default it has none either, with a warning that
  says how many timesteps have none, since a missing measurement can be meant, as a rating
  asked for on some trials only, or a mistake in the data.
- `drop_missing_predictor_rows=nothing`: whether a timestep without a value of a predictor
  is left out of the regression that reads it. By default it is, with a warning that says
  how many are, with `true` without the warning, and with `false` it is an error. A
  predictor has no value where its column of the table is `missing` in the row of the
  timestep, and where it is an observation or an action that is missing on the timestep and
  isn't imputed. In a regression with a row for each session, a session has no value of a
  column that is `missing` in every one of its rows.

# Examples
```jldoctest
julia> using CognitiveModeling: Regression

julia> using Distributions: Normal, Exponential

julia> downstream_model = RegressionDownstreamModel(
           Regression(
               Intercept(Normal(0, 1)),
               ContinuousPredictor(:expected_reward, Normal(0, 1));
               name = :rating,
               transformation = DistributionFamily(
                   Normal, (; mean = RegressionOutcome(), sd = Exponential(1))
               ),
           ),
       );

julia> keys(downstream_model.regressions.parameters)
(:rating,)
```
"""
struct RegressionDownstreamModel{
    Tregressions<:HierarchicalRegressionParameters,
    Tnames_per_session<:Tuple{Vararg{Symbol}},
    Tunits<:Union{Nothing,NamedTuple},
} <: AbstractDownstreamModel
    #The regressions, kept in a HierarchicalRegressionParameters, whose field parameters has the regression of each measurement under its name
    regressions::Tregressions
    #The names of the regressions with a row for each session, where the others have a row for each timestep
    names_per_session::Tnames_per_session
    impute_missing_data::Union{Nothing,Bool}
    #For each regression, the session of each of its rows and its timestep, or nothing for the timesteps of a regression with a row for each session. It is nothing until the model is prepared
    units::Tunits

    #Checks that each measurement has one regression which gives its distribution, and keeps the regressions as a HierarchicalRegressionParameters does, which gives their terms their default priors and settings: those with a row for each timestep, and after them those with a row for each session
    function RegressionDownstreamModel(
        regressions::NamedTuple;
        per_session=(;),
        default_priors::DefaultRegressionPriors=DefaultRegressionPriors(),
        default_settings::DefaultRegressionSettings=DefaultRegressionSettings(),
        correlation_priors::NamedTuple=(;),
        impute_missing_data::Union{Nothing,Bool}=nothing,
        drop_missing_predictor_rows::Union{Nothing,Bool}=nothing,
    )
        regressions_per_session = regressions_by_measurement(per_session)
        check_one_regression_of_each_measurement(regressions, regressions_per_session)
        every_regression = merge(regressions, regressions_per_session)
        foreach(
            check_is_regression_of_measurement,
            keys(every_regression),
            values(every_regression),
        )
        kept_regressions = HierarchicalRegressionParameters(
            every_regression,
            NAME_OF_REGRESSION_DOWNSTREAM_MODEL;
            default_priors,
            default_settings,
            correlation_priors,
            drop_missing_predictor_rows,
        )
        names_per_session = keys(regressions_per_session)
        return new{typeof(kept_regressions),typeof(names_per_session),Nothing}(
            kept_regressions, names_per_session, impute_missing_data, nothing
        )
    end

    #The same model prepared for the sessions: its regressions with their designs and their measurements, and the session and the timestep of each row of each regression
    function RegressionDownstreamModel(
        downstream_model::RegressionDownstreamModel,
        prepared_regressions::HierarchicalRegressionParameters,
        units::NamedTuple,
    )
        return new{
            typeof(prepared_regressions),
            typeof(downstream_model.names_per_session),
            typeof(units),
        }(
            prepared_regressions,
            downstream_model.names_per_session,
            downstream_model.impute_missing_data,
            units,
        )
    end
end

#Regressions that have names are given for the measurements of those names, such as regressions written as formulas
function RegressionDownstreamModel(regressions::Regression...; keyword_arguments...)
    return RegressionDownstreamModel(
        collect_regressions_of_measurements(regressions); keyword_arguments...
    )
end

"""
    PreparedRegressionDownstreamModel

A [`RegressionDownstreamModel`](@ref) that was prepared for the sessions, whose regressions
have their designs and their correlated varying effects, and which has the session and the
timestep of each row of each regression. The functions that run the model take it.
"""
const PreparedRegressionDownstreamModel = RegressionDownstreamModel{
    <:PreparedHierarchicalRegressionParameters,<:Tuple{Vararg{Symbol}},<:NamedTuple
}

"""
    UnpreparedRegressionDownstreamModel

A [`RegressionDownstreamModel`](@ref) as it is made, before it is prepared for the sessions,
without the rows of its regressions. The functions that run the model refuse it.
"""
const UnpreparedRegressionDownstreamModel = RegressionDownstreamModel{
    <:HierarchicalRegressionParameters,<:Tuple{Vararg{Symbol}},Nothing
}

"""
    check_is_regression_of_measurement(name, regression)

Throw an `ArgumentError` unless `regression`, what a [`RegressionDownstreamModel`](@ref)
was given for the measurement `name`, is one [`Regression`](@ref) without another name than
`name`, whose transformation is a [`DistributionFamily`](@ref), which gives the
distribution of the measurement. Used by the constructor of `RegressionDownstreamModel`.
"""
function check_is_regression_of_measurement(name::Symbol, regression::Regression)
    #A name of its own, as from the left-hand side of a formula, is the name it is given under
    if !(regression.name === nothing || regression.name === name)
        throw(
            ArgumentError(
                "RegressionDownstreamModel was given the regression of $(regression.name) for the measurement $name. The name of a Regression, which the left-hand side of a formula gives, must be the name it is given under.",
            ),
        )
    end
    regression.transformation isa DistributionFamily && return nothing
    return throw(
        ArgumentError(
            "The regression of $name in a RegressionDownstreamModel gives the distribution of a measurement, so its transformation is a DistributionFamily, such as DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))) for a normal distribution around the outcome of the regression, but it is $(repr(regression.transformation)).",
        ),
    )
end
function check_is_regression_of_measurement(name::Symbol, given)
    return throw(
        ArgumentError(
            "A RegressionDownstreamModel takes one Regression for each measurement, but for $name it was given a $(nameof(typeof(given))).",
        ),
    )
end

"""
    regressions_by_measurement(per_session)

Return `per_session`, the regressions with a row for each session that a
[`RegressionDownstreamModel`](@ref) was given, in a `NamedTuple` with each under the name of
its measurement: a `NamedTuple` as it is, and a [`Regression`](@ref), or several in a tuple
or a vector, as [`collect_regressions_of_measurements`](@ref) names them. Anything else is
an informative error. Used by the constructor of `RegressionDownstreamModel`.
"""
regressions_by_measurement(per_session::NamedTuple) = per_session
function regressions_by_measurement(per_session::Regression)
    return collect_regressions_of_measurements((per_session,))
end
function regressions_by_measurement(
    per_session::Union{Tuple{Vararg{Regression}},AbstractVector{<:Regression}}
)
    return collect_regressions_of_measurements(Tuple(per_session))
end
function regressions_by_measurement(per_session)
    return throw(
        ArgumentError(
            "The per_session of a RegressionDownstreamModel has its regressions with a row for each session: a Regression, several in a tuple, or a NamedTuple of them under the names of their measurements, but it was given a $(nameof(typeof(per_session))).",
        ),
    )
end

"""
    check_one_regression_of_each_measurement(regressions, regressions_per_session)

Throw an `ArgumentError` if a [`RegressionDownstreamModel`](@ref) was given no regression,
or a measurement has one in `regressions`, those with a row for each timestep, and one in
`regressions_per_session`, those with a row for each session, both `NamedTuple`s under the
names of the measurements. Used by the constructor of `RegressionDownstreamModel`.
"""
function check_one_regression_of_each_measurement(
    regressions::NamedTuple, regressions_per_session::NamedTuple
)
    if isempty(regressions) && isempty(regressions_per_session)
        throw(
            ArgumentError(
                "A RegressionDownstreamModel needs a regression: one with a row for each timestep, given first, or one with a row for each session, given as per_session.",
            ),
        )
    end
    repeated_names = intersect(keys(regressions), keys(regressions_per_session))
    isempty(repeated_names) && return nothing
    return throw(
        ArgumentError(
            "RegressionDownstreamModel was given a regression of $(join(repeated_names, ", ", " and ")) with a row for each timestep and another with a row for each session. Each measurement has one regression.",
        ),
    )
end

"""
    collect_regressions_of_measurements(regressions)

Return `regressions`, a tuple of [`Regression`](@ref)s, in a `NamedTuple` with each under
its name, the name of its measurement, and those that a `Regression` with several names
stands for under theirs, as [`collect_regressions_by_name`](@ref) does. One without a name,
and a name that is given twice, are informative errors. Used by the constructor of
[`RegressionDownstreamModel`](@ref) that takes regressions without the names of their
measurements.
"""
function collect_regressions_of_measurements(regressions::Tuple{Vararg{Regression}})
    isempty(regressions) && return (;)

    #A regression without a name has no measurement
    if any(regression -> regression.name === nothing, regressions)
        throw(
            ArgumentError(
                "RegressionDownstreamModel was given a Regression without a name. Give it under the name of its measurement in a NamedTuple, as in (; rating = Regression(Intercept(Normal(0, 1)); transformation = DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))))), or give it the name itself, as in name = :rating, or by the left-hand side of a formula.",
            ),
        )
    end

    #Each measurement has one regression
    names = collect(
        Iterators.flatten(
            map(
                regression ->
                    regression.name isa Symbol ? (regression.name,) : regression.name,
                regressions,
            ),
        ),
    )
    repeated_names = unique(name for name in names if count(==(name), names) > 1)
    if !isempty(repeated_names)
        throw(
            ArgumentError(
                "RegressionDownstreamModel was given more than one regression of $(join(repeated_names, ", ", " and ")). Each measurement has one regression.",
            ),
        )
    end
    return collect_regressions_by_name(regressions)
end
