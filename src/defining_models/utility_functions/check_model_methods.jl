### CHECKING A MODEL'S OWN METHODS ###
"""
    check_type_attribute_names(attributes, model)

Return `attributes` if it is the [`ModelAttributes`](@ref) that a method of
[`attribute_names`](@ref) must return, and throw an informative error otherwise. `model` is
the model or the submodel whose method returned it. Used wherever the names of a model are
read: by the checks of simulations, instantiated models, `SaveTrajectories` and fitted
sessions, and by the display of a model.
"""
function check_type_attribute_names(attributes::ModelAttributes, ::AbstractSubmodel)
    return attributes
end

function check_type_attribute_names(attributes, model::AbstractSubmodel)
    return error(
        "The attribute_names method of $(describe_model(model)) must return a ModelAttributes, but it returned a value of type $(typeof(attributes)).",
    )
end

"""
    check_model_output(output, model)

Return `output` if it is the `ModelOutput` that a `timestep_model` method of `model` must
return, and throw an error otherwise. Used on each timestep of [`simulate_session`](@ref),
[`simulate_session!`](@ref), [`simulate_timestep`](@ref), [`simulate_timestep!`](@ref) and
fitted sessions.
"""
function check_model_output(output::ModelOutput, ::AbstractTimestepModel)
    return output
end

#Untyped, so that there is always a method, whatever the model is inferred as
function check_model_output(output, model)
    return error(
        "The timestep_model method of $(describe_model(model)) must return a CognitiveModeling.ModelOutput, but it returned a value of type $(typeof(output)).",
    )
end

"""
    has_own_attribute_names(model)

Return whether `model`, a model or a submodel, has its own method of
[`attribute_names`](@ref), instead of the fallback which throws. Used by the display of a
model, which shows one without a method of its own as `not specified`.
"""
function has_own_attribute_names(model::AbstractSubmodel)
    method_signature = which(attribute_names, (typeof(model),)).sig
    return method_signature != Tuple{typeof(attribute_names),AbstractSubmodel}
end

"""
    has_own_stopping_criterion(model)

Return whether `model`, a cognitive model or an environment model, has its own method of
[`stopping_criterion`](@ref), instead of the default, which returns
[`NoStoppingCriterion`](@ref). Used by
[`warn_of_stopping_criteria_without_invalid_timestep`](@ref).
"""
function has_own_stopping_criterion(model::AbstractTimestepModel)
    method_signature = which(stopping_criterion, (typeof(model), Any, Any)).sig
    return method_signature !=
           Tuple{typeof(stopping_criterion),AbstractTimestepModel,Any,Any}
end

"""
    has_own_invalid_timestep(model)

Return whether `model`, a cognitive model or an environment model, has its own method of
[`invalid_timestep`](@ref), instead of the default, which calls [`timestep_model`](@ref).
Used by [`warn_of_stopping_criteria_without_invalid_timestep`](@ref).
"""
function has_own_invalid_timestep(model::AbstractTimestepModel)
    method_signature = which(invalid_timestep, (typeof(model), ModelContext)).sig
    return method_signature !=
           Tuple{typeof(invalid_timestep),AbstractTimestepModel,ModelContext}
end
