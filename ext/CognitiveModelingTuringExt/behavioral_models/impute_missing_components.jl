### IMPUTING THE COMPONENTS OF A VALUE THAT ARE MISSING ###
#The models and functions for the components of a value are kept in this file and in utility_functions/components_of_values.jl, so that they can be replaced or removed in one place. The models that impute whole values reach them through the methods of turing_impute_value, distribution_to_impute_from and with_imputed_value for values with components: NamedTuples, tuples, and the vectors that a session keeps by their elements

#A value with components of which some are missing has those imputed, so that the value is complete, each in a statement of its own, in the methods of turing_impute_value for values with components, without another model between them and the components, since the compiler stops following the types of a session whose models are nested too deeply
"""
    MOST_COMPONENTS_WRITTEN_OUT

The largest number of components of a value for which [`turing_impute_value`](@ref) has a
method with a statement for each component.
"""
const MOST_COMPONENTS_WRITTEN_OUT = 8

#A Turing.jl model which calls itself for the components after the first, as turing_impute_components_in_turn does, hides the types of what it returns from the compiler, so the model has a method for each number of components up to MOST_COMPONENTS_WRITTEN_OUT, made here, in which each component has a statement of its own: one method for the components of a NamedTuple, named after them, and one for those of a tuple, numbered
for n_components in 1:MOST_COMPONENTS_WRITTEN_OUT
    indices = 1:n_components
    filled_in_components = [Symbol(:component_, index) for index in indices]

    #The components known when each component is filled in, of which the first are those in the data
    known = [Symbol(:known_, index) for index in indices]

    #A component is filled in under its name, or its number, when it is missing, from its distribution given the known ones, and the components after it are given it too
    function statements_of(component_of, prefix_of)
        statements = Expr[]
        for index in indices
            push!(
                statements,
                :(
                    $(filled_in_components[index]) ~ to_submodel(
                        prefix(
                            turing_impute_component(
                                data_value[$index],
                                component_distribution_to_impute_from(
                                    data_value[$index],
                                    distribution,
                                    $(component_of(index)),
                                    $(known[index]),
                                ),
                            ),
                            $(prefix_of(index)),
                        ),
                        false,
                    )
                ),
            )
            if index < n_components
                push!(
                    statements,
                    :(
                        $(known[index + 1]) = with_imputed_component(
                            $(known[index]),
                            $(component_of(index)),
                            data_value[$index],
                            $(filled_in_components[index]),
                        )
                    ),
                )
            end
        end
        return statements
    end

    #The components of a NamedTuple, by their names
    named_statements = statements_of(
        index -> :(Val(names[$index])), index -> :(VarName{names[$index]}())
    )
    @eval Turing.@model function turing_impute_value(
        data_value::NamedTuple{names,<:NTuple{$n_components,Any}}, distribution
    ) where {names}

        #A value without a component to sample is taken as it is, and so is one of an output that the model doesn't give, which is an error when some component is in the data
        if !has_latent_component(data_value) || distribution isa AbstractNoValue
            return data_value
        end
        $(known[1]) = components_in_data(data_value)
        $(named_statements...)
        return NamedTuple{names}(($(filled_in_components...),))
    end

    #The components of a tuple, by their numbers
    numbered_statements = statements_of(
        index -> index, index -> :(VarName{$(QuoteNode(Symbol(:component_, index)))}())
    )
    @eval Turing.@model function turing_impute_value(
        data_value::NTuple{$n_components,Any}, distribution
    )
        if !has_latent_component(data_value) || distribution isa AbstractNoValue
            return data_value
        end
        $(known[1]) = components_in_data(data_value)
        $(numbered_statements...)
        return ($(filled_in_components...),)
    end
end

#More components than have a method with a statement for each are filled in one after another, and a value without components, an empty NamedTuple or tuple, is taken as it is
Turing.@model function turing_impute_value(data_value::NamedTuple, distribution)
    if !has_latent_component(data_value) || distribution isa AbstractNoValue
        return data_value
    end
    completed ~ to_submodel(
        turing_impute_components_in_turn(
            data_value, distribution, components_in_data(data_value)
        ),
        false,
    )
    return completed
end
Turing.@model function turing_impute_value(data_value::Tuple, distribution)
    if !has_latent_component(data_value) || distribution isa AbstractNoValue
        return data_value
    end
    completed ~ to_submodel(
        turing_impute_components_in_turn(
            data_value, distribution, components_in_data(data_value), 1
        ),
        false,
    )
    return completed
end

"""
    turing_impute_components_in_turn(data_value, distribution, known_components)
    turing_impute_components_in_turn(data_value, distribution, known_components, number)

Turing.jl model which fills in the components of `data_value` that are missing as
[`turing_impute_value`](@ref) does, for more components than it has a method with a
statement for each for: the first, given `known_components`, those in the data and those
filled in before it, and then, calling itself, the components after the first, given the
first too when it was filled in. The components of a tuple are numbered from `number`, the
number of its first component. The compiler doesn't follow a model which calls itself, so a
session with values of that many components looks up what to call on every timestep while
it runs. Used by `turing_impute_value`.
"""
Turing.@model function turing_impute_components_in_turn(
    data_value::NamedTuple{names}, distribution, known_components
) where {names}
    name = first(names)
    component ~ to_submodel(
        prefix(
            turing_impute_component(
                first(data_value),
                component_distribution_to_impute_from(
                    first(data_value), distribution, Val(name), known_components
                ),
            ),
            VarName{name}(),
        ),
        false,
    )
    rest ~ to_submodel(
        turing_impute_components_in_turn(
            Base.tail(data_value),
            distribution,
            with_imputed_component(
                known_components, Val(name), first(data_value), component
            ),
        ),
        false,
    )
    return NamedTuple{names}((component, Tuple(rest)...))
end
Turing.@model function turing_impute_components_in_turn(
    data_value::NamedTuple{()}, distribution, known_components
)
    return (;)
end
Turing.@model function turing_impute_components_in_turn(
    data_value::Tuple, distribution, known_components, number
)
    component ~ to_submodel(
        prefix(
            turing_impute_component(
                first(data_value),
                component_distribution_to_impute_from(
                    first(data_value), distribution, number, known_components
                ),
            ),
            VarName{Symbol(:component_, number)}(),
        ),
        false,
    )
    rest ~ to_submodel(
        turing_impute_components_in_turn(
            Base.tail(data_value),
            distribution,
            with_imputed_component(known_components, number, first(data_value), component),
            number + 1,
        ),
        false,
    )
    return (component, rest...)
end
Turing.@model function turing_impute_components_in_turn(
    data_value::Tuple{}, distribution, known_components, number
)
    return ()
end

"""
    component_distribution_to_impute_from(component_value, distribution, component,
                                          known_components)

Return what [`turing_impute_component`](@ref) takes for one component of a value, whose
value in the data is `component_value`: for [`ImputedMissingValue`](@ref) and
[`SimulatedMissingValue`](@ref), the distribution of the component given the known
components, from [`conditional_distribution`](@ref) of `distribution`, what the model gave
for the whole value, and otherwise `nothing`, since a component in the data, or a marker
that isn't imputed, is taken as it is. `component` is the name of the component in a `Val`,
or its number, and `known_components` the known components, as `conditional_distribution`
takes them. Used by [`turing_impute_value`](@ref) and
[`turing_impute_components_in_turn`](@ref).
"""
function component_distribution_to_impute_from(
    component_value, distribution, component, known
)
    return nothing
end
function component_distribution_to_impute_from(
    ::LatentValueMarker, distribution, component, known_components
)
    return conditional_distribution(distribution, component, known_components)
end

"""
    with_imputed_component(known_components, component, component_value, value)

Return `known_components`, the components of a value that are known, as
[`conditional_distribution`](@ref) takes them, with `value` added under `component`, its
name in a `Val` or its number, when it was imputed or simulated, as `component_value`, its
value in the data, says, so that the components after it are imputed given it too. A
component in the data is among them already. Used by [`turing_impute_value`](@ref) and
[`turing_impute_components_in_turn`](@ref).
"""
function with_imputed_component(known_components, component, component_value, value)
    return known_components
end
function with_imputed_component(
    known_components::NamedTuple, ::Val{name}, ::LatentValueMarker, value
) where {name}
    return merge(known_components, NamedTuple{(name,)}((value,)))
end
function with_imputed_component(
    (numbers, values)::Pair{<:Tuple,<:Tuple}, number::Int, ::LatentValueMarker, value
)
    return (numbers..., number) => (values..., value)
end

#A component has a model of its own rather than turing_impute_value, which imputes the value that holds it, since the compiler takes a model within a model of the same function for one that calls itself, and then doesn't follow the types of the session
"""
    turing_impute_component(component_value, distribution)

Turing.jl model for one component of a value in the data, as [`turing_impute_value`](@ref)
is for a whole value: a component that is there, or a marker that isn't imputed, is taken as
it is, with `nothing` as its distribution, and one that is [`ImputedMissingValue`](@ref) or
[`SimulatedMissingValue`](@ref) is a latent variable with `distribution`, the distribution
of the component given the known ones, named `imputed` and `simulated`, or the value of a
[`Deterministic`](@ref). Used by [`turing_impute_value`](@ref) and
[`turing_impute_components_in_turn`](@ref).
"""
Turing.@model function turing_impute_component(component_value, distribution)
    return component_value
end
Turing.@model function turing_impute_component(::ImputedMissingValue, distribution)
    imputed ~ distribution
    return imputed
end
Turing.@model function turing_impute_component(
    ::ImputedMissingValue, deterministic::Deterministic
)
    return deterministic.value
end
Turing.@model function turing_impute_component(::SimulatedMissingValue, distribution)
    simulated ~ distribution
    return simulated
end
Turing.@model function turing_impute_component(
    ::SimulatedMissingValue, deterministic::Deterministic
)
    return deterministic.value
end

### IMPUTING THE ELEMENTS OF A VECTOR THAT ARE MISSING ###

#A vector that a session keeps by its elements is given back as the vector. Its missing elements are imputed one at a time, each as a variable of its own with the number of the element, as in ratings.imputed[2], from the distribution of the element given the elements in the data and those imputed before it, so that their log densities add up, with that of the elements in the data under their marginal distribution, to the log density of the whole vector. The vector is made with a number type that Turing.jl sets to that of the automatic differentiation, so that it has one type whichever elements were imputed
Turing.@model function turing_impute_value(
    data_value::VectorWithMissingElements{ImputedMissingValue},
    distribution,
    ::Type{T}=Float64,
) where {T}

    #A vector with every element in the data is taken as it is, and so is one of an output that the model doesn't give, which is an error when some element is in the data
    if isempty(data_value.missing_indices) || distribution isa AbstractNoValue
        return whole_value(data_value)
    end

    #The vector with every element, which is named for the variables of the elements that are imputed
    n_elements = length(data_value)
    n_in_data = length(data_value.indices_in_data)
    Telement = type_of_completed_elements(T, eltype(data_value.values_in_data))
    imputed = Vector{Telement}(undef, n_elements)

    #The known elements, of which the first are those in the data
    known_indices = Vector{Int}(undef, n_elements)
    known_values = Vector{Telement}(undef, n_elements)
    copyto!(known_indices, data_value.indices_in_data)
    copyto!(known_values, data_value.values_in_data)

    #Each missing element in turn, from its distribution given the known ones, which the elements after it are given too
    for (n_imputed, index) in enumerate(data_value.missing_indices)
        n_known = n_in_data + n_imputed - 1
        conditional = conditional_distribution(
            distribution, index, known_indices[1:n_known] => known_values[1:n_known]
        )
        if conditional isa Deterministic
            imputed[index] = conditional.value
        else
            imputed[index] ~ conditional
        end
        known_indices[n_known + 1] = index
        known_values[n_known + 1] = imputed[index]
    end

    #The elements in the data go in at their places
    for (index, value) in zip(data_value.indices_in_data, data_value.values_in_data)
        imputed[index] = value
    end
    return imputed
end

#Without imputation, a vector with every element in the data is the vector, and one with missing elements is received as the session keeps it
Turing.@model function turing_impute_value(
    data_value::VectorWithMissingElements{UnimputedMissingValue}, distribution
)
    if isempty(data_value.missing_indices)
        return whole_value(data_value)
    end
    return data_value
end

"""
    type_of_completed_elements(T, Tdata)

Return the type of the elements of a vector whose missing elements were imputed, from `T`,
the number type that Turing.jl gives a model, and `Tdata`, the type of its elements in the
data: the type that holds both when the elements in the data are floating-point numbers,
and `Tdata` itself otherwise, as for whole numbers. Used by the method of
[`turing_impute_value`](@ref) for a [`VectorWithMissingElements`](@ref).
"""
function type_of_completed_elements(::Type{T}, ::Type{Tdata}) where {T,Tdata<:AbstractFloat}
    return promote_type(T, Tdata)
end
type_of_completed_elements(::Type{T}, ::Type{Tdata}) where {T,Tdata} = Tdata

### THE COMPONENTS OF AN OUTPUT OF A SELECTION OF MODELS WHOSE MODELS GIVE SEVERAL OUTPUTS ###

#The methods for a value with components of which some are missing, a NamedTuple, a tuple or a vector that a session keeps by its elements, of the functions that give the distribution to impute an output of such a selection from, and the weights of its models after it
function distribution_to_impute_from(
    data_value::Union{NamedTuple,Tuple,VectorWithMissingElements},
    output::JointlyMixedOutput,
    ::Nothing,
)
    has_latent_component(data_value) || return output
    return MixtureOfOutputs(output.log_weights, output.distributions_of_models)
end
function distribution_to_impute_from(
    data_value::Union{NamedTuple,Tuple,VectorWithMissingElements},
    output::JointlyMixedOutput,
    log_weights::Tuple,
)
    has_latent_component(data_value) || return output
    return MixtureOfOutputs(
        log_weights_given_values(
            output.log_weights,
            log_weights_without_value_in_data(log_weights, data_value, output),
        ),
        output.distributions_of_models,
    )
end

#A value with components of which some were imputed is known as a whole after them, in place of its components in the data
function with_imputed_value(
    log_weights,
    data_value::Union{NamedTuple,Tuple,VectorWithMissingElements},
    output::JointlyMixedOutput,
    value,
)
    has_latent_component(data_value) || return log_weights
    return add_known_value(
        log_weights_without_value_in_data(log_weights, data_value, output), value, output
    )
end

"""
    log_weights_without_value_in_data(log_weights, data_value, output)

Return `log_weights`, the weights of the models of a [`ModelSelection`](@ref) given the
values of a timestep that are known, without the components of `data_value` that are in the
data, a value of the output that `output`, a [`JointlyMixedOutput`](@ref), is for, whose
other components are missing: the log density of those components under the distribution of
each model is taken away from the model's, unless the model's weight is zero already, and
`nothing` stays `nothing`. A value without a component in the data leaves them as they are.
Used by [`distribution_to_impute_from`](@ref) and [`with_imputed_value`](@ref).
"""
log_weights_without_value_in_data(::Nothing, data_value, output) = nothing
function log_weights_without_value_in_data(
    log_weights::Tuple, data_value, output::JointlyMixedOutput
)
    is_value_to_condition_on(data_value) || return log_weights
    known = value_to_condition_on(data_value)
    return map(
        (log_weight, distribution) -> if is_minus_infinity(log_weight)
            log_weight
        else
            log_weight - log_density_of_value_to_condition_on(distribution, known)
        end,
        log_weights,
        output.distributions_of_models,
    )
end
