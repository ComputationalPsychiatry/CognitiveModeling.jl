## The probability of each model of a selection, read from a fit ##

"""
    model_selection_posterior(returned_values, sessions_info::MultipleSessionsInfo;
                              selection=nothing)
    model_selection_posterior(returned_values, session_info::SessionInfo;
                              selection=nothing)
    model_selection_posterior(model, chain; selection=nothing)

Return the posterior probability of each model of a [`ModelSelection`](@ref) for fitted
sessions whose cognitive model or environment is the selection: the share of the samples in
which the parameter `selected_model` of a session selects the model. `selection` says which
of the two it is, `:cognitive_model` or `:environment`, and without it the one that is a
`ModelSelection` is taken, which is an error when both are.

`returned_values` is a matrix with one element for each sample, with what an inference
backend's model of the fitted sessions returned for that sample, as for
[`sampled_session_parameters`](@ref): the full model or the model of several sessions, given
with their `MultipleSessionsInfo`, or the model of a single session, given with its
`SessionInfo`. The third form takes one of those models and a chain sampled from it, with a
method of each inference backend for its own models.

With several sessions, the probabilities are a table, a `NamedTuple` with a vector for each
column: `session_id` has the data identifier of each session, in the order of the sessions,
and the column under the name of each model has the probability of that model for each
session. With a single session, they are a `NamedTuple` with the probability of each model
under its name. The probabilities of a session sum to 1.

# Examples
```julia
#The probability of the model named learner for each participant of a fit
probabilities = model_selection_posterior(model, chain)
probabilities.learner
```
"""
function model_selection_posterior end

#The probabilities for each session of a full model or of several sessions, as a table with the sessions' data identifiers
function model_selection_posterior(
    returned_values::AbstractMatrix, sessions_info::MultipleSessionsInfo; selection=nothing
)
    #The model of the sessions which is the selection, and the parameters it has in the returned values
    model_with_selection = model_with_selection_of(first(sessions_info.sessions), selection)
    selection_model = selection_model_of(
        first(sessions_info.sessions), model_with_selection
    )
    check_returned_selected_models(returned_values, model_with_selection)

    #A column named after a model can't be told from the column of the sessions
    if :session_id in keys(selection_model.models)
        throw(
            ArgumentError(
                "A model of the ModelSelection is named session_id, which is the name of the column with the sessions' data identifiers in the table of model_selection_posterior. Give the model another name.",
            ),
        )
    end

    #Each sample has one vector with the selected model of every session, so session i has the value i
    probabilities_of_sessions = map(eachindex(sessions_info.session_ids)) do i
        return share_of_samples_selecting_each_model(
            selection_model,
            map(
                returned_value ->
                    selected_models_of(returned_value, model_with_selection)[i],
                returned_values,
            ),
        )
    end

    #One column for each model, with its probability for every session
    probabilities_of_models = map(keys(selection_model.models)) do model_name
        return map(
            probabilities -> getproperty(probabilities, model_name),
            probabilities_of_sessions,
        )
    end
    return merge(
        (; session_id=collect(sessions_info.session_ids)),
        NamedTuple{keys(selection_model.models)}(probabilities_of_models),
    )
end

#The probabilities for a single session, under the names of the models
function model_selection_posterior(
    returned_values::AbstractMatrix, session_info::SessionInfo; selection=nothing
)
    model_with_selection = model_with_selection_of(session_info, selection)
    check_returned_selected_models(returned_values, model_with_selection)
    return share_of_samples_selecting_each_model(
        selection_model_of(session_info, model_with_selection),
        map(
            returned_value -> selected_models_of(returned_value, model_with_selection),
            returned_values,
        ),
    )
end

#Without a method for the arguments, the inference backend has none for them
function model_selection_posterior(arguments...; keywords...)
    return throw(
        ArgumentError(
            "There is no model_selection_posterior method for arguments of the types $(map(typeof, arguments)). It takes the returned values of the samples of a fit with the session info, or a model and a chain of an inference backend whose package is loaded.",
        ),
    )
end
