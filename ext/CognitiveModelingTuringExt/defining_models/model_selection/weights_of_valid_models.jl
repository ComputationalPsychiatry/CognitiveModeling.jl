### THE WEIGHTS OF THE MODELS WHOSE PARAMETERS ARE VALID ###
"""
    LogProbabilityOfValidModels(log_probability)

What a [`ModelSelection`](@ref) whose selected model a fit sums out gives for
`parameters_valid` on a timestep: `log_probability` is the logarithm of the probability that
the outputs of the timestep come from one of its models which can give them, the sum of the
weights of the models whose parameters are valid, as [`weights_of_valid_models`](@ref) gives
it. The parameters of the selection are valid when that probability is above zero. A fitted
session adds the logarithm to the log density of the parameters, in
[`turing_run_timestep_one_model`](@ref), and a selection whose model it is takes it into the
weight of that model instead, so that it counts when that model gives the outputs. It is
combined with what the other model of a session gives by
[`CognitiveModeling.combine_parameters_valid`](@ref).
"""
struct LogProbabilityOfValidModels{Tlog_probability<:Real}
    log_probability::Tlog_probability
end

#The parameters are valid when the probability is above zero
function CognitiveModeling.parameters_are_valid(
    parameters_valid::LogProbabilityOfValidModels
)
    return !is_minus_infinity(parameters_valid.log_probability)
end

#Combined with what the other model of a session gives: valid by default leaves it as it is, a flag that is false makes the probability zero, and two probabilities multiply
function CognitiveModeling.combine_parameters_valid(
    parameters_valid::LogProbabilityOfValidModels, ::ValidByDefault
)
    return parameters_valid
end
function CognitiveModeling.combine_parameters_valid(
    ::ValidByDefault, parameters_valid::LogProbabilityOfValidModels
)
    return parameters_valid
end
function CognitiveModeling.combine_parameters_valid(
    parameters_valid::LogProbabilityOfValidModels,
    other_parameters_valid::LogProbabilityOfValidModels,
)
    return LogProbabilityOfValidModels(
        parameters_valid.log_probability + other_parameters_valid.log_probability
    )
end
function CognitiveModeling.combine_parameters_valid(
    parameters_valid::LogProbabilityOfValidModels, other_parameters_valid
)
    return LogProbabilityOfValidModels(
        log_weight_if_valid(parameters_valid.log_probability, other_parameters_valid)
    )
end
function CognitiveModeling.combine_parameters_valid(
    other_parameters_valid, parameters_valid::LogProbabilityOfValidModels
)
    return combine_parameters_valid(parameters_valid, other_parameters_valid)
end

"""
    log_probability_of_valid_models(parameters_valid)

Return the logarithm of the probability in `parameters_valid`, what a model gave for it on a
timestep of a fitted session, when it is a [`LogProbabilityOfValidModels`](@ref), and
`nothing` otherwise. Used by [`turing_run_timestep_one_model`](@ref), which adds it to the
log density.
"""
log_probability_of_valid_models(parameters_valid) = nothing
function log_probability_of_valid_models(parameters_valid::LogProbabilityOfValidModels)
    return parameters_valid.log_probability
end

"""
    weights_of_valid_models(log_weights, parameters_valid)

Return the weights with which a [`ModelSelection`](@ref) whose selected model a fit sums out
mixes the outputs of a timestep, from `log_weights`, a tuple with the logarithm of the
weight of each model before the timestep, and `parameters_valid`, a tuple with whether each
model can give the outputs, from what it gave for `parameters_valid` in its
[`ModelOutput`](@ref) and whether it was ruled out before the timestep, as
[`valid_unless_ruled_out`](@ref) combines them. A model whose parameters are
invalid can't give the outputs, so its weight is zero, and the weight of a model which is
itself such a selection is times the probability in its
[`LogProbabilityOfValidModels`](@ref). It returns a `NamedTuple` with `log_weights`, the
logarithms of the weights, made to sum to 1, and `parameters_valid`, the
`LogProbabilityOfValidModels` of the selection, with the logarithm of the sum of the weights
before they are made to sum to 1. When that sum is zero, the weights are as they were. When
every model gives [`ValidByDefault`](@ref), the weights are as they are and
`parameters_valid` is `ValidByDefault()`. Used by the methods of
[`turing_timestep_model`](@ref) of a selection whose selected model a fit sums out.
"""
function weights_of_valid_models(
    log_weights::Tuple, parameters_valid::Tuple{Vararg{ValidByDefault}}
)
    return (; log_weights, parameters_valid=ValidByDefault())
end
function weights_of_valid_models(log_weights::Tuple, parameters_valid::Tuple)

    #The weight of a model whose parameters are invalid is zero, and that of a selection is times the probability that one of its models which can give the outputs gives them
    log_weights_of_valid = map(log_weight_if_valid, log_weights, parameters_valid)

    #The weights are made to sum to 1, unless they are all zero, when they are left as they were
    log_total = logsumexp(log_weights_of_valid)
    any_valid = !is_minus_infinity(log_total)
    made_to_sum_to_one = map(
        (log_weight, log_weight_of_valid) -> ifelse(
            any_valid,
            log_weight_of_valid - log_total,
            oftype(log_weight_of_valid - log_total, log_weight),
        ),
        log_weights,
        log_weights_of_valid,
    )
    return (;
        log_weights=made_to_sum_to_one,
        parameters_valid=LogProbabilityOfValidModels(log_total),
    )
end

"""
    log_weight_if_valid(log_weight, parameters_valid)

Return `log_weight`, the logarithm of the weight of a model of a [`ModelSelection`](@ref)
whose selected model a fit sums out, given `parameters_valid`, what the model gave for it on
a timestep: as it is when the model's parameters are valid, `-Inf` when they aren't, and
with the logarithm of the probability in a [`LogProbabilityOfValidModels`](@ref) added, as
[`add_log_density`](@ref) adds it, for a model which is itself such a selection. Used by
[`weights_of_valid_models`](@ref).
"""
function log_weight_if_valid(log_weight, parameters_valid::LogProbabilityOfValidModels)
    return add_log_density(log_weight, parameters_valid.log_probability)
end
function log_weight_if_valid(log_weight, parameters_valid)
    return ifelse(
        parameters_are_valid(parameters_valid), log_weight, oftype(log_weight, -Inf)
    )
end
