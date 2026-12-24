## A downstream model that regresses data on what the sessions did ##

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
outcome of the regression, as `DistributionFamily(Normal, (; mean = RegressionOutcome(),
sd = Exponential(1)))` does for a normal distribution around the outcome. The measurement
is the column of the table with the name of the regression, the column that the family
names as its `data`, or a vector that it has as its `data`, with a value for every timestep
of every session. A timestep without a measurement, where the column has one of the
family's `missing_data_values`, by default `missing`, has no row in the regression, unless
`impute_missing_data` is `true`.

A predictor is a column of the table that the sessions were split from, with the value of
the timestep's row, or what the sessions give when the model runs, named as the cognitive
model names it: a state after the timestep, an observation that it received or an action
that it gave on it, or a parameter of the session.
- A [`ContinuousPredictor`](@ref) can be any of them, or what its function makes of
  several, as in `ContinuousPredictor((:reward, :expected_reward), Normal(0, 1);
  name = :surprise, preprocessing = (rewards, expected_rewards) ->
  abs.(rewards .- expected_rewards))`.
- A [`CategoricalPredictor`](@ref) of one column can be what the sessions give when the
  cognitive model gives the values that it can take, the possible values of its
  [`Domain`](@ref), as `state_domains` gives those of a state. They are its levels, in
  their order.
- The levels of [`VaryingEffects`](@ref) and their groups are read from columns of the
  table.
- The states of a submodel are under the name of the submodel, in a `NamedTuple`, which
  the `preprocessing` of a predictor takes its part of, as in
  `ContinuousPredictor(:perception, Normal(0, 1); name = :expected_reward,
  preprocessing = states -> map(state -> state.expected_reward, states))`.
- The state of one of the models of a [`ModelSelection`](@ref) whose selected model the
  fit sums out can't be a predictor.

A regression needs a value of every predictor in every row that it has, unless
`drop_missing_predictor_rows` is `true`. The sessions of the full model save the states,
the observations and the actions that the regressions read, with a warning when they
weren't made to.

The variables of each regression are named under its name, as those of the regression of a
parameter are, and the full model has them under `downstream_model`, as in
`downstream_model.rating.coef`. The model returns the values of each measurement under its
name, for the rows of its regression, in the order of the sessions and of their timesteps.

For the sessions of another table, from [`condition_sessions`](@ref), the model keeps the
levels of its categorical predictors and the levels and the groups of its varying effects,
as a [`HierarchicalRegressionParameters`](@ref) does: the table can have fewer of them, in
any order, and a level of varying effects that the model doesn't have gets deviations of
its own.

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
- `impute_missing_data=false`: whether a timestep without a measurement has a row in the
  regression, with its measurement sampled from the regression, in a variable of its own
  which is named after its session and its timestep, as in
  `downstream_model.rating.sessions[3].timesteps[2].imputed`. Every timestep then has a
  row, and every session in a regression with a row for each session. With it, the
  measurements of another table are predicted by giving the table with the measurement
  missing, as [`predict_downstream_values`](@ref) describes.
- `drop_missing_predictor_rows=false`: whether a timestep without a value of a predictor
  is left out of the regression that reads it, with an info message that says how many
  are, where it is an error by default. A predictor has no value where its column of the
  table is `missing` in the row of the timestep, and where it is an observation or an
  action that is missing on the timestep and isn't imputed. In a regression with a row for
  each session, a session has no value of a column that is `missing` in every one of its
  rows.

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
    impute_missing_data::Bool
    #For each regression, the session of each of its rows and its timestep, or nothing for the timesteps of a regression with a row for each session. It is nothing until the model is prepared
    units::Tunits

    #Checks that each measurement has one regression which gives its distribution, and keeps the regressions as a HierarchicalRegressionParameters does, which gives their terms their default priors and settings: those with a row for each timestep, and after them those with a row for each session
    function RegressionDownstreamModel(
        regressions::NamedTuple;
        per_session=(;),
        default_priors::DefaultRegressionPriors=DefaultRegressionPriors(),
        default_settings::DefaultRegressionSettings=DefaultRegressionSettings(),
        correlation_priors::NamedTuple=(;),
        impute_missing_data::Bool=false,
        drop_missing_predictor_rows::Bool=false,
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

## The trajectories that its regressions read ##

#The sessions save what the predictors of the regressions read of them, so that the model has it when it runs
function trajectories_to_save(
    downstream_model::RegressionDownstreamModel, sessions_info::MultipleSessionsInfo
)
    names_from_sessions = names_given_by_sessions(sessions_info)
    names_read = columns_read_by_regressions(downstream_model.regressions)
    return (;
        save_cognitive_trajectories=SaveTrajectories(;
            states=Tuple(name for name in names_read if name in names_from_sessions.states),
            inputs=Tuple(
                name for name in names_read if name in names_from_sessions.observations
            ),
            outputs=Tuple(
                name for name in names_read if name in names_from_sessions.actions
            ),
            save_initial_timestep=false,
        ),
        save_environment_trajectories=SaveTrajectories(),
    )
end

## Preparing it for the sessions ##

#Its variables are the coefficients of its regressions, which aren't those of a session, and the measurements that it samples, which are named after the number of their session, so it takes the sessions of another table than it was made with
takes_other_sessions(::RegressionDownstreamModel) = true

#The design of every regression is built once, when the full model is prepared, for the timesteps that have its measurement, which the family of the regression is given as its data
function prepare_downstream_model(
    downstream_model::RegressionDownstreamModel, sessions_info::MultipleSessionsInfo
)
    return prepare_regressions_of_measurements(downstream_model, sessions_info, nothing)
end

#For the sessions of another table, the design of every regression keeps the levels that it has in the model, of its categorical predictors and of its varying effects, so that the rows get the coefficients and the deviations that were estimated for their levels
function prepare_downstream_model(
    downstream_model::RegressionDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    prepared_before::RegressionDownstreamModel,
)
    #The levels to keep are in the designs that the model was prepared with
    designs_before = prepared_before.regressions.designs
    if designs_before === nothing
        throw(
            ArgumentError(
                "A RegressionDownstreamModel is prepared for the sessions of another table with the model as it was prepared for the sessions of the first, whose levels it keeps, but it was given one that wasn't prepared, which has no designs.",
            ),
        )
    end
    return prepare_regressions_of_measurements(
        downstream_model, sessions_info, designs_before
    )
end

"""
    prepare_regressions_of_measurements(downstream_model, sessions_info, designs_of_fit)

Return `downstream_model`, a [`RegressionDownstreamModel`](@ref), prepared for the sessions
in `sessions_info`: with the measurement of every regression in its family and the units
that it has a row for, from [`units_and_family_of_regression`](@ref), the design of every
regression for those units, from [`build_regression_design`](@ref), the correlated varying
effects, and the session and the timestep of each row of each regression, where a regression
with a row for each session has `nothing` for the timesteps. `designs_of_fit` is `nothing`,
or, for the sessions of another table than the model was made with, a `NamedTuple` with the
design that each regression has in the model under its name, whose levels the designs keep.
Used by [`prepare_downstream_model`](@ref).
"""
function prepare_regressions_of_measurements(
    downstream_model::RegressionDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    designs_of_fit::Union{Nothing,NamedTuple},
)
    kept_regressions = downstream_model.regressions
    names_from_sessions = names_given_by_sessions(sessions_info)
    regressions = kept_regressions.parameters
    regression_names = keys(regressions)

    #The units that each regression has a row for, and its family with the values of its measurement
    units_and_families = map(regression_names, values(regressions)) do name, regression
        return units_and_family_of_regression(
            downstream_model, sessions_info, name, regression, names_from_sessions
        )
    end
    units_of_regressions = map(of_regression -> of_regression.units, units_and_families)

    #The design of each regression for its units, and the varying effects that are correlated between the regressions
    designs = NamedTuple{regression_names}(
        map(
            units_of_regressions, values(regressions), regression_names
        ) do units, regression, name
            design_of_fit = if designs_of_fit === nothing
                nothing
            else
                getproperty(designs_of_fit, name)
            end
            return build_regression_design(units, regression, name, design_of_fit)
        end,
    )
    designs_of_fit === nothing || inform_of_new_levels(designs)
    correlations = build_correlated_varying_effects(
        kept_regressions, designs, NAME_OF_REGRESSION_DOWNSTREAM_MODEL
    )
    check_same_levels_of_correlated_effects(designs, correlations)

    #Each regression with the values of its measurement in its family
    regressions_with_measurements = NamedTuple{regression_names}(
        map(
            (regression, of_regression) -> Regression(regression, of_regression.family),
            values(regressions),
            units_and_families,
        ),
    )

    #The model with its prepared regressions, and the session and the timestep of each row of each regression
    prepared_regressions = HierarchicalRegressionParameters(
        kept_regressions,
        regressions_with_measurements,
        with_correlated_rows(designs, correlations),
        correlations,
    )
    rows_of_regressions = NamedTuple{regression_names}(
        map(
            units -> (;
                session_of_each_unit=units.session_of_each_unit,
                timestep_of_each_unit=timesteps_of_units(units),
            ),
            units_of_regressions,
        ),
    )
    return RegressionDownstreamModel(
        downstream_model, prepared_regressions, rows_of_regressions
    )
end

"""
    units_and_family_of_regression(downstream_model, sessions_info, name, regression,
                                   names_from_sessions)

Return the units that `regression`, the [`Regression`](@ref) of the measurement `name` of
`downstream_model`, a [`RegressionDownstreamModel`](@ref), has a row for, as `units`, and
its [`DistributionFamily`](@ref) with the values of the measurement, as `family`. The units
are the timesteps or the sessions in `sessions_info` that have the measurement, or every
one when the missing ones are sampled, from [`read_measurement`](@ref), without those that
have no value of a predictor, from [`leave_out_units_without_predictors`](@ref).
`names_from_sessions` has the names of what the sessions give the model. Used by
[`prepare_regressions_of_measurements`](@ref).
"""
function units_and_family_of_regression(
    downstream_model::RegressionDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    name::Symbol,
    regression::Regression,
    names_from_sessions::NamedTuple,
)
    every_unit = every_unit_of_regression(
        sessions_info, name in downstream_model.names_per_session, names_from_sessions
    )
    measurement = read_measurement(
        every_unit, regression, name, downstream_model.impute_missing_data
    )

    #The places, among every unit, of the units that the regression has a row for
    units_of_regression = leave_out_units_without_predictors(
        every_unit,
        measurement.units_of_regression,
        regression,
        name,
        downstream_model.regressions.drop_missing_predictor_rows,
    )
    units = select_units(every_unit, units_of_regression)
    family = family_with_measurement(
        regression.transformation, measurement, units, units_of_regression
    )
    return (; units, family)
end

"""
    every_unit_of_regression(sessions_info, has_row_per_session, names_from_sessions)

Return the units that a regression of a [`RegressionDownstreamModel`](@ref) can have a row
for: every session in `sessions_info` when `has_row_per_session` is `true`, as
[`SessionsAsUnits`](@ref), and every timestep of every session otherwise, as
[`TimestepsAsUnits`](@ref), with `names_from_sessions`, the names of what the sessions give
the model. Used by [`units_and_family_of_regression`](@ref).
"""
function every_unit_of_regression(
    sessions_info::MultipleSessionsInfo,
    has_row_per_session::Bool,
    names_from_sessions::NamedTuple,
)
    if has_row_per_session
        return SessionsAsUnits(
            sessions_info, NAME_OF_REGRESSION_DOWNSTREAM_MODEL; names_from_sessions
        )
    end
    return TimestepsAsUnits(
        sessions_info, NAME_OF_REGRESSION_DOWNSTREAM_MODEL; names_from_sessions
    )
end

"""
    timesteps_of_units(units)

Return the number of the timestep of each unit in `units`, the units of a regression, or
`nothing` for units that are sessions. Used by
[`prepare_regressions_of_measurements`](@ref).
"""
timesteps_of_units(::SessionsAsUnits) = nothing
timesteps_of_units(units::TimestepsAsUnits) = units.timestep_of_each_unit

"""
    read_measurement(every_unit, regression, name, impute_missing_data)

Return the measurement of `regression`, the regression of the measurement `name` in a
[`RegressionDownstreamModel`](@ref), from the table of the sessions, in a `NamedTuple`: what
it is read from, `data`, its value for every unit in `every_unit`, every timestep of every
session or every session, with [`ImputedMissingValue`](@ref) in the place of a value that is
missing, `marked_values`, and the units that the regression can have a row for,
`units_of_regression`. The measurement is the column named `name`, or the column or the
vector that the family has as its `data`, and a value that is one of the family's
`missing_data_values` is missing. When `impute_missing_data` is `true`, the regression can
have a row for every unit. Otherwise it can have one for the units with a value, and a
measurement without a value for any unit is an error. Used by
[`units_and_family_of_regression`](@ref).
"""
function read_measurement(
    every_unit::RegressionUnits,
    regression::Regression,
    name::Symbol,
    impute_missing_data::Bool,
)
    family = regression.transformation
    data = family.data === nothing ? name : family.data
    values = values_of_measurement(every_unit, data, name, family.missing_data_values)

    #The values that stand for a missing one are marked as those of the actions of a session are
    marked_values = mark_missing_values(values, family.missing_data_values, true)

    #The units without a value have theirs sampled, or have no row in the regression
    if impute_missing_data
        return (; data, marked_values, units_of_regression=collect(eachindex(values)))
    end
    units_with_value = findall(value -> !(value isa ImputedMissingValue), marked_values)
    if isempty(units_with_value)
        throw(
            ArgumentError(
                "RegressionDownstreamModel reads the measurement $name from $(describe_measurement(data)), which has no value for any $(unit_names(every_unit).one). With impute_missing_data = true, the model samples the measurement of every $(unit_names(every_unit).one) without one, as a prediction of it.",
            ),
        )
    end
    return (; data, marked_values, units_of_regression=units_with_value)
end

"""
    family_with_measurement(family, measurement, units, units_of_regression)

Return `family`, the [`DistributionFamily`](@ref) of a regression in a
[`RegressionDownstreamModel`](@ref), with the values of `measurement`, as
[`read_measurement`](@ref) read it, for `units`, the units that the regression has a row
for, whose places among every unit are `units_of_regression`: its data values, with
[`ImputedMissingValue`](@ref) for a value that is missing, which the family samples. The
family names the values that it samples after the numbers that
[`numbers_of_units`](@ref) gives the units. Used by
[`units_and_family_of_regression`](@ref).
"""
function family_with_measurement(
    family::DistributionFamily,
    measurement::NamedTuple,
    units::RegressionUnits,
    units_of_regression::Vector{Int},
)

    #The family is made again with what the measurement is read from as its data, since a family without data takes no values
    family_with_data = DistributionFamily(
        family.distribution,
        family.distribution_parameters;
        data=measurement.data,
        missing_data_values=family.missing_data_values,
    )

    #The values that it samples are named after the session and the timestep of each unit
    family_with_numbers = DistributionFamily(family_with_data, numbers_of_units(units))

    #The values of the units, which the family keeps as a vector of them when none is missing
    values_of_units = measurement.marked_values[units_of_regression]
    return DistributionFamily(family_with_numbers, values_of_units)
end

#The values that a family samples are named after the number that the session of each has in the model, which a copy of the model for another table keeps, and after its timestep
"""
    numbers_of_units(units)

Return the numbers that the values which a [`DistributionFamily`](@ref) samples for `units`,
the units of a regression in a [`RegressionDownstreamModel`](@ref), are named after: for
sessions, a [`SessionNumbersOfModel`](@ref) with the number that each has in the model, from
[`CognitiveModeling.session_number`](@ref), and for timesteps, a
[`SessionAndTimestepNumbers`](@ref) with the number of the session and of the timestep of
each. Used by [`family_with_measurement`](@ref).
"""
function numbers_of_units(units::SessionsAsUnits)
    sessions_info = units.sessions_info
    return SessionNumbersOfModel(
        map(session -> session_number(sessions_info, session), units.session_of_each_unit),
        session_ids_of_model(sessions_info),
    )
end
function numbers_of_units(units::TimestepsAsUnits)
    sessions_info = units.sessions_info
    return SessionAndTimestepNumbers(
        map(session -> session_number(sessions_info, session), units.session_of_each_unit),
        units.timestep_of_each_unit,
    )
end

#A regression needs a value of every predictor in every row. A row without one is an error, or is left out of the regression when the model says so, with a message that says how many are, as a regression of data leaves out the rows with a missing predictor
"""
    leave_out_units_without_predictors(every_unit, units_of_regression, regression, name,
                                       drop_missing_predictor_rows)

Return those of `units_of_regression`, the units in `every_unit` that `regression`, the
regression of the measurement `name` in a [`RegressionDownstreamModel`](@ref), can have a
row for, which have a value of everything that the regression reads, as
[`units_without_predictors`](@ref) finds the others. A unit without one is an error, which
names what is missing, in how many units, and the first of them, unless
`drop_missing_predictor_rows` is `true`: the units without one are then left out, with an
info message, and it is an error when none is left. Used by
[`units_and_family_of_regression`](@ref).
"""
function leave_out_units_without_predictors(
    every_unit::RegressionUnits,
    units_of_regression::Vector{Int},
    regression::Regression,
    name::Symbol,
    drop_missing_predictor_rows::Bool,
)
    units_of_predictors = units_without_predictors(
        every_unit, units_of_regression, regression
    )
    isempty(units_of_predictors) && return units_of_regression
    n_units_of_regression = length(units_of_regression)
    (; one, several) = unit_names(every_unit)
    if !drop_missing_predictor_rows
        described, units = first(units_of_predictors)
        throw(
            ArgumentError(
                "RegressionDownstreamModel predicts $name from $described, which is missing in $(length(units)) of the $n_units_of_regression $several that the regression has a row for, the first of them $(describe_unit(every_unit, first(units))). A regression needs a value of every predictor in every row. With drop_missing_predictor_rows = true, the rows without one are left out of the regression.",
            ),
        )
    end

    #The units that have every predictor are kept, in their order
    left_out = unique(Iterators.flatten(map(last, units_of_predictors)))
    kept = setdiff(units_of_regression, left_out)
    if isempty(kept)
        throw(
            ArgumentError(
                "RegressionDownstreamModel has no row left for the regression of $name: with drop_missing_predictor_rows = true, each of its $n_units_of_regression $several is left out, since it has no value of a predictor.",
            ),
        )
    end
    described_predictors = join(
        (
            "$described in $(length(units)) $(length(units) == 1 ? one : several)" for
            (described, units) in units_of_predictors
        ),
        "; ",
    )
    @info "RegressionDownstreamModel leaves $(length(left_out)) of the $n_units_of_regression $several out of the regression of $name, since drop_missing_predictor_rows is true and they have no value of a predictor: $described_predictors."
    return kept
end

"""
    units_without_predictors(every_unit, units_of_regression, regression)

Return what `regression`, a regression of a [`RegressionDownstreamModel`](@ref), reads that
has no value for some of `units_of_regression`, the units in `every_unit` that the
regression can have a row for, each as a pair of a description of it and the units without
a value, in the order in which the regression reads them, where
[`units_without_value`](@ref) finds the units. A name that is neither a column nor given by
the sessions is left for the errors of the functions that build the design. Used by
[`leave_out_units_without_predictors`](@ref).
"""
function units_without_predictors(
    every_unit::RegressionUnits, units_of_regression::Vector{Int}, regression::Regression
)
    units_of_predictors = Pair{String,Vector{Int}}[]

    #The names that the regression reads, each once, in the order in which it reads them
    names_read = Symbol[]
    for term in values(regression.terms), column in columns_read_by(term)
        column in names_read || push!(names_read, column)
    end
    for column in names_read
        without_value = units_without_value(every_unit, units_of_regression, column)
        without_value === nothing && continue
        described, units = without_value
        isempty(units) || push!(units_of_predictors, described => units)
    end
    return units_of_predictors
end

"""
    units_without_value(every_unit, units_of_regression, name)

Return a description of `name`, something that a regression of a
[`RegressionDownstreamModel`](@ref) reads, and those of `units_of_regression`, units in
`every_unit`, that have no value of it, or `nothing` when it always has a value or isn't
checked. A column of the table has no value for a timestep in whose row it is `missing`,
and for a session in whose every row it is, and is described as `"the column age"`. An
observation or an action of the sessions has no value on a timestep where it is missing and
isn't imputed, and is described as `"the observation reward"`. For a session it is a vector
with the value of every timestep, which isn't checked, and a parameter and a state always
have a value. Used by [`units_without_predictors`](@ref).
"""
function units_without_value(
    every_unit::RegressionUnits, units_of_regression::Vector{Int}, name::Symbol
)
    sessions_info = every_unit.sessions_info
    kind = kind_of_session_name(every_unit.names_from_sessions, name)
    if kind === nothing
        #A name that the table doesn't have either, and sessions without a table, are errors of the functions that build the design
        table = sessions_info.table
        table isa NamedTuple && haskey(table, name) || return nothing
        values_of_sessions = session_column_values(sessions_info, name)
        is_missing = map(
            unit -> has_no_value_in_column(every_unit, unit, values_of_sessions),
            units_of_regression,
        )
        return "the column $name" => units_of_regression[is_missing]
    end
    kind isa Union{ObservationKind,ActionKind} || return nothing
    every_unit isa TimestepsAsUnits || return nothing
    is_missing = map(units_of_regression) do unit
        session = every_unit.session_of_each_unit[unit]
        timestep = every_unit.timestep_of_each_unit[unit]
        data = data_of_kind(kind, sessions_info.sessions[session])
        return getproperty(data, name)[timestep] isa UnimputedMissingValue
    end
    return "$(describe_kind_with_the(kind)) $name" => units_of_regression[is_missing]
end

"""
    has_no_value_in_column(every_unit, unit, values_of_sessions)

Return whether the unit at the place `unit` among `every_unit`, the units that a regression
can have a row for, has no value of a column of the table, whose values in the rows of each
session are in `values_of_sessions`: for a timestep, whether the column is `missing` in its
row, and for a session, whether it is in every row of the session. Used by
[`units_without_value`](@ref).
"""
function has_no_value_in_column(
    every_unit::TimestepsAsUnits, unit::Integer, values_of_sessions::AbstractVector
)
    session = every_unit.session_of_each_unit[unit]
    return ismissing(values_of_sessions[session][every_unit.timestep_of_each_unit[unit]])
end
function has_no_value_in_column(
    every_unit::SessionsAsUnits, unit::Integer, values_of_sessions::AbstractVector
)
    return all(ismissing, values_of_sessions[every_unit.session_of_each_unit[unit]])
end

"""
    describe_kind_with_the(kind)

Return what the attribute of `kind` is, an [`ObservationKind`](@ref) or an
[`ActionKind`](@ref), as text for the errors and the messages about one of them, such as
`"the observation"`. Used by [`units_without_value`](@ref).
"""
describe_kind_with_the(::ObservationKind) = "the observation"
describe_kind_with_the(::ActionKind) = "the action"

"""
    data_of_kind(kind, session_info)

Return the data of `kind` in `session_info`, the [`SessionInfo`](@ref) of a session: its
observations for an [`ObservationKind`](@ref) and its actions for an [`ActionKind`](@ref),
each a `NamedTuple` with a column for every name. Used by [`units_without_value`](@ref).
"""
function data_of_kind(::ObservationKind, session_info::SessionInfo)
    return session_info.observations
end
data_of_kind(::ActionKind, session_info::SessionInfo) = session_info.actions

"""
    values_of_measurement(every_unit, data, name, missing_data_values)

Return the value of the measurement `name` for every unit in `every_unit`, every timestep of
every session or every session, where a missing value is allowed: the values of the column
`data` in the rows of the timesteps, or the one value that it has in each session, from
[`read_one_value_of_each_session`](@ref), or the vector `data` itself, which must have a
value for each unit. A column that the table doesn't have is an error, which says how a
table without the measurement is given, with `missing_data_values`, the values that stand
for a missing one. Used by [`read_measurement`](@ref).
"""
function values_of_measurement(
    every_unit::RegressionUnits, column::Symbol, name::Symbol, missing_data_values::Tuple
)
    sessions_info = every_unit.sessions_info
    table = sessions_info.table
    (; one) = unit_names(every_unit)
    if table isa NamedTuple && !haskey(table, column)
        throw(
            ArgumentError(
                "RegressionDownstreamModel reads the measurement $name from the column $column, which the table that the sessions were split from doesn't have: its columns are $(keys(table)). A table that the measurement is predicted for has the column with a value that stands for a missing one in every row, one of $(missing_data_values), and a model with impute_missing_data = true samples the measurement of every $one.",
            ),
        )
    end
    return values_of_column_for_units(every_unit, column, name)
end
function values_of_measurement(
    every_unit::RegressionUnits,
    values::AbstractVector,
    name::Symbol,
    missing_data_values::Tuple,
)
    if length(values) != n_units(every_unit)
        (; one, several) = unit_names(every_unit)
        throw(
            ArgumentError(
                "RegressionDownstreamModel was given the measurement $name as a vector of $(length(values)) values, but there are $(n_units(every_unit)) $several. The data of a DistributionFamily in a RegressionDownstreamModel has the value of every $one, in the order of the sessions.",
            ),
        )
    end
    return values
end

"""
    values_of_column_for_units(every_unit, column, name)

Return the value of `column`, the column of the table that the measurement `name` of a
[`RegressionDownstreamModel`](@ref) is read from, for every unit in `every_unit`, where a
missing value is allowed: the value in the row of each timestep, or the one value that the
column has in each session, from [`read_one_value_of_each_session`](@ref). Used by
[`values_of_measurement`](@ref).
"""
function values_of_column_for_units(
    every_unit::TimestepsAsUnits, column::Symbol, name::Symbol
)
    values_of_sessions = session_column_values(every_unit.sessions_info, column)
    return map(
        (session, timestep) -> values_of_sessions[session][timestep],
        every_unit.session_of_each_unit,
        every_unit.timestep_of_each_unit,
    )
end
function values_of_column_for_units(
    every_unit::SessionsAsUnits, column::Symbol, name::Symbol
)
    return read_one_value_of_each_session(
        every_unit.sessions_info,
        column,
        "RegressionDownstreamModel reads the measurement $name of each session from";
        missing_allowed=true,
        sessions=every_unit.session_of_each_unit,
    )
end

"""
    describe_measurement(data)

Return what `data`, the data of the family of a regression in a
[`RegressionDownstreamModel`](@ref), is, for the errors: the column of its name, or a vector
of values. Used by [`read_measurement`](@ref).
"""
describe_measurement(column::Symbol) = "the column $column"
describe_measurement(::AbstractVector) = "a vector of values"

#The correlated standard normal values of varying effects have a column for each level, which the regressions that share them read by the numbers of their levels. The levels of each regression are those of its own rows, so they are the same only when the regressions have rows of the same levels
"""
    check_same_levels_of_correlated_effects(designs, correlations)

Throw an `ArgumentError` if varying effects that are correlated between regressions, in
`correlations`, as [`build_correlated_varying_effects`](@ref) gives them, don't have the
same levels in the designs of those regressions, in `designs`, which can happen when a level
has rows with one measurement and none with another. Used by
[`prepare_regressions_of_measurements`](@ref).
"""
function check_same_levels_of_correlated_effects(
    designs::NamedTuple, correlations::NamedTuple
)
    for (name, correlation) in pairs(correlations)
        regression_names = keys(correlation.coefficients_of_regressions)

        #The levels of the model, and after them those that only another table has
        levels_of_regressions = map(regression_names) do regression_name
            varying_effects = getproperty(designs, regression_name).varying_effects
            levels = getproperty(varying_effects, name).levels
            new_levels = levels.new_levels
            new_levels === nothing && return levels.level_symbol_names
            return vcat(levels.level_symbol_names, new_levels.level_symbol_names)
        end
        allequal(levels_of_regressions) && continue
        throw(
            ArgumentError(
                "The varying effects $name are correlated between the regressions of $(join(regression_names, ", ")) in a RegressionDownstreamModel, but they don't have the same levels in each, since a level has rows with one of the measurements and none with another. Give correlation_priors = (; $name = nothing) for independent deviations.",
            ),
        )
    end
    return nothing
end

## Reading what the sessions give when the model runs ##

"""
    fill_designs(downstream_model, parameters_model_output, saved_trajectories)

Return the designs of the regressions of `downstream_model`, a prepared
[`RegressionDownstreamModel`](@ref), under their names, with the columns that the sessions
give read from `parameters_model_output` and `saved_trajectories`, for the units of each
regression, by [`fill_design`](@ref). Used by the model that an inference backend makes of
the downstream model, on every evaluation.
"""
function fill_designs(
    downstream_model::PreparedRegressionDownstreamModel,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
)
    return map(
        (design, units) -> fill_design(
            design,
            parameters_model_output,
            saved_trajectories,
            units.session_of_each_unit,
            units.timestep_of_each_unit,
        ),
        downstream_model.regressions.designs,
        downstream_model.units,
    )
end

"""
    fill_design(design, parameters_model_output, saved_trajectories, session_of_each_unit,
                timestep_of_each_unit)

Return `design`, the design of a regression, with every column that the sessions give read
by [`fill_design_columns`](@ref): the columns of its coefficients, and those of the
coefficients of its varying effects. Used by [`fill_designs`](@ref).
"""
function fill_design(
    design::NamedTuple,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
)
    fill_columns(columns) = fill_design_columns(
        columns,
        parameters_model_output,
        saved_trajectories,
        session_of_each_unit,
        timestep_of_each_unit,
    )
    varying_effects = map(
        varying_design -> merge(
            varying_design,
            (; design_columns=fill_columns(varying_design.design_columns)),
        ),
        design.varying_effects,
    )
    return merge(
        design, (; design_columns=fill_columns(design.design_columns), varying_effects)
    )
end
