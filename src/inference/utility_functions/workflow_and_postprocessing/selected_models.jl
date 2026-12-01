## The selected models of fitted sessions, read from the returned values of a fit ##

"""
    selection_of_sessions(cognitive_model)

Return `cognitive_model`, the cognitive model of fitted sessions, when it is a
[`ModelSelection`](@ref), and throw an informative error otherwise. Used by
[`posterior_model_probabilities`](@ref).
"""
selection_of_sessions(selection::ModelSelection) = selection
function selection_of_sessions(cognitive_model)
    return throw(
        ArgumentError(
            "posterior_model_probabilities takes sessions whose cognitive model is a ModelSelection, but it is $(describe_model(cognitive_model)).",
        ),
    )
end

"""
    check_returned_selected_models(returned_values)

Throw an informative error if `returned_values`, the returned values of the samples of a
fit, has no samples, or doesn't have the parameter `selected_model` among the parameters of
the cognitive model in its first sample. Used by [`posterior_model_probabilities`](@ref).
"""
function check_returned_selected_models(returned_values::AbstractMatrix)
    isempty(returned_values) && throw(
        ArgumentError("There are no returned values to read the selected models from.")
    )
    returned_value = first(returned_values)
    if !(
        returned_value isa NamedTuple &&
        hasproperty(returned_value, :cognitive_parameters) &&
        hasproperty(returned_value.cognitive_parameters, :selected_model)
    )
        throw(
            ArgumentError(
                "The returned values must be what the model of the fitted sessions returns for each sample, as full_model, multiple_sessions_model or session_model make it, with the parameter selected_model among the parameters of the cognitive model, but they are of type $(typeof(returned_value)).",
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
[`posterior_model_probabilities`](@ref).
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
