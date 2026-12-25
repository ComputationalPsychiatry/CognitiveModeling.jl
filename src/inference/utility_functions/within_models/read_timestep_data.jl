### NamedTuples WHOSE VALUES CAN HAVE TWO TYPES ###

#A call of its own, so that a value which can have two types gives one of two NamedTuples with a concrete field each: (; a = x) written out is inferred as a NamedTuple whose field type is the Union, which nothing is compiled for, while a call with a Union-typed argument is split by type
"""
    build_named_entry(::Val{name}, value)

Return `(; name = value)`. A `NamedTuple` which holds a value that can have two types is
built with `merge` of these. Used by [`select_timestep_values_to_save`](@ref) and by the
timesteps of fitted sessions.
"""
build_named_entry(::Val{name}, value) where {name} = NamedTuple{(name,)}((value,))

#A call of its own for the same reason: several values of which one can have two types, such as an action that is recorded on some timesteps and sampled as a number of another type on others, give one of two NamedTuples with concrete fields. The number of values is a type parameter, so that the function is compiled for each number of them
"""
    build_named_values(::Val{names}, values...)

Return the `NamedTuple` of `values` under `names`, in their order. Used by the timesteps of
fitted sessions, for the outputs of a model once those that are missing in the data are
filled in, which can have two types, as for [`build_named_entry`](@ref).
"""
function build_named_values(::Val{names}, values::Vararg{Any,N}) where {names,N}
    return NamedTuple{names}(values)
end

### READING THE DATA OF ONE TIMESTEP ###

"""
    select_row(columns, t)

Return the `NamedTuple` of the values at timestep `t` of `columns`, a `NamedTuple` of
vectors with one entry for each timestep. The values are read as a tuple with
[`read_row_entries`](@ref), so that a column which holds two types, such as an action that is
[`ImputedMissingValue`](@ref) on some timesteps, gives one of two `NamedTuple`s with
concrete fields rather than one without a definite type. Used by the models of several
sessions, which read the parameters of one session with it, and by a
[`FixedObservationsEnvironment`](@ref), which reads the observations of a timestep. A
fitted session reads the rows of its data with [`select_row_values`](@ref).
"""
function select_row(columns::NamedTuple{names}, t) where {names}

    #The values are read as a tuple, which keeps the type of the row with any number of columns. A recursive merge of NamedTuples isn't inferred from three columns on, so that every read allocated, and Enzyme aborted inside the sessions of a Turing.jl model
    return NamedTuple{names}(read_row_entries(Tuple(columns), t))
end

"""
    read_row_entries(columns, t)

Return the values at timestep `t` of `columns`, a tuple of vectors, as a tuple. Each value
is put in front of the values of the remaining columns by [`prepend_value`](@ref), a call
of its own, so that a value which can have two types gives one of two tuples with concrete
elements, since the compiler splits a call over the types of its arguments. Used by
[`select_row`](@ref).
"""
read_row_entries(columns::Tuple{}, t) = ()
function read_row_entries(columns::Tuple, t)
    return prepend_value(first(columns)[t], read_row_entries(Base.tail(columns), t))
end

"""
    prepend_value(value, values)

Return the tuple `values` with `value` in front. Used by [`read_row_entries`](@ref) and
[`read_values_of_row`](@ref).
"""
prepend_value(value, values::Tuple) = (value, values...)

#Written with a branch for each case, so that the compiler works the type out beforehand from the element type
"""
    latent_markers_in(element_type)

Return the union of the markers of a value that a fitted session samples,
[`ImputedMissingValue`](@ref) and [`SimulatedMissingValue`](@ref), which a column of data
whose entries are of `element_type` can hold, and `Union{}` when it can hold neither. Used
by [`row_value_status`](@ref).
"""
function latent_markers_in(element_type::Type)
    can_be_imputed = ImputedMissingValue <: element_type
    can_be_simulated = SimulatedMissingValue <: element_type
    if can_be_imputed && can_be_simulated
        return LatentValueMarker
    elseif can_be_imputed
        return ImputedMissingValue
    elseif can_be_simulated
        return SimulatedMissingValue
    else
        return Union{}
    end
end

#Reading a status costs little, but a timestep that reads more is compiled as a call of its own, which copies the values of the timestep, so nothing is read where the type of the column says the status
"""
    row_value_status(column, t)

Return the [`RowValueStatus`](@ref) of timestep `t` of `column`, the observations or the
actions of one name: the [`ValueStatus`](@ref) that a [`DataColumn`](@ref) keeps for the
timestep, and for any other vector that of its entry, as [`status_of_value`](@ref) gives
it, with the markers of a value to sample that the column can hold by its element type, from
[`latent_markers_in`](@ref). A column whose element type can hold no marker of
[`MarkerInData`](@ref), and one whose entries are all the same marker by their type, have
one status on every timestep, which is returned without reading the column. Used by
[`statuses_of_row`](@ref).
"""
Base.@propagate_inbounds function row_value_status(column::AbstractVector, t)
    latent_markers = latent_markers_in(eltype(column))

    #A status that the type of the column says
    if typeintersect(eltype(column), MarkerInData) === Union{}
        return RowValueStatus{latent_markers}(VALUE_IN_DATA)
    elseif Base.issingletontype(eltype(column))
        return RowValueStatus{latent_markers}(status_of_value(eltype(column).instance))
    end

    #The status of the timestep
    return RowValueStatus{latent_markers}(status_at(column, t))
end

"""
    status_at(column, t)

Return the [`ValueStatus`](@ref) that timestep `t` of `column` has: the one that a
[`DataColumn`](@ref) keeps, and for any other vector that of its entry, as
[`status_of_value`](@ref) gives it. Used by [`row_value_status`](@ref).
"""
Base.@propagate_inbounds status_at(column::DataColumn, t) = column.statuses[t]
Base.@propagate_inbounds status_at(column::AbstractVector, t) = status_of_value(column[t])

"""
    statuses_of_row(columns, t)

Return the [`RowValueStatus`](@ref) on timestep `t` of each of `columns`, a `NamedTuple` of
vectors with one entry for each timestep, as a tuple in the order of the columns, as
[`row_value_status`](@ref) gives them. Used by the timesteps of fitted sessions, which read
the row with them, with [`select_row_values`](@ref).
"""
function statuses_of_row(columns::NamedTuple, t)
    return map(column -> row_value_status(column, t), Tuple(columns))
end

#The value of a timestep that is imputed or simulated has the type of the values of its column, so that the rows of a session have one type whichever of their values are sampled, where a marker in its place gave a row type for each combination of them. The markers that a model receives stay markers, since the model takes them as its input
"""
    row_value(column, status, t)

Return what a fitted session reads from `column`, the observations or the actions of one
name, on timestep `t`, whose [`RowValueStatus`](@ref) is `status`: the value in the data, or
the marker that a model receives in place of one, [`UnimputedMissingValue`](@ref) or
[`NoValue`](@ref). For a value that the session imputes or simulates, it is the filler of a
[`DataColumn`](@ref), which stands in for the sampled value and isn't used, or the marker
itself when the column has no values. The entry of any other vector is returned as it is.
Used by [`select_row_values`](@ref).
"""
Base.@propagate_inbounds row_value(column::AbstractVector, status, t) = column[t]
Base.@propagate_inbounds function row_value(
    column::DataColumn{T,M}, status::RowValueStatus, t
) where {T,M}
    value_status = status.value_status

    #The markers that a model receives, where the column can hold them, which its type says
    if UnimputedMissingValue <: M && value_status === VALUE_NOT_IMPUTED
        return UnimputedMissingValue()
    end
    if NoValue <: M && value_status === VALUE_NOT_GIVEN
        return NoValue()
    end

    #A column without values, as its type can say, has only its markers to give for the values that are sampled
    if T === Union{} || isempty(column.values)
        if ImputedMissingValue <: M && value_status === VALUE_TO_IMPUTE
            return ImputedMissingValue()
        end
        if SimulatedMissingValue <: M && value_status === VALUE_TO_SIMULATE
            return SimulatedMissingValue()
        end
    end

    #The value in the data, or the filler in place of a value that is sampled
    return column.values[t]
end

"""
    select_row_values(columns, statuses, t)

Return the `NamedTuple` of what a fitted session reads on timestep `t` from `columns`, a
`NamedTuple` of vectors with one entry for each timestep: the [`row_value`](@ref) of each,
with its status in the tuple `statuses`, from [`statuses_of_row`](@ref). The values are read
as a tuple with [`read_values_of_row`](@ref), as [`select_row`](@ref) reads the entries.
Used by [`row_types_that_occur`](@ref), which gives a session the types of its rows. A
fitted session reads its rows with the method that takes their types.
"""
function select_row_values(columns::NamedTuple{names}, statuses::Tuple, t) where {names}
    return NamedTuple{names}(read_values_of_row(Tuple(columns), statuses, t))
end

"""
    read_values_of_row(columns, statuses, t)

Return the [`row_value`](@ref) on timestep `t` of each of `columns`, a tuple of vectors,
with its status in the tuple `statuses`, as a tuple, built as [`read_row_entries`](@ref)
builds the tuple of the entries. Used by [`select_row_values`](@ref).
"""
read_values_of_row(columns::Tuple{}, statuses::Tuple{}, t) = ()
function read_values_of_row(columns::Tuple, statuses::Tuple, t)
    return prepend_value(
        row_value(first(columns), first(statuses), t),
        read_values_of_row(Base.tail(columns), Base.tail(statuses), t),
    )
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

#What a session reads for a value of a column without values is the marker itself, which then says by its type that the value is sampled, and a column that can hold no value to sample says by the type of its status that it isn't, as a marker that a status stands for does by its own type. Any other marker, such as NoInitialValue, is among the values of its column, and can be the filler of a value that is sampled, so its type says nothing
"""
    is_value_to_sample(status, value)

Return whether a fitted session imputes or simulates a value of one timestep, from `status`,
its [`RowValueStatus`](@ref), and `value`, what the session read for it, from
[`row_value`](@ref): whether `value` is the marker itself, [`ImputedMissingValue`](@ref) or
[`SimulatedMissingValue`](@ref), or the status is that of such a value, in a column that can
hold one. [`NoValue`](@ref) and [`UnimputedMissingValue`](@ref), which a model receives,
aren't sampled. Used by the timesteps of fitted sessions and by
[`any_value_to_sample`](@ref).
"""
function is_value_to_sample(status::RowValueStatus{L}, value) where {L}
    value isa LatentValueMarker && return true
    (L === Union{} || value isa Union{NoValue,UnimputedMissingValue}) && return false
    return status.value_status === VALUE_TO_IMPUTE ||
           status.value_status === VALUE_TO_SIMULATE
end

#A column that can only hold one of the two says by the type of its status which of them a value that is sampled is
"""
    is_value_to_simulate(status)

Return whether a value that a fitted session samples, whose [`RowValueStatus`](@ref) is
`status`, is simulated and not imputed. Used by the timesteps of fitted sessions, which name
the variable of the value after it.
"""
is_value_to_simulate(::RowValueStatus{ImputedMissingValue}) = false
is_value_to_simulate(::RowValueStatus{SimulatedMissingValue}) = true
function is_value_to_simulate(status::RowValueStatus{LatentValueMarker})
    return status.value_status === VALUE_TO_SIMULATE
end

#The values are taken one at a time, which the compiler follows through the types, so that it knows beforehand when nothing of a row can be sampled, and when something always is
"""
    has_value_to_sample(statuses, data)

Return whether any value of one timestep is to be imputed or simulated, as
[`is_value_to_sample`](@ref) says of each: of `data`, the `NamedTuple` of the actions or the
observations of the timestep, from [`select_row_values`](@ref), with `statuses`, the
[`RowValueStatus`](@ref) of each in a tuple, from [`statuses_of_row`](@ref). Used by the
timesteps of fitted sessions, which take the data as it is when nothing is missing.
"""
function has_value_to_sample(statuses::Tuple, data::NamedTuple)
    return any_value_to_sample(statuses, Tuple(data))
end

"""
    any_value_to_sample(statuses, values)

Return whether any of `values`, a tuple with what a fitted session read on one timestep, is
to be imputed or simulated, as [`is_value_to_sample`](@ref) says of each with its status in
the tuple `statuses`. Used by [`has_value_to_sample`](@ref).
"""
any_value_to_sample(statuses::Tuple{}, values::Tuple{}) = false
function any_value_to_sample(statuses::Tuple, values::Tuple)
    return is_value_to_sample(first(statuses), first(values)) ||
           any_value_to_sample(Base.tail(statuses), Base.tail(values))
end

### THE VALUES OF A TIMESTEP OF A FITTED SESSION ###

#The action that the environment received is made here from the action, and not handed in beside it. When an action can have one of two types, the compiler would otherwise count the types of the two as if they could differ, which gives more types of these values than it keeps apart
"""
    collect_fitted_timestep_values(session_info, cognitive, environment)

Return the values of a timestep of a fitted session with an environment, from `cognitive`
and `environment`, what the timestep of each model gave: its `new_state`, its `output`, its
`output_distribution` with `no_output`, its `outputs_to_condition_on` and its
`parameters_valid`. They are arranged as those of a simulation, with the values of the
cognitive model at the top, and those of the environment under `environment`, in its own
names, where the observation and the action are passed on as the maps of `session_info` do.
Used by the timesteps of fitted sessions.
"""
function collect_fitted_timestep_values(
    session_info::SessionInfo, cognitive::NamedTuple, environment::NamedTuple
)

    #Collect the environment's values, in its own names. The observations and the actions can have one of two types, so they go in through build_named_entry
    environment_timestep_values = merge(
        (; state=environment.new_state),
        build_named_entry(Val(:observation), environment.output),
        build_named_entry(
            Val(:action), map_names(cognitive.output, session_info.action_map)
        ),
        (;
            observation_distribution=environment.output_distribution,
            no_observation=environment.no_output,
            observations_to_condition_on_at_timestep=environment.outputs_to_condition_on,
        ),
    )

    #Collect the cognitive model's values at the top, with the environment's under environment
    return merge(
        (; state=cognitive.new_state),
        build_named_entry(
            Val(:observation), map_names(environment.output, session_info.observation_map)
        ),
        build_named_entry(Val(:action), cognitive.output),
        (;
            action_distribution=cognitive.output_distribution,
            no_action=cognitive.no_output,
            actions_to_condition_on_at_timestep=cognitive.outputs_to_condition_on,
            parameters_valid=combine_parameters_valid(
                cognitive.parameters_valid, environment.parameters_valid
            ),
        ),
        build_named_entry(Val(:environment), environment_timestep_values),
    )
end
