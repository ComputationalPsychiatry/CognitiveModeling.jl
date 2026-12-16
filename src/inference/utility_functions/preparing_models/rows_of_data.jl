## The types of the rows of the data of a session ##

#The rows themselves aren't kept, which would double the data in memory, and Reactant.jl can't compile a function which holds a vector whose element type is a union of NamedTuple or Tuple types, since it reads the parameters of the union as those of one type
"""
    RowType{T}

The type of the row of each timestep of one kind of data of a session, the actions, the
observations or the environment's observations, as a type parameter: `T` is the union of the
`NamedTuple` types of the rows that occur, as [`row_types_that_occur`](@ref) gives it. A
[`SessionInfo`](@ref) keeps one for each kind of data, and a fitted session reads the row of
each timestep as one of those types, with [`select_row_values`](@ref). It has no fields, so
that it costs nothing to keep and an inference backend that compiles the session sees only
its type.
"""
struct RowType{T} end

"""
    row_types_that_occur(columns, n_timesteps)

Return the union of the types of the rows of `columns`, a `NamedTuple` with one vector for
each name, on each of `n_timesteps` timesteps, as [`select_row_values`](@ref) gives them,
which is `Union{}` without timesteps. A row of columns which hold a marker that a model
receives on some timesteps, [`UnimputedMissingValue`](@ref) or [`NoValue`](@ref), can have
one type for each combination of the markers, and only those that occur are kept. A value
that is imputed or simulated has the type of the values of its [`DataColumn`](@ref) in the
row, so it adds no type. Used by [`prepare_session`](@ref), for the fields
`row_type_of_observations`, `row_type_of_actions` and
`row_type_of_environment_observations` of a [`SessionInfo`](@ref).
"""
function row_types_that_occur(columns::NamedTuple, n_timesteps::Integer)
    #Each type that occurs is kept once, and a new one is added to the union only when it is new
    types = Type[]
    for t in 1:n_timesteps
        row_type = typeof(select_row_values(columns, statuses_of_row(columns, t), t))
        any(known_type -> known_type === row_type, types) || push!(types, row_type)
    end
    return Union{types...}
end

"""
    select_row_values(columns, statuses, t, ::RowType{T})

Return the row of timestep `t` of `columns`, with the [`row_value`](@ref) of each column by
its status in the tuple `statuses`, from [`statuses_of_row`](@ref), as one of the types in
`T`, the union of the types of its rows that occur, from a [`RowType`](@ref): the
`NamedTuple` type whose fields have the types of the values of the timestep, which is built
with each value of the known type of its field. A row built from columns which hold a marker
that a model receives on some timesteps can have one type for each combination of the
markers, and the compiler keeps no more than three types apart, so the row that the method
without the types builds has no type that the compiler knows from two such columns on, and a
session which reads it looks up what to call on every timestep, where this one has only the
types that occur, which the compiler splits a timestep over while there are no more than
three. Used by the timesteps of fitted sessions.
"""
@generated function select_row_values(
    columns::NamedTuple{names}, statuses::Tuple, t, ::RowType{T}
) where {names,T}
    #Data without names has an empty row on each timestep
    isempty(names) && return :((;))

    #What the session reads from each column on the timestep, each read in a statement of its own
    values = [Symbol(:value_, index) for index in eachindex(names)]
    reads = [
        :($(values[index]) = row_value(getfield(columns, $index), statuses[$index], t)) for
        index in eachindex(names)
    ]

    #The row is the type in the union whose fields have the types of the values, built with each value as that type
    rows = map(Base.uniontypes(T)) do row_type
        field_types = fieldtypes(row_type)
        checks = [
            :($(values[index]) isa $(field_types[index])) for index in eachindex(names)
        ]
        typed_values = [
            :($(values[index])::$(field_types[index])) for index in eachindex(names)
        ]
        return :(
            if $(foldr((check, rest) -> :($check && $rest), checks))
                return $row_type(($(typed_values...),))
            end
        )
    end
    return quote
        $(reads...)
        $(rows...)
        return throw_row_of_another_type(t, $(T))
    end
end

"""
    throw_row_of_another_type(t, row_types)

Throw an error for a row of timestep `t` whose type isn't among `row_types`, the types of
the rows that a session found in its data, which happens only when the data changed after
the session was prepared. Used by [`select_row_values`](@ref).
"""
@noinline function throw_row_of_another_type(t, row_types)
    return error(
        "The row of timestep $t has a type that isn't among the types of the rows of the session's data, $row_types. Prepare the session again after changing its data.",
    )
end

"""
    with_row_types_of_all(sessions)

Return `sessions`, a vector of [`SessionInfo`](@ref), with the types of the rows of each
kind of data, in the fields `row_type_of_observations`, `row_type_of_actions` and
`row_type_of_environment_observations`, made the same in every session: the union of the
types of the rows of all of them, as [`union_of_row_types`](@ref) gives it. Sessions whose
data has the same columns then have one type, as a [`MultipleSessionsInfo`](@ref) needs, and
each reads its rows with no more types than occur in all of them together. A session whose
row types are those already is kept as it is. Used by `MultipleSessionsInfo`.
"""
function with_row_types_of_all(sessions::AbstractVector{<:SessionInfo})
    #The types of the rows of every session, for each kind of data
    row_type_of_observations = union_of_row_types(
        session -> session.row_type_of_observations, sessions
    )
    row_type_of_actions = union_of_row_types(
        session -> session.row_type_of_actions, sessions
    )
    row_type_of_environment_observations = union_of_row_types(
        session -> session.row_type_of_environment_observations, sessions
    )

    #Every session gets those types
    return map(
        session -> with_row_types(
            session,
            row_type_of_observations,
            row_type_of_actions,
            row_type_of_environment_observations,
        ),
        sessions,
    )
end

"""
    union_of_row_types(row_type_of, sessions)

Return the [`RowType`](@ref) with the union of the types of the rows of one kind of data of
every session in `sessions`, where `row_type_of` gives the `RowType` of a session. Used by
[`with_row_types_of_all`](@ref).
"""
function union_of_row_types(row_type_of, sessions::AbstractVector{<:SessionInfo})
    return RowType{
        mapreduce(
            session -> type_of_rows(row_type_of(session)),
            (first_type, second_type) -> Union{first_type,second_type},
            sessions,
        ),
    }()
end

"""
    type_of_rows(row_type)

Return `T`, the union of the types of the rows of a [`RowType{T}`](@ref RowType). Used by
[`union_of_row_types`](@ref).
"""
type_of_rows(::RowType{T}) where {T} = T

"""
    with_row_types(session_info, row_type_of_observations, row_type_of_actions,
                   row_type_of_environment_observations)

Return `session_info`, a [`SessionInfo`](@ref), with the given [`RowType`](@ref)s of its
data in place of its own, and everything else the same. It is returned as it is when they
are its own. Used by [`with_row_types_of_all`](@ref).
"""
function with_row_types(
    session_info::SessionInfo,
    row_type_of_observations::RowType,
    row_type_of_actions::RowType,
    row_type_of_environment_observations::RowType,
)
    #Types that are the session's own leave it as it is
    if row_type_of_observations === session_info.row_type_of_observations &&
        row_type_of_actions === session_info.row_type_of_actions &&
        row_type_of_environment_observations ===
        session_info.row_type_of_environment_observations
        return session_info
    end
    return SessionInfo(
        session_info.cognitive_model,
        session_info.environment,
        session_info.observation_map,
        session_info.action_map,
        session_info.include_environment,
        session_info.includes_environment,
        session_info.observations,
        session_info.actions,
        session_info.environment_observations,
        row_type_of_observations,
        row_type_of_actions,
        row_type_of_environment_observations,
        session_info.actions_to_condition_on,
        session_info.observations_to_condition_on,
        session_info.n_timesteps,
        session_info.who_starts,
        session_info.timestep_sizes,
        session_info.saved_timestep_sizes,
        session_info.save_cognitive_trajectories,
        session_info.save_environment_trajectories,
        session_info.last_timestep_with_action,
        session_info.last_timestep_with_observation,
        session_info.check_parameter_domains,
        session_info.previous_observation,
        session_info.previous_action,
        session_info.previous_environment_observation,
    )
end
