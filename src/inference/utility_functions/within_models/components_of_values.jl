## The components of a value in the data, such as the choice and the response time of a response ##

"""
    has_latent_component(value)

Return whether `value`, an action or an observation in the data, is a `NamedTuple` or a
tuple with a component that is [`ImputedMissingValue`](@ref) or
[`SimulatedMissingValue`](@ref), which fitting samples, or a
[`VectorWithMissingElements`](@ref) with a missing element that it imputes. Used by
[`has_missing_value`](@ref) and [`has_missing_entries`](@ref), and by the inference
backends, which sample those components.
"""
has_latent_component(value) = false
function has_latent_component(value::Union{NamedTuple,Tuple})
    #Read as a tuple, so that the compiler knows the answer from the types: any over a NamedTuple goes through its values one by one at runtime, and a model which imputes the components would then return one of two types
    return any(component -> component isa LatentValueMarker, Tuple(value))
end
function has_latent_component(value::VectorWithMissingElements{<:LatentValueMarker})
    return !isempty(value.missing_indices)
end

"""
    has_component_not_in_data(value)

Return whether `value`, an action or an observation in the data, is a `NamedTuple` or a
tuple with a component that isn't in the data: a marker, such as
[`ImputedMissingValue`](@ref) or [`UnimputedMissingValue`](@ref), or a
[`VectorWithMissingElements`](@ref) with a missing element. Its other components are then
what fitting conditions on, as [`value_to_condition_on`](@ref) gives them. Used by
`value_to_condition_on` and by [`check_columns_in_domains`](@ref).
"""
has_component_not_in_data(value) = false
function has_component_not_in_data(value::Union{NamedTuple,Tuple})
    return any(
        component -> component isa Union{LatentValueMarker,AbstractNoValue}, Tuple(value)
    )
end
function has_component_not_in_data(value::VectorWithMissingElements)
    return !isempty(value.missing_indices)
end

"""
    is_filled_in_by_imputation(value)

Return whether `value`, an action or an observation in the data, is one that the imputation
of an inference backend gives back as another value: a marker of a value that fitting
samples, a value with a component that is one, as [`has_latent_component`](@ref) says, and
a [`VectorWithMissingElements`](@ref), which it gives back as the vector, with or without
missing elements. Used by [`has_missing_value`](@ref).
"""
function is_filled_in_by_imputation(value)
    return value isa LatentValueMarker || has_latent_component(value)
end
is_filled_in_by_imputation(value::VectorWithMissingElements) = true

"""
    whole_value(value)

Return `value`, an action or an observation in the data with every component in the data,
as a model receives it: the value itself, and for a [`VectorWithMissingElements`](@ref)
without a missing element, the vector of its elements. Used by
[`check_columns_in_domains`](@ref), and by the inference backends for a vector without a
missing element.
"""
whole_value(value) = value
whole_value(value::VectorWithMissingElements) = value.values_in_data

#Which components are in the data is read from the type of the value, so that the compiler knows the type of what is returned
"""
    components_in_data(value)

Return the components of `value`, a `NamedTuple` or a tuple, that are in the data, which
aren't markers such as [`ImputedMissingValue`](@ref): a `NamedTuple` with those of a
`NamedTuple`, and for a tuple a `Pair` of their numbers and their values, in tuples, as in
`(1, 3) => (true, 0.5)`. Used by [`value_to_condition_on`](@ref) and by the inference
backends, which impute the other components given them.
"""
@generated function components_in_data(
    value::NamedTuple{names,Tvalues}
) where {names,Tvalues}
    kept = [
        index for (index, type) in enumerate(fieldtypes(Tvalues)) if
        !(type <: Union{LatentValueMarker,AbstractNoValue})
    ]
    kept_names = Tuple(names[index] for index in kept)
    return :(NamedTuple{$kept_names}((
        $((:(getfield(value, $index)) for index in kept)...),
    )))
end
@generated function components_in_data(value::Tuple)
    kept = Tuple(
        index for (index, type) in enumerate(fieldtypes(value)) if
        !(type <: Union{LatentValueMarker,AbstractNoValue})
    )
    return :($kept => ($((:(getfield(value, $index)) for index in kept)...),))
end

"""
    value_to_condition_on(value)

Return `value`, an action or an observation in the data that has a value to condition on,
as fitting conditions on it: the value itself, or, for a `NamedTuple` or a tuple with a
component that isn't in the data, a [`ComponentsToConditionOn`](@ref) with the components
that are, as [`components_in_data`](@ref) reads them. Used by
[`collect_values_to_condition_on`](@ref) and by the inference backends, which weigh the
models of a mixture by the components that are in the data.
"""
value_to_condition_on(value) = value
function value_to_condition_on(value::NamedTuple)
    has_component_not_in_data(value) || return value
    return components_of_named_value_to_condition_on(components_in_data(value))
end
function value_to_condition_on(value::Tuple)
    has_component_not_in_data(value) || return value
    return components_of_tuple_to_condition_on(value)
end

"""
    components_of_named_value_to_condition_on(components)
    components_of_tuple_to_condition_on(value)

Return the [`ComponentsToConditionOn`](@ref) of a value with a component that isn't in the
data: from `components`, a `NamedTuple` with the components of a `NamedTuple` that are in
the data, under their names, and for a tuple, `value`, from the components of `value` that
are in the data, under their numbers, which are read from its type, so that the compiler
knows the type of what is returned. Used by [`value_to_condition_on`](@ref).
"""
function components_of_named_value_to_condition_on(
    components::NamedTuple{names}
) where {names}
    return ComponentsToConditionOn{names}(components)
end
@generated function components_of_tuple_to_condition_on(value::Tuple)
    kept = Tuple(
        index for (index, type) in enumerate(fieldtypes(value)) if
        !(type <: Union{LatentValueMarker,AbstractNoValue})
    )
    return :(ComponentsToConditionOn{$kept}((
        $((:(getfield(value, $index)) for index in kept)...),
    )))
end
