## The probability of each model of a selection, read from a fit ##

"""
    posterior_model_probabilities(returned_values, sessions_info::MultipleSessionsInfo)
    posterior_model_probabilities(returned_values, session_info::SessionInfo)
    posterior_model_probabilities(model, chain)

Return the posterior probability of each model of a [`ModelSelection`](@ref) for fitted
sessions whose cognitive model is the selection: the share of the samples in which the
parameter `selected_model` of a session selects the model.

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
probabilities = posterior_model_probabilities(model, chain)
probabilities.learner
```
"""
function posterior_model_probabilities end

#The probabilities for each session of a full model or of several sessions, as a table with the sessions' data identifiers
function posterior_model_probabilities(
    returned_values::AbstractMatrix, sessions_info::MultipleSessionsInfo
)
    selection = selection_of_sessions(first(sessions_info.sessions).cognitive_model)
    check_returned_selected_models(returned_values)

    #A column named after a model can't be told from the column of the sessions
    if :session_id in keys(selection.models)
        throw(
            ArgumentError(
                "A model of the ModelSelection is named session_id, which is the name of the column with the sessions' data identifiers in the table of posterior_model_probabilities. Give the model another name.",
            ),
        )
    end

    #Each sample has one vector with the selected model of every session, so session i has the value i
    probabilities_of_sessions = map(eachindex(sessions_info.session_ids)) do i
        return share_of_samples_selecting_each_model(
            selection,
            map(
                returned_value -> returned_value.cognitive_parameters.selected_model[i],
                returned_values,
            ),
        )
    end

    #One column for each model, with its probability for every session
    probabilities_of_models = map(keys(selection.models)) do model_name
        return map(
            probabilities -> getproperty(probabilities, model_name),
            probabilities_of_sessions,
        )
    end
    return merge(
        (; session_id=collect(sessions_info.session_ids)),
        NamedTuple{keys(selection.models)}(probabilities_of_models),
    )
end

#The probabilities for a single session, under the names of the models
function posterior_model_probabilities(
    returned_values::AbstractMatrix, session_info::SessionInfo
)
    selection = selection_of_sessions(session_info.cognitive_model)
    check_returned_selected_models(returned_values)
    return share_of_samples_selecting_each_model(
        selection,
        map(
            returned_value -> returned_value.cognitive_parameters.selected_model,
            returned_values,
        ),
    )
end

#Without a method for the arguments, the inference backend has none for them
function posterior_model_probabilities(arguments...)
    return throw(
        ArgumentError(
            "There is no posterior_model_probabilities method for arguments of the types $(map(typeof, arguments)). It takes the returned values of the samples of a fit with the session info, or a model and a chain of an inference backend whose package is loaded.",
        ),
    )
end
