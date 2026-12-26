### SIMULATING THE TIMESTEPS OF A SESSION ###
"""
    check_stopping_criterion_not_met(model, state, parameters)

Throw an informative error if [`stopping_criterion`](@ref) of `model` is already met with
`state` and `parameters`, before the first timestep, since no timestep can then run, and
return `false` otherwise. A criterion that must be masked, as [`must_be_masked`](@ref) says,
such as a traced `Bool` of a compiler like Reactant.jl, can't be checked, and is returned
instead, for the masking of the simulation or the session. Used for each model by
[`simulate_all_timesteps`](@ref), and by fitted sessions, where there is nothing to check
for an environment a session doesn't have.
"""
function check_stopping_criterion_not_met(model, state, parameters)
    criterion_met = stopping_criterion_is_met(stopping_criterion(model, state, parameters))
    must_be_masked(criterion_met) && return criterion_met
    if criterion_met
        throw(
            ArgumentError(
                "The stopping criterion of $(describe_model(model)) is already met before the first timestep, so no timestep can run. An InstantiatedModel whose stopping criterion is met starts again after reset!, and a fitted session needs parameters, and priors, under which it isn't met before the first timestep.",
            ),
        )
    end
    return false
end

#Its own function, which isn't inlined, so that it is compiled for the types that the vectors have when the simulation ends. Inside the loop over the timesteps a vector of saved values can be one of two types, where Enzyme.jl's forward mode with runtime activity threw an IllegalTypeAnalysisException on the resize!
"""
    shorten_saved_vectors!(storage, n_timesteps)

Shorten each vector in `storage`, the vectors with what a simulation saved, to its first
`n_timesteps` elements. Used by [`simulation_if_stopped_before_timestep`](@ref).
"""
@noinline function shorten_saved_vectors!(storage, n_timesteps)
    map_saved(vector -> resize!(vector, n_timesteps), storage)
    return nothing
end

#Ends the simulation when a stopping criterion is met after a timestep, and is inlined, since a call on every timestep makes the loop slower
"""
    simulation_if_stopped_before_timestep(timestep_values, t, storage, keeps_last_values,
                                          who_starts, cognitive_model, environment,
                                          cognitive_parameters, environment_parameters,
                                          save_cognitive_trajectories,
                                          save_environment_trajectories, observation_map,
                                          action_map, rng, timestep_sizes, n_steps)

Return what [`simulate_remaining_timesteps`](@ref) returns when the
[`stopping_criterion`](@ref) of either model is met after timestep `t - 1`, whose values are
`timestep_values`, so that the simulation ends before timestep `t`, and `nothing` when it
goes on. The simulation keeps the timesteps before `t`, and its last record is that of
timestep `t - 1`. A criterion that must be masked, as [`must_be_masked`](@ref) says,
continues the simulation with [`simulate_remaining_timesteps_masked`](@ref) from timestep
`t` instead. Used by `simulate_remaining_timesteps`.
"""
@inline function simulation_if_stopped_before_timestep(
    timestep_values,
    t,
    storage,
    keeps_last_values,
    who_starts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_sizes,
    n_steps,
)
    #Whether the stopping criterion of either model is met after the timestep. Without a criterion in either model, nothing is checked
    criterion_met = stopping_criterion_is_met(
        stopping_criterion_of_either_model(
            cognitive_model,
            environment,
            timestep_values,
            cognitive_parameters,
            environment_parameters,
        ),
    )

    #A criterion that must be masked can't be branched on, so the remaining timesteps are masked
    if must_be_masked(criterion_met)
        return simulate_remaining_timesteps_masked(
            storage,
            masking_before_timestep(timestep_values, t),
            t,
            who_starts,
            cognitive_model,
            environment,
            cognitive_parameters,
            environment_parameters,
            save_cognitive_trajectories,
            save_environment_trajectories,
            observation_map,
            action_map,
            rng,
            timestep_sizes,
            n_steps,
        )
    end

    #A criterion that is met ends the simulation, which keeps only the timesteps that were simulated
    if criterion_met
        shorten_saved_vectors!(storage, t - 1)
        return (;
            storage,
            last_kept_values=kept_values(keeps_last_values, timestep_values),
            n_timesteps=t - 1,
            parameters_valid=true,
            last_record=record_of_timestep(
                timestep_values.parameters_valid_of_each_model, t - 1
            ),
            masked=Val(false),
        )
    end
    return nothing
end

#Its own function, so that it is compiled for the types of the values of the first timestep
"""
    simulate_remaining_timesteps(storage, timestep_values, who_starts, cognitive_model,
                                 environment, cognitive_parameters, environment_parameters,
                                 save_cognitive_trajectories, save_environment_trajectories,
                                 observation_map, action_map, rng, timestep_sizes, n_steps,
                                 keeps_last_values::Val)

Simulate the timesteps after the first, whose values are `timestep_values`, and return what
[`simulate_all_timesteps`](@ref) returns. The simulation stops before `n_steps` timesteps if
[`stopping_criterion`](@ref) of either model is met after a timestep, as
[`simulation_if_stopped_before_timestep`](@ref) checks. It also stops when the parameters of
either model turn invalid on a timestep, which is left out. From the first timestep whose
stopping criterion or `parameters_valid` must be masked, as [`flag_must_be_masked`](@ref)
says, the simulation continues with [`simulate_remaining_timesteps_masked`](@ref) instead.
The record of the last timestep that was simulated comes from [`record_of_timestep`](@ref)
when the simulation ends. Used by [`simulate_all_timesteps`](@ref).
"""
function simulate_remaining_timesteps(
    storage,
    timestep_values,
    who_starts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_sizes,
    n_steps,
    keeps_last_values::Val,
)

    #A simulation of one timestep ends after it, with the record of that timestep
    if n_steps == 1
        return (;
            storage,
            last_kept_values=kept_values(keeps_last_values, timestep_values),
            n_timesteps=1,
            parameters_valid=true,
            last_record=record_of_timestep(
                timestep_values.parameters_valid_of_each_model, 1
            ),
            masked=Val(false),
        )
    end

    #Stop before the second timestep if the stopping criterion of either model is met after the first
    stopped_simulation = simulation_if_stopped_before_timestep(
        timestep_values,
        2,
        storage,
        keeps_last_values,
        who_starts,
        cognitive_model,
        environment,
        cognitive_parameters,
        environment_parameters,
        save_cognitive_trajectories,
        save_environment_trajectories,
        observation_map,
        action_map,
        rng,
        timestep_sizes,
        n_steps,
    )
    stopped_simulation === nothing || return stopped_simulation

    #Loop through timesteps
    for t in 2:n_steps

        #The values to continue from if this timestep turns invalid, for a caller that continues, and for masking from this timestep
        values_before = kept_values(keeps_last_values, timestep_values)
        previous_timestep_values = timestep_values

        #Simulate the timestep, starting from the values of the one before
        timestep_values = simulate_timestep_both_models(
            who_starts,
            cognitive_model,
            environment,
            cognitive_parameters,
            environment_parameters,
            save_cognitive_trajectories,
            save_environment_trajectories,
            observation_map,
            action_map,
            rng,
            size_of_timestep(timestep_sizes, t),
            previous_timestep_values,
        )

        #A flag that must be masked can't be branched on, so this timestep is counted as the masking loop counts it, which masks the remaining ones
        if flag_must_be_masked(timestep_values.parameters_valid)
            return simulate_remaining_timesteps_masked(
                store_timestep_values!(storage, timestep_values.saved, t),
                masking_after_timestep(
                    previous_timestep_values,
                    timestep_values,
                    t,
                    selected_model_of_either_had_stopped(
                        cognitive_model,
                        environment,
                        previous_timestep_values,
                        timestep_values,
                        cognitive_parameters,
                        environment_parameters,
                    ),
                ),
                t + 1,
                who_starts,
                cognitive_model,
                environment,
                cognitive_parameters,
                environment_parameters,
                save_cognitive_trajectories,
                save_environment_trajectories,
                observation_map,
                action_map,
                rng,
                timestep_sizes,
                n_steps,
            )
        end

        #Stop if the parameters of either model turned invalid, and leave this timestep out. When the model that either model selected had stopped before the timestep, the simulation ends as when a stopping criterion is met, and the parameters count as valid
        if !parameters_are_valid(timestep_values.parameters_valid)
            map_saved(vector -> resize!(vector, t - 1), storage)
            return (;
                storage,
                last_kept_values=values_before,
                n_timesteps=t - 1,
                parameters_valid=selected_model_of_either_had_stopped(
                    cognitive_model,
                    environment,
                    previous_timestep_values,
                    timestep_values,
                    cognitive_parameters,
                    environment_parameters,
                ),
                last_record=record_of_timestep(
                    timestep_values.parameters_valid_of_each_model, t
                ),
                masked=Val(false),
            )
        end

        #Store what the timestep saved
        storage = store_timestep_values!(storage, timestep_values.saved, t)

        #Stop before the next timestep if the stopping criterion of either model is met after this one
        if t < n_steps
            stopped_simulation = simulation_if_stopped_before_timestep(
                timestep_values,
                t + 1,
                storage,
                keeps_last_values,
                who_starts,
                cognitive_model,
                environment,
                cognitive_parameters,
                environment_parameters,
                save_cognitive_trajectories,
                save_environment_trajectories,
                observation_map,
                action_map,
                rng,
                timestep_sizes,
                n_steps,
            )
            stopped_simulation === nothing || return stopped_simulation
        end
    end

    #Return what was stored, and the values of the last timestep for continuing from
    return (;
        storage,
        last_kept_values=kept_values(keeps_last_values, timestep_values),
        n_timesteps=n_steps,
        parameters_valid=true,
        last_record=record_of_timestep(
            timestep_values.parameters_valid_of_each_model, n_steps
        ),
        masked=Val(false),
    )
end

"""
    simulate_all_timesteps(previous_timestep_values, who_starts, cognitive_model,
                           environment, cognitive_parameters, environment_parameters,
                           save_cognitive_trajectories, save_environment_trajectories,
                           observation_map, action_map, rng, timestep_sizes, n_steps,
                           keeps_last_values::Val=Val(true))

Simulate up to `n_steps` timesteps starting from `previous_timestep_values`, and return in a
`NamedTuple` the vectors with what the simulated timesteps saved, under `storage`, the
values of the last timestep that was kept, under `last_kept_values`, the number of timesteps
that were kept, under `n_timesteps`, whether the parameters of both models stayed valid,
under `parameters_valid`, under `last_record` the record of the last timestep that was
simulated, from [`record_of_timestep`](@ref) with the timestep's number, and under `masked`
whether the simulation was masked, as `Val(true)` or `Val(false)`. The simulation stops
before `n_steps` timesteps if [`stopping_criterion`](@ref) of either model is met, and none
can be simulated if it is met already, which [`check_stopping_criterion_not_met`](@ref)
makes an error. The simulation also stops when the parameters of either model turn invalid,
and that timestep is left out, so that it is the last one simulated but not the last one
kept. When the model that either model selected on that timestep had stopped before it, as
[`selected_model_of_either_had_stopped`](@ref) says, the parameters count as valid. The
vectors start with the first timestep: what is saved from before it, the initial timestep,
is collected by the caller, with [`collect_initial_timestep_values`](@ref), before the first
timestep is simulated, since a timestep can change a state in place.

A flag that must be masked, as [`flag_must_be_masked`](@ref) says, such as a traced Bool of
a compiler like Reactant.jl, can't be branched on. From the first timestep with such a
`parameters_valid` or stopping criterion, the simulation is masked instead of stopped, with
[`simulate_remaining_timesteps_masked`](@ref): every timestep is simulated and stored, and
`n_timesteps`, `parameters_valid` and `last_record` say where the simulation ended, while
`last_kept_values` is `nothing`. A stopping criterion that must be masked and is met before
the first timestep isn't an error, but leaves no timestep kept.

`previous_timestep_values` and the last values kept are those of a timestep: the state and
the action of the cognitive model, and under `environment` the state and the observation of
the environment, each in its own names. When no timestep was kept, the last values kept are
those of the first timestep, which turned invalid. The vectors are arranged as
[`map_saved`](@ref) arranges them, with what `save_cognitive_trajectories` and
`save_environment_trajectories` select.

[`simulate_session!`](@ref) continues from the values of the last timestep instead of from
what was saved, because what is saved of a state can be a selection or a copy of it, and
because the next simulation can change a state in place. Used by [`simulate_session`](@ref)
and [`simulate_session!`](@ref).
"""
function simulate_all_timesteps(
    previous_timestep_values,
    who_starts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_sizes,
    n_steps,
    keeps_last_values::Val=Val(true),
)

    #The first timestep sets the types of the storage, so there must be at least one
    n_steps >= 1 || throw(ArgumentError("n_steps must be at least 1, but it is $n_steps."))

    #A vector of timestep sizes must have one size for each timestep
    if timestep_sizes isa AbstractVector && length(timestep_sizes) != n_steps
        throw(
            DimensionMismatch(
                "timestep_sizes must have one size for each timestep, but it has $(length(timestep_sizes)) sizes and n_steps is $n_steps.",
            ),
        )
    end

    #No timestep can be simulated when the stopping criterion of either model is met already. A criterion that must be masked can't be checked, and ends a masked simulation before its first timestep instead
    stopped_before_first =
        check_stopping_criterion_not_met(
            environment, previous_timestep_values.environment.state, environment_parameters
        ) | check_stopping_criterion_not_met(
            cognitive_model, previous_timestep_values.state, cognitive_parameters
        )

    #Simulate the first timestep outside the loop, since its inputs can have other types than all the rest
    timestep_values = simulate_timestep_both_models(
        who_starts,
        cognitive_model,
        environment,
        cognitive_parameters,
        environment_parameters,
        save_cognitive_trajectories,
        save_environment_trajectories,
        observation_map,
        action_map,
        rng,
        size_of_timestep(timestep_sizes, 1),
        previous_timestep_values,
    )

    #Initialize storage for the trajectories that are saved, which start with the first timestep
    storage = initialize_all_storage(timestep_values.saved, n_steps)

    #Nothing can branch on a flag that a compiler traces, so the remaining timesteps are masked when the flag of the first timestep or the stopping criterion before it must be masked
    if flag_must_be_masked(timestep_values.parameters_valid) |
        must_be_masked(stopped_before_first)
        return simulate_remaining_timesteps_masked(
            storage,
            masking_after_first_timestep(
                timestep_values,
                stopped_before_first,
                selected_model_of_either_had_stopped(
                    cognitive_model,
                    environment,
                    previous_timestep_values,
                    timestep_values,
                    cognitive_parameters,
                    environment_parameters,
                ),
            ),
            2,
            who_starts,
            cognitive_model,
            environment,
            cognitive_parameters,
            environment_parameters,
            save_cognitive_trajectories,
            save_environment_trajectories,
            observation_map,
            action_map,
            rng,
            timestep_sizes,
            n_steps,
        )
    end

    #Stop if the parameters of either model turned invalid on the first timestep, which is left out. The storage still gets the types of its values. When the model that either model selected had stopped before the timestep, the simulation ends as when a stopping criterion is met, and the parameters count as valid
    if !parameters_are_valid(timestep_values.parameters_valid)
        map_saved(vector -> resize!(vector, 0), storage)
        return (;
            storage,
            last_kept_values=kept_values(keeps_last_values, timestep_values),
            n_timesteps=0,
            parameters_valid=selected_model_of_either_had_stopped(
                cognitive_model,
                environment,
                previous_timestep_values,
                timestep_values,
                cognitive_parameters,
                environment_parameters,
            ),
            last_record=record_of_timestep(
                timestep_values.parameters_valid_of_each_model, 1
            ),
            masked=Val(false),
        )
    end

    #Simulate the remaining timesteps
    return simulate_remaining_timesteps(
        storage,
        timestep_values,
        who_starts,
        cognitive_model,
        environment,
        cognitive_parameters,
        environment_parameters,
        save_cognitive_trajectories,
        save_environment_trajectories,
        observation_map,
        action_map,
        rng,
        timestep_sizes,
        n_steps,
        keeps_last_values,
    )
end
