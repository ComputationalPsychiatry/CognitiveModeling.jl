### IMPUTING THE VALUES THAT ARE MISSING IN THE DATA ###

"""
    turing_impute_missing_values(data, distributions)

Turing.jl model which fills in the outputs of one model on one timestep: each value that is
[`ImputedMissingValue`](@ref) in `data` is imputed as a latent variable named after it, such
as `choice.imputed`, with the distribution the model gives for it in `distributions`, each
value that is [`SimulatedMissingValue`](@ref) is simulated in the same way as a latent
variable such as `choice.simulated`, and the rest are taken from the data. It goes through
the names of `data` one at a time and imputes each value with [`turing_impute_value`](@ref),
and returns the rest of the data as it is once nothing in it is missing. For an environment
it runs under the prefix `environment`, so that an observation and an action with the same
name get a latent variable each.

The outputs of a [`ModelMixture`](@ref) whose models give more than one output are from the
same model on a timestep, so each of those that are missing is imputed given the others,
under the same names: [`turing_impute_jointly_mixed_values`](@ref) goes through them, after
[`values_in_data`](@ref) has found the values of the timestep that are in the data. Used by
[`turing_run_timestep_one_model`](@ref).
"""
Turing.@model function turing_impute_missing_values(
    data::NamedTuple{names}, distributions
) where {names}

    #The data as it is when nothing in it is missing
    if !has_missing_value(data)
        return data
    end

    #The first value, imputed under its name when it is missing, and then the rest of the data
    name = first(names)
    value ~ to_submodel(
        prefix(
            turing_impute_value(first(data), getproperty(distributions, name)),
            VarName{name}(),
        ),
        false,
    )
    rest ~ to_submodel(turing_impute_missing_values(Base.tail(data), distributions), false)
    return NamedTuple{names}((value, Tuple(rest)...))
end

Turing.@model function turing_impute_missing_values(data::NamedTuple{()}, distributions)
    return (;)
end

#The outputs of a mixture of models with more than one output, of which those that are missing are imputed given the others
Turing.@model function turing_impute_missing_values(
    data::NamedTuple{names}, distributions::JointlyMixedOutputs
) where {names}

    #The data as it is when nothing in it is missing
    if !has_missing_value(data)
        return data
    end

    #Each value that is missing, imputed given the values of the timestep that are in the data and those imputed before it
    output ~ to_submodel(
        turing_impute_jointly_mixed_values(
            data, distributions, values_in_data(data, distributions)
        ),
        false,
    )
    return output
end

#A method of its own for no data, since the one for any distributions and the one above would be ambiguous for it
Turing.@model function turing_impute_missing_values(
    data::NamedTuple{()}, distributions::JointlyMixedOutputs
)
    return (;)
end

"""
    turing_impute_jointly_mixed_values(data, distributions, known_values)

Turing.jl model which fills in the outputs of a [`ModelMixture`](@ref) whose models give
more than one output on one timestep, as [`turing_impute_missing_values`](@ref) does for the
outputs of any model, with the same names of the latent variables, such as `rating.imputed`.
It goes through the names of `data` one at a time. A value that is missing is imputed or
simulated with [`turing_impute_value`](@ref), from the mixture of the distributions that the
models gave for its output in `distributions`, with the weights of the models given
`known_values`, a `NamedTuple` with the values of the timestep that are in the data and
those imputed before it, as [`distribution_to_impute_from`](@ref) gives it. The values that
are imputed are then from the same model as the values in the data, and their log densities
add up to that of the outputs of the timestep together. A value that is in the data is taken
from it, and an output that no model gave on the timestep stays the marker. It calls itself
for the names after the first, which the compiler doesn't follow, and is only run on a
timestep with a missing value.
"""
Turing.@model function turing_impute_jointly_mixed_values(
    data::NamedTuple{names}, distributions, known_values::NamedTuple
) where {names}
    name = first(names)
    output = getproperty(distributions, name)

    #The first value, imputed under its name when it is missing, given the values that are known
    value ~ to_submodel(
        prefix(
            turing_impute_value(
                first(data),
                distribution_to_impute_from(
                    first(data), output, Val(name), distributions, known_values
                ),
            ),
            VarName{name}(),
        ),
        false,
    )

    #The rest of the data, given the value too when it was imputed
    rest ~ to_submodel(
        turing_impute_jointly_mixed_values(
            Base.tail(data),
            distributions,
            with_imputed_value(known_values, Val(name), first(data), output, value),
        ),
        false,
    )
    return NamedTuple{names}((value, Tuple(rest)...))
end

Turing.@model function turing_impute_jointly_mixed_values(
    data::NamedTuple{()}, distributions, known_values::NamedTuple
)
    return (;)
end

"""
    values_in_data(data, distributions)

Return the values of the outputs of a [`ModelMixture`](@ref) whose models give more than one
output on one timestep that are in the data, in a `NamedTuple`: each value of `data` that is
a value to condition on, as [`is_value_to_condition_on`](@ref) says, of an output that the
models gave on the timestep, a [`JointlyMixedOutput`](@ref) in `distributions`. It goes
through the names of `data` one at a time. Used by the method of
[`turing_impute_missing_values`](@ref) for those outputs.
"""
values_in_data(data::NamedTuple{()}, distributions::NamedTuple) = (;)
function values_in_data(data::NamedTuple{names}, distributions::NamedTuple) where {names}
    name = first(names)
    value = first(data)
    rest = values_in_data(Base.tail(data), distributions)
    if is_value_to_condition_on(value) &&
        getproperty(distributions, name) isa JointlyMixedOutput
        return merge(NamedTuple{(name,)}((value,)), rest)
    end
    return rest
end

"""
    distribution_to_impute_from(data_value, output, ::Val{name}, outputs, known_values)

Return what [`turing_impute_value`](@ref) takes for the output `name` of a
[`ModelMixture`](@ref) whose models give more than one output on a timestep. For a value
that is missing in the data, [`ImputedMissingValue`](@ref) or
[`SimulatedMissingValue`](@ref), it is the distribution of the output given `known_values`,
a `NamedTuple` with the values of other outputs of the timestep: the
[`CognitiveModeling.conditional_distribution`](@ref) of the
[`JointMixtureOfOutputs`](@ref) of those outputs and this one, in `outputs`, with the
outputs whose values aren't known marginalized. Otherwise it is `output` as it is, what the
mixture gave for the output: for a value that is in the data, which isn't imputed, and the
marker of an output that no model gave on the timestep. Used by
[`turing_impute_jointly_mixed_values`](@ref).
"""
function distribution_to_impute_from(
    data_value, output, name::Val, outputs::NamedTuple, known_values::NamedTuple
)
    return output
end
function distribution_to_impute_from(
    ::LatentValueMarker,
    output::JointlyMixedOutput,
    ::Val{name},
    outputs::NamedTuple,
    known_values::NamedTuple{known_names},
) where {name,known_names}
    joint = joint_mixture_of_outputs(NamedTuple{(known_names..., name)}(outputs))
    return conditional_distribution(joint, Val(name), known_values)
end

"""
    with_imputed_value(known_values, ::Val{name}, data_value, output, value)

Return `known_values`, the values of the outputs of a [`ModelMixture`](@ref) on a timestep
that the outputs after `name` are imputed given, with `value` under `name` added when it was
imputed or simulated from a [`JointlyMixedOutput`](@ref), as `data_value` and `output` say.
A value that is in the data is among them already, and a marker isn't a value. Used by
[`turing_impute_jointly_mixed_values`](@ref).
"""
function with_imputed_value(known_values::NamedTuple, name::Val, data_value, output, value)
    return known_values
end
function with_imputed_value(
    known_values::NamedTuple,
    ::Val{name},
    ::LatentValueMarker,
    output::JointlyMixedOutput,
    value,
) where {name}
    return merge(known_values, NamedTuple{(name,)}((value,)))
end

"""
    turing_impute_value(data_value, distribution)

Turing.jl model for one value of the data: a value that is there is taken as it is, and so
is any marker but [`ImputedMissingValue`](@ref) and [`SimulatedMissingValue`](@ref). Each of
those is a latent variable with `distribution`, named `imputed` and `simulated`, the value
of a [`Deterministic`](@ref), or the marker itself when the model gives [`NoValue`](@ref) on
that timestep. Used by [`turing_impute_missing_values`](@ref).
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
