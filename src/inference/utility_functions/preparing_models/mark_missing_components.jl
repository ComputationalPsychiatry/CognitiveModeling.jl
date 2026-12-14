## Marking the components of values that are missing ##
#The code for the components of values is kept in files of their own, so that it can be replaced or removed in one place: here the marking of the components that are missing, and the elements of vectors, which mark_missing_values calls, in within_models/components_of_values.jl what a session reads of them, and in the Turing.jl extension the models that impute them and the functions that score them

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

## Marking the elements of vectors that are missing ##

"""
    mark_missing_elements(column, missing_values, marker)

Return `column` with each of its vectors kept by its elements, as a
[`VectorWithMissingElements`](@ref) for `marker`, [`ImputedMissingValue`](@ref) or
[`UnimputedMissingValue`](@ref), when a vector of the column has a missing element, as
[`has_missing_element`](@ref) says: every vector of such a column is, so that the column
has one type whichever elements are missing. A vector whose every element is missing is
`marker` as a whole, as [`with_missing_elements_marked`](@ref) gives it. Vectors that are
kept by their elements already get the marker of a session that doesn't impute. `column`
itself is returned when nothing in it changes. Used by [`mark_missing_values`](@ref).
"""
function mark_missing_elements(column::AbstractVector, missing_values::Tuple, marker)
    #Asserted to be a Bool, since for an AbstractVector of unknown type any could return something else, which JET reports
    any(
        value ->
            has_missing_element(value, missing_values) ||
            value isa VectorWithMissingElements{ImputedMissingValue} &&
            marker isa UnimputedMissingValue,
        column,
    )::Bool || return column
    return narrow_element_type([
        with_missing_elements_marked(value, missing_values, marker) for value in column
    ])
end

"""
    has_missing_element(value, missing_values)

Return whether `value` in the data is a vector with an element that is missing:
`ImputedMissingValue()` or equal to one of `missing_values` that isn't a function, as
[`is_missing_component`](@ref) says. Used by [`mark_missing_elements`](@ref).
"""
has_missing_element(value, missing_values::Tuple) = false
function has_missing_element(value::AbstractVector, missing_values::Tuple)
    return any(element -> is_missing_component(element, missing_values), value)
end

"""
    with_missing_elements_marked(value, missing_values, marker)

Return `value`, a vector in the data, as a [`VectorWithMissingElements`](@ref) for
`marker`, with the elements that are missing, as [`is_missing_component`](@ref) says, and
the others, whose values have the types that [`values_of_elements`](@ref) gives them, and
`marker` itself when every element is missing. A vector that is kept by its elements for
`ImputedMissingValue` is one for `UnimputedMissingValue` when that is the marker, and any
other value is returned as it is. Used by [`mark_missing_elements`](@ref).
"""
with_missing_elements_marked(value, missing_values::Tuple, marker) = value
function with_missing_elements_marked(value::AbstractVector, missing_values::Tuple, marker)
    is_missing = Bool[is_missing_component(element, missing_values) for element in value]

    #A vector whose every element is missing is missing as a whole
    !isempty(value) && all(is_missing) && return marker
    indices_in_data = findall(!, is_missing)
    return VectorWithMissingElements{typeof(marker)}(
        indices_in_data,
        values_of_elements(value, indices_in_data, missing_values),
        findall(is_missing),
    )
end
function with_missing_elements_marked(
    value::VectorWithMissingElements{ImputedMissingValue},
    missing_values::Tuple,
    ::UnimputedMissingValue,
)
    return VectorWithMissingElements{UnimputedMissingValue}(
        value.indices_in_data, value.values_in_data, value.missing_indices
    )
end

"""
    values_of_elements(value, indices, missing_values)

Return the elements of `value`, a vector in the data, at `indices`, in a vector whose
element type is that of `value` without `ImputedMissingValue` and the types of
`missing_values` that have a single value, such as `Missing`, when that leaves one type,
and otherwise the types of the elements themselves. Used by
[`with_missing_elements_marked`](@ref).
"""
function values_of_elements(value::AbstractVector, indices, missing_values::Tuple)
    T = Base.typesplit(eltype(value), ImputedMissingValue)
    for missing_value in missing_values
        Base.issingletontype(typeof(missing_value)) || continue
        missing_value isa Function && continue
        T = Base.typesplit(T, typeof(missing_value))
    end
    isconcretetype(T) && return T[value[index] for index in indices]
    return [value[index] for index in indices]
end
