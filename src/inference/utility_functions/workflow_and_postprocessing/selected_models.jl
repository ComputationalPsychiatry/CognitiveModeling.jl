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
    parameters_of_model(returned_value, model_with_selection)

Return the parameters of the cognitive model in `returned_value`, what the model of the
fitted sessions returned for one sample, when `model_with_selection` is `:cognitive_model`,
and those of the environment when it is `:environment`. Used by
[`selected_models_of`](@ref) and [`check_returned_selected_models`](@ref).
"""
function parameters_of_model(returned_value, model_with_selection::Symbol)
    if model_with_selection === :cognitive_model
        return returned_value.cognitive_parameters
    else
        return returned_value.environment_parameters
    end
end

"""
    selected_models_of(returned_value, model_with_selection)

Return the values of the parameter `selected_model` in `returned_value`, what the model of
the fitted sessions returned for one sample, among the parameters of the model that
`model_with_selection` names, as [`parameters_of_model`](@ref) gives them. With several
sessions they are a vector with the value of each session. Used by
[`posterior_table_of_selection`](@ref) and
[`posterior_of_selection_in_session`](@ref).
"""
function selected_models_of(returned_value, model_with_selection::Symbol)
    return parameters_of_model(returned_value, model_with_selection).selected_model
end

"""
    check_returned_selected_models(returned_values, model_with_selection)

Throw an informative error if `returned_values`, the returned values of the samples of a
fit, has no samples, or doesn't have the parameter `selected_model` among the parameters of
the model that `model_with_selection` names in its first sample. Used by
[`posterior_table_of_selection`](@ref) and
[`posterior_of_selection_in_session`](@ref).
"""
function check_returned_selected_models(
    returned_values::AbstractMatrix, model_with_selection::Symbol
)
    isempty(returned_values) && throw(
        ArgumentError("There are no returned values to read the selected models from.")
    )
    returned_value = first(returned_values)
    parameters_name = if model_with_selection === :cognitive_model
        :cognitive_parameters
    else
        :environment_parameters
    end
    if !(
        returned_value isa NamedTuple &&
        hasproperty(returned_value, parameters_name) &&
        hasproperty(getproperty(returned_value, parameters_name), :selected_model)
    )
        model_description = if model_with_selection === :cognitive_model
            "cognitive model"
        else
            "environment"
        end
        throw(
            ArgumentError(
                "The returned values must be what the model of the fitted sessions returns for each sample, as full_model, multiple_sessions_model or session_model make it, with the parameter selected_model among the parameters of the $model_description, but they are of type $(typeof(returned_value)).",
            ),
        )
    end
    return nothing
end

"""
    share_of_samples_selecting_each_model(selection, selected_models)

Return the share of `selected_models`, the values of the parameter `selected_model` of one
session in the samples of a fit, which select each model of `selection`, a
[`ModelSelection`](@ref), as a `NamedTuple` with the names of its models. Used by
[`posterior_table_of_selection`](@ref) and
[`posterior_of_selection_in_session`](@ref).
"""
function share_of_samples_selecting_each_model(
    selection::ModelSelection, selected_models::AbstractArray
)
    #The number of the model that each sample selects, in the order of the models
    indices = map(
        selected_model -> model_index(selected_model, Val(n_models(selection))),
        selected_models,
    )
    shares = map(
        index -> count(==(index), indices) / length(indices), 1:n_models(selection)
    )
    return NamedTuple{keys(selection.models)}(Tuple(shares))
end

"""
    posterior_table_of_selection(returned_values, sessions_info, model_with_selection)

Return the posterior probability of each model of the [`ModelSelection`](@ref) which is
`model_with_selection` of the sessions of `sessions_info`, a [`MultipleSessionsInfo`](@ref),
`:cognitive_model` or `:environment`, from the selected models in `returned_values`, as a
table: a `NamedTuple` with the data identifiers of the sessions under `session_id`, and the
probability of each model for every session under the model's name. Used by
[`model_selection_posterior`](@ref).
"""
function posterior_table_of_selection(
    returned_values::AbstractMatrix,
    sessions_info::MultipleSessionsInfo,
    model_with_selection::Symbol,
)
    #The selection, and its parameters in the returned values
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

"""
    posterior_of_selection_in_session(returned_values, session_info, model_with_selection)

Return the posterior probability of each model of the [`ModelSelection`](@ref) which is
`model_with_selection` of the session of `session_info`, a [`SessionInfo`](@ref),
`:cognitive_model` or `:environment`, from the selected models in `returned_values`, as a
`NamedTuple` with the probability of each model under its name. Used by
[`model_selection_posterior`](@ref).
"""
function posterior_of_selection_in_session(
    returned_values::AbstractMatrix, session_info::SessionInfo, model_with_selection::Symbol
)
    check_returned_selected_models(returned_values, model_with_selection)
    return share_of_samples_selecting_each_model(
        selection_model_of(session_info, model_with_selection),
        map(
            returned_value -> selected_models_of(returned_value, model_with_selection),
            returned_values,
        ),
    )
end
