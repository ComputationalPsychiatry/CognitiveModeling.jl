### SELECTIONS OF MODELS ###

## The state where a session starts ##

#A selection per session which a fit sums out starts from the logarithm of the probability of each model before the data, and selects no model. The state of each model comes from the Turing.jl version of its initialize_state, so that a model which samples its start has its variables, named under the model's name, as in initial_state.learner.initial_offset
Turing.@model function CognitiveModeling.turing_initialize_state(
    model::SelectionWith{SelectedPerSession,MarginalizedFitting}, context
)
    state ~ to_submodel(
        turing_initial_state_of_each_model(
            Val(keys(model.models)), values(model.models), context
        ),
        false,
    )
    return merge(
        (;
            selected_model=NoValue(),
            log_model_selection_posterior=log_probabilities_of_models(
                model, context.parameters.selection_probabilities
            ),
            invalid_models=no_model_invalid(model),
        ),
        state,
    )
end

#A selection per session which a fit samples has its selected model as a variable of the session, as in initial_state.selected_model, so that each session's can be given a sampler of its own
Turing.@model function CognitiveModeling.turing_initialize_state(
    model::SelectionWith{SelectedPerSession,SampledFitting}, context
)
    probabilities = check_probability_for_each_model(
        context.parameters.selection_probabilities, Val(n_models(model))
    )
    selected_model ~ Categorical(probabilities)
    state ~ to_submodel(
        turing_initial_state_of_each_model(
            Val(keys(model.models)), values(model.models), context
        ),
        false,
    )
    return merge(
        (;
            selected_model,
            log_model_selection_posterior=NoValue(),
            invalid_models=no_model_invalid(model),
        ),
        state,
    )
end

"""
    selected_model_before_first_timestep(model)

Return the state `selected_model` of `model`, a [`ModelSelection`](@ref) per timestep,
before its first timestep in a fit: [`NoInitialValue`](@ref) when the fit samples the model
of each timestep, whose number the state has after it, and [`NoValue`](@ref) when the fit
sums it out, as the state has it on every timestep after. Used by the method of
[`turing_initialize_state`](@ref) of a selection per timestep.
"""
function selected_model_before_first_timestep(
    model::SelectionWith{SelectedPerTimestep,SampledFitting}
)
    return NoInitialValue()
end
function selected_model_before_first_timestep(
    model::SelectionWith{SelectedPerTimestep,MarginalizedFitting}
)
    return NoValue()
end

#A selection per timestep selects no model before the first timestep
Turing.@model function CognitiveModeling.turing_initialize_state(
    model::SelectionWith{SelectedPerTimestep}, context
)
    state ~ to_submodel(
        turing_initial_state_of_each_model(
            Val(keys(model.models)), values(model.models), context
        ),
        false,
    )
    return merge(
        (;
            selected_model=selected_model_before_first_timestep(model),
            log_model_selection_posterior=NoValue(),
            invalid_models=no_model_invalid(model),
        ),
        state,
    )
end

"""
    log_probabilities_of_models(model, probabilities)

Return the logarithm of each of `probabilities`, the parameter `selection_probabilities` of
`model`, a [`ModelSelection`](@ref), under the names of its models, after checking that
there is one for each model with [`check_probability_for_each_model`](@ref). A probability
of 0 gives `-Inf`. Used for the state `log_model_selection_posterior` of a selection whose
selected model a fit sums out, before the data of a session, and for the weights of its
models on each timestep of a selection per timestep.
"""
function log_probabilities_of_models(model::ModelSelection, probabilities)
    check_probability_for_each_model(probabilities, Val(n_models(model)))
    return NamedTuple{keys(model.models)}(
        ntuple(index -> log(probabilities[index]), Val(n_models(model)))
    )
end

"""
    turing_initial_state_of_each_model(::Val{names}, models, context)

Turing.jl model which gives the states that the models of a [`ModelSelection`](@ref) start
from, from `models`, a tuple of its models, named in `names`: the state of each from
[`turing_initial_state_in_selection`](@ref) with the model's own context, which
[`InitializationContext`](@ref) makes from `context`, the context of the selection, and the
model's name, run under the model's name, and kept under that name, as
[`named_state`](@ref) keeps it. Each model has a statement of its own, in a method for each
number of models up to [`MOST_MODELS_WRITTEN_OUT`](@ref), and with more models the first is
taken off until that many are left. Used by the methods of `turing_initialize_state` of a
selection.
"""
Turing.@model function turing_initial_state_of_each_model(
    ::Val{names}, models::Tuple, context
) where {names}
    name = first(names)
    state ~ to_submodel(
        prefix(
            turing_initial_state_in_selection(
                first(models), InitializationContext(context, name)
            ),
            VarName{name}(),
        ),
        false,
    )
    other_states ~ to_submodel(
        turing_initial_state_of_each_model(
            Val(Base.tail(names)), Base.tail(models), context
        ),
        false,
    )
    return merge(named_state(Val(name), state), other_states)
end

Turing.@model function turing_initial_state_of_each_model(
    ::Val{()}, models::Tuple{}, context
)
    return (;)
end

## A timestep ##

"""
    turing_timestep_of_each_model(::Val{names}, models, model, context, ruled_out)

Turing.jl model which runs a timestep of each of `models`, a tuple of the models of `model`,
a [`ModelSelection`](@ref), named in `names`, on the context that [`context_of_model`](@ref)
makes of `context`, run under the model's name, so that a model which samples within its
timesteps has its variables, named like `timesteps[3].learner.noise`: with
[`turing_invalid_timestep`](@ref) for a model that `ruled_out`, a tuple with whether the
selection has ruled out each model before the timestep, says is ruled out, from the second
timestep on, as [`runs_invalid_timestep`](@ref) says, and with
[`turing_timestep_model`](@ref) otherwise. Each model has a statement of its own, in a
method for each number of models up to [`MOST_MODELS_WRITTEN_OUT`](@ref), and with more
models the first is taken off until that many are left. It returns what
[`timestep_of_each_model`](@ref) returns for a simulation: what each model gave for the
outputs, under the names of the selection, and which of them each leaves out, in tuples, the
state of each model under its name, and whether the parameters of each are valid, in a tuple.
Used by the methods of `turing_timestep_model` of a selection.
"""
Turing.@model function turing_timestep_of_each_model(
    ::Val{names}, models::Tuple, model, context, ruled_out::Tuple
) where {names}
    name = first(names)
    submodel = first(models)
    context_of_submodel = context_of_model(model, Val(name), context)

    #Run the model on its own context, under its name, with turing_invalid_timestep when the selection has ruled it out, and check that it returned a ModelOutput
    if runs_invalid_timestep(context_of_submodel, first(ruled_out))
        output ~ to_submodel(
            prefix(turing_invalid_timestep(submodel, context_of_submodel), VarName{name}()),
            false,
        )
    else
        output ~ to_submodel(
            prefix(turing_timestep_model(submodel, context_of_submodel), VarName{name}()),
            false,
        )
    end
    output = check_model_output(output, submodel)

    #Run the other models, and put what this one gave before theirs
    others ~ to_submodel(
        turing_timestep_of_each_model(
            Val(Base.tail(names)), Base.tail(models), model, context, Base.tail(ruled_out)
        ),
        false,
    )
    return (;
        outputs=(
            outputs_in_combined_names(model, Val(name), output.output_distribution),
            others.outputs...,
        ),
        no_outputs=(
            no_output_in_combined_names(
                model, Val(name), output.no_output, output.output_distribution
            ),
            others.no_outputs...,
        ),
        new_state=merge(named_state(Val(name), output.new_state), others.new_state),
        parameters_valid=(output.parameters_valid, others.parameters_valid...),
    )
end

Turing.@model function turing_timestep_of_each_model(
    ::Val{()}, models::Tuple{}, model, context, ruled_out::Tuple{}
)
    return (; outputs=(), no_outputs=(), new_state=(;), parameters_valid=())
end

"""
    MOST_MODELS_WRITTEN_OUT

The largest number of models of a [`ModelSelection`](@ref) for which
[`turing_initial_state_of_each_model`](@ref) and [`turing_timestep_of_each_model`](@ref)
have a method with a statement for each model.
"""
const MOST_MODELS_WRITTEN_OUT = 8

#A Turing.jl model which calls itself, as the two above do for the models after the first, hides the types of what it returns from the compiler, and a session then looks up what to call on every timestep while it runs. So the two have a method for each number of models up to MOST_MODELS_WRITTEN_OUT, made here, in which each model has a statement of its own
for n_models_written_out in 2:MOST_MODELS_WRITTEN_OUT
    indices = 1:n_models_written_out
    states = [Symbol(:state_, index) for index in indices]
    outputs = [Symbol(:output_, index) for index in indices]
    checked_outputs = [Symbol(:checked_output_, index) for index in indices]
    contexts = [Symbol(:context_, index) for index in indices]

    @eval Turing.@model function turing_initial_state_of_each_model(
        ::Val{names}, models::NTuple{$n_models_written_out,Any}, context
    ) where {names}

        #The state of each model, from the Turing.jl version of its initialize_state, run under its name
        $(
            [
                :(
                    $(states[index]) ~ to_submodel(
                        prefix(
                            turing_initial_state_in_selection(
                                models[$index],
                                InitializationContext(context, names[$index]),
                            ),
                            VarName{names[$index]}(),
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )

        #The state of each model that has one, under the model's name
        return merge(
            $(
                [
                    :(named_state(Val(names[$index]), $(states[index]))) for
                    index in indices
                ]...
            ),
        )
    end

    @eval Turing.@model function turing_timestep_of_each_model(
        ::Val{names},
        models::NTuple{$n_models_written_out,Any},
        model,
        context,
        ruled_out::NTuple{$n_models_written_out,Any},
    ) where {names}

        #The context of each model
        $(
            [
                :(
                    $(contexts[index]) = context_of_model(
                        model, Val(names[$index]), context
                    )
                ) for index in indices
            ]...
        )

        #Run each model on its own context, under its name, with turing_invalid_timestep when the selection has ruled it out
        $(
            [
                :(
                    if runs_invalid_timestep($(contexts[index]), ruled_out[$index])
                        $(outputs[index]) ~ to_submodel(
                            prefix(
                                turing_invalid_timestep(models[$index], $(contexts[index])),
                                VarName{names[$index]}(),
                            ),
                            false,
                        )
                    else
                        $(outputs[index]) ~ to_submodel(
                            prefix(
                                turing_timestep_model(models[$index], $(contexts[index])),
                                VarName{names[$index]}(),
                            ),
                            false,
                        )
                    end
                ) for index in indices
            ]...
        )

        #Check that each returned a ModelOutput
        $(
            [
                :(
                    $(checked_outputs[index]) = check_model_output(
                        $(outputs[index]), models[$index]
                    )
                ) for index in indices
            ]...
        )

        #What each model gave for the outputs, under the names of the combined model, which of them it leaves out, the state of each under its name, and whether the parameters of each are valid
        return (;
            outputs=(
                $(
                    [
                        :(outputs_in_combined_names(
                            model,
                            Val(names[$index]),
                            $(checked_outputs[index]).output_distribution,
                        )) for index in indices
                    ]...
                ),
            ),
            no_outputs=(
                $(
                    [
                        :(no_output_in_combined_names(
                            model,
                            Val(names[$index]),
                            $(checked_outputs[index]).no_output,
                            $(checked_outputs[index]).output_distribution,
                        )) for index in indices
                    ]...
                ),
            ),
            new_state=merge(
                $(
                    [
                        :(named_state(
                            Val(names[$index]), $(checked_outputs[index]).new_state
                        )) for index in indices
                    ]...
                ),
            ),
            parameters_valid=(
                $([:($(checked_outputs[index]).parameters_valid) for index in indices]...),
            ),
        )
    end
end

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

#A selection that another selection has ruled out runs its own Turing.jl timestep, as invalid_timestep runs its timestep in a simulation, since the default would call the timestep of a simulation for a selection whose models don't sample within their timesteps
Turing.@model function CognitiveModeling.turing_invalid_timestep(
    model::ModelSelection, context::ModelContext
)
    output ~ to_submodel(CognitiveModeling.turing_timestep_model(model, context), false)
    return output
end

#A timestep of a selection per session which a fit sums out: every model runs, and the outputs are mixed from the distributions that the models give for them, weighted by the posterior probability of each model given the outputs of the session before, which the state keeps. A model whose parameters are invalid, or which is ruled out because its parameters were invalid before or its stopping criterion was met, can't give the outputs, so its weight is zero from this timestep on, and it keeps the state it had before. The probability that a model which can give the outputs does is what the selection gives for parameters_valid. The state is updated by this timestep's outputs once they are known, by state_after_outputs
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::SelectionWith{SelectedPerSession,MarginalizedFitting}, context::ModelContext
)
    criteria = stopping_criteria_of_models(
        Val(keys(model.models)),
        values(model.models),
        context.previous_state,
        context.parameters,
    )
    ruled_out = models_ruled_out_before_timestep(
        context.previous_state.invalid_models, criteria
    )
    each_model ~ to_submodel(
        turing_timestep_of_each_model(
            Val(keys(model.models)), values(model.models), model, context, values(ruled_out)
        ),
        false,
    )
    invalid_models = models_invalid_after_timestep(
        model, ruled_out, each_model.parameters_valid, each_model.new_state
    )
    weights = weights_of_valid_models(
        Tuple(context.previous_state.log_model_selection_posterior),
        map(
            valid_unless_ruled_out, each_model.parameters_valid, values(ruled_out), criteria
        ),
    )

    #An output is left out when the models that can give the outputs leave it out, which they must agree on
    no_output = agreed_no_output(
        weights.log_weights, each_model.no_outputs, Val(attribute_names(model).outputs)
    )
    return ModelOutput(
        mix_each_output(weights.log_weights, each_model.outputs, no_output),
        merge(
            (;
                selected_model=NoValue(),
                log_model_selection_posterior=NamedTuple{keys(model.models)}(
                    weights.log_weights
                ),
                invalid_models,
            ),
            states_kept_for_models(
                model,
                Val(keys(each_model.new_state)),
                invalid_models,
                context.previous_state,
                each_model.new_state,
            ),
        );
        parameters_valid=weights.parameters_valid,
        no_output,
    )
end

#A timestep of a selection per session which a fit samples: every model runs, so that the variables of each are there whichever is selected, and each output has what the selected model gives for it. A model that is ruled out keeps the state it had before. The selected model is never ruled out on a timestep that runs, since the session ends when its parameters turn invalid or its stopping criterion is met
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::SelectionWith{SelectedPerSession,SampledFitting}, context::ModelContext
)
    criteria = stopping_criteria_of_models(
        Val(keys(model.models)),
        values(model.models),
        context.previous_state,
        context.parameters,
    )
    ruled_out = models_ruled_out_before_timestep(
        context.previous_state.invalid_models, criteria
    )
    each_model ~ to_submodel(
        turing_timestep_of_each_model(
            Val(keys(model.models)), values(model.models), model, context, values(ruled_out)
        ),
        false,
    )
    invalid_models = models_invalid_after_timestep(
        model, ruled_out, each_model.parameters_valid, each_model.new_state
    )
    index = model_index(context.previous_state.selected_model, Val(n_models(model)))
    return ModelOutput(
        combine_each_output(
            given_by_models -> selected_output(index, given_by_models), each_model.outputs
        ),
        merge(
            (;
                selected_model=index,
                log_model_selection_posterior=NoValue(),
                invalid_models,
            ),
            states_kept_for_models(
                model,
                Val(keys(each_model.new_state)),
                invalid_models,
                context.previous_state,
                each_model.new_state,
            ),
        );
        parameters_valid=parameters_valid_of_selected_model(
            each_model.parameters_valid, index
        ),
        no_output=no_output_of_selected_model(
            each_model.no_outputs, index, Val(attribute_names(model).outputs)
        ),
    )
end

#A timestep of a selection per timestep which a fit sums out: every model runs, and the outputs are mixed from the distributions that the models give for them, weighted by the selection probabilities. A model whose parameters are invalid, or which is ruled out because its parameters were invalid before or its stopping criterion was met, can't give the outputs, so its weight is zero from this timestep to the end of the session, and it keeps the state it had before. The probability that a model which can give the outputs is selected is what the selection gives for parameters_valid. The state has the posterior probability of each model of the timestep once its outputs are known, from state_after_outputs
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::SelectionWith{SelectedPerTimestep,MarginalizedFitting}, context::ModelContext
)
    criteria = stopping_criteria_of_models(
        Val(keys(model.models)),
        values(model.models),
        context.previous_state,
        context.parameters,
    )
    ruled_out = models_ruled_out_before_timestep(
        context.previous_state.invalid_models, criteria
    )
    each_model ~ to_submodel(
        turing_timestep_of_each_model(
            Val(keys(model.models)), values(model.models), model, context, values(ruled_out)
        ),
        false,
    )
    invalid_models = models_invalid_after_timestep(
        model, ruled_out, each_model.parameters_valid, each_model.new_state
    )
    weights = weights_of_valid_models(
        Tuple(
            log_probabilities_of_models(model, context.parameters.selection_probabilities)
        ),
        map(
            valid_unless_ruled_out, each_model.parameters_valid, values(ruled_out), criteria
        ),
    )

    #An output is left out when the models that can give the outputs leave it out, which they must agree on
    no_output = agreed_no_output(
        weights.log_weights, each_model.no_outputs, Val(attribute_names(model).outputs)
    )
    return ModelOutput(
        mix_each_output(weights.log_weights, each_model.outputs, no_output),
        merge(
            (;
                selected_model=NoValue(),
                log_model_selection_posterior=NamedTuple{keys(model.models)}(
                    weights.log_weights
                ),
                invalid_models,
            ),
            states_kept_for_models(
                model,
                Val(keys(each_model.new_state)),
                invalid_models,
                context.previous_state,
                each_model.new_state,
            ),
        );
        parameters_valid=weights.parameters_valid,
        no_output,
    )
end

#A timestep of a selection per timestep which a fit samples: the model of the timestep is a variable of the timestep, as in timesteps[3].selected_model, every model runs, and each output has what the selected model gives for it. Only the selected model gives the outputs, so only its parameters must be valid on this timestep, and it mustn't be ruled out before it. A model that is ruled out keeps the state it had before
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::SelectionWith{SelectedPerTimestep,SampledFitting}, context::ModelContext
)
    probabilities = check_probability_for_each_model(
        context.parameters.selection_probabilities, Val(n_models(model))
    )
    selected_model ~ Categorical(probabilities)
    criteria = stopping_criteria_of_models(
        Val(keys(model.models)),
        values(model.models),
        context.previous_state,
        context.parameters,
    )
    ruled_out = models_ruled_out_before_timestep(
        context.previous_state.invalid_models, criteria
    )
    each_model ~ to_submodel(
        turing_timestep_of_each_model(
            Val(keys(model.models)), values(model.models), model, context, values(ruled_out)
        ),
        false,
    )
    invalid_models = models_invalid_after_timestep(
        model, ruled_out, each_model.parameters_valid, each_model.new_state
    )
    return ModelOutput(
        selected_outputs(selected_model, each_model.outputs),
        merge(
            (; selected_model, log_model_selection_posterior=NoValue(), invalid_models),
            states_kept_for_models(
                model,
                Val(keys(each_model.new_state)),
                invalid_models,
                context.previous_state,
                each_model.new_state,
            ),
        );
        parameters_valid=parameters_valid_of_selected_model(
            map(
                valid_unless_ruled_out,
                each_model.parameters_valid,
                values(ruled_out),
                criteria,
            ),
            selected_model,
        ),
        no_output=no_output_of_selected_model(
            each_model.no_outputs, selected_model, Val(attribute_names(model).outputs)
        ),
    )
end

"""
    combine_each_output(combine, outputs_of_models)

Return what a [`ModelSelection`](@ref) gives for each of its outputs on a timestep, in a
`NamedTuple`: `combine` of what each of its models gave for the output, in a tuple in the
order of the models. `outputs_of_models` is a tuple with the outputs of each model, each a
`NamedTuple` with the names and the order of the outputs of the selection. It goes through
the outputs one at a time, with [`combine_first_of_each`](@ref), so that the compiler knows
the type of what each model gave for each output, also when the outputs are of different
types. Used by [`mix_outputs_unless_left_out`](@ref) and by the methods of
[`turing_timestep_model`](@ref) of a selection which a fit samples.
"""
function combine_each_output(
    combine::F, outputs_of_models::Tuple{NamedTuple{names},Vararg{NamedTuple{names}}}
) where {F,names}
    return NamedTuple{names}(combine_first_of_each(combine, map(Tuple, outputs_of_models)))
end

"""
    combine_first_of_each(combine, outputs_of_models)

Return a tuple with `combine` of what each model gave for each output: of the first element
of every tuple in `outputs_of_models`, a tuple with the outputs of each model in a tuple,
followed by the same of the elements after the first, until none are left. Used by
[`combine_each_output`](@ref).
"""
function combine_first_of_each(
    combine::F, outputs_of_models::Tuple{Tuple{},Vararg{Tuple{}}}
) where {F}
    return ()
end
function combine_first_of_each(combine::F, outputs_of_models::Tuple) where {F}
    return (
        combine(map(first, outputs_of_models)),
        combine_first_of_each(combine, map(Base.tail, outputs_of_models))...,
    )
end

"""
    mix_each_output(log_weights, outputs_of_models, no_output)

Return what a [`ModelSelection`](@ref) whose selected model a fit sums out gives for each of
its outputs on a timestep, in a `NamedTuple`, from `outputs_of_models`, a tuple with the
outputs of each model, as [`combine_each_output`](@ref) takes them, `log_weights`, a tuple
with the logarithm of the weight of each model, and `no_output`, which outputs the models
leave out, from [`agreed_no_output`](@ref). The output of a selection with one output is its
[`mixture_output`](@ref), a distribution which is scored as any other. The outputs of a
selection with more are each a [`jointly_mixed_output`](@ref), which are scored together, so
that every output of a timestep is from the same model. How many outputs there are is in the
type of `outputs_of_models`, so that the compiler knows which of the two it is. An output
that is left out is [`NoValue`](@ref) when what the models gave in its place can't be mixed,
as [`can_be_mixed`](@ref) says, and otherwise mixed like any other, so that its type is the
same on every timestep. Used by the methods of [`turing_timestep_model`](@ref) of a
selection which a fit sums out.
"""
function mix_each_output(
    log_weights::Tuple,
    outputs_of_models::Tuple{NamedTuple{<:Any,<:Tuple{Any}},Vararg{NamedTuple}},
    no_output,
)
    return mix_outputs_unless_left_out(
        mixture_output, log_weights, outputs_of_models, no_output
    )
end
function mix_each_output(log_weights::Tuple, outputs_of_models::Tuple, no_output)
    return mix_outputs_unless_left_out(
        jointly_mixed_output, log_weights, outputs_of_models, no_output
    )
end

"""
    agreed_no_output(log_weights, no_outputs, names)

Return what a [`ModelSelection`](@ref) whose selected model a fit sums out gives for
`no_output` in its [`ModelOutput`](@ref) on a timestep, from `no_outputs`, a tuple with what
each of its models gave for it, `log_weights`, a tuple with the logarithm of the weight of
each model on the timestep, and `names`, the names of its outputs in a `Val`: what the
models agree on for each output, as [`agreed_flag`](@ref) gives it, in the form that
[`combine_no_output`](@ref) gives. Used by the methods of [`turing_timestep_model`](@ref) of
a selection which a fit sums out.
"""
function agreed_no_output(log_weights::Tuple, no_outputs::Tuple, names::Val)
    return combine_no_output(flags -> agreed_flag(log_weights, flags), names, no_outputs)
end

"""
    agreed_flag(log_weights, flags)

Return whether the models of a [`ModelSelection`](@ref) whose selected model a fit sums out
leave an output out on a timestep, from `flags`, a tuple with whether each of them does, and
`log_weights`, a tuple with the logarithm of the weight of each. Every model with a weight
must agree, or an informative error is thrown. A model without weight, such as one that is
ruled out, can't give the outputs, so its flag doesn't count, unless no model has a weight,
when it is the flag of the first. Used by [`agreed_no_output`](@ref).
"""
function agreed_flag(log_weights::Tuple, flags::Tuple)

    #Whether any model with a weight leaves the output out, and whether any gives it
    left_out = any(
        map((log_weight, flag) -> flag & !is_minus_infinity(log_weight), log_weights, flags)
    )
    given = any(
        map(
            (log_weight, flag) -> !flag & !is_minus_infinity(log_weight), log_weights, flags
        ),
    )
    left_out && given && throw_models_do_not_agree_on_no_output()
    return left_out || (!given && first(flags))
end

"""
    throw_models_do_not_agree_on_no_output()

Throw the `ArgumentError` of [`agreed_flag`](@ref) for models of a [`ModelSelection`](@ref)
which don't agree on whether an output is left out on a timestep.
"""
@noinline function throw_models_do_not_agree_on_no_output()
    return throw(
        ArgumentError(
            "On a timestep, some models of a ModelSelection left an output out, with no_output in their ModelOutput, and others gave it, but a fit which sums the selected model out mixes the output from what every model gives for it, or leaves it out when all of them do.",
        ),
    )
end

"""
    mix_outputs_unless_left_out(mix, log_weights, outputs_of_models, no_output)

Return `mix` of `log_weights` and what the models gave for an output, for each output of
`outputs_of_models`, as [`mix_each_output`](@ref) describes, in a `NamedTuple`: `mix` is
[`mixture_output`](@ref) or [`jointly_mixed_output`](@ref). An output that is left out, as
`no_output` says, and can't be mixed from what the models gave in its place, as
[`can_be_mixed`](@ref) says, is [`NoValue`](@ref). Used by `mix_each_output`.
"""
function mix_outputs_unless_left_out(
    mix::F,
    log_weights::Tuple,
    outputs_of_models::Tuple{NamedTuple{names},Vararg{NamedTuple{names}}},
    no_output,
) where {F,names}

    #Whether each output is left out is put after what the models gave for it, so that the outputs are gone through one at a time with it
    is_left_out = NamedTuple{names}(map(name -> leaves_out(no_output, name), names))
    return combine_each_output((outputs_of_models..., is_left_out)) do given_for_output
        given_by_models = Base.front(given_for_output)
        if last(given_for_output) && !can_be_mixed(given_by_models)
            return NoValue()
        else
            return mix(log_weights, given_by_models)
        end
    end
end

"""
    can_be_mixed(given_by_models)

Return whether every element of `given_by_models`, a tuple with what each model of a
[`ModelSelection`](@ref) gave for an output on a timestep, is a distribution, or a
[`Deterministic`](@ref) with a [`PointMassValue`](@ref), as a mixture takes them. Decided by
their types. Used by [`mix_outputs_unless_left_out`](@ref).
"""
can_be_mixed(::Tuple{Vararg{Union{Distribution,Deterministic{<:PointMassValue}}}}) = true
can_be_mixed(::Tuple) = false

## What the models give together for an output ##

"""
    MixtureOfOutputs(log_weights, distributions_of_models)

The distribution of an output of a [`ModelSelection`](@ref) whose selected model a fit sums
out, on a timestep: the mixture of `distributions_of_models`, a tuple with the distribution
that each of its models gave for the output, with `log_weights`, a tuple with the logarithm
of the weight of each model. The weights sum to 1. Its log density at a value is the
logarithm of the weighted sum of the densities of the models' distributions, and a sample is
drawn from one of them, chosen with the weights. The distributions are kept in a tuple, so
that models which give distributions of different types are mixed without losing their
types. It is a distribution of the form of the models' distributions, such as one of
numbers, with their kind of values, as [`variate_form_of`](@ref) and
[`value_support_of`](@ref) read them. Used by [`mixture_output`](@ref).
"""
struct MixtureOfOutputs{
    Tform<:VariateForm,Tsupport<:ValueSupport,Tlog_weights<:Tuple,Tdistributions<:Tuple
} <: Distribution{Tform,Tsupport}
    log_weights::Tlog_weights
    distributions_of_models::Tdistributions

    #Takes the logarithms of the weights, which are kept as logarithms since a weight that rounds to zero would give a gradient that isn't a number, and the distributions of the models, whose form and kind of values the mixture has
    function MixtureOfOutputs(log_weights::Tuple, distributions_of_models::Tuple)
        return new{
            variate_form_of(distributions_of_models),
            value_support_of(distributions_of_models),
            typeof(log_weights),
            typeof(distributions_of_models),
        }(
            log_weights, distributions_of_models
        )
    end
end

"""
    SelectedOutput(index, distributions_of_models)

The distribution of an output of a [`ModelSelection`](@ref) whose selected model a fit
samples, on a timestep: the one at `index` in `distributions_of_models`, a tuple with the
distribution that each of its models gave for the output. Its log density at a value and its
samples are those of that distribution. The distribution of every model is kept, so that its
type doesn't depend on which model is selected. It is a distribution of the form of the
models' distributions, with their kind of values, as for a [`MixtureOfOutputs`](@ref). Used
by [`selected_output`](@ref).
"""
struct SelectedOutput{Tform<:VariateForm,Tsupport<:ValueSupport,Tdistributions<:Tuple} <:
       Distribution{Tform,Tsupport}
    index::Int
    distributions_of_models::Tdistributions

    #Takes the number of the selected model and the distributions of the models, whose form and kind of values it has
    function SelectedOutput(index::Integer, distributions_of_models::Tuple)
        return new{
            variate_form_of(distributions_of_models),
            value_support_of(distributions_of_models),
            typeof(distributions_of_models),
        }(
            index, distributions_of_models
        )
    end
end

"""
    JointlyMixedOutput(log_weights, distributions_of_models)

What a [`ModelSelection`](@ref) whose selected model a fit sums out, and whose models give
more than one output, gives for one of them on a timestep: `distributions_of_models`, a
tuple with the distribution that each of its models gave for the output, and `log_weights`,
a tuple with the logarithm of the weight of each model, which every output of the timestep
has. Every output of a timestep is from the same model, so the outputs of a timestep are
scored and sampled together, and not each under a mixture of its own: it isn't a
distribution, and its `logpdf` and `rand` throw an informative error. A session scores the
outputs of each timestep together at its end, in a [`ProductOfJointlyMixedOutputs`](@ref),
and imputes those that are missing in the data one after another, each given the others, in
[`turing_impute_missing_values`](@ref). The distributions are of one form, as those of a
[`MixtureOfOutputs`](@ref). Used by [`jointly_mixed_output`](@ref).
"""
struct JointlyMixedOutput{Tlog_weights<:Tuple,Tdistributions<:Tuple}
    log_weights::Tlog_weights
    distributions_of_models::Tdistributions

    #Takes the logarithms of the weights and the distributions of the models, after checking that the distributions are of one form
    function JointlyMixedOutput(log_weights::Tuple, distributions_of_models::Tuple)
        variate_form_of(distributions_of_models)
        return new{typeof(log_weights),typeof(distributions_of_models)}(
            log_weights, distributions_of_models
        )
    end
end

"""
    JointlyMixedOutputs

The type of a `NamedTuple` with what a [`ModelSelection`](@ref) whose selected model a fit
sums out, and whose models give more than one output, gives for some of them on a timestep:
the [`JointlyMixedOutput`](@ref) of each, or the marker of an output that no model gave. The
methods which keep, score and impute those outputs together are chosen by it. The outputs of
any other model have the type too on a timestep where it gives none of them, and those
methods then do what the methods for any outputs do.
"""
const JointlyMixedOutputs = NamedTuple{
    <:Any,<:Tuple{Vararg{Union{JointlyMixedOutput,AbstractNoValue}}}
}

"""
    variate_form_of(distributions)

Return the variate form of the distributions in the tuple `distributions`, such as
`Univariate` for distributions of numbers, which they must share, or an informative error is
thrown. It goes through the tuple one distribution at a time, so that the form is known when
the code is compiled. Used by [`MixtureOfOutputs`](@ref), [`SelectedOutput`](@ref) and
[`JointlyMixedOutput`](@ref).
"""
function variate_form_of(distributions::Tuple{Distribution})
    return Distributions.variate_form(typeof(first(distributions)))
end
function variate_form_of(distributions::Tuple)
    return same_variate_form(
        Distributions.variate_form(typeof(first(distributions))),
        variate_form_of(Base.tail(distributions)),
    )
end

"""
    same_variate_form(form, other_form)

Return the variate form that two distributions share, and throw an informative error when
`form` and `other_form` differ. Used by [`variate_form_of`](@ref).
"""
same_variate_form(::Type{Tform}, ::Type{Tform}) where {Tform<:VariateForm} = Tform
function same_variate_form(form::Type, other_form::Type)
    return throw(
        ArgumentError(
            "The models of a ModelSelection gave distributions of different forms for one output on a timestep, $form and $other_form, such as a number from one model and a vector from another, which can't be one output.",
        ),
    )
end

"""
    value_support_of(distributions)

Return the kind of values of the distributions in the tuple `distributions`: `Discrete` or
`Continuous` when all of them have that kind, `Continuous` when some are discrete and others
continuous, such as a point mass and a normal distribution, and `ValueSupport` otherwise. It
goes through the tuple one distribution at a time, so that the kind is known when the code
is compiled. Used by [`MixtureOfOutputs`](@ref) and [`SelectedOutput`](@ref).
"""
function value_support_of(distributions::Tuple{Distribution})
    return Distributions.value_support(typeof(first(distributions)))
end
function value_support_of(distributions::Tuple)
    return joined_value_support(
        Distributions.value_support(typeof(first(distributions))),
        value_support_of(Base.tail(distributions)),
    )
end

"""
    joined_value_support(support, other_support)

Return the kind of values of two distributions together, from the kind of each, as
[`value_support_of`](@ref) describes.
"""
function joined_value_support(
    ::Type{Tsupport}, ::Type{Tsupport}
) where {Tsupport<:ValueSupport}
    return Tsupport
end
joined_value_support(::Type{Discrete}, ::Type{Continuous}) = Continuous
joined_value_support(::Type{Continuous}, ::Type{Discrete}) = Continuous
joined_value_support(::Type{<:ValueSupport}, ::Type{<:ValueSupport}) = ValueSupport

"""
    mixture_output(log_weights, given_by_models)

Return what a [`ModelSelection`](@ref) whose selected model a fit sums out gives for an
output on a timestep, from `given_by_models`, a tuple with what each of its models gave for
it, and `log_weights`, a tuple with the logarithm of the weight of each model: the
[`MixtureOfOutputs`](@ref) of the distributions, with a [`Deterministic`](@ref) as a point
mass, or the marker itself when no model gives the output on the timestep. Anything else is
an informative error, from [`distribution_to_mix`](@ref). Used by
[`mix_each_output`](@ref).
"""
function mixture_output(log_weights::Tuple, given_by_models::Tuple{Vararg{AbstractNoValue}})
    return first(given_by_models)
end
function mixture_output(log_weights::Tuple, given_by_models::Tuple)
    return MixtureOfOutputs(log_weights, map(distribution_to_mix, given_by_models))
end

"""
    distribution_to_mix(given)

Return `given`, what one model of a [`ModelSelection`](@ref) whose selected model a fit sums
out gave for an output on a timestep, as a distribution to mix: a distribution as it is, and
the [`point_mass`](@ref) at the value of a [`Deterministic`](@ref). Anything else is an
informative error: a marker for no output, which is only mixed with other markers, a
[`JointlyMixedOutput`](@ref), which a model that is itself such a selection with more than
one output gives, a `Deterministic` whose value isn't a [`PointMassValue`](@ref), and what
isn't a distribution of Distributions.jl. Used by [`mixture_output`](@ref) and
[`jointly_mixed_output`](@ref).
"""
distribution_to_mix(given::Distribution) = given
distribution_to_mix(given::Deterministic{<:PointMassValue}) = point_mass(given.value)
function distribution_to_mix(given::JointlyMixedOutput)
    return throw(
        ArgumentError(
            "A model of a ModelSelection which a fit sums out is itself such a ModelSelection whose models give more than one output, whose outputs are scored together, and a mixture of such mixtures isn't fitted. Give the models of all of them in one ModelSelection.",
        ),
    )
end
function distribution_to_mix(given::AbstractNoValue)
    return throw(
        ArgumentError(
            "On a timestep, some models of a ModelSelection gave an output and others gave none for it, $(repr(given)), but a fit which sums the selected model out mixes the output from what every model gives for it, or leaves it out when none of them gives it.",
        ),
    )
end
function distribution_to_mix(given)
    return throw(
        ArgumentError(
            "A model of a ModelSelection gave $(repr(given)), of type $(typeof(given)), for an output, but a fit which sums the selected model out mixes distributions of Distributions.jl, and a Deterministic with a number, a Bool, an array of them, or a NamedTuple of those as a point mass.",
        ),
    )
end

"""
    jointly_mixed_output(log_weights, given_by_models)

Return what a [`ModelSelection`](@ref) whose selected model a fit sums out, and whose models
give more than one output, gives for one of them on a timestep, from `given_by_models`, a
tuple with what each of its models gave for it, and `log_weights`, a tuple with the
logarithm of the weight of each model: the [`JointlyMixedOutput`](@ref) of the
distributions, with a [`Deterministic`](@ref) as a point mass, or the marker itself when no
model gives the output on the timestep, as for [`mixture_output`](@ref). Used by
[`mix_each_output`](@ref).
"""
function jointly_mixed_output(
    log_weights::Tuple, given_by_models::Tuple{Vararg{AbstractNoValue}}
)
    return first(given_by_models)
end
function jointly_mixed_output(log_weights::Tuple, given_by_models::Tuple)
    return JointlyMixedOutput(log_weights, map(distribution_to_mix, given_by_models))
end

#A function of its own, since a function written inside the model which used selected_model, a variable that a ~ statement gives its value, would hide the type of the variable from the compiler in the whole model
"""
    selected_outputs(index, outputs_of_models)

Return what a [`ModelSelection`](@ref) whose selected model a fit samples gives for each of
its outputs on a timestep, in a `NamedTuple`: what [`selected_output`](@ref) gives for each,
from `outputs_of_models`, a tuple with the outputs of each model, and `index`, the number of
the selected model. Used by the method of [`turing_timestep_model`](@ref) of a selection per
timestep which a fit samples.
"""
function selected_outputs(index, outputs_of_models::Tuple)
    return combine_each_output(
        given_by_models -> selected_output(index, given_by_models), outputs_of_models
    )
end

"""
    selected_output(index, given_by_models)

Return what a [`ModelSelection`](@ref) whose selected model a fit samples gives for an
output on a timestep, from `given_by_models`, a tuple with what each of its models gave for
it, and `index`, the number of the selected model: a [`SelectedOutput`](@ref) when every
model gave a distribution of the same form, so that the type of the output doesn't depend on
which model is selected, and otherwise what the selected model gave, as it is, such as a
[`Deterministic`](@ref) or a marker for no output. Used by the methods of
[`turing_timestep_model`](@ref) of a selection which a fit samples.
"""
function selected_output(
    index::Integer, given_by_models::Tuple{Vararg{Distribution{Tform}}}
) where {Tform<:VariateForm}
    return SelectedOutput(index, given_by_models)
end
function selected_output(index::Integer, given_by_models::Tuple)
    return select_by_index(given_by_models, index)
end

## Scoring and sampling them ##

"""
    add_log_density(log_weight, log_density)

Return `log_weight`, the logarithm of the weight of a model of a [`ModelSelection`](@ref)
whose selected model a fit sums out, plus `log_density`, the log density of a value under
the model's distribution, or `log_weight` itself when it is `-Inf`, for a model without
weight, such as one whose parameters are invalid, whose density then adds nothing, also
when it isn't a number. The result has the number type of the sum. Used wherever the
weights of the models and the densities of values under them are added.
"""
function add_log_density(log_weight, log_density)
    sum_of_logs = log_weight + log_density
    return ifelse(
        is_minus_infinity(log_weight), oftype(sum_of_logs, log_weight), sum_of_logs
    )
end

"""
    is_minus_infinity(log_number)

Return whether `log_number`, the logarithm of a weight or of a density, is `-Inf`, from its
value alone, also for a number that carries derivatives, such as a dual number of
ForwardDiff.jl, whose `==` compares the derivatives too. Used by [`add_log_density`](@ref)
and wherever the weights of the models of a [`ModelSelection`](@ref) are checked for zero.
"""
is_minus_infinity(log_number) = isinf(log_number) & (log_number < 0)

"""
    log_density_of_mixture(mixture, value)

Return the log density of `value` under `mixture`, a [`MixtureOfOutputs`](@ref): the
logarithm of the sum of the densities of the models' distributions, each times its weight,
from the logarithms of the weights, as [`add_log_density`](@ref) adds them. Used by its
methods of `logpdf`.
"""
function log_density_of_mixture(mixture::MixtureOfOutputs, value)
    return logsumexp(
        map(
            (log_weight, distribution) ->
                add_log_density(log_weight, logpdf(distribution, value)),
            mixture.log_weights,
            mixture.distributions_of_models,
        ),
    )
end

#A number under a mixture of distributions of numbers, an array under one of distributions of arrays, and any other value, such as a NamedTuple of a choice and a response time, under the mixture of distributions which score it
function Distributions.logpdf(mixture::MixtureOfOutputs{Univariate}, value::Real)
    return log_density_of_mixture(mixture, value)
end
function Distributions.logpdf(
    mixture::MixtureOfOutputs{ArrayLikeVariate{N}}, value::AbstractArray{<:Real,N}
) where {N}
    return log_density_of_mixture(mixture, value)
end
function Distributions.logpdf(mixture::MixtureOfOutputs, value)
    return log_density_of_mixture(mixture, value)
end

#A sample from the distribution of one of the models, chosen with the weights
function Base.rand(rng::AbstractRNG, mixture::MixtureOfOutputs)
    return apply_to_selected(
        distribution -> rand(rng, distribution),
        mixture.distributions_of_models,
        draw_model_index_from_log_weights(rng, mixture.log_weights),
    )
end

"""
    apply_to_selected(apply, distributions_of_models, index)

Return `apply` of the element of the tuple `distributions_of_models` at `index`, going
through the tuple one element at a time, so that the compiler knows the types of what it can
return. Used to score and to sample the distribution of the selected model of a
[`SelectedOutput`](@ref), and to sample one of the distributions of a
[`MixtureOfOutputs`](@ref).
"""
function apply_to_selected(
    apply::F, distributions_of_models::Tuple{Any}, index::Integer
) where {F}
    return apply(first(distributions_of_models))
end
function apply_to_selected(
    apply::F, distributions_of_models::Tuple, index::Integer
) where {F}
    index == 1 && return apply(first(distributions_of_models))
    return apply_to_selected(apply, Base.tail(distributions_of_models), index - 1)
end

#The log density and the samples of the distribution of the selected model, with the same methods as for a mixture
function Distributions.logpdf(selected::SelectedOutput{Univariate}, value::Real)
    return apply_to_selected(
        distribution -> logpdf(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
function Distributions.logpdf(
    selected::SelectedOutput{ArrayLikeVariate{N}}, value::AbstractArray{<:Real,N}
) where {N}
    return apply_to_selected(
        distribution -> logpdf(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
function Distributions.logpdf(selected::SelectedOutput, value)
    return apply_to_selected(
        distribution -> logpdf(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
function Base.rand(rng::AbstractRNG, selected::SelectedOutput)
    return apply_to_selected(
        distribution -> rand(rng, distribution),
        selected.distributions_of_models,
        selected.index,
    )
end

#The size of a value is that of the values of the models' distributions, which are of one form
function Base.size(mixture::MixtureOfOutputs{<:ArrayLikeVariate})
    return size(first(mixture.distributions_of_models))
end
function Base.size(selected::SelectedOutput{<:ArrayLikeVariate})
    return size(first(selected.distributions_of_models))
end
function Base.length(mixture::MixtureOfOutputs{Multivariate})
    return length(first(mixture.distributions_of_models))
end
function Base.length(selected::SelectedOutput{Multivariate})
    return length(first(selected.distributions_of_models))
end

#The smallest and the largest value, which Turing.jl reads for a missing output that it samples as a latent variable: over the distribution of every model of a mixture, and of the distribution of the selected model
function Base.minimum(mixture::MixtureOfOutputs{Univariate})
    return minimum(map(minimum, mixture.distributions_of_models))
end
function Base.maximum(mixture::MixtureOfOutputs{Univariate})
    return maximum(map(maximum, mixture.distributions_of_models))
end
function Distributions.insupport(mixture::MixtureOfOutputs{Univariate}, value::Real)
    return any(
        distribution -> insupport(distribution, value), mixture.distributions_of_models
    )
end
function Base.minimum(selected::SelectedOutput{Univariate})
    return apply_to_selected(minimum, selected.distributions_of_models, selected.index)
end
function Base.maximum(selected::SelectedOutput{Univariate})
    return apply_to_selected(maximum, selected.distributions_of_models, selected.index)
end
function Distributions.insupport(selected::SelectedOutput{Univariate}, value::Real)
    return apply_to_selected(
        distribution -> insupport(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end

## The outputs of a timestep of a mixture together ##

#An output of a mixture with more than one output is neither scored nor sampled on its own, where it could be from another model than the other outputs of its timestep
function Distributions.logpdf(output::JointlyMixedOutput, value)
    return throw_jointly_mixed_output_on_its_own("scored")
end
function Base.rand(rng::AbstractRNG, output::JointlyMixedOutput)
    return throw_jointly_mixed_output_on_its_own("sampled")
end

"""
    throw_jointly_mixed_output_on_its_own(scored_or_sampled)

Throw the informative error for a [`JointlyMixedOutput`](@ref) that is scored or sampled on
its own, as `scored_or_sampled` says.
"""
@noinline function throw_jointly_mixed_output_on_its_own(scored_or_sampled)
    return throw(
        ArgumentError(
            "An output of a ModelSelection which a fit sums out, and whose models give more than one output, can't be $scored_or_sampled on its own: every output of a timestep is from the same model, so the outputs of a timestep are $scored_or_sampled together, as a fitted session does.",
        ),
    )
end

"""
    JointMixtureOfOutputs(log_weights, distributions_of_models)

The distribution of several outputs of a [`ModelSelection`](@ref) whose selected model a fit
sums out, on one timestep together, whose values are `NamedTuple`s with a value for each of
them: `distributions_of_models` is a `NamedTuple` with, for each of the outputs, a tuple
with the distribution that each model gave for it, and `log_weights` a tuple with the
logarithm of the weight of each model. Every value is from the same model: the density of
the values is the sum over the models of the weight of the model times the densities of the
values under its distributions, and a sample draws one model with the weights, and every
value from its distributions. [`marginal_distribution`](@ref) gives the distribution of
some of its outputs, and [`conditional_distribution`](@ref) that of one of them given the
values of others. A fitted session doesn't make one: it scores the outputs of its timesteps
together in a [`ProductOfJointlyMixedOutputs`](@ref), and imputes those that are missing in
[`turing_impute_missing_values`](@ref), with the same sums.
"""
struct JointMixtureOfOutputs{names,Tlog_weights<:Tuple,Tdistributions<:NamedTuple{names}} <:
       Distribution{Distributions.NamedTupleVariate{names},ValueSupport}
    log_weights::Tlog_weights
    distributions_of_models::Tdistributions
end

"""
    add_log_densities(log_weights, distributions_of_models, value)
    add_log_densities_of_each(log_weights, distributions_of_outputs, values)

Return `log_weights`, a tuple with a number for each model of a [`ModelSelection`](@ref),
with the log density of `value` under the model's distribution in the tuple
`distributions_of_models` added to each, as [`add_log_density`](@ref) adds it, so that a
model without weight adds nothing. From the logarithms of the weights, the outputs of a
timestep are added one after another, which gives the logarithm of the weight of each model
times the densities of the values under it: the terms of the density of the values together,
and the weights of the models given the values, before they are made to sum to one. The
second form adds each of `values`, a tuple with the values of several outputs, under the
distributions of its output in the tuple `distributions_of_outputs`, going through the
outputs one at a time. Used to score and to split the outputs of a timestep, to impute those
that are missing, by [`add_known_value`](@ref), and by [`conditional_distribution`](@ref).
"""
function add_log_densities(log_weights::Tuple, distributions_of_models::Tuple, value)
    return map(
        (log_weight, distribution) ->
            add_log_density(log_weight, logpdf(distribution, value)),
        log_weights,
        distributions_of_models,
    )
end
function add_log_densities_of_each(
    log_weights::Tuple, distributions_of_outputs::Tuple{}, values::Tuple{}
)
    return log_weights
end
function add_log_densities_of_each(
    log_weights::Tuple, distributions_of_outputs::Tuple, values::Tuple
)
    return add_log_densities_of_each(
        add_log_densities(log_weights, first(distributions_of_outputs), first(values)),
        Base.tail(distributions_of_outputs),
        Base.tail(values),
    )
end

"""
    log_weights_given_values(log_weights_before, log_weights)

Return the logarithms of the weights of the models of a [`ModelSelection`](@ref) whose
selected model a fit sums out, given the values of some of its outputs on a timestep, in a
tuple: the logarithm of the probability of each model given the values, from `log_weights`,
the logarithm of each weight before them plus the log density of the values under its model,
as [`add_log_densities`](@ref) gives them, made to sum to 1 in the logarithm. Values that no
model gives leave `log_weights_before`, the logarithms of the weights before them, as they
are, where the probabilities would be zero divided by zero: the log density of such values
is `-Inf` where they are scored. Used by [`distribution_to_impute_from`](@ref) and by
[`conditional_distribution`](@ref).
"""
function log_weights_given_values(log_weights_before::Tuple, log_weights::Tuple)
    log_density_of_values = logsumexp(log_weights)

    #The weights as they are, with the number type of the others, when no model gives the values
    if is_minus_infinity(log_density_of_values)
        return map(
            (log_weight_before, log_weight) -> oftype(log_weight, log_weight_before),
            log_weights_before,
            log_weights,
        )
    end
    return map(log_weight -> log_weight - log_density_of_values, log_weights)
end

"""
    draw_model_index_from_log_weights(rng, log_weights)

Return the number of a model drawn with `rng`, each with the weight whose logarithm is at
its place in the tuple `log_weights`, as [`draw_model_index`](@ref) draws it from the
weights. Used to sample a [`MixtureOfOutputs`](@ref), a [`JointMixtureOfOutputs`](@ref) and
a [`ProductOfJointlyMixedOutputs`](@ref).
"""
function draw_model_index_from_log_weights(rng::AbstractRNG, log_weights::Tuple)
    log_total = logsumexp(log_weights)
    return draw_model_index(
        rng, map(log_weight -> exp(log_weight - log_total), log_weights)
    )
end

#The log density of a value for each output together: the logarithm of the sum over the models of the weight of the model times the densities of the values under its distributions
function Distributions.logpdf(
    joint::JointMixtureOfOutputs{names}, values::NamedTuple{names}
) where {names}
    return logsumexp(
        add_log_densities_of_each(
            joint.log_weights, Tuple(joint.distributions_of_models), Tuple(values)
        ),
    )
end

#A sample of every output from the distributions of one model, drawn with the weights
function Base.rand(rng::AbstractRNG, joint::JointMixtureOfOutputs)
    index = draw_model_index_from_log_weights(rng, joint.log_weights)
    return map(
        distributions_of_models -> apply_to_selected(
            distribution -> rand(rng, distribution), distributions_of_models, index
        ),
        joint.distributions_of_models,
    )
end

"""
    marginal_distribution(joint, ::Val{output_names})

Return the distribution of the outputs of `joint`, a [`JointMixtureOfOutputs`](@ref), that
are named in the `Val`, in a tuple, as in `Val((:choice, :rating))`, with its other outputs
marginalized: the `JointMixtureOfOutputs` of those outputs, with the same weights. The
outputs are independent under each model, so the distributions of the others are left out.
It is what a fitted session scores the outputs of a timestep that are in the data against,
when others are missing.

See also [`conditional_distribution`](@ref).
"""
function marginal_distribution(
    joint::JointMixtureOfOutputs, ::Val{output_names}
) where {output_names}
    check_names_are_outputs(joint, output_names)
    return JointMixtureOfOutputs(
        joint.log_weights, NamedTuple{output_names}(joint.distributions_of_models)
    )
end

"""
    conditional_distribution(joint, ::Val{output_name}, known_values)

Return the distribution of the output of `joint`, a [`JointMixtureOfOutputs`](@ref), that is
named in the `Val`, as in `Val(:rating)`, given the values of others in the `NamedTuple`
`known_values`, as in `(; choice = 1)`, with the rest marginalized: the
[`MixtureOfOutputs`](@ref) of the distributions that the models gave for it, with the
weights of the models given the known values, as [`log_weights_given_values`](@ref) gives
them, and with the weights of `joint` as they are when no values are known. It is what a
fitted session imputes a missing output of a timestep from, given the outputs in the data
and those imputed before it.

See also [`marginal_distribution`](@ref).
"""
function conditional_distribution(
    joint::JointMixtureOfOutputs, ::Val{output_name}, known_values::NamedTuple{()}
) where {output_name}
    check_names_are_outputs(joint, (output_name,))
    return MixtureOfOutputs(
        joint.log_weights, getfield(joint.distributions_of_models, output_name)
    )
end
function conditional_distribution(
    joint::JointMixtureOfOutputs, ::Val{output_name}, known_values::NamedTuple{known_names}
) where {output_name,known_names}
    check_names_are_outputs(joint, (output_name, known_names...))
    if output_name in known_names
        throw(
            ArgumentError(
                "The distribution of the output $output_name of a JointMixtureOfOutputs was asked for given the outputs $known_names, which it is among: an output is given others than itself.",
            ),
        )
    end

    #The logarithm of the weight of each model times the densities of the known values under it
    log_weights = add_log_densities_of_each(
        joint.log_weights,
        Tuple(NamedTuple{known_names}(joint.distributions_of_models)),
        Tuple(known_values),
    )
    return MixtureOfOutputs(
        log_weights_given_values(joint.log_weights, log_weights),
        getfield(joint.distributions_of_models, output_name),
    )
end

"""
    check_names_are_outputs(joint, output_names)

Throw an informative error if `output_names` isn't a tuple with names of outputs of `joint`,
a [`JointMixtureOfOutputs`](@ref). Used by [`marginal_distribution`](@ref) and
[`conditional_distribution`](@ref).
"""
function check_names_are_outputs(
    joint::JointMixtureOfOutputs{names}, output_names
) where {names}
    if !(output_names isa Tuple{Vararg{Symbol}}) || !all(in(names), output_names)
        throw(
            ArgumentError(
                "The outputs $(repr(output_names)) of a JointMixtureOfOutputs were asked for, but its outputs are $names. Name them in a Val: several in a tuple, as in Val((:choice, :rating)), for marginal_distribution, and one for conditional_distribution, as in Val(:rating), with the known ones in a NamedTuple.",
            ),
        )
    end
    return nothing
end

## The posterior probability of each model once the outputs of a timestep are known ##

"""
    state_after_outputs(model, state, output_distributions, outputs)

Return `state`, the new state that `model` gave on a timestep of a fitted session, once the
outputs of the timestep are known: `outputs`, a `NamedTuple` with the values in the data and
those imputed, for which `model` gave `output_distributions`. It is `state` as it is for
every model but a [`ModelSelection`](@ref). The state `log_model_selection_posterior` of a
selection whose selected model the fit sums out is updated by the outputs, as
[`log_posterior_given_outputs`](@ref) gives it, and the state of each of its models which is
itself a selection is updated in the same way, with the distributions that the model gave
and the outputs under its own names, as [`states_of_models_after_outputs`](@ref) does, on
the hypothesis that the outputs came from that model. Used by
[`turing_run_timestep_one_model`](@ref).
"""
state_after_outputs(model, state, output_distributions, outputs) = state
function state_after_outputs(
    model::ModelSelection,
    state::NamedTuple,
    output_distributions::NamedTuple,
    outputs::NamedTuple,
)
    return states_of_models_after_outputs(
        Val(keys(model.models)),
        Val(1),
        model,
        own_posterior_after_outputs(model, state, output_distributions, outputs),
        output_distributions,
        outputs,
    )
end

"""
    own_posterior_after_outputs(model, state, output_distributions, outputs)

Return `state`, the state of `model`, a [`ModelSelection`](@ref), after a timestep, with its
state `log_model_selection_posterior` given the outputs of the timestep, as
[`log_posterior_given_outputs`](@ref) gives it, when a fit sums out the selected model, and
as it is when the fit samples it. Used by [`state_after_outputs`](@ref).
"""
function own_posterior_after_outputs(
    model::SelectionWith{<:AbstractSelectionTiming,SampledFitting},
    state,
    output_distributions,
    outputs,
)
    return state
end
function own_posterior_after_outputs(
    model::SelectionWith{<:AbstractSelectionTiming,MarginalizedFitting},
    state::NamedTuple,
    output_distributions::NamedTuple{names},
    outputs::NamedTuple,
) where {names}
    log_posterior = log_posterior_given_outputs(
        Tuple(state.log_model_selection_posterior),
        Tuple(output_distributions),
        Tuple(NamedTuple{names}(outputs)),
    )
    return merge(
        state,
        (; log_model_selection_posterior=NamedTuple{keys(model.models)}(log_posterior)),
    )
end

"""
    states_of_models_after_outputs(::Val{names}, ::Val{index}, model, state,
                                   output_distributions, outputs)

Return `state`, the state of `model`, a [`ModelSelection`](@ref), after a timestep, with the
state of each of its models which is itself a selection after the outputs of the timestep,
from [`state_after_outputs`](@ref) of that model with the distributions that the model gave
for the outputs, which `output_distributions`, what the selection gave for them, keeps, as
[`distribution_of_model`](@ref) reads them, and with `outputs`, both under the model's own
names, as the model's map of its outputs gives them. A model whose distributions aren't
kept, such as one that isn't the selected model of a fit which samples it, when the models
give distributions of different forms, keeps its state as it is. The models are named in
`names`, from the one at `index` in the selection on, and taken one at a time. Used by
`state_after_outputs`.
"""
function states_of_models_after_outputs(
    ::Val{()}, ::Val, model, state, output_distributions, outputs
)
    return state
end
function states_of_models_after_outputs(
    ::Val{names}, ::Val{index}, model, state, output_distributions, outputs
) where {names,index}
    name = first(names)
    state = state_of_model_after_outputs(
        getfield(model.models, name),
        Val(name),
        Val(index),
        model,
        state,
        output_distributions,
        outputs,
    )
    return states_of_models_after_outputs(
        Val(Base.tail(names)), Val(index + 1), model, state, output_distributions, outputs
    )
end

#A model which isn't a selection keeps its state, and one which is has it updated with the distributions it gave and the outputs, under its own names
function state_of_model_after_outputs(
    submodel, ::Val, ::Val, model, state, output_distributions, outputs
)
    return state
end
function state_of_model_after_outputs(
    submodel::ModelSelection,
    ::Val{name},
    ::Val{index},
    model,
    state::NamedTuple,
    output_distributions::NamedTuple,
    outputs::NamedTuple,
) where {name,index}
    distributions_of_submodel = map(
        output_distribution -> distribution_of_model(output_distribution, Val(index)),
        output_distributions,
    )
    any(isnothing, values(distributions_of_submodel)) && return state
    output_map = map_of_model(model.output_maps, Val(name))
    state_of_submodel = getfield(state, name)
    new_state_of_submodel = state_after_outputs(
        submodel,
        state_of_submodel,
        map_names_back(distributions_of_submodel, output_map),
        map_names_back(outputs, output_map),
    )

    #A selection that is ruled out keeps the state it had before
    kept = state_kept_for_model(
        !iszero(getfield(state.invalid_models, name)),
        state_of_submodel,
        new_state_of_submodel,
    )
    return merge(state, NamedTuple{(name,)}((kept,)))
end

"""
    distribution_of_model(output_distribution, ::Val{index})

Return the distribution that the model at `index` of a [`ModelSelection`](@ref) gave for an
output on a timestep, from `output_distribution`, what the selection gave for it: a
[`MixtureOfOutputs`](@ref), a [`JointlyMixedOutput`](@ref) and a [`SelectedOutput`](@ref)
keep the distribution of each model, and the marker of an output that no model gave is the
marker for each. What else a selection gives, such as what the selected model gave when the
models give distributions of different forms, gives `nothing`. Used by
[`states_of_models_after_outputs`](@ref).
"""
function distribution_of_model(
    output_distribution::Union{MixtureOfOutputs,JointlyMixedOutput,SelectedOutput},
    ::Val{index},
) where {index}
    return output_distribution.distributions_of_models[index]
end
distribution_of_model(output_distribution::AbstractNoValue, ::Val) = output_distribution
distribution_of_model(output_distribution, ::Val) = nothing

"""
    log_posterior_given_outputs(log_weights, output_distributions, values)

Return the logarithm of the posterior probability of each model of a
[`ModelSelection`](@ref) whose selected model a fit sums out, in a tuple, given the values
of the outputs of a timestep: `log_weights`, the logarithm of the probability of each model
before them, with the log density of each value in the tuple `values` under the distribution
that each model gave for its output added, from the tuple `output_distributions`, as
[`add_log_densities_of_outputs`](@ref) adds them, and then made to sum to 1 in the
logarithm. When no model gives the values a density, the sum is `-Inf`, and they are kept as
they are. Used by [`state_after_outputs`](@ref).
"""
function log_posterior_given_outputs(
    log_weights::Tuple, output_distributions::Tuple, values::Tuple
)
    log_weights_with_values = add_log_densities_of_outputs(
        log_weights, output_distributions, values
    )
    log_density_of_values = logsumexp(log_weights_with_values)
    is_minus_infinity(log_density_of_values) && return log_weights_with_values
    return map(log_weight -> log_weight - log_density_of_values, log_weights_with_values)
end

"""
    add_log_densities_of_outputs(log_weights, output_distributions, values)

Return `log_weights`, a tuple with a number for each model of a [`ModelSelection`](@ref),
with the log density of each value in the tuple `values` under the distribution that each
model gave for its output added, from what the selection gave for the output in the tuple
`output_distributions`: a [`MixtureOfOutputs`](@ref) or a [`JointlyMixedOutput`](@ref),
whose distributions of the models are used, as [`add_log_densities`](@ref) adds them. A
marker isn't a value, and an output that no model gave on the timestep leaves them as they
are. It goes through the outputs one at a time. Used by
[`log_posterior_given_outputs`](@ref).
"""
function add_log_densities_of_outputs(
    log_weights::Tuple, output_distributions::Tuple{}, values::Tuple{}
)
    return log_weights
end
function add_log_densities_of_outputs(
    log_weights::Tuple, output_distributions::Tuple, values::Tuple
)
    return add_log_densities_of_outputs(
        add_log_densities_of_output(
            log_weights, first(output_distributions), first(values)
        ),
        Base.tail(output_distributions),
        Base.tail(values),
    )
end

"""
    add_log_densities_of_output(log_weights, output_distribution, value)

Return `log_weights` with the log density of `value` under the distribution that each model
gave for one output added, from `output_distribution`, what a [`ModelSelection`](@ref) whose
selected model a fit sums out gave for the output, as [`add_log_densities_of_outputs`](@ref)
describes. Used by `add_log_densities_of_outputs`.
"""
add_log_densities_of_output(log_weights::Tuple, output_distribution, value) = log_weights
function add_log_densities_of_output(
    log_weights::Tuple,
    output_distribution::Union{MixtureOfOutputs,JointlyMixedOutput},
    value,
)
    is_value_to_condition_on(value) || return log_weights
    return add_log_densities(
        log_weights, output_distribution.distributions_of_models, value
    )
end
