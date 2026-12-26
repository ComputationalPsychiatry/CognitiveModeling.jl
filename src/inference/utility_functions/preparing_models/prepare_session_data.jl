### PREPARING THE DATA OF A SESSION ###

"""
    collect_values_to_condition_on(columns)

Return the values to condition on of each action or observation in `columns`, a `NamedTuple`
with one vector per name, as a `NamedTuple` of vectors in the order of the timesteps.
Fitting scores these against the distributions the model gave on the same timesteps: the
actions against the cognitive model's, and the observations against the environment's. Each
vector has the element type of its column without [`ImputedMissingValue`](@ref) and the
other markers, so that a session without values to condition on for a name gets an empty
vector of the same type as other sessions, which scores nothing. A name whose column can
only hold those markers is left out, which is decided by its type, so that it is the same
for every session of a table. Used by [`prepare_session`](@ref), whose `SessionInfo` keeps
the results in its fields `actions_to_condition_on` and `observations_to_condition_on`.
"""
function collect_values_to_condition_on(columns::NamedTuple{names}) where {names}
    values_to_condition_on = map(columns) do column
        element_type = Base.typesplit(
            eltype(column), Union{LatentValueMarker,AbstractNoValue}
        )
        return Vector{element_type}(filter(is_value_to_condition_on, column))
    end
    names_with_a_type = Tuple(
        name for
        name in names if eltype(getproperty(values_to_condition_on, name)) !== Union{}
    )
    return NamedTuple{names_with_a_type}(values_to_condition_on)
end

"""
    narrow_element_type(column)

Return `column` with the types it holds as its element type, when its element type is `Any`
or another abstract type that isn't a `Union`, and `column` itself otherwise. A vector
written as `[true, ImputedMissingValue(), true]` has the element type `Any`, since only
`missing` is promoted to a `Union`, and an `Any` in the data makes every timestep run with
its types unknown. Used by [`mark_missing_values`](@ref), [`build_column`](@ref) and
[`mark_missing_entries`](@ref).
"""
function narrow_element_type(column::AbstractVector)
    T = eltype(column)
    (isconcretetype(T) || T isa Union) && return column
    narrowed_type = Union{}
    for value in column
        narrowed_type = Union{narrowed_type,typeof(value)}
    end
    return Vector{narrowed_type}(column)
end

"""
    column_can_hold(column, missing_value)

Return whether `column` can hold `missing_value`, by its element type, or holds a value which
is equal to it without having its type, such as `-1.0` for `-1`, as `isequal` compares them.
For a function, return whether `column` holds a value it returns `true` for. Used by
[`mark_missing_values`](@ref).
"""
function column_can_hold(column::AbstractVector, missing_value)
    return typeof(missing_value) <: eltype(column) || any(isequal(missing_value), column)
end
function column_can_hold(column::AbstractVector, missing_value::Function)
    return any(value -> matches_missing_value(missing_value, value), column)
end

"""
    matches_missing_value(missing_value, value)

Return whether `value` in the data stands for a missing one by `missing_value`, one of the
values given for missing ones: whether `missing_value` returns `true` for `value` when it is
a function, and whether the two are equal, as `isequal` compares them, otherwise. Used by
[`is_missing_data_value`](@ref), [`mark_missing_values`](@ref) and
[`column_can_hold`](@ref).
"""
matches_missing_value(missing_value, value) = isequal(missing_value, value)
matches_missing_value(missing_value::Function, value) = missing_value(value) === true

"""
    missing_value_marker(impute)

Return the marker which the missing values in the data of a session become:
[`ImputedMissingValue`](@ref) when they are imputed, and [`UnimputedMissingValue`](@ref)
when `impute` is `false`. Used by [`mark_missing_values`](@ref), [`build_column`](@ref) and
[`mark_missing_entries`](@ref).
"""
function missing_value_marker(impute::Bool)
    return impute ? ImputedMissingValue() : UnimputedMissingValue()
end

"""
    is_missing_data_value(value, missing_values)

Return whether `value` is missing in the data: [`ImputedMissingValue`](@ref) itself, or
matched by one of `missing_values`, as [`matches_missing_value`](@ref) says. Used by
[`build_column`](@ref), for a value which is built from several columns.
"""
function is_missing_data_value(value, missing_values::Tuple)
    return value isa ImputedMissingValue ||
           any(missing_value -> matches_missing_value(missing_value, value), missing_values)
end

"""
    narrow_parts(value)

Return `value` with each array in it narrowed to the types it holds, such as a
`Vector{Float64}` for a `Vector{Union{Missing,Float64}}` without a missing element, and
`value` itself when there is nothing to narrow. Used by
[`narrow_arrays_in_values`](@ref).
"""
narrow_parts(value) = value
narrow_parts(value::Union{Tuple,NamedTuple}) = map(narrow_parts, value)
function narrow_parts(value::AbstractArray)
    #An array whose element type is concrete and has no parts is narrow already
    T = eltype(value)
    isconcretetype(T) && !(T <: Union{AbstractArray,Tuple,NamedTuple}) && return value

    #Otherwise, a new array gets its element type from the values it holds, unless it is narrow already
    narrowed = map(narrow_parts, value)
    return typeof(narrowed) == typeof(value) ? value : narrowed
end

"""
    narrow_arrays_in_values(column)

Return `column` with the arrays in its values narrowed by [`narrow_parts`](@ref), and its
element type made to match them, keeping its other types, such as that of a marker.
`column` itself is returned when no value changes, so that a column marked for a whole
table keeps its element type in each session. Used by [`mark_missing_values`](@ref) and
[`build_column`](@ref).
"""
function narrow_arrays_in_values(column::AbstractVector)
    #Asserted to be a Bool, since for an AbstractVector of unknown type any could return something else, which JET reports
    any(value -> value isa Union{AbstractArray,Tuple,NamedTuple}, column)::Bool ||
        return column
    narrowed = map(narrow_parts, column)
    all(((new, old),) -> new === old, zip(narrowed, column)) && return column

    #The element type loses the types with parts, and gets those of the narrowed values
    T = Base.typesplit(eltype(column), Union{AbstractArray,Tuple,NamedTuple})
    for value in narrowed
        value isa Union{AbstractArray,Tuple,NamedTuple} && (T = Union{T,typeof(value)})
    end
    return convert(Vector{T}, narrowed)
end

"""
    mark_missing_values(columns, missing_values, impute)

Return `columns`, a `NamedTuple` with one vector per name, or a single vector, with every
value which is matched by one of `missing_values`, as [`matches_missing_value`](@ref) says,
replaced by the marker for a missing value: [`ImputedMissingValue`](@ref) when `impute` is
`true`. When it is `false`, the marker is [`UnimputedMissingValue`](@ref), which every
`ImputedMissingValue()` that is in the data already becomes too. The arrays in the values
that are kept are narrowed to the types they hold, by [`narrow_arrays_in_values`](@ref).

A column gets the type of the marker in its element type when its element type allows one of
the values, whether it holds one or not, so that sessions whose columns have the same types
keep them, or when it holds a value equal to one of them of another type, such as `-1.0` for
`-1`, or a value that one of them, a function, returns `true` for. Any other column is kept
as it is, after [`narrow_element_type`](@ref). A column whose element type has a marker is
returned as a [`DataColumn`](@ref), as [`as_data_column`](@ref) makes it, and one that is a
`DataColumn` already is returned as it is when nothing in it is replaced. Anything that
isn't a `NamedTuple` of vectors is returned as it is, for [`check_data_fits`](@ref) to
report. Used by [`prepare_session`](@ref) on the observations and the actions, by
[`build_column`](@ref), by [`mark_missing_data_values`](@ref) and by
[`read_measurement`](@ref).
"""
function mark_missing_values(columns::NamedTuple, missing_values::Tuple, impute::Bool)
    return map(column -> mark_missing_values(column, missing_values, impute), columns)
end

function mark_missing_values(column::AbstractVector, missing_values::Tuple, impute::Bool)
    column = narrow_element_type(column)
    marker = missing_value_marker(impute)

    #Without imputation, a value which is marked as missing in the data already isn't imputed either
    values = impute ? missing_values : (missing_values..., ImputedMissingValue())

    #Only the values that the column can hold are replaced in it
    replaced_values = filter(value -> column_can_hold(column, value), values)
    isempty(replaced_values) && return as_data_column(narrow_arrays_in_values(column))

    #The element type loses a replaced value which is the only one of its type, such as Missing, and gets the type of the marker
    T = eltype(column)
    for value in replaced_values
        value isa Function && continue
        Base.issingletontype(typeof(value)) && (T = Base.typesplit(T, typeof(value)))
    end
    marked = Vector{Union{T,typeof(marker)}}(undef, length(column))
    for i in eachindex(column)
        is_replaced = any(value -> matches_missing_value(value, column[i]), replaced_values)
        marked[i] = is_replaced ? marker : column[i]
    end

    #The arrays of the values that are kept, such as vectors which a function didn't find missing, hold only their own types, and the column keeps its markers as the status of each timestep
    return as_data_column(narrow_arrays_in_values(marked))
end

mark_missing_values(x, missing_values::Tuple, impute::Bool) = x

### THE WARNING FOR VALUES THAT ARE IMPUTED BY DEFAULT ###

#Imputing a missing value is the default, and adds a variable that a fit samples, a discrete one for a choice, which a sampler that uses gradients can't sample. So data that wasn't given with a choice of whether to impute says how many values it imputes, and the variables don't come as a surprise
"""
    imputed_in_rows(marked)

Return, for each row of `marked`, the columns of the observations or of the actions with
their missing values marked by [`mark_missing_values`](@ref), how many of its values are
[`ImputedMissingValue`](@ref): the values that were replaced by the marker of a value to
impute, and those that were given as the marker. Data that isn't a `NamedTuple` of vectors
of one length has none, and is left for the checks of the data. Used by
[`prepare_session`](@ref) and [`imputed_in_sessions`](@ref).
"""
function imputed_in_rows(marked::NamedTuple)
    columns_fit =
        !isempty(marked) &&
        all(column -> column isa AbstractVector, values(marked)) &&
        allequal(map(length, values(marked)))
    columns_fit || return Int[]
    n_imputed = zeros(Int, length(first(marked)))
    for marked_column in values(marked), row in eachindex(n_imputed)
        n_imputed[row] += marked_column[row] isa ImputedMissingValue
    end
    return n_imputed
end
imputed_in_rows(marked) = Int[]

"""
    imputed_in_sessions(marked_columns, rows_of_sessions)

Return how many values of each session of a table are imputed, in a vector:
`marked_columns` has the columns of the observations or of the actions of the whole table
with their missing values marked, as [`build_columns`](@ref) builds them, and
`rows_of_sessions` has the rows of each session. A value that is built from several columns
of the table is counted once. Used by [`MultipleSessionsInfo`](@ref) when it splits a
table.
"""
function imputed_in_sessions(marked_columns::NamedTuple, rows_of_sessions::AbstractVector)
    n_in_rows = imputed_in_rows(marked_columns)
    isempty(n_in_rows) && return zeros(Int, length(rows_of_sessions))
    return map(rows -> sum(view(n_in_rows, rows); init=0), rows_of_sessions)
end

"""
    warn_of_imputed_values(n_in_sessions, kind, place=nothing)

Warn that missing values are imputed, when any is. `n_in_sessions` has the number of values
of each session that are imputed, from [`imputed_in_sessions`](@ref), and `kind` is
[`ObservationKind`](@ref) or [`ActionKind`](@ref). The warning says how many values of how
many sessions are imputed, or of `place` when it is given, as in `"the session"`, that each
is a latent variable, and the keyword argument that imputes them without the warning, or
doesn't impute them. Used by [`prepare_session`](@ref) and by
[`MultipleSessionsInfo`](@ref) when it splits a table, when they weren't told whether to
impute.
"""
function warn_of_imputed_values(
    n_in_sessions::AbstractVector{Int},
    kind::Union{ObservationKind,ActionKind},
    place::Union{Nothing,String}=nothing,
)
    n_values = sum(n_in_sessions; init=0)
    n_values == 0 && return nothing
    is_one = n_values == 1
    n_sessions_with_values = count(>(0), n_in_sessions)
    where_missing = if place === nothing
        "$n_sessions_with_values session$(n_sessions_with_values == 1 ? "" : "s")"
    else
        place
    end
    wording = wording_of_imputed_values(kind, is_one)
    @warn "$n_values $(wording.values) $(is_one ? "is" : "are") missing in $where_missing and $(is_one ? "is" : "are") imputed: $(is_one ? "it" : "each") is sampled as a latent variable$(wording.as_what). Set $(wording.keyword) = true to impute $(is_one ? "it" : "them") without this warning, or false to $(wording.otherwise)."
    return nothing
end

"""
    wording_of_imputed_values(kind, is_one)

Return the words of the warning of [`warn_of_imputed_values`](@ref) that differ between the
observations and the actions, for [`ObservationKind`](@ref) or [`ActionKind`](@ref) as
`kind`, and for one value or several: what the values are called, what kind of latent
variable each is, the keyword argument, and what happens without imputation, in a
`NamedTuple`. Used by [`warn_of_imputed_values`](@ref).
"""
function wording_of_imputed_values(::ActionKind, is_one::Bool)
    return (;
        values=is_one ? "action" : "actions",
        as_what=", a discrete one for a choice",
        keyword="impute_missing_actions",
        otherwise="leave $(is_one ? "it" : "them") unscored",
    )
end
function wording_of_imputed_values(::ObservationKind, is_one::Bool)
    return (;
        values=is_one ? "observation" : "observations",
        as_what=" by the environment model",
        keyword="impute_missing_observations",
        otherwise="give the models UnimputedMissingValue() in $(is_one ? "its" : "their") place",
    )
end

"""
    check_data_fits(cognitive_model, observations, actions)

Throw an informative error if the data of a session isn't a `NamedTuple` of vectors for the
observations and one for the actions, doesn't have the observations and the actions in the
cognitive model's attributes, from [`attribute_names`](@ref), or has columns of different
lengths, and return the number of timesteps otherwise. Used by [`prepare_session`](@ref).
"""
function check_data_fits(
    cognitive_model::AbstractTimestepModel, observations::NamedTuple, actions::NamedTuple
)
    attributes = check_type_attribute_names(
        attribute_names(cognitive_model), cognitive_model
    )
    if !has_every_name(attributes.inputs, keys(observations))
        throw(
            ArgumentError(
                "The observations in the data are named $(keys(observations)), but the observations in the attributes of $(describe_model(cognitive_model)), its inputs, are $(attributes.inputs). The data must have every observation in the cognitive model's attributes.",
            ),
        )
    end
    if !same_names(keys(actions), attributes.outputs)
        throw(
            ArgumentError(
                "The actions in the data are named $(keys(actions)), but the actions in the attributes of $(describe_model(cognitive_model)), its outputs, are $(attributes.outputs).",
            ),
        )
    end
    lengths = (map(length, values(observations))..., map(length, values(actions))...)
    isempty(lengths) && throw(
        ArgumentError(
            "The data has no observations and no actions, so the number of timesteps is unknown.",
        ),
    )
    allequal(lengths) || throw(
        ArgumentError(
            "Every observation and action in the data must have one value for each timestep, but their lengths are $(map(length, observations)) and $(map(length, actions)).",
        ),
    )
    return first(lengths)
end

#The same for the data that isn't a NamedTuple of vectors
function check_data_fits(cognitive_model::AbstractTimestepModel, observations, actions)
    return throw(
        ArgumentError(
            "The observations and the actions must each be a NamedTuple with one vector for each name, such as (; reward = [1.0, 0.0]), or a single vector when the model has only one kind of them in its attributes, but they have types $(typeof(observations)) and $(typeof(actions)).",
        ),
    )
end

"""
    check_environment_fits(cognitive_model, environment, observations, observation_map,
                           action_map)

Throw an informative error if a session can't run with `environment`: without one, it takes
no `observation_map` or `action_map`, and no observation in the data can be
[`ImputedMissingValue`](@ref) or [`SimulatedMissingValue`](@ref), since nothing imputes or
simulates it, and with one, the names of the two models must fit, directly or through the
maps, as [`check_names_fit`](@ref) checks. Used by [`prepare_session`](@ref).
"""
function check_environment_fits(
    cognitive_model::AbstractTimestepModel,
    ::NoEnvironment,
    observations::NamedTuple,
    observation_map,
    action_map,
)
    if observation_map !== nothing || action_map !== nothing
        throw(
            ArgumentError(
                "A session without an environment takes no observation_map or action_map, since nothing passes between two models.",
            ),
        )
    end
    if has_entries_to_sample(observations)
        throw(
            ArgumentError(
                "The observations have entries that are ImputedMissingValue() or SimulatedMissingValue(), but no environment was given to impute or simulate them. Give an environment model, or have the model receive the missing ones as UnimputedMissingValue(), with impute_missing_observations = false.",
            ),
        )
    end
    return nothing
end

function check_environment_fits(
    cognitive_model::AbstractTimestepModel,
    environment::AbstractTimestepModel,
    observations::NamedTuple,
    observation_map,
    action_map,
)
    check_names_fit(cognitive_model, environment, observation_map, action_map)
    return nothing
end

"""
    map_to_environment_outputs(values, environment, observation_map, value_if_not_passed_on)

Return `values`, a `NamedTuple` in the names under which the cognitive model receives the
observations, as `environment` gives them: under each output name in the environment's
attributes, the value that `observation_map` passes on from it, or `value_if_not_passed_on`
for an output that the map doesn't pass on. Without a map the names are the same. Without an
environment `values` is returned as it is. Used by [`prepare_session`](@ref) for the
environment's data, with a column of the marker from [`marker_of_unmapped_outputs`](@ref)
for each output that isn't passed on, and for the observation the environment starts from,
with [`NoInitialValue`](@ref).
"""
function map_to_environment_outputs(
    values, ::NoEnvironment, observation_map, value_if_not_passed_on
)
    return values
end
function map_to_environment_outputs(
    values, environment::AbstractTimestepModel, observation_map, value_if_not_passed_on
)
    outputs = check_type_attribute_names(attribute_names(environment), environment).outputs
    return NamedTuple{outputs}(
        map(
            name -> value_passed_on(values, name, observation_map, value_if_not_passed_on),
            outputs,
        ),
    )
end

#The marker follows the types of the columns, not their values, so that every session of a table gets the same one, and the sessions keep one type
"""
    marker_of_unmapped_outputs(observations, actions)

Return the marker of the outputs of the environment that the observation map doesn't pass
on, on every timestep of a session: [`SimulatedMissingValue`](@ref) when a column of
`observations` or `actions` can hold one, so that they are simulated, and
[`ImputedMissingValue`](@ref) otherwise, so that they are imputed. Used by
[`prepare_session`](@ref), with [`map_to_environment_outputs`](@ref).
"""
function marker_of_unmapped_outputs(observations::NamedTuple, actions::NamedTuple)
    if can_hold_simulated_value(observations, actions)
        return SimulatedMissingValue()
    else
        return ImputedMissingValue()
    end
end

"""
    value_passed_on(values, name, observation_map, value_if_not_passed_on)

Return the value in `values` that the environment's output `name` is received as: under the
same name without a map, under the name `observation_map` gives it, or
`value_if_not_passed_on` when the map doesn't pass it on. Used by
[`map_to_environment_outputs`](@ref), and by the Turing.jl extension when it puts the values
of a chain in the data of a session.
"""
value_passed_on(values, name, ::Nothing, value_if_not_passed_on) = values[name]
function value_passed_on(
    values, name, ::NameMap{Tgiven,Treceived}, value_if_not_passed_on
) where {Tgiven,Treceived}
    index = findfirst(==(name), Tgiven)
    return index === nothing ? value_if_not_passed_on : values[Treceived[index]]
end

### CHECKING THE DATA AGAINST THE DOMAINS OF THE COGNITIVE MODEL ###
"""
    check_data_in_domains(cognitive_model, observations, actions, in_table)

Throw an `ArgumentError` if a value in `observations` or in `actions`, each a `NamedTuple`
of vectors under the names of `cognitive_model`, is outside its domain: an observation
outside the domain of its input in [`input_domains`](@ref), and an action outside the domain
of its output in [`output_domains`](@ref), as [`check_value_in_domain`](@ref) checks them.
Markers, such as [`ImputedMissingValue`](@ref) and [`NoValue`](@ref), aren't checked. The
error names the row of the table when `in_table` is `true`, and the timestep of the session
otherwise. Used by [`prepare_session`](@ref), and by [`MultipleSessionsInfo`](@ref) for a
whole table.
"""
function check_data_in_domains(
    cognitive_model::AbstractTimestepModel,
    observations::NamedTuple,
    actions::NamedTuple,
    in_table::Bool,
)
    #The domains must be Domains under names of the model's inputs and outputs
    domains_of_inputs = input_domains(cognitive_model)
    check_data_domains_fit_model(cognitive_model, domains_of_inputs, :inputs)
    domains_of_outputs = output_domains(cognitive_model)
    check_data_domains_fit_model(cognitive_model, domains_of_outputs, :outputs)

    #The observations are checked against the domains of the inputs, and the actions against those of the outputs
    check_columns_in_domains(:observation, observations, domains_of_inputs, in_table)
    check_columns_in_domains(:action, actions, domains_of_outputs, in_table)
    return nothing
end

"""
    check_columns_in_domains(kind, columns, domains, in_table)

Check each value of each column in `columns` that has a domain in `domains` with
[`check_value_in_domain`](@ref), as a [`DataValue`](@ref) of `kind`, `:observation` or
`:action`, at its index in the column. A column without a domain, a domain without a column,
and a marker such as [`ImputedMissingValue`](@ref) or [`NoValue`](@ref) aren't checked. Used
by [`check_data_in_domains`](@ref).
"""
function check_columns_in_domains(
    kind::Symbol, columns::NamedTuple, domains::NamedTuple, in_table::Bool
)
    for name in keys(domains)

        #A domain of an input or an output that isn't in the data, such as one which only an environment gives, has nothing to check
        haskey(columns, name) || continue
        domain = getproperty(domains, name)
        for (index, value) in enumerate(getproperty(columns, name))

            #A marker of a value to sample or of nothing happening isn't a value of the domain
            (value isa AbstractNoValue || value isa LatentValueMarker) && continue
            check_value_in_domain(DataValue(kind, index, in_table), name, value, domain)
        end
    end
    return nothing
end

"""
    last_timestep_with_data(columns)

Return the last timestep on which any column in `columns`, a `NamedTuple` of vectors, has a
value that isn't [`ImputedMissingValue`](@ref) or [`SimulatedMissingValue`](@ref), and 0
when none has. Any other marker counts as data, since it says that the timestep happened.
Used by [`SessionInfo`](@ref), which keeps it for [`data_continues_after`](@ref).
"""
function last_timestep_with_data(columns::NamedTuple)
    last_timestep = 0
    for column in columns
        t = findlast(value -> !(value isa LatentValueMarker), column)
        t === nothing || (last_timestep = max(last_timestep, t))
    end
    return last_timestep
end
