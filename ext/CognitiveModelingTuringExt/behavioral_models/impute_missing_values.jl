### IMPUTING THE VALUES THAT ARE MISSING IN THE DATA ###

"""
    turing_impute_missing_values(data, distributions)

Turing.jl model which fills in the outputs of one model on one timestep: each value that is
[`ImputedMissingValue`](@ref) in `data` is imputed as a latent variable named after it, such
as `choice.imputed`, with the distribution the model gives for it in `distributions`, each
value that is [`SimulatedMissingValue`](@ref) is simulated in the same way as a latent
variable such as `choice.simulated`, a value with components of which some are missing has
those filled in as latent variables such as `response.rt.imputed`, and the rest are taken
from the data. The data is returned as it is when nothing in it is missing. Otherwise each
value is filled in with [`turing_impute_value`](@ref), in a statement of its own, in a
method for each number of values up to [`MOST_VALUES_WRITTEN_OUT`](@ref), and with more
values by [`turing_impute_values_in_turn`](@ref). For an environment it runs under the
prefix `environment`, so that an observation and an action with the same name get a latent
variable each.

The outputs of a [`ModelSelection`](@ref) whose selected model a fit sums out, and whose
models give more than one output, are from the same model on a timestep, so each of those
that are missing is imputed given the others, under the same names: from the mixture of the
distributions that the models gave for it, with the weights of the models given the values
of the timestep that are in the data and those imputed before it, as
[`distribution_to_impute_from`](@ref) gives it. The log densities of the imputed values and
of the values in the data then add up to that of the outputs together. The weights are kept
as [`log_weights_given_data`](@ref) and [`with_imputed_value`](@ref) give them, which is
`nothing` for the outputs of any other model. Used by
[`turing_run_timestep_one_model`](@ref).
"""
Turing.@model function turing_impute_missing_values(
    data::NamedTuple{names}, distributions
) where {names}

    #The data as it is when nothing in it is missing
    if !has_missing_value(data)
        return data
    end

    #More values than have a method with a statement for each are filled in one after another
    output ~ to_submodel(
        turing_impute_values_in_turn(
            data, distributions, log_weights_given_data(data, distributions)
        ),
        false,
    )
    return output
end

Turing.@model function turing_impute_missing_values(data::NamedTuple{()}, distributions)
    return (;)
end

"""
    MOST_VALUES_WRITTEN_OUT

The largest number of values for which [`turing_impute_missing_values`](@ref) has a method
with a statement for each value.
"""
const MOST_VALUES_WRITTEN_OUT = 8

#A Turing.jl model which calls itself for the values after the first, as turing_impute_values_in_turn does, hides the types of what it returns from the compiler, from three values on, and a session with a missing value then looks up what to call on every timestep while it runs. So the model has a method for each number of values up to MOST_VALUES_WRITTEN_OUT, made here, in which each value has a statement of its own
for n_values_written_out in 1:MOST_VALUES_WRITTEN_OUT
    indices = 1:n_values_written_out
    filled_in_values = [Symbol(:value_, index) for index in indices]

    #The weights of the models of a mixture when each value is filled in, of which the first are those given the values in the data
    log_weights = [Symbol(:log_weights_, index) for index in indices]

    #A value is filled in under its name when it is missing, from its distribution with the weights
    function fill_in_value(index)
        return :(
            $(filled_in_values[index]) ~ to_submodel(
                prefix(
                    turing_impute_value(
                        data[$index],
                        distribution_to_impute_from(
                            data[$index],
                            getproperty(distributions, names[$index]),
                            $(log_weights[index]),
                        ),
                    ),
                    VarName{names[$index]}(),
                ),
                false,
            )
        )
    end

    #The values after one that was imputed are given it too
    function add_imputed_value(index)
        return :(
            $(log_weights[index + 1]) = with_imputed_value(
                $(log_weights[index]),
                data[$index],
                getproperty(distributions, names[$index]),
                $(filled_in_values[index]),
            )
        )
    end

    #Each value in turn, and after each but the last the weights for those after it
    statements = Expr[]
    for index in indices
        push!(statements, fill_in_value(index))
        index < n_values_written_out && push!(statements, add_imputed_value(index))
    end

    @eval Turing.@model function turing_impute_missing_values(
        data::NamedTuple{names,<:NTuple{$n_values_written_out,Any}}, distributions
    ) where {names}

        #The data as it is when nothing in it is missing
        if !has_missing_value(data)
            return data
        end

        #The weights of the models of a mixture given the values of the timestep that are in the data
        $(log_weights[1]) = log_weights_given_data(data, distributions)

        $(statements...)
        return NamedTuple{names}(($(filled_in_values...),))
    end
end

"""
    turing_impute_values_in_turn(data, distributions, log_weights)

Turing.jl model which fills in the outputs of one model on one timestep as
[`turing_impute_missing_values`](@ref) does, for more values than have a method with a
statement for each there. It fills in the first value with [`turing_impute_value`](@ref),
from what [`distribution_to_impute_from`](@ref) gives for it with `log_weights`, the weights
of the models of a [`ModelSelection`](@ref) as [`log_weights_given_data`](@ref) gives them,
and calls itself for the values after the first, which are given the first too when it was
imputed. The compiler doesn't follow a model which calls itself, so a session with that many
outputs looks up what to call on every timestep while it runs. Used by
`turing_impute_missing_values`.
"""
Turing.@model function turing_impute_values_in_turn(
    data::NamedTuple{names}, distributions, log_weights
) where {names}
    name = first(names)
    output = getproperty(distributions, name)

    #The first value, imputed under its name when it is missing, from its distribution with the weights
    value ~ to_submodel(
        prefix(
            turing_impute_value(
                first(data), distribution_to_impute_from(first(data), output, log_weights)
            ),
            VarName{name}(),
        ),
        false,
    )

    #The rest of the data, given the value too when it was imputed
    rest ~ to_submodel(
        turing_impute_values_in_turn(
            Base.tail(data),
            distributions,
            with_imputed_value(log_weights, first(data), output, value),
        ),
        false,
    )
    return NamedTuple{names}((value, Tuple(rest)...))
end

Turing.@model function turing_impute_values_in_turn(
    data::NamedTuple{()}, distributions, log_weights
)
    return (;)
end

"""
    log_weights_given_data(data, distributions)

Return the weights of the models of a [`ModelSelection`](@ref) whose selected model a fit
sums out, and whose models give more than one output, given the values of one timestep that
are in the data, as the missing outputs of the timestep are imputed with them: a tuple with,
for each model, the logarithm of its weight plus the log densities under it of each value of
`data` that is a value to condition on, as [`is_value_to_condition_on`](@ref) says, of an
output that the models gave on the timestep, a [`JointlyMixedOutput`](@ref) in
`distributions`. They are `nothing` when there is no such value, as for the outputs of any
other model, which are each imputed on their own. Used by
[`turing_impute_missing_values`](@ref).
"""
function log_weights_given_data(
    data::NamedTuple{names}, distributions::NamedTuple
) where {names}
    return add_known_values(nothing, Tuple(data), Tuple(NamedTuple{names}(distributions)))
end

"""
    add_known_values(log_weights, values, outputs)

Return `log_weights` with each of `values`, a tuple with the values of the outputs of one
timestep, added as [`add_known_value`](@ref) adds one, with what the model gave for its
output in the tuple `outputs`. It goes through the values one at a time. Used by
[`log_weights_given_data`](@ref).
"""
add_known_values(log_weights, values::Tuple{}, outputs::Tuple{}) = log_weights
function add_known_values(log_weights, values::Tuple, outputs::Tuple)
    return add_known_values(
        add_known_value(log_weights, first(values), first(outputs)),
        Base.tail(values),
        Base.tail(outputs),
    )
end

"""
    add_known_value(log_weights, value, output)

Return `log_weights`, the weights of the models of a [`ModelSelection`](@ref) given the
values of a timestep that are known, as [`log_weights_given_data`](@ref) describes them,
with `value` added to those values: the log density of `value` under the distribution that
each model gave for its output, in `output`, a [`JointlyMixedOutput`](@ref), is added to the
model's, starting from the logarithms of the weights of the mixture when no value was known,
which `nothing` says. A value whose other components are missing adds the log density of the
components that are in the data, as [`value_to_condition_on`](@ref) gives them. A marker
isn't a value, and what any other model gave for an output leaves them as they are. Used by
[`add_known_values`](@ref) and [`with_imputed_value`](@ref).
"""
add_known_value(log_weights, value, output) = log_weights
function add_known_value(::Nothing, value, output::JointlyMixedOutput)
    is_value_to_condition_on(value) || return nothing
    return add_log_densities(
        output.log_weights, output.distributions_of_models, value_to_condition_on(value)
    )
end
function add_known_value(log_weights::Tuple, value, output::JointlyMixedOutput)
    is_value_to_condition_on(value) || return log_weights
    return add_log_densities(
        log_weights, output.distributions_of_models, value_to_condition_on(value)
    )
end

"""
    distribution_to_impute_from(data_value, output, log_weights)

Return what [`turing_impute_value`](@ref) takes for an output of a model on a timestep, from
`output`, what the model gave for it. For a value that is missing in the data,
[`ImputedMissingValue`](@ref) or [`SimulatedMissingValue`](@ref), of an output of a
[`ModelSelection`](@ref) whose selected model a fit sums out, and whose models give more
than one output, it is the distribution of the output given the values of the timestep that
are known: the [`MixtureOfOutputs`](@ref) of the distributions that the models gave for it,
with the weights of the models given those values, from `log_weights`, as
[`log_weights_given_values`](@ref) gives them, or with the weights of the mixture when no
value is known, which `nothing` says. It is what
[`CognitiveModeling.conditional_distribution`](@ref) gives for the output of the
[`JointMixtureOfOutputs`](@ref) of the timestep, with the outputs whose values aren't known
marginalized. A value with components of which some are missing has them imputed from the
same mixture, with the weights given the values of the timestep without its own components,
which the conditional distribution of the mixture weighs them by, as
[`log_weights_without_value_in_data`](@ref) gives them. Otherwise it is `output` as it is:
for the outputs of any other model, for a value that is in the data, which isn't imputed,
and for the marker of an output that no model gave on the timestep. Used by
[`turing_impute_missing_values`](@ref) and [`turing_impute_values_in_turn`](@ref).
"""
distribution_to_impute_from(data_value, output, log_weights) = output
function distribution_to_impute_from(
    data_value::Union{NamedTuple,Tuple}, output::JointlyMixedOutput, ::Nothing
)
    has_latent_component(data_value) || return output
    return MixtureOfOutputs(output.log_weights, output.distributions_of_models)
end
function distribution_to_impute_from(
    data_value::Union{NamedTuple,Tuple}, output::JointlyMixedOutput, log_weights::Tuple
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
function distribution_to_impute_from(
    ::LatentValueMarker, output::JointlyMixedOutput, ::Nothing
)
    return MixtureOfOutputs(output.log_weights, output.distributions_of_models)
end
function distribution_to_impute_from(
    ::LatentValueMarker, output::JointlyMixedOutput, log_weights::Tuple
)
    return MixtureOfOutputs(
        log_weights_given_values(output.log_weights, log_weights),
        output.distributions_of_models,
    )
end

"""
    with_imputed_value(log_weights, data_value, output, value)

Return `log_weights`, the weights of the models of a [`ModelSelection`](@ref) given the
values of a timestep that are known, with `value` added to those values, as
[`add_known_value`](@ref) adds one, when it was imputed or simulated from a
[`JointlyMixedOutput`](@ref), as `data_value` and `output` say, so that the outputs after it
are imputed given it too. A value that is in the data is among them already, and the outputs
of any other model leave them as they are. Used by [`turing_impute_missing_values`](@ref)
and [`turing_impute_values_in_turn`](@ref).
"""
with_imputed_value(log_weights, data_value, output, value) = log_weights
function with_imputed_value(
    log_weights, ::LatentValueMarker, output::JointlyMixedOutput, value
)
    return add_known_value(log_weights, value, output)
end

#A value with components of which some were imputed is known as a whole after them, in place of its components in the data
function with_imputed_value(
    log_weights, data_value::Union{NamedTuple,Tuple}, output::JointlyMixedOutput, value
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

"""
    turing_impute_value(data_value, distribution)

Turing.jl model for one value of the data: a value that is there is taken as it is, and so
is any marker but [`ImputedMissingValue`](@ref) and [`SimulatedMissingValue`](@ref). Each of
those is a latent variable with `distribution`, named `imputed` and `simulated`, the value
of a [`Deterministic`](@ref), or the marker itself when the model gives [`NoValue`](@ref) on
that timestep. A `NamedTuple` or a tuple with components that are those markers has them
filled in from `distribution`, what the model gave for the whole value, and is returned with
them: each with [`turing_impute_component`](@ref), as a latent variable under the name of
its component, such as `rt.imputed`, or `component_2.imputed` for the second component of a
tuple, in the order of the components, from the distribution of the component given those
in the data and those filled in before it, as
[`component_distribution_to_impute_from`](@ref) gives it. Their log densities then add up,
with that of the components in the data under their marginal distribution, to the log
density of the whole value. It has a method with a statement for each component for up to
[`MOST_COMPONENTS_WRITTEN_OUT`](@ref) components, and with more,
[`turing_impute_components_in_turn`](@ref) fills them in one after another. Used by
[`turing_impute_missing_values`](@ref) and [`turing_impute_values_in_turn`](@ref).
"""
Turing.@model function turing_impute_value(data_value, distribution)
    return data_value
end

#A missing value is a latent, with the distribution the model gives for it
Turing.@model function turing_impute_value(::ImputedMissingValue, distribution)
    imputed ~ distribution
    return imputed
end

#A missing value that the model gives without randomness is that value, with nothing to sample
Turing.@model function turing_impute_value(
    ::ImputedMissingValue, deterministic::Deterministic
)
    return deterministic.value
end

#A missing value where the model takes no action or gives no observation on this timestep stays as the model gives it
Turing.@model function turing_impute_value(::ImputedMissingValue, no_value::AbstractNoValue)
    return no_value
end

#A value to simulate is a latent in the same way, under another name than an imputed value, so that a chain of a fit, which has the imputed values under their names, never gives it a value
Turing.@model function turing_impute_value(::SimulatedMissingValue, distribution)
    simulated ~ distribution
    return simulated
end

#Methods of their own for each marker, since one for both would be ambiguous with the methods for any distribution
Turing.@model function turing_impute_value(
    ::SimulatedMissingValue, deterministic::Deterministic
)
    return deterministic.value
end
Turing.@model function turing_impute_value(
    ::SimulatedMissingValue, no_value::AbstractNoValue
)
    return no_value
end

### IMPUTING THE COMPONENTS OF A VALUE THAT ARE MISSING ###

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
