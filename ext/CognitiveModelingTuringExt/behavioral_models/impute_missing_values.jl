### IMPUTING THE VALUES THAT ARE MISSING IN THE DATA ###

"""
    turing_impute_missing_values(data, distributions)

Turing.jl model which fills in the outputs of one model on one timestep: each value that is
[`ImputedMissingValue`](@ref) in `data` is imputed as a latent variable named after it, such
as `choice.imputed`, with the distribution the model gives for it in `distributions`, each
value that is [`SimulatedMissingValue`](@ref) is simulated in the same way as a latent
variable such as `choice.simulated`, a value with components of which some are missing has
those filled in as latent variables such as `response.rt.imputed`, a vector with missing
elements has those filled in as latent variables such as `ratings.imputed[2]`, and the rest
are taken from the data. The data is returned as it is when nothing in it is missing.
Otherwise each value is filled in with [`turing_impute_value`](@ref), in a statement of its
own, in a method for each number of values up to [`MOST_VALUES_WRITTEN_OUT`](@ref), and with
more values by [`turing_impute_values_in_turn`](@ref). For an environment it runs under the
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
[`turing_impute_components_in_turn`](@ref) fills them in one after another. A
[`VectorWithMissingElements`](@ref) is returned as the vector: its missing elements are
filled in in the same way, in their order, as latent variables with the numbers of the
elements, such as `imputed[2]`, when the session imputes them, and without imputation a
vector with missing elements is returned as it is. Used by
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
