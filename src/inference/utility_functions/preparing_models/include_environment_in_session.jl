### INCLUDING THE ENVIRONMENT IN A SESSION, OR LEAVING IT OUT ###

"""
    has_entries_to_sample(columns)

Return whether any entry of `columns`, the observations or the actions in the data of a
session with one vector for each name, is [`ImputedMissingValue`](@ref) or
[`SimulatedMissingValue`](@ref). Used by [`decide_whether_environment_is_included`](@ref),
which decides whether the environment runs, and by [`check_environment_fits`](@ref).
"""
function has_entries_to_sample(columns::NamedTuple)
    return any(column -> any(value -> value isa LatentValueMarker, column), values(columns))
end

"""
    decide_whether_environment_is_included(include_environment, environment, observations,
                                           actions, action_map,
                                           save_environment_trajectories)

Return whether a session includes its environment, as the `include_environment` of
[`SessionInfo`](@ref) says: always with `true`, which needs an environment, never with
`false`, and with `nothing` only when an observation, or an action that the environment
receives, is [`ImputedMissingValue`](@ref) or [`SimulatedMissingValue`](@ref), the
environment's trajectories are saved, or the environment is a [`ModelSelection`](@ref),
whose selected model the observations inform. The environment receives the actions that
`action_map` passes on, or all of them when it is `nothing`. A session without an
environment never includes one. With `false`, it is an error when an observation is
`ImputedMissingValue()` or the environment's trajectories are saved, since those need the
environment. Used by [`prepare_session`](@ref).
"""
function decide_whether_environment_is_included(
    include_environment::Union{Nothing,Bool},
    environment,
    observations,
    actions,
    action_map::Union{Nothing,NameMap},
    save_environment_trajectories::SaveTrajectories,
)
    #A session without an environment has none to include
    if environment isa NoEnvironment
        include_environment === true && throw(
            ArgumentError(
                "include_environment = true needs an environment model, but the session has none.",
            ),
        )
        return false
    end
    include_environment === true && return true

    #What can't be done without the environment
    needs_environment = if has_entries_to_sample(observations)
        "the data has observations that are ImputedMissingValue() or SimulatedMissingValue(), which only the environment can impute or simulate"
    elseif !saves_nothing(save_environment_trajectories)
        "save_environment_trajectories saves its trajectories"
    else
        nothing
    end
    if include_environment === false
        needs_environment === nothing || throw(
            ArgumentError(
                "include_environment = false leaves the environment out of the session, but $needs_environment.",
            ),
        )
        return false
    end

    #By default it is included when it is needed, when an action that it receives is to be imputed, or when it selects one of several models, which the observations it scores inform. The observations say nothing about an action that it doesn't receive
    return needs_environment !== nothing ||
           has_entries_to_sample(map_names(actions, action_map)) ||
           environment isa ModelSelection
end

"""
    remake_session_without_environment(session_info)

Return the session as one without an environment, so that it runs as such: with
`NoEnvironment()` as its environment, without maps, with `includes_environment` as `false`,
and with the observations, their row type and the previous observation of the cognitive
model in the place of the environment's. Everything else is the same. Used by fitted
sessions whose environment doesn't run, since every observation is in the data.
"""
function remake_session_without_environment(session_info::SessionInfo)
    return SessionInfo(
        session_info.cognitive_model,
        NoEnvironment(),
        nothing,
        nothing,
        session_info.include_environment,
        false,
        session_info.observations,
        session_info.actions,
        session_info.observations,
        session_info.row_type_of_observations,
        session_info.row_type_of_actions,
        session_info.row_type_of_observations,
        session_info.actions_to_condition_on,
        session_info.observations_to_condition_on,
        session_info.n_timesteps,
        session_info.who_starts,
        session_info.timestep_sizes,
        session_info.saved_timestep_sizes,
        session_info.save_cognitive_trajectories,
        session_info.save_environment_trajectories,
        session_info.last_timestep_with_action,
        session_info.last_timestep_with_observation,
        session_info.check_parameter_domains,
        session_info.previous_observation,
        session_info.previous_action,
        session_info.previous_observation,
    )
end

"""
    remake_session_including_environment(session_info)

Return the session including its environment when it has one, and everything else the same.
A session that was prepared with `include_environment = false` is an error. Used by
[`include_environments_if_estimated`](@ref).
"""
function remake_session_including_environment(session_info::SessionInfo)
    if has_environment(session_info) && session_info.include_environment === false
        throw(
            ArgumentError(
                "The environment's parameters are estimated, which every session must include its environment for, but a session was prepared with include_environment = false.",
            ),
        )
    end
    return SessionInfo(
        session_info.cognitive_model,
        session_info.environment,
        session_info.observation_map,
        session_info.action_map,
        session_info.include_environment,
        has_environment(session_info),
        session_info.observations,
        session_info.actions,
        session_info.environment_observations,
        session_info.row_type_of_observations,
        session_info.row_type_of_actions,
        session_info.row_type_of_environment_observations,
        session_info.actions_to_condition_on,
        session_info.observations_to_condition_on,
        session_info.n_timesteps,
        session_info.who_starts,
        session_info.timestep_sizes,
        session_info.saved_timestep_sizes,
        session_info.save_cognitive_trajectories,
        session_info.save_environment_trajectories,
        session_info.last_timestep_with_action,
        session_info.last_timestep_with_observation,
        session_info.check_parameter_domains,
        session_info.previous_observation,
        session_info.previous_action,
        session_info.previous_environment_observation,
    )
end

"""
    include_environments_if_estimated(parameters_model, sessions_info)

Return the sessions as a full model runs them with `parameters_model`, its parameter model:
as they are when it estimates no parameter of the environment model, as
[`estimates_environment_parameters`](@ref) says, and otherwise with every session that has
an environment including it, so that the observations in the data inform the parameters.
Used by [`prepare_full_model`](@ref), [`prepare_full_model_again`](@ref) and
[`with_sessions_info`](@ref).
"""
function include_environments_if_estimated(
    parameters_model, sessions_info::MultipleSessionsInfo
)
    estimates_environment_parameters(parameters_model) || return sessions_info
    return with_sessions(
        sessions_info, map(remake_session_including_environment, sessions_info.sessions)
    )
end

"""
    estimates_environment_parameters(parameters_model)

Return whether `parameters_model`, the parameter model of a full model, estimates a
parameter of the environment model: whether it estimates its parameters, as
[`estimates_parameters`](@ref) says, and gives one whose name starts with the prefix
`environment__`, as [`parameter_names`](@ref) says, or, for a [`CompositeParameters`](@ref),
whether any of its parts does. A parameter model whose parameters `parameter_names` doesn't
know is taken to estimate none of the environment's. Used by
[`include_environments_if_estimated`](@ref).
"""
function estimates_environment_parameters(parameters_model)
    estimates_parameters(parameters_model) || return false
    names = parameter_names(parameters_model)
    names === nothing && return false
    return any(is_environment_parameter_name, names)
end
function estimates_environment_parameters(parameters_model::CompositeParameters)
    return any(estimates_environment_parameters, parameters_model.parts)
end
