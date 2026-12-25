### THE REGRESSIONS OF THE PARAMETERS, BY NAME AND BY PLACE ###

"""
    regression_of_parameter(name, regression)

Return the regression of the parameter `name` from what a
[`HierarchicalRegressionParameters`](@ref) was given for it: a
[`Regression`](@ref) or a [`CombinedRegressions`](@ref) as it is, after checking
that its name, when it has one, is the name it is given under, and a `CombinedRegressions`
of several regressions in an array, a `Tuple` or a `NamedTuple`, or of one with several
names. Anything else is an informative error. Used by the constructor of
`HierarchicalRegressionParameters`.
"""
function regression_of_parameter(name::Symbol, regression::Regression)
    #A regression with several names stands for several regressions, those of the parts of this parameter
    regression.name isa Tuple && return CombinedRegressions(regression)
    check_given_under_its_name(name, regression)
    return regression
end
function regression_of_parameter(name::Symbol, combined_regressions::CombinedRegressions)
    check_given_under_its_name(name, combined_regressions)
    return combined_regressions
end
function regression_of_parameter(
    name::Symbol, regressions::Union{AbstractArray,Tuple,NamedTuple}
)
    return regression_of_parameter(name, CombinedRegressions(regressions))
end
function regression_of_parameter(name::Symbol, given)
    return throw(
        ArgumentError(
            "HierarchicalRegressionParameters takes a Regression for each parameter, such as Regression(Intercept(Normal(0, 1)), VaryingEffects(:participant, Intercept(Exponential(1)))), or several which are combined, in a CombinedRegressions, an array, a Tuple or a NamedTuple, but for $name it was given $(repr(given)).",
        ),
    )
end

"""
    check_given_under_its_name(name, regression)

Throw an informative error if `regression`, a [`Regression`](@ref) or a
[`CombinedRegressions`](@ref) that was given for the parameter `name`, has another name, as
from the left-hand side of its formula. Used by [`regression_of_parameter`](@ref).
"""
function check_given_under_its_name(
    name::Symbol, regression::Union{Regression,CombinedRegressions}
)
    regression.name === nothing && return nothing
    regression.name === name && return nothing
    return throw(
        ArgumentError(
            "HierarchicalRegressionParameters was given the regression of $(regression.name) for the parameter $name. The name of a $(nameof(typeof(regression))), which the left-hand side of a formula gives, must be the name it is given under.",
        ),
    )
end

"""
    collect_regressions_by_name(regressions)

Return `regressions`, a tuple of [`Regression`](@ref)s and
[`CombinedRegressions`](@ref), in a `NamedTuple` with each under its name, and those that a
`Regression` with several names stands for under theirs. One without a name, and a
name that is given twice, are informative errors. Used by the constructor of
[`HierarchicalRegressionParameters`](@ref) that takes regressions without the names of their
parameters.
"""
function collect_regressions_by_name(regressions::Tuple)
    by_name = map(regressions) do regression
        if regression.name === nothing
            throw(
                ArgumentError(
                    "HierarchicalRegressionParameters was given a $(nameof(typeof(regression))) without a name. Give it under the name of its parameter in a NamedTuple, as in (; bias = Regression(Intercept(Normal(0, 1)))), or give it the name itself, as in name = :bias, or by the left-hand side of a formula.",
                ),
            )
        end
        regression.name isa Tuple && return split_by_name(regression)
        return NamedTuple{(regression.name,)}((regression,))
    end

    #Each parameter has one regression, or one combination
    names = collect(Iterators.flatten(map(keys, by_name)))
    repeated_names = unique(name for name in names if count(==(name), names) > 1)
    if !isempty(repeated_names)
        throw(
            ArgumentError(
                "HierarchicalRegressionParameters was given more than one regression of $(join(repeated_names, ", ", " and ")). Several regressions that give one parameter together are given in a CombinedRegressions.",
            ),
        )
    end
    return merge(by_name...)
end

"""
    places_of_regressions(Val(parameter_name), regression)

Return the place among the parameters of `regression`, the [`Regression`](@ref) of the
parameter `parameter_name`, a tuple with the name of the parameter,
`(Val(parameter_name),)`, or those of the regressions of a [`CombinedRegressions`](@ref), in
a tuple or a `NamedTuple`, as it keeps them: with the name of the regression after that of
the parameter, as in `(Val(:bias), Val(:mean))`, or with `regressions` and its index in an
array or a `Tuple`, a tuple of numbers, as in
`(Val(:expected_rewards), Val(:regressions), (2,))` and
`(Val(:transition_probabilities), Val(:regressions), (2, 1))`. The variables of a regression
are named after its place, as [`name_of_place`](@ref) writes it. Used by
[`flatten_regressions`](@ref), [`regroup_by_parameter`](@ref),
[`flatten_by_regression`](@ref) and the models of the inference backends.
"""
places_of_regressions(parameter_name::Val, ::Regression) = (parameter_name,)
function places_of_regressions(
    parameter_name::Val, ::CombinedRegressions{NamedTupleForm,<:NamedTuple{names}}
) where {names}
    return NamedTuple{names}(map(name -> (parameter_name, name), map(Val, names)))
end
function places_of_regressions(
    parameter_name::Val, combined_regressions::CombinedRegressions
)
    return map(
        index -> (parameter_name, Val(:regressions), index),
        indices_of_regressions(combined_regressions),
    )
end

"""
    indices_of_regressions(combined_regressions)

Return the index of each regression of `combined_regressions`, a
[`CombinedRegressions`](@ref) of regressions in an array or a `Tuple`, as a tuple of
numbers, in the order that it keeps the regressions in: its index in the array, such as
`(2, 1)` in a matrix, or its number in the `Tuple`, such as `(2,)`. Used by
[`places_of_regressions`](@ref).
"""
function indices_of_regressions(combined_regressions::CombinedRegressions{<:ArrayForm})
    cartesian_indices = CartesianIndices(combined_regressions.form.dimensions)
    return ntuple(
        number -> Tuple(cartesian_indices[number]),
        Val(length(combined_regressions.regressions)),
    )
end
function indices_of_regressions(combined_regressions::CombinedRegressions{TupleForm})
    return ntuple(number -> (number,), Val(length(combined_regressions.regressions)))
end

"""
    name_of_place(place)

Return the name of the regression at `place`, as [`places_of_regressions`](@ref) gives it,
which is the name that its variables are under, such as `:bias`, `Symbol("bias.mean")`,
`Symbol("expected_rewards.regressions[2]")` or
`Symbol("transition_probabilities.regressions[2, 1]")`. Used by
[`flatten_regressions`](@ref), [`regroup_by_parameter`](@ref) and
[`flatten_by_regression`](@ref).
"""
name_of_place(::Tuple{Val{name}}) where {name} = name
function name_of_place(::Tuple{Val{name},Val{part}}) where {name,part}
    return Symbol(name, ".", part)
end
function name_of_place(
    place::Tuple{Val{name},Val{group},Tuple{Vararg{Int}}}
) where {name,group}
    return Symbol(name, ".", group, "[", join(last(place), ", "), "]")
end

"""
    flatten_regressions(parameters)

Return every regression in `parameters`, the [`Regression`](@ref) or the
[`CombinedRegressions`](@ref) of each parameter, whichever parameter it belongs to, in the
`NamedTuple` `regressions`, each under its name, as [`name_of_place`](@ref) gives it, and
its place among the parameters, as [`places_of_regressions`](@ref) gives it, under the same
name in `places`. The defaults, the design and the correlations of the varying effects of a
regression are the same for one that gives a parameter on its own as for one of several, so
they are worked out in this form. Used by the constructor of
[`HierarchicalRegressionParameters`](@ref), by [`prepare_regressions`](@ref), by
[`columns_read_by_regressions`](@ref) and by [`build_correlated_varying_effects`](@ref).
"""
function flatten_regressions(parameters::NamedTuple)
    regressions = Regression[]
    places = Tuple[]
    for (parameter_name, regression) in pairs(parameters)
        places_of_parameter = places_of_regressions(Val(parameter_name), regression)
        if regression isa CombinedRegressions
            append!(regressions, values(regression.regressions))
            append!(places, values(places_of_parameter))
        else
            push!(regressions, regression)
            push!(places, places_of_parameter)
        end
    end
    names = Tuple(map(name_of_place, places))
    return (;
        regressions=NamedTuple{names}(Tuple(regressions)),
        places=NamedTuple{names}(Tuple(places)),
    )
end

"""
    regroup_by_parameter(parameters, values_of_regressions)

Return `values_of_regressions`, a `NamedTuple` with something of every regression in
`parameters` under its name, as [`flatten_regressions`](@ref) names them, such as its
design, by parameter again: that of the one regression of a parameter, and those of a
[`CombinedRegressions`](@ref) in a tuple or a `NamedTuple`, as it keeps its regressions.
Used by the constructor of [`HierarchicalRegressionParameters`](@ref) and by
[`prepare_regressions`](@ref).
"""
function regroup_by_parameter(parameters::NamedTuple, values_of_regressions::NamedTuple)
    value_at(place) = getproperty(values_of_regressions, name_of_place(place))
    parameter_names = keys(parameters)
    return NamedTuple{parameter_names}(
        map(parameter_names, values(parameters)) do parameter_name, regression
            places = places_of_regressions(Val(parameter_name), regression)
            return if regression isa CombinedRegressions
                map(value_at, places)
            else
                value_at(places)
            end
        end,
    )
end

"""
    flatten_by_regression(parameters, values_of_parameters)

Return `values_of_parameters`, a `NamedTuple` with something of the regressions of each
parameter in `parameters` under the name of the parameter, such as the designs of a prepared
[`HierarchicalRegressionParameters`](@ref), by regression: that of every regression under
its name, as [`flatten_regressions`](@ref) names them, which is what
[`regroup_by_parameter`](@ref) makes it from. Used by [`prepare_parameters_model`](@ref) for
the sessions of another table.
"""
function flatten_by_regression(parameters::NamedTuple, values_of_parameters::NamedTuple)
    names = Symbol[]
    values_of_regressions = Any[]
    for (parameter_name, regression) in pairs(parameters)
        places = places_of_regressions(Val(parameter_name), regression)
        value = getproperty(values_of_parameters, parameter_name)
        if regression isa CombinedRegressions
            append!(names, map(name_of_place, values(places)))
            append!(values_of_regressions, values(value))
        else
            push!(names, name_of_place(places))
            push!(values_of_regressions, value)
        end
    end
    return NamedTuple{Tuple(names)}(Tuple(values_of_regressions))
end

"""
    with_regressions(regression, regressions)

Return `regression`, the [`Regression`](@ref) or the [`CombinedRegressions`](@ref)
of a parameter, with `regressions` in the place of its own: the one regression itself, or
the combination of the others in the same form. Used by the constructor of
[`HierarchicalRegressionParameters`](@ref).
"""
with_regressions(::Regression, regression::Regression) = regression
function with_regressions(
    combined_regressions::CombinedRegressions, regressions::Union{Tuple,NamedTuple}
)
    return CombinedRegressions(combined_regressions, regressions)
end
