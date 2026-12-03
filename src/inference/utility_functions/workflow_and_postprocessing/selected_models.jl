## The selected models of fitted sessions, read from the returned values of a fit ##

"""
    models_with_selection_of(session_info)

Return which models of the sessions of `session_info`, a [`SessionInfo`](@ref), are
[`ModelSelection`](@ref)s, whose posteriors are given: a tuple with `:cognitive_model`,
`:environment` or both. Throw an informative error when neither is. Used by
[`model_selection_posterior`](@ref).
"""
function models_with_selection_of(session_info::SessionInfo)
    cognitive_is_selection = session_info.cognitive_model isa ModelSelection
    environment_is_selection = session_info.environment isa ModelSelection
    if cognitive_is_selection && environment_is_selection
        return (:cognitive_model, :environment)
    end
    cognitive_is_selection && return (:cognitive_model,)
    environment_is_selection && return (:environment,)
    return throw(
        ArgumentError(
            "model_selection_posterior takes sessions whose cognitive model or environment is a ModelSelection, but the cognitive model is $(describe_model(session_info.cognitive_model)) and $(describe_environment_of(session_info)).",
        ),
    )
end

"""
    describe_environment_of(session_info)

Return a description of the environment of the sessions of `session_info` for the error of
[`models_with_selection_of`](@ref): that they have none, or what it is.
"""
function describe_environment_of(::SessionInfo{<:Any,NoEnvironment})
    return "the sessions have no environment"
end
function describe_environment_of(session_info::SessionInfo)
    return "the environment is $(describe_model(session_info.environment))"
end

"""
    selection_model_of(session_info, model_with_selection)

Return the [`ModelSelection`](@ref) of the sessions of `session_info`: their cognitive model
when `model_with_selection` is `:cognitive_model`, and their environment when it is
`:environment`, one of those that [`models_with_selection_of`](@ref) gives. Used by
[`posterior_table_of_selection`](@ref) and
[`posterior_of_selection_in_session`](@ref).
"""
function selection_model_of(session_info::SessionInfo, model_with_selection::Symbol)
    if model_with_selection === :cognitive_model
        return session_info.cognitive_model
    else
        return session_info.environment
    end
end

"""
    state_read_for_posterior(selection)

Return the name of the state of `selection`, a [`ModelSelection`](@ref), which its
posterior is read from: `log_model_selection_posterior` when a fit sums the selected model
out, and `selected_model` when it samples it. Used by [`model_selection_posterior`](@ref),
and by the method of an inference backend which saves that state.
"""
function state_read_for_posterior(
    ::SelectionWith{<:AbstractSelectionTiming,MarginalizedFitting}
)
    return :log_model_selection_posterior
end
function state_read_for_posterior(::SelectionWith{<:AbstractSelectionTiming,SampledFitting})
    return :selected_model
end

"""
    saved_states_of(trajectories, model_with_selection)

Return the states that `trajectories`, the [`SessionTrajectories`](@ref) of one session in
one sample of a fit, saved for the model that `model_with_selection` names: those of the
cognitive model for `:cognitive_model`, and those of the environment for `:environment`, or
`nothing` when the session saved none for it. Used by [`saved_selection_states`](@ref).
"""
function saved_states_of(trajectories::SessionTrajectories, model_with_selection::Symbol)
    if model_with_selection === :cognitive_model
        return trajectories.states
    end
    environment = trajectories.environment
    return if environment isa NamedTuple && hasproperty(environment, :states)
        environment.states
    else
        nothing
    end
end
saved_states_of(trajectories, model_with_selection::Symbol) = nothing

"""
    saved_selection_states(trajectories, selection, model_with_selection)

Return the values of the state that the posterior of `selection`, a
[`ModelSelection`](@ref), is read from, as [`state_read_for_posterior`](@ref) names it, on
each timestep that ran in a session, in a vector, from `trajectories`, the
[`SessionTrajectories`](@ref) of the session in one sample of a fit, for the model that
`model_with_selection` names. The state of timestep 0, which the session can save too, is
left out. A session which didn't save the state is an informative error, which says how to
save it. Used by [`posterior_table_of_selection`](@ref) and
[`posterior_of_selection_in_session`](@ref).
"""
function saved_selection_states(
    trajectories, selection::ModelSelection, model_with_selection::Symbol
)
    state_name = state_read_for_posterior(selection)
    states = saved_states_of(trajectories, model_with_selection)
    n_timesteps = trajectories.n_timesteps
    n_timesteps == 0 && return Any[]
    if !(
        states isa AbstractVector &&
        length(states) >= n_timesteps &&
        hasproperty(last(states), state_name)
    )
        throw_selection_state_not_saved(state_name, model_with_selection)
    end
    return map(
        state -> getproperty(state, state_name),
        states[(lastindex(states) - n_timesteps + 1):lastindex(states)],
    )
end

"""
    throw_selection_state_not_saved(state_name, model_with_selection)

Throw the `ArgumentError` of [`saved_selection_states`](@ref) for sessions which didn't save
the state `state_name` of the [`ModelSelection`](@ref) that `model_with_selection` names.
"""
@noinline function throw_selection_state_not_saved(state_name, model_with_selection)
    keyword = if model_with_selection === :cognitive_model
        "save_cognitive_trajectories"
    else
        "save_environment_trajectories"
    end
    return throw(
        ArgumentError(
            "model_selection_posterior reads the state $state_name of the ModelSelection, which the fitted sessions didn't save. Save it with $keyword = SaveTrajectories(; states = :$state_name) in the session info, as in MultipleSessionsInfo(sessions_info; $keyword = SaveTrajectories(; states = :$state_name)), or give model_selection_posterior the model and the chain, which saves it.",
        ),
    )
end

"""
    trajectories_of_sessions(returned_value)

Return the trajectories that the sessions of one sample of a fit saved, from
`returned_value`, what the model of the fitted sessions returned for the sample: a vector
with those of each session for several sessions, and those of the session for a single one.
Anything else is an informative error. Used by [`posterior_table_of_selection`](@ref) and
[`posterior_of_selection_in_session`](@ref).
"""
function trajectories_of_sessions(returned_value)
    if !(returned_value isa NamedTuple && hasproperty(returned_value, :saved_trajectories))
        throw(
            ArgumentError(
                "The returned values must be what the model of the fitted sessions returns for each sample, as full_model, multiple_sessions_model or session_model make it, with the trajectories the sessions saved under saved_trajectories, but one is of type $(typeof(returned_value)).",
            ),
        )
    end
    return returned_value.saved_trajectories
end

"""
    probabilities_of_models(selection, value)

Return the probability of each model of `selection`, a [`ModelSelection`](@ref), in a tuple
in the order of its models, from `value`, what one sample of a fit saved in the state that
its posterior is read from: the logarithms of the posterior probabilities, which are made to
sum to 1, when the fit sums the selected model out, and the number of the sampled model, as
a probability of 1 for that model, when it samples it. Used by
[`posterior_of_saved_states`](@ref).
"""
function probabilities_of_models(
    selection::SelectionWith{<:AbstractSelectionTiming,MarginalizedFitting},
    value::NamedTuple,
)
    log_probabilities = Tuple(value)
    largest = maximum(log_probabilities)
    unnormalized = map(log_probability -> exp(log_probability - largest), log_probabilities)
    return map(probability -> probability / sum(unnormalized), unnormalized)
end
function probabilities_of_models(
    selection::SelectionWith{<:AbstractSelectionTiming,SampledFitting}, value::Real
)
    index = model_index(value, Val(n_models(selection)))
    return ntuple(model -> model == index ? 1.0 : 0.0, Val(n_models(selection)))
end
function probabilities_of_models(selection::ModelSelection, value)
    return throw(
        ArgumentError(
            "A fitted session saved $(repr(value)) in the state $(state_read_for_posterior(selection)) of $(describe_model(selection)), which has the posterior of its models when a fit sums the selected model out, and the sampled model when a fit samples it. The returned values must be from a fit of the same ModelSelection, with the same marker of how the fit treats the selected model.",
        ),
    )
end

"""
    posterior_of_saved_states(selection, values)

Return the posterior probability of each model of `selection`, a [`ModelSelection`](@ref),
as a `NamedTuple` with the names of its models, from `values`, what the samples of a fit
saved in the state that the posterior is read from, at one point of a session, one value for
each sample: the mean over the samples of the probabilities that
[`probabilities_of_models`](@ref) gives for each, which for a sampled selected model is the
share of the samples that selected each model. Used by
[`posterior_table_of_selection`](@ref) and [`posterior_of_selection_in_session`](@ref).
"""
function posterior_of_saved_states(selection::ModelSelection, values::AbstractVector)
    probabilities = map(value -> probabilities_of_models(selection, value), values)
    means = ntuple(
        model -> sum(sample -> sample[model], probabilities) / length(probabilities),
        Val(n_models(selection)),
    )
    return NamedTuple{keys(selection.models)}(means)
end

"""
    posterior_of_one_session(selection, states_of_samples)

Return the posterior probability of each model of `selection`, a [`ModelSelection`](@ref),
in one session, from `states_of_samples`, a vector with what
[`saved_selection_states`](@ref) gives for the session in each sample of a fit. For a
selection per session it is a `NamedTuple` with the names of the models, from the state
after the last timestep of each sample. For a selection per timestep it is a vector with one
such `NamedTuple` for each timestep, from the samples in which the session ran that
timestep. Samples in which the session ran no timestep are left out. Used by
[`posterior_table_of_selection`](@ref) and [`posterior_of_selection_in_session`](@ref).
"""
function posterior_of_one_session(
    selection::SelectionWith{SelectedPerSession}, states_of_samples::AbstractVector
)
    ran = filter(!isempty, states_of_samples)
    isempty(ran) && throw_no_timestep_ran()
    return posterior_of_saved_states(selection, map(last, ran))
end
function posterior_of_one_session(
    selection::SelectionWith{SelectedPerTimestep}, states_of_samples::AbstractVector
)
    n_timesteps = maximum(length, states_of_samples)
    n_timesteps == 0 && throw_no_timestep_ran()
    return map(1:n_timesteps) do t
        values = [states[t] for states in states_of_samples if length(states) >= t]
        return posterior_of_saved_states(selection, values)
    end
end

"""
    throw_no_timestep_ran()

Throw the `ArgumentError` of [`posterior_of_one_session`](@ref) for a session that ran no
timestep in any sample of a fit, so that nothing tells its models apart.
"""
@noinline function throw_no_timestep_ran()
    return throw(
        ArgumentError(
            "A fitted session ran no timestep in any sample, as when its parameters were invalid on its first timestep, so there is no posterior probability of its models to read.",
        ),
    )
end

"""
    check_model_names_for_table(selection, column_names)

Throw an informative error if a model of `selection`, a [`ModelSelection`](@ref), is named
like one of `column_names`, the other columns of the table of
[`model_selection_posterior`](@ref), since its column couldn't be told from them. Used by
[`posterior_table_of_selection`](@ref) and [`posterior_of_selection_in_session`](@ref).
"""
function check_model_names_for_table(selection::ModelSelection, column_names::Tuple)
    for name in column_names
        if name in keys(selection.models)
            throw(
                ArgumentError(
                    "A model of the ModelSelection is named $name, which is the name of another column of the table of model_selection_posterior. Give the model another name.",
                ),
            )
        end
    end
    return nothing
end

"""
    posterior_table_of_selection(returned_values, sessions_info, model_with_selection)

Return the posterior probability of each model of the [`ModelSelection`](@ref) which is
`model_with_selection` of the sessions of `sessions_info`, a [`MultipleSessionsInfo`](@ref),
`:cognitive_model` or `:environment`, from the states that the sessions saved in
`returned_values`, as a table: a `NamedTuple` of columns, with the data identifiers of the
sessions under `session_id`, and the probability of each model under the model's name. A
selection per session has a row for each session. A selection per timestep has a row for
each timestep of each session, with the timestep under `timestep`. Used by
[`model_selection_posterior`](@ref).
"""
function posterior_table_of_selection(
    returned_values::AbstractMatrix,
    sessions_info::MultipleSessionsInfo,
    model_with_selection::Symbol,
)
    selection = selection_model_of(first(sessions_info.sessions), model_with_selection)
    isempty(returned_values) && throw_no_returned_values()

    #The saved states of each session in each sample, session i being the trajectories at i
    posteriors_of_sessions = map(eachindex(sessions_info.session_ids)) do i
        states_of_samples = vec(
            map(
                returned_value -> saved_selection_states(
                    trajectories_of_sessions(returned_value)[i],
                    selection,
                    model_with_selection,
                ),
                returned_values,
            ),
        )
        return posterior_of_one_session(selection, states_of_samples)
    end
    return table_of_posteriors(selection, sessions_info.session_ids, posteriors_of_sessions)
end

"""
    table_of_posteriors(selection, session_ids, posteriors_of_sessions)

Return the table of [`posterior_table_of_selection`](@ref) from `posteriors_of_sessions`,
what [`posterior_of_one_session`](@ref) gives for each session, whose data identifiers are
in `session_ids`: a row for each session of a selection per session, and a row for each
timestep of each session of a selection per timestep.
"""
function table_of_posteriors(
    selection::SelectionWith{SelectedPerSession}, session_ids, posteriors_of_sessions
)
    check_model_names_for_table(selection, (:session_id,))
    columns = map(
        model_name ->
            map(posterior -> getproperty(posterior, model_name), posteriors_of_sessions),
        keys(selection.models),
    )
    return merge(
        (; session_id=collect(session_ids)), NamedTuple{keys(selection.models)}(columns)
    )
end
function table_of_posteriors(
    selection::SelectionWith{SelectedPerTimestep}, session_ids, posteriors_of_sessions
)
    check_model_names_for_table(selection, (:session_id, :timestep))
    rows = [
        (session_id, t, posterior) for
        (session_id, posteriors) in zip(session_ids, posteriors_of_sessions) for
        (t, posterior) in enumerate(posteriors)
    ]
    columns = map(
        model_name -> [getproperty(row[3], model_name) for row in rows],
        keys(selection.models),
    )
    return merge(
        (; session_id=[row[1] for row in rows], timestep=[row[2] for row in rows]),
        NamedTuple{keys(selection.models)}(columns),
    )
end

"""
    posterior_of_selection_in_session(returned_values, session_info, model_with_selection)

Return the posterior probability of each model of the [`ModelSelection`](@ref) which is
`model_with_selection` of the session of `session_info`, a [`SessionInfo`](@ref),
`:cognitive_model` or `:environment`, from the states that the session saved in
`returned_values`: a `NamedTuple` with the probability of each model under its name for a
selection per session, and a table with a row for each timestep, with the timestep under
`timestep`, for a selection per timestep. Used by [`model_selection_posterior`](@ref).
"""
function posterior_of_selection_in_session(
    returned_values::AbstractMatrix, session_info::SessionInfo, model_with_selection::Symbol
)
    selection = selection_model_of(session_info, model_with_selection)
    isempty(returned_values) && throw_no_returned_values()
    states_of_samples = vec(
        map(
            returned_value -> saved_selection_states(
                trajectories_of_sessions(returned_value),
                selection,
                model_with_selection,
            ),
            returned_values,
        ),
    )
    return posterior_or_table_of_session(
        selection, posterior_of_one_session(selection, states_of_samples)
    )
end

"""
    posterior_or_table_of_session(selection, posterior)

Return what [`posterior_of_selection_in_session`](@ref) gives from `posterior`, what
[`posterior_of_one_session`](@ref) gives: the `NamedTuple` as it is for a selection per
session, and a table with a row for each timestep for a selection per timestep.
"""
function posterior_or_table_of_session(
    selection::SelectionWith{SelectedPerSession}, posterior::NamedTuple
)
    return posterior
end
function posterior_or_table_of_session(
    selection::SelectionWith{SelectedPerTimestep}, posteriors::AbstractVector
)
    check_model_names_for_table(selection, (:timestep,))
    columns = map(
        model_name -> map(posterior -> getproperty(posterior, model_name), posteriors),
        keys(selection.models),
    )
    return merge(
        (; timestep=collect(eachindex(posteriors))),
        NamedTuple{keys(selection.models)}(columns),
    )
end

"""
    throw_no_returned_values()

Throw the `ArgumentError` for returned values without a sample, which
[`model_selection_posterior`](@ref) can't read a posterior from.
"""
@noinline function throw_no_returned_values()
    return throw(
        ArgumentError("There are no returned values to read the selected models from.")
    )
end

"""
    with_selection_states_saved(info)

Return `info`, a [`SessionInfo`](@ref) or a [`MultipleSessionsInfo`](@ref), with sessions
which save the state that the posterior of each of their models that is a
[`ModelSelection`](@ref) is read from, as [`state_read_for_posterior`](@ref) names it, on
each timestep after timestep 0, and nothing else. Sessions without a selection are the error
of [`models_with_selection_of`](@ref). Used by the methods of inference backends of
[`model_selection_posterior`](@ref) which take a model and a chain.
"""
function with_selection_states_saved(info::Union{SessionInfo,MultipleSessionsInfo})
    session_info = info isa SessionInfo ? info : first(info.sessions)
    models_with_selection_of(session_info)
    return with_save_trajectories(
        info,
        save_selection_state(session_info.cognitive_model),
        save_selection_state(session_info.environment),
    )
end

"""
    save_selection_state(model)

Return the [`SaveTrajectories`](@ref) of [`with_selection_states_saved`](@ref) for `model`:
the state that the posterior of a [`ModelSelection`](@ref) is read from, without the state
of timestep 0, and nothing for any other model.
"""
function save_selection_state(model::ModelSelection)
    return SaveTrajectories(;
        states=state_read_for_posterior(model), save_initial_timestep_values=false
    )
end
save_selection_state(model) = SaveTrajectories()
