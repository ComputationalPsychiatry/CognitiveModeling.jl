## The units of a regression: what each row of its design stands for ##

#The regression of a parameter has a value of each predictor for every session, and a regression of data, in a downstream model, for every timestep of every session. The functions that build the design of a regression take its units, and read one value of each column for every unit, so that the same functions build the designs of both
"""
    SessionsAsUnits(sessions_info, model_name)

The units of a regression whose design has a row for each session in `sessions_info`, a
[`MultipleSessionsInfo`](@ref) with the table that the sessions were split from, as the
regression of a parameter in a [`HierarchicalRegressionParameters`](@ref) has them. A column
that the regression reads has one value in each session. `model_name` is the name of the
model that the regression is in, such as `"HierarchicalRegressionParameters"`, which the
errors of the functions that build the design name. Used by [`prepare_regressions`](@ref).
"""
struct SessionsAsUnits{Tsessions_info<:MultipleSessionsInfo}
    sessions_info::Tsessions_info
    model_name::String
end

"""
    TimestepsAsUnits(sessions_info, model_name)
    TimestepsAsUnits(sessions_info, model_name, session_of_each_unit, timestep_of_each_unit)

The units of a regression whose design has a row for a timestep of a session in
`sessions_info`, a [`MultipleSessionsInfo`](@ref) with the table that the sessions were
split from, as a regression of data on what the sessions did has them. The first form has
every timestep of every session, in the order of the sessions, and the second the timesteps
in `timestep_of_each_unit` of the sessions in `session_of_each_unit`, two vectors with the
number of the timestep and of the session of each unit. A column that the regression reads
has the value of the row of the table that the timestep was read from. `model_name` is the
name of the model that the regression is in, which the errors of the functions that build
the design name.
"""
struct TimestepsAsUnits{Tsessions_info<:MultipleSessionsInfo}
    sessions_info::Tsessions_info
    model_name::String
    session_of_each_unit::Vector{Int}
    timestep_of_each_unit::Vector{Int}

    #Only takes timesteps that the sessions have rows of the table for
    function TimestepsAsUnits(
        sessions_info::MultipleSessionsInfo,
        model_name::String,
        session_of_each_unit::AbstractVector{<:Integer},
        timestep_of_each_unit::AbstractVector{<:Integer},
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
        return new{typeof(sessions_info)}(
            sessions_info,
            model_name,
            Vector{Int}(session_of_each_unit),
            Vector{Int}(timestep_of_each_unit),
        )
    end
end

#Every timestep of every session, in the order of the sessions
function TimestepsAsUnits(sessions_info::MultipleSessionsInfo, model_name::String)
    rows_of_sessions = rows_of_sessions_in_table(sessions_info, model_name)
    session_of_each_unit = Int[]
    timestep_of_each_unit = Int[]
    for (session, rows) in enumerate(rows_of_sessions)
        append!(session_of_each_unit, fill(session, length(rows)))
        append!(timestep_of_each_unit, eachindex(rows))
    end
    return TimestepsAsUnits(
        sessions_info, model_name, session_of_each_unit, timestep_of_each_unit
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

Return the number of units in `units`, the units of a regression: its sessions, or the
timesteps of its sessions that it has. Used by the functions that build the design of a
regression, such as [`build_term_columns`](@ref).
"""
n_units(units::SessionsAsUnits) = n_sessions(units.sessions_info)
n_units(units::TimestepsAsUnits) = length(units.session_of_each_unit)

"""
    unit_names(units)

Return what the units in `units`, the units of a regression, are called in the errors and
the warnings of the functions that build its design, as a `NamedTuple` with the word for
one of them, `one`, and for several, `several`.
"""
unit_names(::SessionsAsUnits) = (; one="session", several="sessions")
unit_names(::TimestepsAsUnits) = (; one="timestep", several="timesteps")

"""
    read_one_value_of_each_unit(units, column, reader; missing_allowed=false)

Return the value of `column`, a column of the table that the sessions were split from, for
every unit in `units`, the units of a regression, as a vector in their order: for sessions,
the one value that the column has in the session, from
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
    return read_one_value_of_each_session(
        units.sessions_info, column, reader; missing_allowed
    )
end
function read_one_value_of_each_unit(
    units::TimestepsAsUnits, column::Symbol, reader::String; missing_allowed::Bool=false
)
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

"""
    read_level_of_each_unit(units, columns, reader)

Return the level of every unit in `units`, the units of a regression, in the columns in
`columns`, a tuple of names, as a vector in the order of the units: its value of a single
column, or a `NamedTuple` of its values of several. Each value is read with
[`read_one_value_of_each_unit`](@ref), whose errors start with `reader`. Used by
[`group_units`](@ref) and by the functions that build the design of a regression, such as
[`build_contrast_columns`](@ref).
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
