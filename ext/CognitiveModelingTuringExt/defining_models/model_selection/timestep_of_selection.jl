### A TIMESTEP OF A SELECTION ###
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
