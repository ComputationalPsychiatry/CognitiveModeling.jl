### THE STATE WHERE A SESSION STARTS ###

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
