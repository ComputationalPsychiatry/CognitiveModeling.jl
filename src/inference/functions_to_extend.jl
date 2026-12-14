## Functions that the distribution of an output can implement ##

"""
    marginal_distribution(distribution, components)

Return the distribution of some of the components of the values of `distribution`, with the
other components marginalized. A fitted session scores the components of a value that are
in the data under it when the others are missing, such as the choice of a response whose
response time is missing.

`distribution` is one whose values have components, such as `NamedTuple`s of a choice and a
response time, or vectors, and `components` says which of them the returned distribution
keeps:
- for values with named components, a `Val` with their names, as in
  `Val((:choice, :response_time))`, which gives a distribution of `NamedTuple`s with those
  names;
- for vectors, their numbers, as in `[1, 3]`, which gives a distribution of vectors with
  those components, in that order, and for tuples, their numbers in a tuple, as in
  `(1, 3)`, which gives a distribution of tuples.

# Implementation
A distribution of one's own can add a method of this function, for the way its values name
their components, so that a fitted session can score its values when some of their
components are missing. Without one, an inference backend can take the marginal
distribution from another package, as the documentation of the inference backend
describes, and otherwise the default throws an error which says which method to add.

# Examples
A response whose choice is `true` with a probability, and whose response time is exponential
with a rate that depends on the choice, has a choice on its own that is a Bernoulli
distribution, and a response time on its own that is a mixture over the two choices:
```jldoctest
julia> using Distributions

julia> struct Response
           probability_of_true::Float64
           rate_if_true::Float64
           rate_if_false::Float64
       end

julia> function CognitiveModeling.marginal_distribution(
           response::Response, ::Val{(:choice,)}
       )
           return product_distribution((; choice = Bernoulli(response.probability_of_true)))
       end;

julia> function CognitiveModeling.marginal_distribution(
           response::Response, ::Val{(:response_time,)}
       )
           p = response.probability_of_true
           after_true = Exponential(1 / response.rate_if_true)
           after_false = Exponential(1 / response.rate_if_false)
           times = MixtureModel([after_true, after_false], [p, 1 - p])
           return product_distribution((; response_time = times))
       end;

julia> response = Response(0.7, 2.0, 1.0);

julia> choice = CognitiveModeling.marginal_distribution(response, Val((:choice,)));

julia> logpdf(choice, (; choice = true)) ≈ log(0.7)
true

julia> response_time = CognitiveModeling.marginal_distribution(
           response, Val((:response_time,))
       );

julia> logpdf(response_time, (; response_time = 0.5)) ≈
       log(0.7 * pdf(Exponential(0.5), 0.5) + 0.3 * pdf(Exponential(1.0), 0.5))
true
```

See also [`conditional_distribution`](@ref).
"""
function marginal_distribution(distribution, components)
    return fallback_marginal_distribution(distribution, components)
end

"""
    conditional_distribution(distribution, component, known_components)

Return the distribution of one component of the values of `distribution`, given the values
of other components. The components that are neither the one nor known are marginalized. A
fitted session which imputes missing values draws a component that is missing in the data
from it, given the components that are in the data and those imputed before it.

`distribution` is one whose values have components, such as `NamedTuple`s of a choice and a
response time, or vectors. The component and the known components are given in one of two
ways:
- for values with named components, `component` is a `Val` with the name, as in
  `Val(:response_time)`, and `known_components` a `NamedTuple` with the values of the known
  components, as in `(; choice = true)`;
- for vectors and tuples, `component` is the number of the component, as in `2`, and
  `known_components` a `Pair` of the numbers of the known components and their values, in
  vectors for vectors, as in `[1, 3] => [0.3, 0.8]`, and in tuples for tuples, as in
  `(1, 3) => (true, 0.8)`.

Without known components, it is the distribution of the component on its own, with every
other component marginalized.

# Implementation
A distribution of one's own can add a method of this function, for the way its values name
their components, so that a fitted session can impute the components of its values that
are missing. Without one, an inference backend can take the conditional distribution from
another package, as the documentation of the inference backend describes, and otherwise
the default throws an error which says which method to add.

# Examples
A response whose response time is exponential with a rate that depends on its choice has,
given the choice, an exponential response time with the rate of that choice:
```jldoctest
julia> using Distributions

julia> struct Response
           probability_of_true::Float64
           rate_if_true::Float64
           rate_if_false::Float64
       end

julia> function CognitiveModeling.conditional_distribution(
           response::Response,
           ::Val{:response_time},
           known_components::NamedTuple{(:choice,)},
       )
           rate = known_components.choice ? response.rate_if_true : response.rate_if_false
           return Exponential(1 / rate)
       end;

julia> time_after_true = CognitiveModeling.conditional_distribution(
           Response(0.7, 2.0, 1.0), Val(:response_time), (; choice = true)
       );

julia> mean(time_after_true)
0.5
```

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
    throw_no_method_for_components(kind, distribution, arguments, other_way="")

Throw the `ArgumentError` for `distribution` without a method that gives the distribution of
some of the components of its values: their marginal distribution when `kind` is
`:marginal`, and the conditional distribution of one of them when it is `:conditional`, for
what is given after the distribution, in the tuple `arguments`. It says which method to add
and how its arguments are given, then `other_way`, a sentence which an extension gives when
it also looked for the distribution in another package, on what a package of distributions
can add there instead, and, as another way, how to treat a value as missing as a whole
where any of its components is, which needs no method. Used by the methods of
[`marginal_distribution`](@ref) and [`conditional_distribution`](@ref) which throw without
one, and by those of an extension which look in another package.
"""
@noinline function throw_no_method_for_components(
    kind::Symbol, distribution, arguments::Tuple, other_way::String=""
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
    whole_value_missing = "Or treat a value as missing as a whole where any of its components is, which needs no method: give missing in every column of the value on those rows, or build the value from its columns with a function, as in (:choice, :response_time) => ((choice, response_time) -> (; choice, response_time)), which makes the whole value missing when any of its columns is. A vector is missing as a whole where any of its elements is with a function among the values that stand for a missing one, as in value -> value isa AbstractVector && any(ismissing, value)."
    #The sentence of an extension, when there is one, comes between the method to add and the way without one
    sentences = (what_is_missing, method_to_add, other_way, whole_value_missing)
    return throw(ArgumentError(join(Iterators.filter(!isempty, sentences), " ")))
end
