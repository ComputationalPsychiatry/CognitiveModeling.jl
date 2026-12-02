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
  those components, in that order, and as in `(1, 3)` for tuples, which gives a distribution
  of tuples.

A fitted session scores the components of a value that are in the data against it, when the
others are missing.

# Implementation
A distribution can add a method of this function, for either way of saying which components
are kept. The default throws an error.

See also [`conditional_distribution`](@ref).
"""
function marginal_distribution(distribution, components)
    return fallback_marginal_distribution(distribution, components)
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
- by number, for vectors and tuples: `component` is the number of the component, as in `2`,
  and `known_components` a `Pair` of the numbers of the known components and their values,
  in vectors for vectors, as in `[1, 3] => [0.3, 0.8]`, and in tuples for tuples, as in
  `(1, 3) => (true, 0.8)`.

Without known components, it is the distribution of the component with every other one
marginalized. A fitted session imputes a component that is missing in the data from it,
given the components that are in the data and those imputed before it.

# Implementation
A distribution can add a method of this function, for either way of saying which components
are meant. The default throws an error.

See also [`marginal_distribution`](@ref).
"""
function conditional_distribution(distribution, component, known_components)
    return fallback_conditional_distribution(distribution, component, known_components)
end

#The methods of other packages are reached through functions of their own, so that a method of a distribution of one's own is always more specific than the default
"""
    fallback_marginal_distribution(distribution, components)
    fallback_conditional_distribution(distribution, component, known_components)

Return what [`marginal_distribution`](@ref) and [`conditional_distribution`](@ref) give for
a distribution without a method of its own. An extension adds methods for the distributions
of the packages that it loads, such as Distributions.jl's distributions of `NamedTuple`s
through PartitionedDistributions.jl, and otherwise they throw the error of
[`throw_no_method_for_components`](@ref). Used by the default methods of the two
functions.
"""
function fallback_marginal_distribution(distribution, components)
    return throw_no_method_for_components(:marginal, distribution, (components,))
end
function fallback_conditional_distribution(distribution, component, known_components)
    return throw_no_method_for_components(
        :conditional, distribution, (component, known_components)
    )
end

#What a distribution adds for the components of its values is said in this one place, so that the errors without it name it
"""
    throw_no_method_for_components(kind, distribution, arguments)

Throw the `ArgumentError` for `distribution` without a method that gives the distribution of
some of the components of its values: their marginal distribution when `kind` is
`:marginal`, and the conditional distribution of one of them when it is `:conditional`, for
what is given after the distribution, in the tuple `arguments`. It says which method to add
and how its arguments are given, and, as another way, how to treat a value as missing as a
whole where any of its components is, which needs no method. Used by the methods of
[`marginal_distribution`](@ref) and [`conditional_distribution`](@ref) which throw without
one.
"""
@noinline function throw_no_method_for_components(
    kind::Symbol, distribution, arguments::Tuple
)
    T = typeof(distribution)
    what_is_missing, method_to_add = if kind === :marginal
        (
            "There is no marginal_distribution method for a distribution of type $T with the components $(repr(only(arguments))).",
            "Add a method CognitiveModeling.marginal_distribution(distribution::$T, components) which returns the distribution of the components that are kept, with the others marginalized: named in a Val, as in Val((:choice, :response_time)), or by their numbers, as in [1, 3].",
        )
    else
        (
            "There is no conditional_distribution method for a distribution of type $T with the component $(repr(first(arguments))) and the known components $(repr(last(arguments))).",
            "Add a method CognitiveModeling.conditional_distribution(distribution::$T, component, known_components) which returns the distribution of the component given the known ones, with the others marginalized: with the component named in a Val, as in Val(:response_time), and the known ones in a NamedTuple, as in (; choice = true), or with the number of the component, as in 2, and a Pair of the numbers of the known ones and their values, as in [1, 3] => [0.3, 0.8].",
        )
    end
    whole_value_missing = "Or treat a value as missing as a whole where any of its components is, which needs no method: give missing in every column of the value on those rows, or build the value from its columns with a function, as in (:choice, :response_time) => ((choice, response_time) -> (; choice, response_time)), which makes the whole value missing when any of its columns is."
    return throw(ArgumentError("$what_is_missing $method_to_add $whole_value_missing"))
end
