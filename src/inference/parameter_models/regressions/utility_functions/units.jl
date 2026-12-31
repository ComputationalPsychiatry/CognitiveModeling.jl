### THE UNITS OF A REGRESSION: WHAT EACH ROW OF ITS DESIGN STANDS FOR ###

#The regression of a parameter has a value of each predictor for every session, and a regression of data, in a downstream model, for every timestep of every session. The functions that build the design of a regression take its units, and read one value of each column for every unit, so that the same functions build the designs of both
"""
    SessionsAsUnits(sessions_info, model_name; names_from_sessions=nothing)
    SessionsAsUnits(sessions_info, model_name, session_of_each_unit;
                    names_from_sessions=nothing)

The units of a regression whose design has a row for a session in `sessions_info`, a
[`MultipleSessionsInfo`](@ref) with the table that the sessions were split from, as the
regression of a parameter in a [`HierarchicalRegressionParameters`](@ref) has them. The
first form has every session, in their order, and the second the sessions in
`session_of_each_unit`, a vector with the number of the session of each unit. A column that
the regression reads has one value in each session. `model_name` is the name of the model
that the regression is in, such as `"HierarchicalRegressionParameters"`, which the errors of
the functions that build the design name.

`names_from_sessions` is `nothing` for a regression that only reads the table, as the
regression of a parameter does, since the sessions haven't run when the parameters are
given. For a regression of data in a downstream model, it has the names of what the
sessions give the model, from [`names_given_by_sessions`](@ref), which a predictor can then
be, as [`column_from_sessions`](@ref) describes. Used by [`prepare_regressions`](@ref).
"""
struct SessionsAsUnits{Tsessions_info<:MultipleSessionsInfo,Tnames_from_sessions}
    sessions_info::Tsessions_info
    model_name::String
    session_of_each_unit::Vector{Int}
    names_from_sessions::Tnames_from_sessions

    #Only takes sessions that there are
    function SessionsAsUnits(
        sessions_info::MultipleSessionsInfo,
        model_name::String,
        session_of_each_unit::AbstractVector{<:Integer};
        names_from_sessions=nothing,
    )
        for session in session_of_each_unit
            if !(session in eachindex(sessions_info.sessions))
                throw(
                    ArgumentError(
                        "A unit of a regression is session number $session, but there are $(n_sessions(sessions_info)) sessions.",
                    ),
                )
            end
        end
        return new{typeof(sessions_info),typeof(names_from_sessions)}(
            sessions_info,
            model_name,
            Vector{Int}(session_of_each_unit),
            names_from_sessions,
        )
    end
end

#Every session, in their order
function SessionsAsUnits(
    sessions_info::MultipleSessionsInfo, model_name::String; names_from_sessions=nothing
)
    return SessionsAsUnits(
        sessions_info,
        model_name,
        collect(eachindex(sessions_info.sessions));
        names_from_sessions,
    )
end

"""
    TimestepsAsUnits(sessions_info, model_name; names_from_sessions=nothing)
    TimestepsAsUnits(sessions_info, model_name, session_of_each_unit, timestep_of_each_unit;
                     names_from_sessions=nothing)

The units of a regression whose design has a row for a timestep of a session in
`sessions_info`, a [`MultipleSessionsInfo`](@ref) with the table that the sessions were
split from, as a regression of data on what the sessions did has them. The first form has
every timestep of every session, in the order of the sessions, and the second the timesteps
in `timestep_of_each_unit` of the sessions in `session_of_each_unit`, two vectors with the
number of the timestep and of the session of each unit. A column that the regression reads
has the value of the row of the table that the timestep was read from. `model_name` is the
name of the model that the regression is in, which the errors of the functions that build
the design name, and `names_from_sessions` has the names of what the sessions give the
model, as for [`SessionsAsUnits`](@ref).
"""
struct TimestepsAsUnits{Tsessions_info<:MultipleSessionsInfo,Tnames_from_sessions}
    sessions_info::Tsessions_info
    model_name::String
    session_of_each_unit::Vector{Int}
    timestep_of_each_unit::Vector{Int}
    names_from_sessions::Tnames_from_sessions

    #Only takes timesteps that the sessions have rows of the table for
    function TimestepsAsUnits(
        sessions_info::MultipleSessionsInfo,
        model_name::String,
        session_of_each_unit::AbstractVector{<:Integer},
        timestep_of_each_unit::AbstractVector{<:Integer};
        names_from_sessions=nothing,
    )
        rows_of_sessions = rows_of_sessions_in_table(sessions_info, model_name)
        if length(session_of_each_unit) != length(timestep_of_each_unit)
            throw(
                ArgumentError(
                    "The units of a regression have a session and a timestep each, but $(length(session_of_each_unit)) sessions and $(length(timestep_of_each_unit)) timesteps were given.",
                ),
            )
        end
        for (session, timestep) in zip(session_of_each_unit, timestep_of_each_unit)
            if !(session in eachindex(rows_of_sessions)) ||
                !(timestep in eachindex(rows_of_sessions[session]))
                throw(
                    ArgumentError(
                        "A unit of a regression is timestep $timestep of session number $session, which the table that the sessions were split from has no row for.",
                    ),
                )
            end
        end
        return new{typeof(sessions_info),typeof(names_from_sessions)}(
            sessions_info,
            model_name,
            Vector{Int}(session_of_each_unit),
            Vector{Int}(timestep_of_each_unit),
            names_from_sessions,
        )
    end
end

#Every timestep of every session, in the order of the sessions
function TimestepsAsUnits(
    sessions_info::MultipleSessionsInfo, model_name::String; names_from_sessions=nothing
)
    rows_of_sessions = rows_of_sessions_in_table(sessions_info, model_name)
    session_of_each_unit = Int[]
    timestep_of_each_unit = Int[]
    for (session, rows) in enumerate(rows_of_sessions)
        append!(session_of_each_unit, fill(session, length(rows)))
        append!(timestep_of_each_unit, eachindex(rows))
    end
    return TimestepsAsUnits(
        sessions_info,
        model_name,
        session_of_each_unit,
        timestep_of_each_unit;
        names_from_sessions,
    )
end

"""
    rows_of_sessions_in_table(sessions_info, model_name)

Return the rows that each session in `sessions_info` has in the table that the sessions were
split from, a row for each of its timesteps, as a vector with the numbers of the rows of
each session. Sessions without a table are an error, which names `model_name`, the model
that reads the table by its timesteps. Used by [`TimestepsAsUnits`](@ref).
"""
function rows_of_sessions_in_table(sessions_info::MultipleSessionsInfo, model_name::String)
    if !(sessions_info.table isa NamedTuple) || sessions_info.session_rows === nothing
        throw(
            ArgumentError(
                "$model_name reads the table that the sessions were split from by the timesteps of the sessions, but the sessions have no table. Split them from a table with MultipleSessionsInfo, and read the table when the full model is prepared, where the sessions still have it.",
            ),
        )
    end
    return sessions_info.session_rows
end

"""
    RegressionUnits

The units of a regression, which the functions that build its design take:
[`SessionsAsUnits`](@ref), with a unit for each session, or [`TimestepsAsUnits`](@ref), with
a unit for each timestep of each session.
"""
const RegressionUnits = Union{SessionsAsUnits,TimestepsAsUnits}

"""
    n_units(units)

Return the number of units in `units`, the units of a regression: the sessions or the
timesteps of sessions that it has. Used by the functions that build the design of a
regression, such as [`build_term_columns`](@ref).
"""
n_units(units::RegressionUnits) = length(units.session_of_each_unit)

"""
    unit_names(units)

Return what the units in `units`, the units of a regression, are called in the errors and
the warnings of the functions that build its design, as a `NamedTuple` with the word for one
of them, `one`, and for several, `several`. Used by the functions that build a design and by
a downstream model with regressions.
"""
unit_names(::SessionsAsUnits) = (; one="session", several="sessions")
unit_names(::TimestepsAsUnits) = (; one="timestep", several="timesteps")

"""
    select_units(units, kept)

Return the units at the places in `kept` among `units`, the units of a regression, as units
of the same kind, in the order of `kept`. Used by a downstream model with regressions, for
the units that a regression has a row for.
"""
function select_units(units::SessionsAsUnits, kept::AbstractVector{<:Integer})
    return SessionsAsUnits(
        units.sessions_info,
        units.model_name,
        units.session_of_each_unit[kept];
        names_from_sessions=units.names_from_sessions,
    )
end
function select_units(units::TimestepsAsUnits, kept::AbstractVector{<:Integer})
    return TimestepsAsUnits(
        units.sessions_info,
        units.model_name,
        units.session_of_each_unit[kept],
        units.timestep_of_each_unit[kept];
        names_from_sessions=units.names_from_sessions,
    )
end

"""
    describe_unit(units, unit)

Return a description of the unit at the place `unit` among `units`, the units of a
regression, for the errors: its session, as in `the session "S2"`, or its timestep and its
session, as in `timestep 2 of the session "S2"`. Used by a downstream model with
regressions.
"""
function describe_unit(units::SessionsAsUnits, unit::Integer)
    session = units.session_of_each_unit[unit]
    return "the session $(repr(units.sessions_info.session_ids[session]))"
end
function describe_unit(units::TimestepsAsUnits, unit::Integer)
    session = units.session_of_each_unit[unit]
    timestep = units.timestep_of_each_unit[unit]
    return "timestep $timestep of the session $(repr(units.sessions_info.session_ids[session]))"
end

"""
    read_one_value_of_each_unit(units, column, reader; missing_allowed=false)

Return the value of `column`, a column of the table that the sessions were split from, for
every unit in `units`, the units of a regression, as a vector in their order: for sessions,
the one value that the column has in the session of the unit, from
[`read_one_value_of_each_session`](@ref), and for timesteps, the value in the row of the
timestep. A missing value is an error unless `missing_allowed` is `true`. The errors start
with `reader`, a description of what reads the column, such as
`"HierarchicalRegressionParameters predicts learning_rate from"`. Used by
[`read_level_of_each_unit`](@ref) and by the functions that build the design of a
regression, such as [`read_predictor_values`](@ref).
"""
function read_one_value_of_each_unit(
    units::SessionsAsUnits, column::Symbol, reader::String; missing_allowed::Bool=false
)
    check_is_column_of_table(units, column, reader)
    return read_one_value_of_each_session(
        units.sessions_info,
        column,
        reader;
        missing_allowed,
        sessions=units.session_of_each_unit,
    )
end
function read_one_value_of_each_unit(
    units::TimestepsAsUnits, column::Symbol, reader::String; missing_allowed::Bool=false
)
    check_is_column_of_table(units, column, reader)
    values_of_sessions = session_column_values(units.sessions_info, column)
    return map(units.session_of_each_unit, units.timestep_of_each_unit) do session, timestep
        value = values_of_sessions[session][timestep]
        if !missing_allowed && ismissing(value)
            throw(
                ArgumentError(
                    "$reader the column $column, which is missing in timestep $timestep of the session $(repr(units.sessions_info.session_ids[session])). Each timestep that a regression has a row for must have a value of every column that the regression reads.",
                ),
            )
        end
        return value
    end
end

#The levels of varying effects and their groups are known when a design is built, so they are read from the table, where a predictor can be what the sessions give when the model runs: a categorical one then has the levels that it is given, or the possible values that the cognitive model gives its column
"""
    check_is_column_of_table(units, column, reader)

Throw an `ArgumentError` if `column`, a name that is read as a column of the table for the
units in `units`, is something that the sessions give when the model runs, as
[`column_from_sessions`](@ref) finds it, which only a predictor can be, or, for units with
the names of what the sessions give, isn't a column of the table either, or is a column that
the sessions read an observation or an action from, from [`columns_of_session_data`](@ref).
A name that isn't a column and has to do with the environment model gets the message of
[`describe_environment_name_not_found`](@ref). Units without the names of what the sessions
give, as those of the regression of a parameter, pass. The error starts with `reader`, a
description of what reads the column. Used by [`read_one_value_of_each_unit`](@ref).
"""
function check_is_column_of_table(units::RegressionUnits, column::Symbol, reader::String)
    names_from_sessions = units.names_from_sessions
    names_from_sessions === nothing && return nothing
    from_sessions = column_from_sessions(units, column, reader)
    if from_sessions !== nothing
        throw(
            ArgumentError(
                "$reader $column, which is $(describe_kind_of_model(from_sessions.kind)), where a column of the table is needed. What the sessions give when the model runs can be a predictor, continuous or categorical, and the levels of varying effects and their groups are read from columns of the table.",
            ),
        )
    end
    table = units.sessions_info.table
    if table isa NamedTuple && !haskey(table, column)
        #A name that has to do with the environment model says what is amiss with it
        of_environment = describe_environment_name_not_found(
            units.sessions_info, names_from_sessions, column
        )
        of_environment === nothing ||
            throw(ArgumentError("$reader $column, $of_environment"))
        throw(
            ArgumentError(
                "$reader $column, which is neither a column of the table that the sessions were split from nor a parameter, a state, an observation or an action of the cognitive model. The table has the columns $(keys(table)), and the cognitive model has the parameters $(names_from_sessions.parameters), the states $(names_from_sessions.states), the observations $(names_from_sessions.observations) and the actions $(names_from_sessions.actions).",
            ),
        )
    end

    #A column that the sessions have an observation or an action from is read from the sessions, under the name that the model has for it
    for (column_of_data, described) in columns_of_session_data(units.sessions_info)
        column_of_data === column || continue
        throw(
            ArgumentError(
                "$reader the column $column, which the sessions read their $described from. A predictor is what the sessions have when the model runs, also when they are simulated, so name it as the cognitive model names it, as a continuous predictor.",
            ),
        )
    end
    return nothing
end

"""
    read_level_of_each_unit(units, columns, reader)

Return the level of every unit in `units`, the units of a regression, in the columns in
`columns`, a tuple of names, as a vector in the order of the units: its value of a single
column, or a `NamedTuple` of its values of several. Each value is read with
[`read_one_value_of_each_unit`](@ref), whose errors start with `reader`. Used by
[`group_units`](@ref) and by the functions that build the design of a regression, such as
[`build_coding_columns`](@ref).
"""
function read_level_of_each_unit(
    units::RegressionUnits, columns::Tuple{Vararg{Symbol}}, reader::String
)

    #The value of each column for each unit
    values_of_columns = map(
        column -> read_one_value_of_each_unit(units, column, reader), columns
    )

    #The level of a unit is its value of a single column, or the NamedTuple of its values of several
    return map(1:n_units(units)) do i
        values = map(values_of_column -> values_of_column[i], values_of_columns)
        return length(columns) == 1 ? only(values) : NamedTuple{columns}(values)
    end
end

"""
    group_units(units, group_by, reader)

Return the groups of the units in `units`, the units of a regression, by the values of the
columns in `group_by`, a tuple of names: a `NamedTuple` with the group of every unit,
`group_of_each_unit`, the number of groups, `n_groups`, and the symbol name of each group,
`group_symbol_names`, made from its values as [`session_id_to_symbol`](@ref) makes the
symbol name of a session from its data identifier. Groups are numbered in the order of
their first unit. The errors of reading the columns start with `reader`, as for
[`read_level_of_each_unit`](@ref). Used by [`find_varying_effects_levels`](@ref) and
[`find_groups_of_levels`](@ref).
"""
function group_units(
    units::RegressionUnits, group_by::Tuple{Vararg{Symbol}}, reader::String
)

    #The group of a unit is its level in the columns
    group_of_units = read_level_of_each_unit(units, group_by, reader)

    #Groups are numbered in the order of their first unit
    groups = unique(group_of_units)
    return (;
        group_of_each_unit=[
            something(findfirst(isequal(group), groups)) for group in group_of_units
        ],
        n_groups=length(groups),
        group_symbol_names=map(session_id_to_symbol, groups),
    )
end
