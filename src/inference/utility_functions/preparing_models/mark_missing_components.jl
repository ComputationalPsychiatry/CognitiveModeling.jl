## Marking the components of values that are missing ##
#The code for the components of values is kept in files of their own, so that it can be replaced or removed in one place: here the marking of the components that are missing, which mark_missing_values calls, in within_models/components_of_values.jl what a session reads of them, and in the Turing.jl extension the models that impute them and the functions that score them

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
