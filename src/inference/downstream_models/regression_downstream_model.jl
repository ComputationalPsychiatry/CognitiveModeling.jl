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

A downstream model which regresses measurements in the data on what the sessions did: each
[`Regression`](@ref CognitiveModeling.Regression) gives the distribution of one
measurement, with a row for each timestep of each session. Its predictors are columns of
the table that the sessions were split from, with the value of the timestep's row, and what
the sessions give when the model runs: a state of the cognitive model after the timestep,
an observation that it received or an action that it gave on it, or a parameter of the
session. The regressions are fitted with the parameters of the sessions, in one model, so
the uncertainty of what the cognitive model did is in their coefficients.

A regression is written as for a [`HierarchicalRegressionParameters`](@ref), with terms or
with a formula, and is named after its measurement: the name on the left of a formula, or
its `name`, or the name it has in a `NamedTuple`. Its `transformation` is a
[`DistributionFamily`](@ref), which gives the distribution of the measurement from the
outcome of the regression, as `DistributionFamily(Normal, (; mean = RegressionOutcome(),
sd = Exponential(1)))` does for a normal distribution around the outcome. The measurement
is the column of the table with the name of the regression, or the column that the family
names as its `data`, or a vector that it has as its `data`, with a value for every row of
the table that is a timestep of a session. A timestep without a measurement, where the
column has one of the family's `missing_data_values`, by default `missing`, has no row in
the regression, unless `impute_missing_data` is `true`.

A predictor is named as the table names its column, or as the cognitive model names its
state, observation, action or parameter. A [`ContinuousPredictor`](@ref) can be any of
them, and the levels of a [`CategoricalPredictor`](@ref), the levels of
[`VaryingEffects`](@ref) and their groups are read from columns of the table. A column of
the table must have a value in every row that a regression has. The sessions of the full
model save the states, the observations and the actions that the regressions read, with a
warning when they weren't made to.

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
- `default_priors=DefaultRegressionPriors()`: the priors of the terms that have none of
  their own, as for [`HierarchicalRegressionParameters`](@ref).
- `default_settings=DefaultRegressionSettings()`: the settings of the terms that have none.
- `correlation_priors=(;)`: the priors of the correlations of varying effects, under their
  names.
- `impute_missing_data=false`: whether a timestep without a measurement has a row in the
  regression, with its measurement sampled from the regression, in a variable of its own
  which is named after its session and its timestep, as in
  `downstream_model.rating.sessions[3].timesteps[2].imputed`. Every timestep then has a
  row. With it, the measurements of another table are predicted by giving the table with
  the measurement missing, as [`predict_downstream_values`](@ref) describes.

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
    Tregressions<:HierarchicalRegressionParameters,Tunits<:Union{Nothing,NamedTuple}
} <: AbstractDownstreamModel
    regressions::Tregressions
    impute_missing_data::Bool
    units::Tunits

    #Checks that each measurement has one regression which gives its distribution, and keeps the regressions as a HierarchicalRegressionParameters does, which gives their terms their default priors and settings
    function RegressionDownstreamModel(
        regressions::NamedTuple;
        default_priors::DefaultRegressionPriors=DefaultRegressionPriors(),
        default_settings::DefaultRegressionSettings=DefaultRegressionSettings(),
        correlation_priors::NamedTuple=(;),
        impute_missing_data::Bool=false,
    )
        foreach(check_is_regression_of_measurement, keys(regressions), values(regressions))
        kept_regressions = HierarchicalRegressionParameters(
            regressions,
            NAME_OF_REGRESSION_DOWNSTREAM_MODEL;
            default_priors,
            default_settings,
            correlation_priors,
        )
        return new{typeof(kept_regressions),Nothing}(
            kept_regressions, impute_missing_data, nothing
        )
    end

    #The same model prepared for the sessions: its regressions with their designs and their measurements, and the session and the timestep of each row of each regression
    function RegressionDownstreamModel(
        downstream_model::RegressionDownstreamModel,
        prepared_regressions::HierarchicalRegressionParameters,
        units::NamedTuple,
    )
        return new{typeof(prepared_regressions),typeof(units)}(
            prepared_regressions, downstream_model.impute_missing_data, units
        )
    end
end

#Regressions that have names are given for the measurements of those names, such as regressions written as formulas
function RegressionDownstreamModel(
    regression::Regression, regressions::Regression...; keyword_arguments...
)
    return RegressionDownstreamModel(
        collect_regressions_of_measurements((regression, regressions...));
        keyword_arguments...,
    )
end

"""
    PreparedRegressionDownstreamModel

A [`RegressionDownstreamModel`](@ref) that was prepared for the sessions, whose regressions
have their designs and their correlated varying effects, and which has the session and the
timestep of each row of each regression. The functions that run the model take it.
"""
const PreparedRegressionDownstreamModel = RegressionDownstreamModel{
    <:HierarchicalRegressionParameters{
        <:NamedTuple,<:NamedTuple,<:Any,<:Any,<:Any,<:NamedTuple
    },
    <:NamedTuple,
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
    collect_regressions_of_measurements(regressions)

Return `regressions`, a tuple of [`Regression`](@ref)s, in a `NamedTuple` with each under
its name, the name of its measurement, and those that a `Regression` with several names
stands for under theirs, as [`collect_regressions_by_name`](@ref) does. One without a name,
and a name that is given twice, are informative errors. Used by the constructor of
[`RegressionDownstreamModel`](@ref) that takes regressions without the names of their
measurements.
"""
function collect_regressions_of_measurements(regressions::Tuple{Vararg{Regression}})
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
    names_of_sessions = names_given_by_sessions(sessions_info)
    names_read = columns_read_by_regressions(downstream_model.regressions)
    return (;
        save_cognitive_trajectories=SaveTrajectories(;
            states=Tuple(name for name in names_read if name in names_of_sessions.states),
            inputs=Tuple(
                name for name in names_read if name in names_of_sessions.observations
            ),
            outputs=Tuple(name for name in names_read if name in names_of_sessions.actions),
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
in `sessions_info`: with the measurement of every regression in its family, from
[`read_measurement`](@ref), the design of every regression for the timesteps that it has a
row for, from [`build_regression_design`](@ref), the correlated varying effects, and the
session and the timestep of each row of each regression. `designs_of_fit` is `nothing`, or,
for the sessions of another table than the model was made with, a `NamedTuple` with the
design that each regression has in the model under its name, whose levels the designs keep.
Used by [`prepare_downstream_model`](@ref).
"""
function prepare_regressions_of_measurements(
    downstream_model::RegressionDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    designs_of_fit::Union{Nothing,NamedTuple},
)
    kept_regressions = downstream_model.regressions
    names_of_sessions = names_given_by_sessions(sessions_info)
    every_timestep = TimestepsAsUnits(
        sessions_info, NAME_OF_REGRESSION_DOWNSTREAM_MODEL; names_of_sessions
    )

    #The measurement of each regression, and the timesteps that it has a row for, which are its units: those that have the measurement, or every one when the missing ones are sampled
    regressions = kept_regressions.parameters
    regression_names = keys(regressions)
    measurements = map(
        (name, regression) -> read_measurement(
            every_timestep, regression, name, downstream_model.impute_missing_data
        ),
        regression_names,
        values(regressions),
    )
    units = map(
        measurement -> TimestepsAsUnits(
            sessions_info,
            NAME_OF_REGRESSION_DOWNSTREAM_MODEL,
            every_timestep.session_of_each_unit[measurement.units_of_regression],
            every_timestep.timestep_of_each_unit[measurement.units_of_regression];
            names_of_sessions,
        ),
        measurements,
    )

    #The design of each regression for its units, and the varying effects that are correlated between the regressions
    designs = NamedTuple{regression_names}(
        map(
            units, values(regressions), regression_names
        ) do units_of_regression, regression, name
            design_of_fit = if designs_of_fit === nothing
                nothing
            else
                getproperty(designs_of_fit, name)
            end
            return build_regression_design(
                units_of_regression, regression, name, design_of_fit
            )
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
            (regression, measurement) ->
                Regression(regression, measurement.family_with_values),
            values(regressions),
            measurements,
        ),
    )
    prepared_regressions = HierarchicalRegressionParameters(
        kept_regressions,
        regressions_with_measurements,
        with_correlated_rows(designs, correlations),
        correlations,
    )
    return RegressionDownstreamModel(
        downstream_model,
        prepared_regressions,
        NamedTuple{regression_names}(
            map(
                units_of_regression -> (;
                    session_of_each_unit=units_of_regression.session_of_each_unit,
                    timestep_of_each_unit=units_of_regression.timestep_of_each_unit,
                ),
                units,
            ),
        ),
    )
end

"""
    read_measurement(every_timestep, regression, name, impute_missing_data)

Return the measurement of `regression`, the regression of the measurement `name` in a
[`RegressionDownstreamModel`](@ref), from the table of the sessions, in a `NamedTuple`: the
units in `every_timestep`, a [`TimestepsAsUnits`](@ref) with every timestep of every
session, that the regression has a row for, `units_of_regression`, and the family of the
regression with the values of those units as its data values, `family_with_values`. The
measurement is the column named `name`, or the column or the vector that the family has as
its `data`, and a value that is one of the family's `missing_data_values` is no value. The
regression has a row for the timesteps with a value, and a measurement without a value for
any timestep is then an error, or, when `impute_missing_data` is `true`, for every
timestep, with [`ImputedMissingValue`](@ref) in the place of a value that is missing, which
the family samples. The family names the values that it samples after the session and the
timestep of each, with a [`SessionAndTimestepNumbers`](@ref). Used by
[`prepare_regressions_of_measurements`](@ref).
"""
function read_measurement(
    every_timestep::TimestepsAsUnits,
    regression::Regression,
    name::Symbol,
    impute_missing_data::Bool,
)
    family = regression.transformation
    data = family.data === nothing ? name : family.data
    values = values_of_measurement(every_timestep, data, name, family.missing_data_values)

    #The values that stand for a missing one are marked as those of the actions of a session are
    marked = mark_missing_values(values, family.missing_data_values, true)
    units_with_value = findall(value -> !(value isa ImputedMissingValue), marked)

    #The timesteps without a value have theirs sampled, or have no row in the regression
    if impute_missing_data
        units_of_regression = collect(eachindex(marked))
        values_of_units = marked
    else
        if isempty(units_with_value)
            throw(
                ArgumentError(
                    "RegressionDownstreamModel reads the measurement $name from $(describe_measurement(data)), which has no value for any timestep. With impute_missing_data = true, the model samples the measurement of every timestep without one, as a prediction of it.",
                ),
            )
        end
        units_of_regression = units_with_value

        #The values of the timesteps that have one, with the type that they have without the missing ones
        values_of_units = map(identity, values[units_with_value])
    end

    #The values that the family samples are named after the session and the timestep of each, with the number that the session has in the model
    sessions_info = every_timestep.sessions_info
    numbers = SessionAndTimestepNumbers(
        map(
            session -> session_number(sessions_info, session),
            every_timestep.session_of_each_unit[units_of_regression],
        ),
        every_timestep.timestep_of_each_unit[units_of_regression],
    )
    family_with_data = DistributionFamily(
        DistributionFamily(
            family.distribution,
            family.distribution_parameters;
            data,
            missing_data_values=family.missing_data_values,
        ),
        numbers,
    )
    return (;
        units_of_regression,
        family_with_values=DistributionFamily(family_with_data, values_of_units),
    )
end

"""
    values_of_measurement(every_timestep, data, name, missing_data_values)

Return the value of the measurement `name` for every unit in `every_timestep`, a
[`TimestepsAsUnits`](@ref) with every timestep of every session, where a missing value is
allowed: the values of the column `data` in the rows of the timesteps, or the vector `data`
itself, which must have a value for each of them. A column that the table doesn't have is
an error, which says how a table without the measurement is given, with
`missing_data_values`, the values that stand for a missing one. Used by
[`read_measurement`](@ref).
"""
function values_of_measurement(
    every_timestep::TimestepsAsUnits,
    column::Symbol,
    name::Symbol,
    missing_data_values::Tuple,
)
    sessions_info = every_timestep.sessions_info
    table = sessions_info.table
    if table isa NamedTuple && !haskey(table, column)
        throw(
            ArgumentError(
                "RegressionDownstreamModel reads the measurement $name from the column $column, which the table that the sessions were split from doesn't have: its columns are $(keys(table)). A table that the measurement is predicted for has the column with a value that stands for a missing one in every row, one of $(missing_data_values), and a model with impute_missing_data = true samples the measurement of every timestep.",
            ),
        )
    end
    values_of_sessions = session_column_values(sessions_info, column)
    return map(
        (session, timestep) -> values_of_sessions[session][timestep],
        every_timestep.session_of_each_unit,
        every_timestep.timestep_of_each_unit,
    )
end
function values_of_measurement(
    every_timestep::TimestepsAsUnits,
    values::AbstractVector,
    name::Symbol,
    missing_data_values::Tuple,
)
    if length(values) != n_units(every_timestep)
        throw(
            ArgumentError(
                "RegressionDownstreamModel was given the measurement $name as a vector of $(length(values)) values, but the sessions have $(n_units(every_timestep)) timesteps. The data of a DistributionFamily in a RegressionDownstreamModel has the value of every timestep of every session, in the order of the sessions.",
            ),
        )
    end
    return values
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
same levels in the designs of those regressions, in `designs`, which can happen when a
level has rows with one measurement and none with another. Used by
[`prepare_downstream_model`](@ref).
"""
function check_same_levels_of_correlated_effects(
    designs::NamedTuple, correlations::NamedTuple
)
    for (name, correlation) in pairs(correlations)
        regression_names = keys(correlation.coefficients_of_regressions)

        #The levels of the model, and after them those that only another table has
        levels_of_regressions = map(regression_names) do regression_name
            levels =
                getproperty(getproperty(designs, regression_name).varying_effects, name).levels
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
