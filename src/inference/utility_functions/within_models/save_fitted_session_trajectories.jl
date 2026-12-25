### SAVING WHAT A FITTED SESSION RETURNS ###

"""
    select_timestep_values_to_save(session_info, timestep_values)

Return what a session saves of the values of one timestep, or of where it starts, as the
`SaveTrajectories` of `session_info` select it, arranged as the session returns it: the
cognitive model's `states`, `observations`, `actions` and `action_distributions`, and with
an environment its `states`, `observations`, `actions` and `observation_distributions` under
`environment`, as [`map_saved`](@ref) arranges them. `timestep_values` has the cognitive
model's `state`, `observation`, `action` and `action_distribution`, with the `no_output` it
gave under `no_action`, and under `environment` the environment's `state`, `observation`,
`action` and `observation_distribution`, with the `no_output` it gave under
`no_observation`, each in its own names. Used by fitted sessions, on every timestep.
"""
function select_timestep_values_to_save(
    session_info::SessionInfo{<:Any,NoEnvironment}, timestep_values
)
    return select_cognitive_timestep_values_to_save(
        session_info.cognitive_model,
        timestep_values,
        session_info.save_cognitive_trajectories,
    )
end

function select_timestep_values_to_save(
    session_info::SessionInfo{<:Any,<:AbstractTimestepModel}, timestep_values
)
    return merge(
        select_cognitive_timestep_values_to_save(
            session_info.cognitive_model,
            timestep_values,
            session_info.save_cognitive_trajectories,
        ),
        build_named_entry(
            Val(:environment),
            select_environment_timestep_values_to_save(
                session_info.environment,
                timestep_values.environment,
                session_info.save_environment_trajectories,
            ),
        ),
    )
end

"""
    select_cognitive_timestep_values_to_save(cognitive_model, timestep_values,
                                             save_trajectories)
    select_environment_timestep_values_to_save(environment, environment_timestep_values,
                                               save_trajectories)

Return what `save_trajectories` selects of one model's part of the values of a timestep: the
`states`, `observations`, `actions` and `action_distributions` of the cognitive model, or
the `states`, `observations`, `actions` and `observation_distributions` of the environment,
from the values of the environment alone. The observation and the action can have one of
two types, so they go in through [`build_named_entry`](@ref). Used by
[`select_timestep_values_to_save`](@ref).
"""
function select_cognitive_timestep_values_to_save(
    cognitive_model, timestep_values, save_trajectories
)
    return merge(
        (;
            states=select_state_to_save(
                cognitive_model, timestep_values.state, state_selection(save_trajectories)
            ),
        ),
        build_named_entry(
            Val(:observations),
            select_names(timestep_values.observation, input_selection(save_trajectories)),
        ),
        build_named_entry(
            Val(:actions),
            select_names(timestep_values.action, output_selection(save_trajectories)),
        ),
        (;
            action_distributions=select_distributions_to_save(
                timestep_values.action_distribution,
                timestep_values.no_action,
                output_distribution_selection(save_trajectories),
            ),
        ),
    )
end

function select_environment_timestep_values_to_save(
    environment, environment_timestep_values, save_trajectories
)
    return merge(
        (;
            states=select_state_to_save(
                environment,
                environment_timestep_values.state,
                state_selection(save_trajectories),
            ),
        ),
        build_named_entry(
            Val(:observations),
            select_names(
                environment_timestep_values.observation, output_selection(save_trajectories)
            ),
        ),
        build_named_entry(
            Val(:actions),
            select_names(
                environment_timestep_values.action, input_selection(save_trajectories)
            ),
        ),
        (;
            observation_distributions=select_distributions_to_save(
                environment_timestep_values.observation_distribution,
                environment_timestep_values.no_observation,
                output_distribution_selection(save_trajectories),
            ),
        ),
    )
end

"""
    select_initial_timestep_values_to_save(save_initial_timestep::Val, session_info,
                                           previous)

Return what a session saves from before the first timestep, the initial timestep, when
`save_initial_timestep` is `Val(true)`, and `nothing` otherwise. `previous` has the values
that the first timestep starts from, arranged as those of a timestep. The distributions of
the initial timestep are [`NoInitialValue`](@ref) for every output of each model, since
none was given yet. Used by fitted sessions, before their first timestep runs.
"""
function select_initial_timestep_values_to_save(
    ::Val{true}, session_info::SessionInfo{<:Any,NoEnvironment}, previous
)
    cognitive_model = session_info.cognitive_model

    #No action distribution was given before the first timestep
    return select_timestep_values_to_save(
        session_info,
        merge(
            previous,
            (;
                action_distribution=output_before_first_timestep(cognitive_model),
                no_action=EveryOutputGiven(),
            ),
        ),
    )
end

function select_initial_timestep_values_to_save(
    ::Val{true}, session_info::SessionInfo{<:Any,<:AbstractTimestepModel}, previous
)
    cognitive_model = session_info.cognitive_model

    #No observation distribution was given before the first timestep
    environment_timestep_values = merge(
        previous.environment,
        (;
            observation_distribution=output_before_first_timestep(session_info.environment),
            no_observation=EveryOutputGiven(),
        ),
    )

    #Nor an action distribution
    return select_timestep_values_to_save(
        session_info,
        merge(
            previous,
            (;
                action_distribution=output_before_first_timestep(cognitive_model),
                no_action=EveryOutputGiven(),
                environment=environment_timestep_values,
            ),
        ),
    )
end
function select_initial_timestep_values_to_save(
    ::Val{false}, session_info::SessionInfo, previous
)
    return nothing
end

"""
    with_empty_environment_trajectories(saved_trajectories)

Return `saved_trajectories`, the [`SessionTrajectories`](@ref) of a session without an
environment, with trajectories of an environment whose vectors hold an empty `NamedTuple`
for each saved timestep, and the same in its initial timestep when it has one, for a session
which has an environment but didn't include it, so that every session with an environment
returns trajectories of an environment, since the model's return otherwise has two types.
Used by fitted sessions.
"""
function with_empty_environment_trajectories(saved_trajectories::SessionTrajectories)
    empty_vector = fill((;), length(saved_trajectories.states))
    return SessionTrajectories(
        saved_trajectories.states,
        saved_trajectories.observations,
        saved_trajectories.actions,
        saved_trajectories.action_distributions,
        (;
            states=empty_vector,
            observations=empty_vector,
            actions=empty_vector,
            observation_distributions=empty_vector,
        ),
        saved_trajectories.timestep_sizes,
        with_empty_environment_values(saved_trajectories.initial_timestep),
        saved_trajectories.parameters_valid,
        saved_trajectories.n_timesteps,
        saved_trajectories.last_timestep,
        saved_trajectories.submodel_states,
    )
end

"""
    with_empty_environment_values(initial_timestep)

Return `initial_timestep`, what a session without an environment saved from before its first
timestep, with an empty `NamedTuple` for each kind of value of an environment, and `nothing`
as it is. Used by [`with_empty_environment_trajectories`](@ref).
"""
with_empty_environment_values(::Nothing) = nothing
function with_empty_environment_values(initial_timestep::NamedTuple)
    return merge(
        initial_timestep,
        (;
            environment=(;
                states=(;), observations=(;), actions=(;), observation_distributions=(;)
            ),
        ),
    )
end

"""
    timestep_sizes_until(timestep_sizes, n_saved)

Return the vector of the sizes of the timesteps that a session returns, cut to its first
`n_saved` elements, for a session that ended before its data did when a
[`stopping_criterion`](@ref) was met. An empty vector of sizes, for a session that saves
nothing, is kept. Used by fitted sessions.
"""
function timestep_sizes_until(timestep_sizes::AbstractVector, n_saved)
    return isempty(timestep_sizes) ? timestep_sizes : timestep_sizes[1:n_saved]
end

"""
    session_parameters_valid(parameters_valid, criterion_allows_data)

Return whether the parameters of a session stayed valid, from `parameters_valid`, as the
models gave it on the last timestep that ran, and `criterion_allows_data`, which is `false`
when a [`stopping_criterion`](@ref) ended the session while its data continues, as a
`Bool`, also for models that can't set `parameters_valid`, since the criterion can end the
session. Used by fitted sessions, so that what a session returns has one type.
"""
function session_parameters_valid(parameters_valid, criterion_allows_data::Bool)
    return parameters_are_valid(parameters_valid) & criterion_allows_data
end

#The flags of the sessions have one type, decided by the models and the sessions, so that for ValidByDefault the check is decided when the model is compiled
"""
    parameters_valid_in_every_session(saved_trajectories)

Return whether the parameters stayed valid in every session, from `saved_trajectories`, a
vector with the [`SessionTrajectories`](@ref) of each fitted session, which have whether its
parameters stayed valid, as the models gave it, and `false` when a stopping criterion ended
the session while its data continues. Used by the full model, which runs its downstream
model only when they did.
"""
function parameters_valid_in_every_session(saved_trajectories::AbstractVector)
    first(saved_trajectories).parameters_valid isa ValidByDefault && return true
    return all(saved -> parameters_are_valid(saved.parameters_valid), saved_trajectories)
end
