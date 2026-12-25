### SIMULATING A TIMESTEP OF BOTH MODELS ###
#Always inlined, because a call here makes the loop several times slower
"""
    simulate_timestep_both_models(::EnvironmentStarts, cognitive_model, environment,
                         cognitive_parameters, environment_parameters,
                         save_cognitive_trajectories, save_environment_trajectories,
                         observation_map, action_map, rng, timestep_size, previous)

Simulate a timestep where the environment moves first, starting from `previous`, the values
of the timestep before, and return its values, from [`collect_timestep_values`](@ref). Used
by [`simulate_all_timesteps`](@ref) and [`simulate_remaining_timesteps`](@ref).
"""
@inline function simulate_timestep_both_models(
    ::EnvironmentStarts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_size,
    previous,
)

    #The environment receives the previous action as action_map passes it on
    previous_environment_action = map_names(previous.action, action_map)

    #Update the environment
    environment_output = check_model_output(
        @inline(
            timestep_model(
                environment,
                ModelContext(
                    previous_environment_action,
                    previous.environment.state,
                    previous.environment.observation,
                    environment_parameters,
                    timestep_size,
                    rng,
                    EnvironmentStarts(),
                ),
            )
        ),
        environment,
    )

    #Sample observation
    environment_observation = sample_output(rng, environment_output)

    #The cognitive model receives the observation as observation_map passes it on
    observation = map_names(environment_observation, observation_map)

    #Update the cognitive model
    cognitive_output = check_model_output(
        @inline(
            timestep_model(
                cognitive_model,
                ModelContext(
                    observation,
                    previous.state,
                    previous.action,
                    cognitive_parameters,
                    timestep_size,
                    rng,
                    EnvironmentStarts(),
                ),
            )
        ),
        cognitive_model,
    )

    #Sample action
    action = sample_output(rng, cognitive_output)

    return collect_timestep_values(
        environment_output,
        cognitive_output,
        environment_observation,
        action,
        observation_map,
        action_map,
        cognitive_model,
        environment,
        save_cognitive_trajectories,
        save_environment_trajectories,
    )
end

#Always inlined, because a call here makes the loop several times slower
"""
    simulate_timestep_both_models(::AgentStarts, cognitive_model, environment,
                         cognitive_parameters, environment_parameters,
                         save_cognitive_trajectories, save_environment_trajectories,
                         observation_map, action_map, rng, timestep_size, previous)

Simulate a timestep where the agent moves first, starting from `previous`, the values of the
timestep before, and return its values, from [`collect_timestep_values`](@ref). Used by
[`simulate_all_timesteps`](@ref) and [`simulate_remaining_timesteps`](@ref).
"""
@inline function simulate_timestep_both_models(
    ::AgentStarts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_size,
    previous,
)

    #The cognitive model receives the previous observation as observation_map passes it on
    previous_observation = map_names(previous.environment.observation, observation_map)

    #Update the cognitive model
    cognitive_output = check_model_output(
        @inline(
            timestep_model(
                cognitive_model,
                ModelContext(
                    previous_observation,
                    previous.state,
                    previous.action,
                    cognitive_parameters,
                    timestep_size,
                    rng,
                    AgentStarts(),
                ),
            )
        ),
        cognitive_model,
    )

    #Sample action
    action = sample_output(rng, cognitive_output)

    #The environment receives the action as action_map passes it on
    environment_action = map_names(action, action_map)

    #Update the environment
    environment_output = check_model_output(
        @inline(
            timestep_model(
                environment,
                ModelContext(
                    environment_action,
                    previous.environment.state,
                    previous.environment.observation,
                    environment_parameters,
                    timestep_size,
                    rng,
                    AgentStarts(),
                ),
            )
        ),
        environment,
    )

    #Sample observation
    environment_observation = sample_output(rng, environment_output)

    return collect_timestep_values(
        environment_output,
        cognitive_output,
        environment_observation,
        action,
        observation_map,
        action_map,
        cognitive_model,
        environment,
        save_cognitive_trajectories,
        save_environment_trajectories,
    )
end
