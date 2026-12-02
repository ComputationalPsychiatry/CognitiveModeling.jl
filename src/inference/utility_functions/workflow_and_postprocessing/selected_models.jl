## The selected models of fitted sessions, read from the returned values of a fit ##

"""
    model_with_selection_of(session_info, selection)

Return which model of the sessions of `session_info`, a [`SessionInfo`](@ref), is the
[`ModelSelection`](@ref) whose posterior is given: `:cognitive_model` or `:environment`, as
`selection` says, or, when it is `nothing`, the one of the two that is a `ModelSelection`.
Throw an informative error when the model that `selection` names isn't a `ModelSelection`,
when neither is, when both are and `selection` is `nothing`, and for any other value of
`selection`. Used by [`model_selection_posterior`](@ref).
"""
function model_with_selection_of(session_info::SessionInfo, ::Nothing)
    cognitive_is_selection = session_info.cognitive_model isa ModelSelection
    environment_is_selection = session_info.environment isa ModelSelection
    if cognitive_is_selection && environment_is_selection
        throw(
            ArgumentError(
                "Both the cognitive model and the environment of the sessions are ModelSelections. Say which one's posterior to give, with selection = :cognitive_model or selection = :environment.",
            ),
        )
    end
    cognitive_is_selection && return :cognitive_model
    environment_is_selection && return :environment
    return throw(
        ArgumentError(
            "model_selection_posterior takes sessions whose cognitive model or environment is a ModelSelection, but the cognitive model is $(describe_model(session_info.cognitive_model)) and $(describe_environment_of(session_info)).",
        ),
    )
end
function model_with_selection_of(session_info::SessionInfo, selection::Symbol)
    if selection === :cognitive_model
        session_info.cognitive_model isa ModelSelection && return selection
        throw(
            ArgumentError(
                "selection = :cognitive_model, but the cognitive model of the sessions is $(describe_model(session_info.cognitive_model)), which isn't a ModelSelection.",
            ),
        )
    elseif selection === :environment
        session_info.environment isa ModelSelection && return selection
        throw(
            ArgumentError(
                "selection = :environment, but $(describe_environment_of(session_info)), which isn't a ModelSelection.",
            ),
        )
    end
    return throw_unknown_selection(selection)
end
function model_with_selection_of(session_info::SessionInfo, selection)
    return throw_unknown_selection(selection)
end

"""
    throw_unknown_selection(selection)

Throw the `ArgumentError` of [`model_with_selection_of`](@ref) for a value of `selection`
which names neither model of the sessions.
"""
@noinline function throw_unknown_selection(selection)
    return throw(
        ArgumentError(
            "selection says which model of the sessions is the ModelSelection, :cognitive_model or :environment, or is nothing for the one that is, but it is $(repr(selection)).",
        ),
    )
end

"""
    describe_environment_of(session_info)

Return a description of the environment of the sessions of `session_info` for the errors of
[`model_with_selection_of`](@ref): that they have none, or what it is.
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
`:environment`, as [`model_with_selection_of`](@ref) gives it. Used by
[`model_selection_posterior`](@ref).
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
[`model_selection_posterior`](@ref).
"""
function selected_models_of(returned_value, model_with_selection::Symbol)
    return parameters_of_model(returned_value, model_with_selection).selected_model
end

"""
    check_returned_selected_models(returned_values, model_with_selection)

Throw an informative error if `returned_values`, the returned values of the samples of a
fit, has no samples, or doesn't have the parameter `selected_model` among the parameters of
the model that `model_with_selection` names in its first sample. Used by
[`model_selection_posterior`](@ref).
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
[`model_selection_posterior`](@ref).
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
