## Preparing the data of a session ##

"""
    collect_values_to_condition_on(columns)

Return the values to condition on of each action or observation in `columns`, a `NamedTuple`
with one vector per name, as a `NamedTuple` of vectors in the order of the timesteps.
Fitting scores these against the distributions the model gave on the same timesteps: the
actions against the cognitive model's, and the observations against the environment's. A
value with a component that isn't in the data is kept as a [`ComponentsToConditionOn`](@ref)
with the components that are, as [`value_to_condition_on`](@ref) gives it. Each vector has
the element type of its column without [`ImputedMissingValue`](@ref) and the other markers,
with those values as [`type_to_condition_on`](@ref) gives their types, so that a session
without values to condition on for a name gets an empty vector of the same type as other
sessions, which scores nothing. A name whose column can only hold those markers is left out,
which is decided by its type, so that it is the same for every session of a table. Used by
[`SessionInfo`](@ref), which keeps the results in its fields `actions_to_condition_on` and
`observations_to_condition_on`.
"""
function collect_values_to_condition_on(columns::NamedTuple{names}) where {names}
    values_to_condition_on = map(columns) do column
        element_type = type_to_condition_on(
            Base.typesplit(eltype(column), Union{LatentValueMarker,AbstractNoValue})
        )
        return Vector{element_type}(
            map(value_to_condition_on, filter(is_value_to_condition_on, column))
        )
    end
    names_with_a_type = Tuple(
        name for
        name in names if eltype(getproperty(values_to_condition_on, name)) !== Union{}
    )
    return NamedTuple{names_with_a_type}(values_to_condition_on)
end

"""
    type_to_condition_on(type)

Return the type of what [`value_to_condition_on`](@ref) gives for a value of `type`: the
type itself, or for a `NamedTuple` or a tuple type with components that are markers, such
as [`ImputedMissingValue`](@ref), the [`ComponentsToConditionOn`](@ref) type with the
others. For a `Union`, it is the `Union` of what it gives for each of its types. Used by
[`collect_values_to_condition_on`](@ref), so that the vectors of values to condition on of
every session of a table have the same element type.
"""
function type_to_condition_on(type::Type)
    type isa Union && return Union{map(type_to_condition_on, Base.uniontypes(type))...}

    #Only a concrete NamedTuple or tuple type has components whose types are known
    isconcretetype(type) && type <: Union{NamedTuple,Tuple} || return type
    component_types = fieldtypes(type)
    kept = [
        index for (index, component_type) in enumerate(component_types) if
        !(component_type <: Union{LatentValueMarker,AbstractNoValue})
    ]
    length(kept) == length(component_types) && return type
    kept_types = Tuple{component_types[kept]...}
    if type <: NamedTuple
        kept_names = Tuple(fieldnames(type)[kept])
        return ComponentsToConditionOn{kept_names,NamedTuple{kept_names,kept_types}}
    end
    return ComponentsToConditionOn{Tuple(kept),kept_types}
end

"""
    narrow_element_type(column)

Return `column` with the types it holds as its element type, when its element type is `Any`
or another abstract type that isn't a `Union`, and `column` itself otherwise. A vector
written as `[true, ImputedMissingValue(), true]` has the element type `Any`, since only
`missing` is promoted to a `Union`, and an `Any` in the data makes every timestep run with
its types unknown. Used by [`mark_missing_values`](@ref) and [`build_column`](@ref).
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
values given for missing ones: whether `missing_value` returns `true` for `value` when it
is a function, and whether the two are equal, as `isequal` compares them, otherwise. Used by
[`is_missing_data_value`](@ref) and [`mark_missing_values`](@ref).
"""
matches_missing_value(missing_value, value) = isequal(missing_value, value)
matches_missing_value(missing_value::Function, value) = missing_value(value) === true

"""
    missing_value_marker(impute)

Return the marker which the missing values in the data of a session become:
[`ImputedMissingValue`](@ref) when they are imputed, and [`UnimputedMissingValue`](@ref)
when `impute` is `false`. Used by [`mark_missing_values`](@ref) and
[`build_column_of_components`](@ref).
"""
function missing_value_marker(impute::Bool)
    return impute ? ImputedMissingValue() : UnimputedMissingValue()
end

"""
    is_missing_data_value(value, missing_values)

Return whether `value` is missing in the data: [`ImputedMissingValue`](@ref) itself, or
matched by one of `missing_values`, as [`matches_missing_value`](@ref) says. Used by
[`build_column`](@ref) and [`build_column_of_components`](@ref), for a value which is
built from several columns.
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
`ImputedMissingValue()` that is in the data already becomes too. A `NamedTuple` or a tuple
whose components are some of the values that aren't functions has those components
replaced, as [`mark_missing_components`](@ref) does. The arrays in the values that are kept
are narrowed to the types they hold, by [`narrow_arrays_in_values`](@ref).

A column gets the type of the marker in its element type when its element type allows one
of the values, whether it holds one or not, so that sessions whose columns have the same
types keep them, or when it holds a value equal to one of them of another type, such as
`-1.0` for `-1`, or a value that one of them, a function, returns `true` for. Any other
column is kept as it is, after [`narrow_element_type`](@ref). Anything that isn't a
`NamedTuple` of vectors is returned as it is, for [`check_data_fits`](@ref) to report. Used
by [`SessionInfo`](@ref) on the observations and the actions, and by
[`build_column`](@ref).
"""
function mark_missing_values(columns::NamedTuple, missing_values::Tuple, impute::Bool)
    return map(column -> mark_missing_values(column, missing_values, impute), columns)
end

function mark_missing_values(column::AbstractVector, missing_values::Tuple, impute::Bool)
    column = narrow_element_type(column)
    marker = missing_value_marker(impute)

    #Without imputation, a value which is marked as missing in the data already isn't imputed either
    values = impute ? missing_values : (missing_values..., ImputedMissingValue())

    #Only the values that the column can hold are replaced in it, and then the components of the values that have them
    replaced_values = filter(value -> column_can_hold(column, value), values)
    if isempty(replaced_values)
        return narrow_arrays_in_values(mark_missing_components(column, values, marker))
    end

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

    #The arrays of the values that are kept, such as vectors which a function didn't find missing, hold only their own types
    return narrow_arrays_in_values(mark_missing_components(marked, values, marker))
end

"""
    mark_missing_components(column, missing_values, marker)

Return `column` with the components of its `NamedTuple`s and tuples that are missing
replaced by `marker`, [`ImputedMissingValue`](@ref) or [`UnimputedMissingValue`](@ref): a
component that is `ImputedMissingValue()` or equal to one of `missing_values` that isn't a
function, as [`is_missing_component`](@ref) says. A value whose every component is missing
is `marker` as a whole. A function among `missing_values` is called on whole values, and not
on their components. `column` itself is returned when nothing in it changes, so that a
column marked for a whole table keeps its element type in each session, and otherwise its
element type is the types it holds, as [`narrow_element_type`](@ref) gives it. Used by
[`mark_missing_values`](@ref).
"""
function mark_missing_components(column::AbstractVector, missing_values::Tuple, marker)
    #Asserted to be a Bool, since for an AbstractVector of unknown type any could return something else, which JET reports
    any(
        value -> with_missing_components_marked(value, missing_values, marker) !== value,
        column,
    )::Bool || return column
    return narrow_element_type([
        with_missing_components_marked(value, missing_values, marker) for value in column
    ])
end

"""
    with_missing_components_marked(value, missing_values, marker)

Return `value` with each of its components that is missing, as
[`is_missing_component`](@ref) says, replaced by `marker`, when it is a `NamedTuple` or a
tuple, and `marker` itself when every component is, or is `marker` already. Any other value
is returned as it is. Used by [`mark_missing_components`](@ref).
"""
with_missing_components_marked(value, missing_values::Tuple, marker) = value
function with_missing_components_marked(
    value::Union{NamedTuple,Tuple}, missing_values::Tuple, marker
)
    marked = map(
        component -> is_missing_component(component, missing_values) ? marker : component,
        value,
    )
    !isempty(marked) && all(component -> component === marker, marked) && return marker
    return marked
end

"""
    is_missing_component(component, missing_values)

Return whether `component`, a component of a `NamedTuple` or a tuple in the data, is
missing: [`ImputedMissingValue`](@ref) itself, or equal to one of `missing_values` that
isn't a function, as `isequal` compares them. Used by
[`with_missing_components_marked`](@ref).
"""
function is_missing_component(component, missing_values::Tuple)
    return component isa ImputedMissingValue || any(
        missing_value -> !(missing_value isa Function) && isequal(missing_value, component),
        missing_values,
    )
end

mark_missing_values(x, missing_values::Tuple, impute::Bool) = x

"""
    check_data_fits(cognitive_model, observations, actions)

Throw an informative error if the data of a session isn't a `NamedTuple` of vectors for the
observations and one for the actions, doesn't have the observations and the actions in the
cognitive model's attributes, from [`attribute_names`](@ref), or has columns of different
lengths, and return the number of timesteps otherwise. Used by [`SessionInfo`](@ref).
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
    check_environment_fits(cognitive_model, environment, observations)

Throw an informative error if a session can't run with `environment`: without one, the
observations in the data can't have an [`ImputedMissingValue`](@ref), since nothing imputes
it, and with one, its attributes must have the same observations and actions as those of
`cognitive_model`. Used by [`SessionInfo`](@ref).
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
    if has_missing_entries(observations)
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
environment `values` is returned as it is. Used by [`SessionInfo`](@ref) for the
environment's data, with a column of the marker from [`marker_of_unmapped_outputs`](@ref)
for each output that isn't passed on, and for the observation the environment starts from,
with [`BeforeFirstTimestep`](@ref).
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
[`SessionInfo`](@ref), with [`map_to_environment_outputs`](@ref).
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
[`map_to_environment_outputs`](@ref).
"""
value_passed_on(values, name, ::Nothing, value_if_not_passed_on) = values[name]
function value_passed_on(
    values, name, ::NameMap{Tgiven,Treceived}, value_if_not_passed_on
) where {Tgiven,Treceived}
    index = findfirst(==(name), Tgiven)
    return index === nothing ? value_if_not_passed_on : values[Treceived[index]]
end

## Checking the data against the domains of the cognitive model ##
"""
    check_data_in_domains(cognitive_model, observations, actions, in_table)

Throw an `ArgumentError` if a value in `observations` or in `actions`, each a `NamedTuple`
of vectors under the names of `cognitive_model`, is outside its domain: an observation
outside the domain of its input in [`input_domains`](@ref), and an action outside the domain
of its output in [`output_domains`](@ref), as [`check_value_in_domain`](@ref) checks them.
Markers, such as [`ImputedMissingValue`](@ref) and [`NoValue`](@ref), aren't checked, and
neither are values with a missing component. The error names the row of the table when
`in_table` is `true`, and the timestep of the session otherwise. Used by
[`SessionInfo`](@ref), and by [`MultipleSessionsInfo`](@ref) for a whole table.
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
a marker such as [`ImputedMissingValue`](@ref) or [`NoValue`](@ref), and a value with a
component that is one, as [`has_component_not_in_data`](@ref) says, aren't checked. Used by
[`check_data_in_domains`](@ref).
"""
function check_columns_in_domains(
    kind::Symbol, columns::NamedTuple, domains::NamedTuple, in_table::Bool
)
    for name in keys(domains)

        #A domain of an input or an output that isn't in the data, such as one which only an environment gives, has nothing to check
        haskey(columns, name) || continue
        domain = getproperty(domains, name)
        for (index, value) in enumerate(getproperty(columns, name))

            #A marker of a value to sample or of nothing happening isn't a value of the domain, and a value with one as a component isn't a whole value of it
            (
                value isa AbstractNoValue ||
                value isa LatentValueMarker ||
                has_component_not_in_data(value)
            ) && continue
            check_value_in_domain(DataValue(kind, index, in_table), name, value, domain)
        end
    end
    return nothing
end

"""
    check_data_domains_fit_model(model, domains, attribute)

Throw an `ArgumentError` if `domains`, what [`input_domains`](@ref) or
[`output_domains`](@ref) returns for `model`, as `attribute`, `:inputs` or `:outputs`, says,
isn't a `NamedTuple` of [`Domain`](@ref)s, or names an input or an output that isn't in the
model's attributes, from [`attribute_names`](@ref). Used by
[`check_data_in_domains`](@ref).
"""
function check_data_domains_fit_model(
    ::AbstractTimestepModel, ::NamedTuple{()}, attribute::Symbol
)
    return nothing
end
function check_data_domains_fit_model(
    model::AbstractTimestepModel,
    ::NamedTuple{names,<:Tuple{Vararg{Domain}}},
    attribute::Symbol,
) where {names}
    attributes = check_type_attribute_names(attribute_names(model), model)
    names_in_attributes = getproperty(attributes, attribute)
    if !has_every_name(names, names_in_attributes)
        throw(
            ArgumentError(
                "$(domains_function_name(attribute)) of $(describe_model(model)) has domains for $names, but the $attribute in its attributes are $names_in_attributes.",
            ),
        )
    end
    return nothing
end
function check_data_domains_fit_model(
    model::AbstractTimestepModel, domains, attribute::Symbol
)
    return throw(
        ArgumentError(
            "$(domains_function_name(attribute)) of $(describe_model(model)) returns $(repr(domains)), but it must return a NamedTuple with a Domain under the name of each of its $attribute that has a domain, such as (; choice = Domain(; possible_values = (1, 2))).",
        ),
    )
end

"""
    domains_function_name(attribute)

Return the name of the function that gives the domains of `attribute`, `:inputs` or
`:outputs`, as errors write it. Used by [`check_data_domains_fit_model`](@ref).
"""
function domains_function_name(attribute::Symbol)
    return attribute === :inputs ? "input_domains" : "output_domains"
end
