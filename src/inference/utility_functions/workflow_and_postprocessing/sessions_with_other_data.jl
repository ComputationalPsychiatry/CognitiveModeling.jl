## Sessions with other data, for conditioning and deconditioning them ##

"""
    with_data(session_info, observations, actions;
              timestep_sizes=session_info.timestep_sizes, missing_observation_values=(),
              missing_action_values=())

Return a copy of `session_info`, a [`SessionInfo`](@ref), with `observations` and `actions`
as its data, prepared again with its settings, so that what is scored and whether the
environment runs follow from the new data. The copy has the sizes of the timesteps of
`session_info`, unless others are given, as for data with other timesteps. No value in the data is replaced,
unless values that stand for a missing one are given. Used by [`decondition_sessions`](@ref)
and the methods of [`condition_sessions`](@ref).
"""
function with_data(
    session_info::SessionInfo,
    observations,
    actions;
    timestep_sizes=session_info.timestep_sizes,
    missing_observation_values=(),
    missing_action_values=(),
)
    return prepare_session(
        session_info.cognitive_model,
        observations,
        actions;
        session_settings(session_info)...,
        timestep_sizes,
        missing_observation_values,
        missing_action_values,
        #The session said how it treats missing values when it was made, so other data is given to it without the warning
        impute_missing_observations=true,
        impute_missing_actions=true,
    )
end

"""
    session_settings(session_info)

Return the settings that `session_info`, a [`SessionInfo`](@ref), was prepared with, as the
keyword arguments of `SessionInfo` that take them: who starts, the environment and the maps,
whether the environment is included, the sizes of the timesteps, the `SaveTrajectories`, the
checks, and the observation and the action before the first timestep. Used by
[`with_data`](@ref) and [`condition_sessions`](@ref).
"""
function session_settings(session_info::SessionInfo)
    return (;
        session_info.who_starts,
        session_info.environment,
        session_info.observation_map,
        session_info.action_map,
        session_info.include_environment,
        session_info.timestep_sizes,
        session_info.save_cognitive_trajectories,
        session_info.save_environment_trajectories,
        session_info.check_parameter_domains,
        session_info.previous_observation,
        session_info.previous_action,
    )
end

#The timesteps after the last one with data are where a session samples every action and observation, and where a stopping criterion can end it without the parameters turning invalid, so that their number, and with it the number of variables, would change with the parameters, which a sampler that uses gradients can't handle. Without them, the session is the one that a table with the timesteps of a stopped simulation gives
"""
    cut_after_last_timestep_with_data(observations, actions, timestep_sizes)

Return `observations` and `actions`, the columns of the data of a session, and
`timestep_sizes`, the sizes of its timesteps, without the timesteps after the last one with
data, from [`last_timestep_with_data`](@ref), in a `NamedTuple`. Data without any value is
returned as it is, with every timestep. Used by the methods of [`condition_sessions`](@ref).
"""
function cut_after_last_timestep_with_data(
    observations::NamedTuple, actions::NamedTuple, timestep_sizes
)
    #The last timestep with data, after which the session ends
    n_timesteps = max(
        last_timestep_with_data(observations), last_timestep_with_data(actions)
    )

    #Data without any value has no timestep to end after
    n_timesteps == 0 && return (; observations, actions, timestep_sizes)

    return (;
        observations=map(column -> column[1:n_timesteps], observations),
        actions=map(column -> column[1:n_timesteps], actions),
        timestep_sizes=cut_timestep_sizes(timestep_sizes, n_timesteps),
    )
end

"""
    cut_timestep_sizes(timestep_sizes, n_timesteps)

Return the sizes of the first `n_timesteps` timesteps: those of a vector with a size for
each timestep, and a single size for every timestep as it is. Used by
[`cut_after_last_timestep_with_data`](@ref).
"""
function cut_timestep_sizes(timestep_sizes::AbstractVector, n_timesteps)
    return timestep_sizes[1:n_timesteps]
end
cut_timestep_sizes(timestep_size, n_timesteps) = timestep_size

"""
    with_common_element_types(columns_of_sessions)

Return the `NamedTuple`s of columns in `columns_of_sessions`, the observations or the
actions of each of several sessions, with the column of each name given the same element
type in every session: the types of its entries in all of them. Used by the methods of
[`condition_sessions`](@ref), so that the sessions have one type, as
[`MultipleSessionsInfo`](@ref) needs.
"""
function with_common_element_types(
    columns_of_sessions::AbstractVector{<:NamedTuple{names}}
) where {names}
    #The types of the entries of each name, in every session
    element_types = map(names) do name
        element_type = Union{}
        for columns in columns_of_sessions, entry in getproperty(columns, name)
            element_type = Union{element_type,typeof(entry)}
        end
        return element_type
    end

    #Each column gets the element type of its name
    return map(columns_of_sessions) do columns
        return NamedTuple{names}(
            map(
                (name, element_type) ->
                    convert(Vector{element_type}, getproperty(columns, name)),
                names,
                element_types,
            ),
        )
    end
end

## The sessions of another table ##

"""
    read_sessions_of_table(sessions_info, table)

Return the sessions in `table` as a [`MultipleSessionsInfo`](@ref), read with the column
settings that the sessions in `sessions_info` were read from their table with, and with
their other settings. Sessions that were given already prepared, without column settings,
are an error. Used by [`condition_sessions`](@ref).
"""
function read_sessions_of_table(sessions_info::MultipleSessionsInfo, table)
    #The settings that read the sessions' table
    column_settings = sessions_info.column_settings
    if column_settings === nothing
        throw(
            ArgumentError(
                "The sessions were given already prepared, without the column settings that read them from a table, so another table can't be read in the same way. Make the sessions from a table with MultipleSessionsInfo(cognitive_model, table; observation_columns, action_columns, session_columns), or give MultipleSessionsInfo their column_settings.",
            ),
        )
    end

    #A table without the actions can't be read as the sessions' own was, and the error says what to do to predict them
    first_session = first(sessions_info.sessions)
    check_has_action_columns(table, first_session.cognitive_model, column_settings)

    #Read the table with them, and with the other settings of the sessions
    return MultipleSessionsInfo(
        first_session.cognitive_model,
        table;
        session_settings(first_session)...,
        column_settings...,
    )
end

"""
    check_has_action_columns(table, cognitive_model, column_settings)

Throw an `ArgumentError` if `table` doesn't have a column that the sessions of
`cognitive_model` read their actions from, with the `action_columns` in `column_settings`,
the column settings of a [`MultipleSessionsInfo`](@ref). The error says how the actions of a
table that has none can be predicted: with the column added, and in every row a value that
these sessions read as a missing action, from [`describe_missing_action_value`](@ref). Used
by [`read_sessions_of_table`](@ref).
"""
function check_has_action_columns(
    table, cognitive_model::AbstractTimestepModel, column_settings::NamedTuple
)
    columns_of_table = keys(column_table(table))
    action_column_map = column_map(
        column_settings.action_columns, cognitive_model, ActionKind()
    )
    for column in Iterators.flatten(map(columns_used, values(action_column_map)))
        column in columns_of_table && continue
        throw(
            ArgumentError(
                "The table has no column named $column, which the sessions read their actions from. To predict the actions of a table that has none, add the column with $(describe_missing_action_value(column_settings.missing_action_values)). The columns of the table are $columns_of_table.",
            ),
        )
    end
    return nothing
end

#The sessions may have been made with other values for a missing action than missing, which is then a value like any other, so the error names a value that these sessions read as missing
"""
    describe_missing_action_value(missing_action_values)

Return a description of a value that sessions made with `missing_action_values`, the values
that stand for a missing action in their column settings, read as a missing action, for the
error of a table without actions: `missing` when it is among them, otherwise the first of
them that is a value and not a function, and [`ImputedMissingValue`](@ref) itself, which
always marks one, when they have neither. Used by [`check_has_action_columns`](@ref).
"""
function describe_missing_action_value(missing_action_values)
    missing_values = as_tuple(missing_action_values)
    if any(ismissing, missing_values)
        return "missing in every row"
    end
    index = findfirst(value -> !(value isa Function), missing_values)
    if index === nothing
        return "ImputedMissingValue() in every row, which marks a missing action, since the sessions were made without a value that stands for one"
    end
    return "$(repr(missing_values[index])) in every row, which the sessions were made to read as a missing action, with missing_action_values = $(repr(missing_action_values))"
end

"""
    check_same_sessions(conditioned, sessions_info)

Throw an `ArgumentError` if `conditioned`, the sessions read from another table, aren't the
sessions in `sessions_info`, those of a model, with the same data identifiers in the same
order. Used by [`condition_sessions`](@ref).
"""
function check_same_sessions(
    conditioned::MultipleSessionsInfo, sessions_info::MultipleSessionsInfo
)
    isequal(conditioned.session_ids, sessions_info.session_ids) && return nothing
    return throw(
        ArgumentError(
            "The table has the sessions $(first(conditioned.session_ids, 5)), but the model has $(first(sessions_info.session_ids, 5)), and condition_sessions gives the same sessions other data, in the same order, since what the model was prepared with for each session must still fit. For other sessions, make the model again with them.",
        ),
    )
end
