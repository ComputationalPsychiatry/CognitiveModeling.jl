### THE VALUES OF A TIMESTEP ###
"""
    size_of_timestep(timestep_sizes, t)

Return the size of timestep `t`. A vector has one size for each timestep, and anything else
is the size of all of them. Used on each timestep, by the simulation loop and by fitted
sessions.
"""
function size_of_timestep(timestep_sizes::AbstractVector, t)
    return timestep_sizes[t]
end

function size_of_timestep(timestep_size, t)
    return timestep_size
end

#Its own function, so that the compiler can split the call when an output can have two types, like an observation with an entry that is sometimes NoValue. What follows from an output, its values as the other model has them and the distributions to save, is made here from it, since the compiler would otherwise count their types as if they could differ from those of the output
"""
    collect_timestep_values(environment_output, cognitive_output, environment_observation,
                            action, observation_map, action_map, cognitive_model,
                            environment, save_cognitive_trajectories,
                            save_environment_trajectories)

Collect the values of a timestep in a `NamedTuple`: the state and the action of the
cognitive model, and under `environment` the state and the observation of the environment,
which the next timestep starts from, whether the parameters of both models are valid, under
`parameters_valid`, whether those of each are, under `parameters_valid_of_each_model`, from
[`parameters_valid_of_each_model`](@ref), and under `saved` what
`save_cognitive_trajectories` and `save_environment_trajectories` select, as
[`map_saved`](@ref) arranges them.

Each side has the values in its own names: `environment_observation` is the observation as
the environment gave it, which the cognitive model receives as `observation_map` passes it
on, and `action` is the action as the cognitive model gave it, which the environment
receives as `action_map` passes it on. The two differ when a [`NameMap`](@ref) selects or
renames them. Used by [`simulate_timestep_both_models`](@ref).
"""
function collect_timestep_values(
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
    #Whether the parameters of both models are valid on this timestep
    parameters_valid = combine_parameters_valid(
        cognitive_output.parameters_valid, environment_output.parameters_valid
    )

    return (;
        state=cognitive_output.new_state,
        action,
        environment=environment_values(
            environment_output.new_state, environment_observation
        ),
        parameters_valid,
        parameters_valid_of_each_model=parameters_valid_of_each_model(
            parameters_valid, cognitive_output, environment_output
        ),
        saved=(;
            states=select_state_to_save(
                cognitive_model,
                cognitive_output.new_state,
                state_selection(save_cognitive_trajectories),
            ),
            observations=select_names(
                map_names(environment_observation, observation_map),
                input_selection(save_cognitive_trajectories),
            ),
            actions=select_names(action, output_selection(save_cognitive_trajectories)),
            action_distributions=select_names(
                distributions_of_outputs(cognitive_output, action),
                output_distribution_selection(save_cognitive_trajectories),
            ),
            environment=(;
                states=select_state_to_save(
                    environment,
                    environment_output.new_state,
                    state_selection(save_environment_trajectories),
                ),
                observations=select_names(
                    environment_observation, output_selection(save_environment_trajectories)
                ),
                actions=select_names(
                    map_names(action, action_map),
                    input_selection(save_environment_trajectories),
                ),
                observation_distributions=select_names(
                    distributions_of_outputs(environment_output, environment_observation),
                    output_distribution_selection(save_environment_trajectories),
                ),
            ),
        ),
    )
end

"""
    parameters_valid_of_each_model(parameters_valid, cognitive_output, environment_output)

Return whether the parameters of each model stayed valid on a timestep, for its record from
[`record_of_timestep`](@ref): the cognitive model's under `cognitive_model` and the
environment's under `environment`. `parameters_valid` is the flag of both models together,
and with [`ValidByDefault`](@ref), when no timestep can turn invalid, `nothing` is returned
instead, so that no record is made. Used by [`collect_timestep_values`](@ref).
"""
parameters_valid_of_each_model(::ValidByDefault, _, _) = nothing
function parameters_valid_of_each_model(
    parameters_valid, cognitive_output, environment_output
)
    return (;
        cognitive_model=parameters_are_valid(cognitive_output.parameters_valid),
        environment=parameters_are_valid(environment_output.parameters_valid),
    )
end

#Only the number of the timestep and the flags of the models are kept. What a model gave on a timestep that turned invalid isn't: it can be anything, and the states from before the first timestep can have other types than later ones, such as the selected model of a selection per timestep
"""
    record_of_timestep(parameters_valid_of_each_model, t)

Return what a simulation returns as `last_timestep` for timestep `t`: its number, under
`timestep`, and whether the parameters of each model stayed valid on it, from what
[`parameters_valid_of_each_model`](@ref) gave for the timestep, with the cognitive model's
under `parameters_valid` and the environment's under `environment`. When no timestep can
turn invalid, which it says with `nothing`, `nothing` is returned instead. Used by the
simulation loops when a simulation ends.
"""
record_of_timestep(::Nothing, t) = nothing
function record_of_timestep(parameters_valid_of_each_model::NamedTuple, t)
    return (;
        timestep=t,
        parameters_valid=parameters_valid_of_each_model.cognitive_model,
        environment=(; parameters_valid=parameters_valid_of_each_model.environment),
    )
end

"""
    kept_values(keeps_last_values::Val, timestep_values)

Return `timestep_values`, the values of the last timestep that was kept, when
`keeps_last_values` is `Val(true)`, for [`simulate_session!`](@ref), which continues from
them, and `nothing` otherwise, for [`simulate_session`](@ref), which doesn't. Used by the
simulation loops.
"""
kept_values(::Val{true}, timestep_values) = timestep_values
kept_values(::Val{false}, timestep_values) = nothing

#A call of its own, so that an observation which can have two types, like one with an entry that is sometimes NoValue, gives one of two NamedTuples with concrete fields, as the call is split by type
"""
    environment_values(state, observation)

Return the values of a timestep that the environment continues from, its state and its
observation, in a `NamedTuple`. Used by [`collect_timestep_values`](@ref).
"""
environment_values(state, observation) = (; state, observation)

"""
    collect_initial_timestep_values(save_initial_timestep::Val,
                                    previous_timestep_values, cognitive_model,
                                    environment, observation_map, action_map,
                                    save_cognitive_trajectories,
                                    save_environment_trajectories)

Return what is saved from before the first timestep, the initial timestep, arranged as the
`saved` values of [`collect_timestep_values`](@ref), or `nothing` when
`save_initial_timestep` is `Val(false)`.

The observation and the action are the previous ones, as each side receives them, the
output distributions are [`NoInitialValue`](@ref) for every output, since none was
given yet, and the states are the states before the first timestep. They must be saved
before the first timestep is simulated, since it can change a state in place. Used by
[`simulate_session`](@ref).
"""
function collect_initial_timestep_values(
    ::Val{false},
    previous_timestep_values,
    cognitive_model,
    environment,
    observation_map,
    action_map,
    save_cognitive_trajectories,
    save_environment_trajectories,
)
    return nothing
end

function collect_initial_timestep_values(
    ::Val{true},
    previous_timestep_values,
    cognitive_model,
    environment,
    observation_map,
    action_map,
    save_cognitive_trajectories,
    save_environment_trajectories,
)
    return (;
        states=select_state_to_save(
            cognitive_model,
            previous_timestep_values.state,
            state_selection(save_cognitive_trajectories),
        ),
        observations=select_names(
            map_names(previous_timestep_values.environment.observation, observation_map),
            input_selection(save_cognitive_trajectories),
        ),
        actions=select_names(
            previous_timestep_values.action, output_selection(save_cognitive_trajectories)
        ),
        action_distributions=select_names(
            output_before_first_timestep(cognitive_model),
            output_distribution_selection(save_cognitive_trajectories),
        ),
        environment=(;
            states=select_state_to_save(
                environment,
                previous_timestep_values.environment.state,
                state_selection(save_environment_trajectories),
            ),
            observations=select_names(
                previous_timestep_values.environment.observation,
                output_selection(save_environment_trajectories),
            ),
            actions=select_names(
                map_names(previous_timestep_values.action, action_map),
                input_selection(save_environment_trajectories),
            ),
            observation_distributions=select_names(
                output_before_first_timestep(environment),
                output_distribution_selection(save_environment_trajectories),
            ),
        ),
    )
end
