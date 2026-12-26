### IMPUTING THE VALUES THAT ARE MISSING IN THE DATA ###

#Which values are missing is read from their statuses while the model runs, and not from the types of the data, so that the outputs of a timestep have one type whichever of them are sampled, and a session with values missing in several columns has timesteps of one type. Only a value that is sampled has a model of its own: an evaluation at given values of the variables, such as returned, goes through all of those values for each argument of every model that is called
"""
    turing_impute_missing_values(statuses, data, distributions, no_output)

Turing.jl model which fills in the outputs of one model on one timestep where a value is
missing: each value of `data`, the row of the timestep from [`select_row_values`](@ref),
which is to be sampled by its status in `statuses`, from [`statuses_of_row`](@ref), as
[`is_value_to_sample`](@ref) says, is sampled with [`turing_impute_value`](@ref), from the
distribution the model gives for it in `distributions`, under its name, so that it is a
latent variable such as `choice.imputed` or `choice.simulated`, and the rest are taken from
the data. An output that the model leaves out on the timestep, as `no_output` of its
[`ModelOutput`](@ref) says, is [`NoValue`](@ref) instead, without a variable, as
[`value_left_out`](@ref) gives it. Each value is filled in by a statement of its own, in a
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
as [`log_weights_given_data`](@ref) and [`add_known_value`](@ref) give them, which is
`nothing` for the outputs of any other model. Used by
[`turing_run_timestep_one_model`](@ref), on the timesteps where a value is missing.
"""
Turing.@model function turing_impute_missing_values(
    statuses::Tuple, data::NamedTuple{names}, distributions, no_output
) where {names}

    #Nothing is sampled for a model that leaves out every output
    if leaves_out_every_output(no_output)
        return map(value_left_out, data)
    end

    #More values than have a method with a statement for each are filled in one after another
    output ~ to_submodel(
        turing_impute_values_in_turn(
            statuses,
            data,
            distributions,
            flags_of_single_outputs(no_output),
            log_weights_given_data(statuses, data, distributions),
        ),
        false,
    )
    return output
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

    #A value is sampled under its name when it is missing, from its distribution with the weights, which the values after it are then given too, unless the model leaves the output out, and taken from the data otherwise
    statements = map(indices) do index
        value = filled_in_values[index]
        return quote
            if !is_value_to_sample(statuses[$index], data[$index])
                $value = data[$index]
            elseif leaves_out(single_flags, names[$index])
                $value = value_left_out(data[$index])
            else
                $value ~ to_submodel(
                    prefix(
                        turing_impute_value(
                            statuses[$index],
                            distribution_to_impute_from(
                                getproperty(distributions, names[$index]), log_weights
                            ),
                        ),
                        VarName{names[$index]}(),
                    ),
                    false,
                )
                log_weights = add_known_value(
                    log_weights,
                    is_value_to_condition_on($value),
                    $value,
                    getproperty(distributions, names[$index]),
                )
            end
        end
    end

    @eval Turing.@model function turing_impute_missing_values(
        statuses::NTuple{$n_values_written_out,RowValueStatus},
        data::NamedTuple{names,<:NTuple{$n_values_written_out,Any}},
        distributions,
        no_output,
    ) where {names}

        #Nothing is sampled for a model that leaves out every output, and otherwise only the flags of single outputs are left to read
        if leaves_out_every_output(no_output)
            return map(value_left_out, data)
        end
        single_flags = flags_of_single_outputs(no_output)

        #The weights of the models of a mixture given the values of the timestep that are in the data
        log_weights = log_weights_given_data(statuses, data, distributions)

        #Each value in turn
        $(statements...)

        #The values can have two types, so the row of them is built in a call of its own
        return build_named_values(Val(names), $(filled_in_values...))
    end
end

"""
    turing_impute_values_in_turn(statuses, data, distributions, single_flags,
                                 log_weights)

Turing.jl model which fills in the outputs of one model on one timestep as
[`turing_impute_missing_values`](@ref) does, for more values than have a method with a
statement for each there. It fills in the first value, from its distribution with
`log_weights`, the weights of the models of a [`ModelSelection`](@ref) as
[`log_weights_given_data`](@ref) gives them, when it is missing and the model gives the
output, as `single_flags` from [`flags_of_single_outputs`](@ref) says, and calls itself for
the values after the first, which are given the first too when it was sampled. The compiler
doesn't follow a model which calls itself, so a session with that many outputs looks up what
to call on every timestep while it runs. Used by `turing_impute_missing_values`.
"""
Turing.@model function turing_impute_values_in_turn(
    statuses::Tuple, data::NamedTuple{names}, distributions, single_flags, log_weights
) where {names}
    name = first(names)
    output = getproperty(distributions, name)

    #The first value, sampled under its name when it is missing, from its distribution with the weights, which the values after it are then given too, unless the model leaves the output out
    if !is_value_to_sample(first(statuses), first(data))
        value = first(data)
    elseif leaves_out(single_flags, name)
        value = value_left_out(first(data))
    else
        value ~ to_submodel(
            prefix(
                turing_impute_value(
                    first(statuses), distribution_to_impute_from(output, log_weights)
                ),
                VarName{name}(),
            ),
            false,
        )
        log_weights = add_known_value(
            log_weights, is_value_to_condition_on(value), value, output
        )
    end

    #The rest of the data
    rest ~ to_submodel(
        turing_impute_values_in_turn(
            Base.tail(statuses), Base.tail(data), distributions, single_flags, log_weights
        ),
        false,
    )
    return NamedTuple{names}((value, Tuple(rest)...))
end

Turing.@model function turing_impute_values_in_turn(
    statuses::Tuple{}, data::NamedTuple{()}, distributions, single_flags, log_weights
)
    return (;)
end

"""
    log_weights_given_data(statuses, data, distributions)

Return the weights of the models of a [`ModelSelection`](@ref) whose selected model a fit
sums out, and whose models give more than one output, given the values of one timestep that
are in the data, as the missing outputs of the timestep are imputed with them: a tuple with,
for each model, the logarithm of its weight plus the log densities under it of each value of
`data` that is a value to condition on, as [`is_value_to_condition_on`](@ref) says with its
status in `statuses`, of an output that the models gave on the timestep, a
[`JointlyMixedOutput`](@ref) in `distributions`. They are `nothing` when there is no such
value, as for the outputs of any other model, which are each imputed on their own. Used by
[`turing_impute_missing_values`](@ref).
"""
function log_weights_given_data(
    statuses::Tuple, data::NamedTuple{names}, distributions::NamedTuple
) where {names}
    return add_known_values(
        nothing, statuses, Tuple(data), Tuple(NamedTuple{names}(distributions))
    )
end

"""
    add_known_values(log_weights, statuses, values, outputs)

Return `log_weights` with each of `values`, a tuple with the values of the outputs of one
timestep, that is a value to condition on, as [`is_value_to_condition_on`](@ref) says with
its status in the tuple `statuses`, added as [`add_known_value`](@ref) adds one, with what
the model gave for its output in the tuple `outputs`. It goes through the values one at a
time. Used by [`log_weights_given_data`](@ref).
"""
function add_known_values(log_weights, statuses::Tuple{}, values::Tuple{}, outputs::Tuple{})
    return log_weights
end
function add_known_values(log_weights, statuses::Tuple, values::Tuple, outputs::Tuple)
    return add_known_values(
        add_known_value(
            log_weights,
            is_value_to_condition_on(first(statuses), first(values)),
            first(values),
            first(outputs),
        ),
        Base.tail(statuses),
        Base.tail(values),
        Base.tail(outputs),
    )
end

"""
    add_known_value(log_weights, is_known, value, output)

Return `log_weights`, the weights of the models of a [`ModelSelection`](@ref) given the
values of a timestep that are known, as [`log_weights_given_data`](@ref) describes them,
with `value` added to those values when `is_known` says that it is one: the log density of
`value` under the distribution that each model gave for its output, in `output`, a
[`JointlyMixedOutput`](@ref), is added to the model's, starting from the logarithms of the
weights of the mixture when no value was known, which `nothing` says. What any other model
gave for an output leaves them as they are. Used by [`add_known_values`](@ref), and by
[`turing_impute_missing_values`](@ref) and [`turing_impute_values_in_turn`](@ref) for a
value that was sampled, so that the values after it are imputed given it too.
"""
add_known_value(log_weights, is_known::Bool, value, output) = log_weights
function add_known_value(::Nothing, is_known::Bool, value, output::JointlyMixedOutput)
    is_known || return nothing
    return add_log_densities(output.log_weights, output.distributions_of_models, value)
end
function add_known_value(
    log_weights::Tuple, is_known::Bool, value, output::JointlyMixedOutput
)
    is_known || return log_weights
    return add_log_densities(log_weights, output.distributions_of_models, value)
end

"""
    distribution_to_impute_from(output, log_weights)

Return the distribution that a missing value of an output of a model on a timestep is
imputed or simulated from, from `output`, what the model gave for it. For an output of a
[`ModelSelection`](@ref) whose selected model a fit sums out, and whose models give more
than one output, it is the distribution of the output given the values of the timestep that
are known: the [`MixtureOfOutputs`](@ref) of the distributions that the models gave for it,
with the weights of the models given those values, from `log_weights`, as
[`log_weights_given_values`](@ref) gives them, or with the weights of the mixture when no
value is known, which `nothing` says. It is what [`conditional_distribution`](@ref) gives
for the output of the [`JointMixtureOfOutputs`](@ref) of the timestep, with the outputs
whose values aren't known marginalized. Otherwise it is `output` as it is. Used by
[`turing_impute_missing_values`](@ref) and [`turing_impute_values_in_turn`](@ref), which
give it to [`turing_impute_value`](@ref).
"""
distribution_to_impute_from(output, log_weights) = output
function distribution_to_impute_from(output::JointlyMixedOutput, ::Nothing)
    return MixtureOfOutputs(output.log_weights, output.distributions_of_models)
end
function distribution_to_impute_from(output::JointlyMixedOutput, log_weights::Tuple)
    return MixtureOfOutputs(
        log_weights_given_values(output.log_weights, log_weights),
        output.distributions_of_models,
    )
end

"""
    turing_impute_value(status, distribution)

Turing.jl model for one value that is missing in the data, whose [`RowValueStatus`](@ref) is
`status`, with `distribution`, what the model gave for it, as
[`distribution_to_impute_from`](@ref) gives it. The value is a latent variable with the
distribution, named `imputed`, or `simulated` when [`is_value_to_simulate`](@ref) says so,
the value of a [`Deterministic`](@ref), with nothing to sample, or the marker itself when
the model gives [`NoValue`](@ref) on that timestep. Used by
[`turing_impute_missing_values`](@ref) and [`turing_impute_values_in_turn`](@ref), and by
the models of a [`DistributionFamily`](@ref) whose data has missing values.
"""
Turing.@model function turing_impute_value(status, distribution)
    #A value to simulate has another name than an imputed value, so that a chain of a fit, which has the imputed values under their names, never gives it a value
    if is_value_to_simulate(status)
        simulated ~ distribution
        return simulated
    end

    #An imputed value is a latent, with the distribution the model gives for it
    imputed ~ distribution
    return imputed
end

#A missing value that the model gives without randomness is that value, with nothing to sample
Turing.@model function turing_impute_value(status, deterministic::Deterministic)
    return deterministic.value
end

#A missing value where the model takes no action or gives no observation on this timestep stays as the model gives it
Turing.@model function turing_impute_value(status, no_value::AbstractNoValue)
    return no_value
end
