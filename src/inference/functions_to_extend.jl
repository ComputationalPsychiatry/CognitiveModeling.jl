## Functions that the distribution of an output can implement ##

"""
    marginal_distribution(distribution, components)

Return the distribution of some of the components of a value of `distribution`, with the
other components marginalized. `distribution` is one whose values have components, such as
vectors, or `NamedTuple`s of a choice and a response time, and `components` says which of
them the returned distribution keeps:
- a `Val` with their names, as in `Val((:choice, :response_time))`, for values with named
  components, which gives a distribution of `NamedTuple`s with those names;
- their numbers, as in `[1, 3]`, for vectors, which gives a distribution of vectors with
  those components, in that order.

# Implementation
A distribution can add a method of this function, for either way of saying which components
are kept. The default throws an error.

See also [`conditional_distribution`](@ref).
"""
function marginal_distribution(distribution, components)
    return throw(
        ArgumentError(
            "There is no marginal_distribution method for a distribution of type $(typeof(distribution)) with the components $(repr(components)). Add a method CognitiveModeling.marginal_distribution(distribution::$(typeof(distribution)), components) which returns the distribution of the components that are kept, with the others marginalized: named in a Val, as in Val((:choice, :response_time)), or by their numbers, as in [1, 3].",
        ),
    )
end

"""
    conditional_distribution(distribution, component, known_components)

Return the distribution of one component of a value of `distribution`, given the values of
other components. The components that are neither the one nor known are marginalized.
`distribution` is one whose values have components, such as vectors, or `NamedTuple`s of a
choice and a response time. The component and the known ones are said in one of two ways:
- by name, for values with named components: `component` is a `Val` with the name, as in
  `Val(:response_time)`, and `known_components` a `NamedTuple` with the values of the known
  components, as in `(; choice = true)`;
- by number, for vectors: `component` is the number of the component, as in `2`, and
  `known_components` a `Pair` of the numbers of the known components and their values, as in
  `[1, 3] => [0.3, 0.8]`.

Without known components, it is the distribution of the component with every other one
marginalized.

# Implementation
A distribution can add a method of this function, for either way of saying which components
are meant. The default throws an error.

See also [`marginal_distribution`](@ref).
"""
function conditional_distribution(distribution, component, known_components)
    return throw(
        ArgumentError(
            "There is no conditional_distribution method for a distribution of type $(typeof(distribution)) with the component $(repr(component)) and the known components $(repr(known_components)). Add a method CognitiveModeling.conditional_distribution(distribution::$(typeof(distribution)), component, known_components) which returns the distribution of the component given the known ones, with the others marginalized: with the component named in a Val, as in Val(:response_time), and the known ones in a NamedTuple, as in (; choice = true), or with the number of the component, as in 2, and a Pair of the numbers of the known ones and their values, as in [1, 3] => [0.3, 0.8].",
        ),
    )
end
