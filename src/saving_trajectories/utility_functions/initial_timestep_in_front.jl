## Putting the initial timestep in front of the vectors of trajectories ##

"""
    throw_no_initial_timestep()

Throw an informative error for trajectories that have no initial timestep to put in front of
their vectors. Used by [`with_initial_timestep`](@ref).
"""
@noinline function throw_no_initial_timestep()
    throw(
        ArgumentError(
            "The trajectories have no initial timestep, so there is nothing to put in front of their vectors. A SaveTrajectories saves it unless it is given save_initial_timestep = false, or selects nothing for an instantiated model, and the trajectories that simulate_session! returns never have one, since those of the agent and of the environment have it from where they started.",
        ),
    )
end

"""
    with_value_in_front(value, vector)

Return a vector with `value` and then the elements of `vector`, whose type holds both, and
which holds anything when `vector` does. Used by [`with_initial_timestep`](@ref), for what
was saved from before the first timestep.
"""
function with_value_in_front(value, vector::AbstractVector)
    combined = Vector{Union{typeof(value),eltype(vector)}}(undef, length(vector) + 1)
    combined[1] = value
    copyto!(combined, 2, vector, 1, length(vector))
    return combined
end

"""
    environment_with_initial_timestep(initial_timestep, environment)

Return the trajectories of an environment, `environment`, with what `initial_timestep` has
of the environment in front of each of its vectors, and what trajectories have in place of
an environment's, [`NoEnvironment`](@ref), as it is. Used by
[`with_initial_timestep`](@ref).
"""
function environment_with_initial_timestep(initial_timestep, environment::NamedTuple)
    initial_environment = initial_timestep.environment
    return (;
        states=with_value_in_front(initial_environment.states, environment.states),
        observations=with_value_in_front(
            initial_environment.observations, environment.observations
        ),
        actions=with_value_in_front(initial_environment.actions, environment.actions),
        observation_distributions=with_value_in_front(
            initial_environment.observation_distributions,
            environment.observation_distributions,
        ),
    )
end
environment_with_initial_timestep(initial_timestep, environment) = environment

"""
    timestep_sizes_with_initial_timestep(timestep_sizes, states)

Return the sizes of the timesteps with [`BeforeFirstTimestep`](@ref) in front, for the
initial timestep, when they are a vector with a size for each element of `states`, the
saved states. A single size for every timestep is returned as it is, and so is the empty
vector of sizes of a session that saves nothing. Used by [`with_initial_timestep`](@ref).
"""
function timestep_sizes_with_initial_timestep(timestep_sizes::AbstractVector, states)
    length(timestep_sizes) == length(states) || return timestep_sizes
    return with_value_in_front(BeforeFirstTimestep(), timestep_sizes)
end
timestep_sizes_with_initial_timestep(timestep_size, states) = timestep_size
