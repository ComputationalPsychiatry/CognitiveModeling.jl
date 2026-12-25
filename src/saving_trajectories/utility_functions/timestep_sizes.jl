### THE SIZES OF THE TIMESTEPS THAT ARE SAVED ###

"""
    each_timestep_size(timestep_sizes, n_steps)

Return the size of each of `n_steps` timesteps as a vector, for the trajectories of an
instantiated model. A vector of sizes is returned as it is, and anything else is repeated
for every timestep. Used by [`simulate_session!`](@ref), for the sizes it adds to the
trajectories of the instantiated models, and by [`saved_timestep_sizes`](@ref).
"""
function each_timestep_size(timestep_sizes::AbstractVector, n_steps)
    return timestep_sizes
end

function each_timestep_size(timestep_size, n_steps)
    return fill(timestep_size, n_steps)
end

"""
    returned_timestep_sizes(timestep_sizes, n_timesteps)

Return the sizes of the `n_timesteps` timesteps that were simulated, as a simulation returns
them. A vector of sizes is cut to those timesteps, since a model can stop a simulation
early, so that it has an element for each element of what is saved. Anything else is
returned as it is, since it is the size of every timestep. Used by
[`simulate_session`](@ref), [`simulate_session!`](@ref) and [`saved_timestep_sizes`](@ref).
"""
function returned_timestep_sizes(timestep_sizes::AbstractVector, n_timesteps)
    return timestep_sizes[1:n_timesteps]
end

function returned_timestep_sizes(timestep_size, n_timesteps)
    return timestep_size
end

"""
    saved_timestep_sizes(timestep_sizes, n_steps, save_trajectories)

Return the sizes of `n_steps` timesteps as they are returned with what a session saves: one
size for each timestep when `save_trajectories` saves anything, and an empty vector when it
saves nothing. Used by [`SessionInfo`](@ref), for the sizes a fitted session returns.
"""
function saved_timestep_sizes(timestep_sizes, n_steps, save_trajectories::SaveTrajectories)
    return returned_timestep_sizes(each_timestep_size(timestep_sizes, n_steps), n_steps)
end
function saved_timestep_sizes(
    timestep_sizes, n_steps, ::SaveTrajectories{(),(),(),(),Tsave_initial_timestep}
) where {Tsave_initial_timestep}
    return empty(each_timestep_size(timestep_sizes, 0))
end
