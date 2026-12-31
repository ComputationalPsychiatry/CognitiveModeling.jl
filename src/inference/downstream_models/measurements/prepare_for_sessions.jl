### THE TRAJECTORIES THAT ITS MEASUREMENTS READ ###

#The sessions save what was measured, so that the model has it when it runs: of the cognitive model, and the states of the environment model, which a session then runs
function trajectories_to_save(
    downstream_model::MeasurementDownstreamModel, sessions_info::MultipleSessionsInfo
)
    names_from_sessions = names_given_by_sessions(sessions_info)
    names_measured = unique(
        map(measurement -> measurement.measured, values(downstream_model.measurements))
    )
    return (;
        save_cognitive_trajectories=SaveTrajectories(;
            states=Tuple(
                name for name in names_measured if name in names_from_sessions.states
            ),
            inputs=Tuple(
                name for name in names_measured if name in names_from_sessions.observations
            ),
            outputs=Tuple(
                name for name in names_measured if name in names_from_sessions.actions
            ),
            save_initial_timestep=false,
        ),
        save_environment_trajectories=save_environment_states_read(
            names_from_sessions, names_measured
        ),
    )
end

### PREPARING IT FOR THE SESSIONS ###

#Its variables are the other parameters of its families, which aren't those of a session, and the measured values that it samples, which are named after the number of their session, so it takes the sessions of a new table
supports_new_tables(::MeasurementDownstreamModel) = true

#The column of every measurement is read once, when the full model is prepared, for the timesteps that have a measured value, which the family of the measurement is given as its data. Preparing a prepared model reads the columns again, as for the sessions of a new table
function prepare_downstream_model(
    downstream_model::MeasurementDownstreamModel, sessions_info::MultipleSessionsInfo
)
    every_unit = TimestepsAsUnits(
        sessions_info,
        NAME_OF_MEASUREMENT_DOWNSTREAM_MODEL;
        names_from_sessions=names_given_by_sessions(sessions_info),
    )
    prepared = map(
        measurement -> prepare_measurement(
            measurement, every_unit, downstream_model.impute_missing_data
        ),
        downstream_model.measurements,
    )
    return MeasurementDownstreamModel(
        downstream_model,
        map(of_measurement -> of_measurement.measurement, prepared),
        map(of_measurement -> of_measurement.measured_from_sessions, prepared),
        map(of_measurement -> of_measurement.units, prepared),
    )
end

"""
    prepare_measurement(measurement, every_unit, impute_missing_data)

Return `measurement`, a [`MeasurementOf`](@ref) of a [`MeasurementDownstreamModel`](@ref),
prepared for the sessions whose timesteps are `every_unit`, in a `NamedTuple`: the
`measurement` whose family has the values of its column, as
[`family_with_measurement`](@ref) gives it, how what was measured is read from what the
sessions give, `measured_from_sessions`, from [`find_measured_in_sessions`](@ref), and the
session and the timestep of each of its rows, `units`. The rows are the timesteps that have
a measured value, or every timestep when `impute_missing_data` is `true`, from
[`read_measurement`](@ref), and [`check_measured_is_given`](@ref) checks that the sessions
give what was measured on each. Used by [`prepare_downstream_model`](@ref).
"""
function prepare_measurement(
    measurement::MeasurementOf,
    every_unit::TimestepsAsUnits,
    impute_missing_data::Union{Nothing,Bool},
)
    check_is_column_of_its_own(every_unit.sessions_info, measurement)
    measured_from_sessions = find_measured_in_sessions(every_unit, measurement)

    #The values of the column, and the timesteps that the measurement has a row for
    values_of_column = read_measurement(
        every_unit,
        measurement.family,
        measurement.column,
        impute_missing_data,
        "the measurement",
    )
    units_of_measurement = values_of_column.units_of_regression
    check_measured_is_given(every_unit, units_of_measurement, measurement)
    units = select_units(every_unit, units_of_measurement)
    prepared_family = family_with_measurement(
        measurement.family, values_of_column, units, units_of_measurement
    )
    return (;
        measurement=MeasurementOf(measurement, prepared_family),
        measured_from_sessions,
        units=(;
            session_of_each_unit=units.session_of_each_unit,
            timestep_of_each_unit=units.timestep_of_each_unit,
        ),
    )
end

#The sessions read their observations and their actions from columns of the table, and take the values there for what the models received and gave. A measurement of them in the same column would score those values around themselves
"""
    check_is_column_of_its_own(sessions_info, measurement)

Throw an `ArgumentError` if the column of `measurement`, a [`MeasurementOf`](@ref), is a
column that the sessions in `sessions_info` read an observation or an action from, as
[`columns_of_session_data`](@ref) lists them. Used by [`prepare_measurement`](@ref).
"""
function check_is_column_of_its_own(
    sessions_info::MultipleSessionsInfo, measurement::MeasurementOf
)
    for (column, described) in columns_of_session_data(sessions_info)
        column === measurement.column || continue
        throw(
            ArgumentError(
                "MeasurementDownstreamModel reads the measured values of $(measurement.measured) from the column $column, which the sessions read the $described from. The sessions take the values of that column for what the models received and gave, so the measured values are in a column of their own, and the column of the $described has a missing value where it isn't known.",
            ),
        )
    end
    return nothing
end

"""
    find_measured_in_sessions(every_unit, measurement)

Return how what `measurement` measures, a [`MeasurementOf`](@ref) of a
[`MeasurementDownstreamModel`](@ref), is read from what the sessions give when the model
runs, as a [`ColumnFromSessions`](@ref): a state, an observation or an action of the
cognitive model, or, with [`ENVIRONMENT_PARAMETER_PREFIX`](@ref), a state of the
environment model, among the `names_from_sessions` of `every_unit`, the timesteps of the
sessions. A parameter, a name that neither model has, with the message of
[`describe_environment_name_not_found`](@ref) when it has to do with the environment model,
and the state of one model of a selection whose selected model a fit sums out, as
[`check_state_is_of_session`](@ref) describes, are informative errors. Used by
[`prepare_measurement`](@ref).
"""
function find_measured_in_sessions(every_unit::TimestepsAsUnits, measurement::MeasurementOf)
    (; measured, column) = measurement
    names_from_sessions = every_unit.names_from_sessions
    kind = kind_of_session_name(names_from_sessions, measured)
    if kind === nothing
        #A name that has to do with the environment model says what is amiss with it
        of_environment = describe_environment_name_not_found(
            every_unit.sessions_info, names_from_sessions, measured
        )
        of_environment === nothing || throw(
            ArgumentError(
                "MeasurementDownstreamModel measures $measured in the column $column, $of_environment",
            ),
        )
        throw(
            ArgumentError(
                "MeasurementDownstreamModel measures $measured in the column $column, but the cognitive model has nothing of that name: its states are $(names_from_sessions.states), its observations $(names_from_sessions.observations) and its actions $(names_from_sessions.actions).",
            ),
        )
    end
    if is_parameter_kind(kind)
        throw(
            ArgumentError(
                "MeasurementDownstreamModel measures $measured in the column $column, which is $(describe_kind_of_model(kind)). A MeasurementOf is of a state, an observation or an action, which has a value on every timestep.",
            ),
        )
    end
    if is_state_kind(kind)
        check_state_is_of_session(
            model_of_kind(kind, first(every_unit.sessions_info.sessions)),
            name_in_model(kind, measured),
            "MeasurementDownstreamModel measures",
            kind,
        )
    end
    return ColumnFromSessions(kind, name_in_model(kind, measured))
end

#An observation or an action that is missing and isn't imputed has no value that a measured value could be scored around
"""
    check_measured_is_given(every_unit, units_of_measurement, measurement)

Throw an `ArgumentError` if what `measurement` measures, a [`MeasurementOf`](@ref), is an
observation or an action that is missing and isn't imputed on one of
`units_of_measurement`, the places among `every_unit` of the timesteps that the measurement
has a row for, as [`units_without_value`](@ref) finds them. The error says on how many
timesteps, and names the first. Used by [`prepare_measurement`](@ref).
"""
function check_measured_is_given(
    every_unit::TimestepsAsUnits,
    units_of_measurement::Vector{Int},
    measurement::MeasurementOf,
)
    without_value = units_without_value(
        every_unit, units_of_measurement, measurement.measured
    )
    without_value === nothing && return nothing
    described, units = without_value
    isempty(units) && return nothing
    return throw(
        ArgumentError(
            "MeasurementDownstreamModel measures $described in the column $(measurement.column), but it is missing and isn't imputed on $(length(units)) of the $(length(units_of_measurement)) timesteps that the measurement has a row for, the first of them $(describe_unit(every_unit, first(units))). The sessions sample a missing observation or action unless they are made with impute_missing_observations = false or impute_missing_actions = false, and the measured values then inform what is sampled.",
        ),
    )
end

### READING WHAT WAS MEASURED WHEN THE MODEL RUNS ###

"""
    read_measured_values(downstream_model, parameters_model_output, saved_trajectories)

Return what each measurement of `downstream_model`, a prepared
[`MeasurementDownstreamModel`](@ref), measures, under the name of its column, as a vector
with its value on the timestep of each row of the measurement, read from
`saved_trajectories`, a vector with the [`SessionTrajectories`](@ref) of each session, by
[`values_of_each_unit`](@ref), and checked by [`check_measured_has_values`](@ref). Used by
the model that an inference backend makes of the downstream model, on every evaluation.
"""
function read_measured_values(
    downstream_model::PreparedMeasurementDownstreamModel,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
)
    return map(
        (measurement, measured_from_sessions, units) -> check_measured_has_values(
            values_of_each_unit(
                measured_from_sessions,
                parameters_model_output,
                saved_trajectories,
                units.session_of_each_unit,
                units.timestep_of_each_unit,
            ),
            measurement,
        ),
        downstream_model.measurements,
        downstream_model.measured_from_sessions,
        downstream_model.units,
    )
end

"""
    check_measured_has_values(values, measurement)

Return `values`, what `measurement` measures on the timestep of each of its rows, a
[`MeasurementOf`](@ref), after throwing an `ArgumentError` if the model gave no value on one
of them, [`NoValue`](@ref), as a cognitive model does for an action that it doesn't give on
every timestep. Used by [`read_measured_values`](@ref).
"""
function check_measured_has_values(values::AbstractVector, measurement::MeasurementOf)
    any(value -> value isa NoValue, values)::Bool || return values
    return throw(
        ArgumentError(
            "MeasurementDownstreamModel measures $(measurement.measured) in the column $(measurement.column), which has a measured value on $(count(value -> value isa NoValue, values)) timesteps where the model gave no value, NoValue(). The column has a missing value on a timestep without anything to measure.",
        ),
    )
end
