### THE PROBABILITY OF EACH MODEL OF A SELECTION, READ FROM A FIT ###

"""
    model_selection_posterior(returned_values, sessions_info::MultipleSessionsInfo)
    model_selection_posterior(returned_values, session_info::SessionInfo)
    model_selection_posterior(model, chain; sample_new_variables=false, rng=default_rng())

Return the posterior probability of each model of a [`ModelSelection`](@ref) for fitted
sessions whose cognitive model or environment is the selection. When both are
`ModelSelection`s, the probabilities of each are given under `cognitive_model` and
`environment`.

The probabilities are read from the states that the sessions saved, so the sessions of the
first two forms must save the state that has them, as in
`save_cognitive_trajectories = SaveTrajectories(; states = :log_model_selection_posterior)`:
- With [`MarginalizedFitting`](@ref), the default, the state `log_model_selection_posterior`
  has the posterior probability of each model for each sample of the fit, and the
  probabilities are its mean over the samples: after the last timestep of a session for a
  selection per session, and on each timestep for a selection per timestep.
- With [`SampledFitting`](@ref), the state `selected_model` has the model that each sample
  selected, and the probability of a model is the share of the samples that selected it.

`returned_values` is a matrix with one element for each sample, with what an inference
backend's model of the fitted sessions returned for that sample, as for
[`sampled_session_parameters`](@ref): the full model or the model of several sessions, given
with their `MultipleSessionsInfo`, or the model of a single session, given with its
`SessionInfo`. The third form takes one of those models and a chain sampled from it, with a
method of each inference backend for its own models, which saves the state itself and runs
the model without the downstream model of a full model, and `sample_new_variables` and `rng`
are as for [`sampled_session_trajectories`](@ref).

With several sessions, the probabilities are a table, a `NamedTuple` with a vector for each
column: `session_id` has the data identifier of each session, and the column under the name
of each model has the probability of that model. A selection per session has a row for each
session, in the order of the sessions. A selection per timestep has a row for each timestep
of each session, with the timestep under `timestep`. With a single session, a selection per
session gives a `NamedTuple` with the probability of each model under its name, and a
selection per timestep a table with a row for each timestep. The probabilities of each row
sum to 1.

# Examples
```julia
#The probability of the model named learner for each participant of a fit
probabilities = model_selection_posterior(model, chain)
probabilities.learner

#With sessions whose cognitive model and environment are both selections
model_selection_posterior(model, chain).environment
```
"""
function model_selection_posterior end

#The probabilities for each session of a full model or of several sessions, as a table with the sessions' data identifiers
function model_selection_posterior(
    returned_values::AbstractMatrix, sessions_info::MultipleSessionsInfo
)
    models_with_selection = models_with_selection_of(first(sessions_info.sessions))
    tables = map(
        model_with_selection -> posterior_table_of_selection(
            returned_values, sessions_info, model_with_selection
        ),
        models_with_selection,
    )

    #The table of the model that is a selection, or that of each under the name of the model when both are
    return length(tables) == 1 ? only(tables) : NamedTuple{models_with_selection}(tables)
end

#The probabilities for a single session, under the names of the models
function model_selection_posterior(
    returned_values::AbstractMatrix, session_info::SessionInfo
)
    models_with_selection = models_with_selection_of(session_info)
    probabilities = map(
        model_with_selection -> posterior_of_selection_in_session(
            returned_values, session_info, model_with_selection
        ),
        models_with_selection,
    )

    #The probabilities of the model that is a selection, or those of each under the name of the model when both are
    if length(probabilities) == 1
        return only(probabilities)
    end
    return NamedTuple{models_with_selection}(probabilities)
end

#Without a method for the arguments, the inference backend has none for them
function model_selection_posterior(arguments...; keywords...)
    return throw(
        ArgumentError(
            "There is no model_selection_posterior method for arguments of the types $(map(typeof, arguments)). It takes the returned values of the samples of a fit with the session info, or a model and a chain of an inference backend whose package is loaded.",
        ),
    )
end
