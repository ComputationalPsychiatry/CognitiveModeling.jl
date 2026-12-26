### STARTING A SIMULATION ###
"""
    merge_default_parameters(model, parameters)

Return `parameters` with the values from [`default_parameters`](@ref) of `model`, a
cognitive model or an environment model, and of its submodels, under their flat names, for
the parameters it doesn't have, if they provide defaults for them. Used by
[`simulate_session`](@ref), [`simulate_timestep`](@ref), [`InstantiatedModel`](@ref) and
fitted sessions.
"""
function merge_default_parameters(model::AbstractTimestepModel, parameters)
    return merge(collected_default_parameters(model), parameters)
end

### PASSING OUTPUTS BETWEEN THE MODEL AND THE ENVIRONMENT ###
"""
    check_names_fit(cognitive_model, environment, observation_map=nothing,
                    action_map=nothing)

Throw an informative error if `cognitive_model` and `environment` can't be simulated
together. Without a map, the outputs of each must be the inputs of the other in
[`attribute_names`](@ref): the observations the environment gives are the inputs in the
cognitive model's attributes, and the actions the cognitive model gives are the inputs in
the environment's attributes. With a [`NameMap`](@ref) for the observations or the actions,
the map must take names in the giver's attributes, and give exactly the names in the
receiver's attributes. Used by [`simulate_session`](@ref), [`simulate_session!`](@ref), and
[`SessionInfo`](@ref) for a session with an environment.
"""
function check_names_fit(
    cognitive_model::AbstractTimestepModel,
    environment::AbstractTimestepModel,
    observation_map=nothing,
    action_map=nothing,
)
    cognitive_attributes = check_type_attribute_names(
        attribute_names(cognitive_model), cognitive_model
    )
    environment_attributes = check_type_attribute_names(
        attribute_names(environment), environment
    )
    check_observation_names_fit(
        cognitive_model,
        environment,
        cognitive_attributes.inputs,
        environment_attributes.outputs,
        observation_map,
    )
    check_action_names_fit(
        cognitive_model,
        environment,
        cognitive_attributes.outputs,
        environment_attributes.inputs,
        action_map,
    )
    return nothing
end

"""
    check_observation_names_fit(cognitive_model, environment, cognitive_model_names,
                                environment_names, observation_map)
    check_action_names_fit(cognitive_model, environment, cognitive_model_names,
                           environment_names, action_map)

Throw an informative error if the observations `environment` gives, its outputs, don't fit
the inputs in the attributes of `cognitive_model`, or the actions `cognitive_model` gives,
its outputs, don't fit the inputs in the attributes of `environment`, as
[`check_names_fit`](@ref) describes, with or without a [`NameMap`](@ref). Used by
[`check_names_fit`](@ref).
"""
function check_observation_names_fit(
    cognitive_model, environment, cognitive_model_names, environment_names, ::Nothing
)
    if !same_names(cognitive_model_names, environment_names)
        throw(
            ArgumentError(
                "The attributes of $(describe_model(cognitive_model)) have the observations $cognitive_model_names as inputs, but $(describe_model(environment)) gives $environment_names. Without a map, the two must have the same observations in their attributes. A NameMap as observation_map can select and rename them.",
            ),
        )
    end
    return nothing
end

#Without a map, the actions the cognitive model gives must be the inputs in the environment's attributes. The method above is for the observations
function check_action_names_fit(
    cognitive_model, environment, cognitive_model_names, environment_names, ::Nothing
)
    if !same_names(cognitive_model_names, environment_names)
        throw(
            ArgumentError(
                "$(uppercasefirst(describe_model(cognitive_model))) gives the actions $cognitive_model_names, but the attributes of $(describe_model(environment)) have $environment_names as inputs. Without a map, the two must have the same actions in their attributes. A NameMap as action_map can select and rename them.",
            ),
        )
    end
    return nothing
end

#With a map, it must take observations the environment gives, and give exactly the inputs in the cognitive model's attributes
function check_observation_names_fit(
    cognitive_model,
    environment,
    cognitive_model_names,
    environment_names,
    ::NameMap{Tgiven,Treceived},
) where {Tgiven,Treceived}
    if !has_every_name(Tgiven, environment_names)
        throw(
            ArgumentError(
                "The observation_map takes the observations $Tgiven, but $(describe_model(environment)) gives $environment_names. A map can only take observations the environment gives.",
            ),
        )
    end
    if !same_names(Treceived, cognitive_model_names)
        throw(
            ArgumentError(
                "The observation_map gives the observations $Treceived, but the attributes of $(describe_model(cognitive_model)) have $cognitive_model_names as inputs. A map must give exactly the observations in the cognitive model's attributes.",
            ),
        )
    end
    return nothing
end

#With a map, it must take actions the cognitive model gives, and give exactly the inputs in the environment's attributes
function check_action_names_fit(
    cognitive_model,
    environment,
    cognitive_model_names,
    environment_names,
    ::NameMap{Tgiven,Treceived},
) where {Tgiven,Treceived}
    if !has_every_name(Tgiven, cognitive_model_names)
        throw(
            ArgumentError(
                "The action_map takes the actions $Tgiven, but $(describe_model(cognitive_model)) gives $cognitive_model_names. A map can only take actions the cognitive model gives.",
            ),
        )
    end
    if !same_names(Treceived, environment_names)
        throw(
            ArgumentError(
                "The action_map gives the actions $Treceived, but the attributes of $(describe_model(environment)) have $environment_names as inputs. A map must give exactly the actions in the environment's attributes.",
            ),
        )
    end
    return nothing
end
