### STORING WHAT IS SAVED ###

"""
    initialize_storage(first_value, n_steps)

Create the vector for saving one kind of value over `n_steps` timesteps, using the value of
the first timestep to set its type. Used by simulations and by fitted sessions.
"""
function initialize_storage(first_value, n_steps)

    #Create the vector and put the value in it
    storage = Vector{typeof(first_value)}(undef, n_steps)
    storage[1] = first_value

    return storage
end

"""
    store_value!(storage, value, t)

Save `value` as element `t` of `storage`, and return the vector.

If the value doesn't fit the type of `storage`, the values so far are moved to a wider
vector which can hold both types, and that vector is returned instead. Used by simulations
and by fitted sessions.
"""
function store_value!(storage::Vector{T}, value, t) where {T}

    #If it has the type of the vector, which the compiler can usually see, store it
    if value isa T
        storage[t] = value
        return storage
    end

    #Otherwise, move the values so far to a wider vector which can hold both types
    wider_storage = Vector{Union{T,typeof(value)}}(undef, length(storage))
    copyto!(wider_storage, 1, storage, 1, t - 1)
    wider_storage[t] = value

    return wider_storage
end

"""
    push_value!(storage, value)

Add `value` at the end of `storage`, and return the vector. As for [`store_value!`](@ref), a
value that doesn't fit the type of `storage` moves the values so far to a wider vector,
which is returned instead. Starting from `Vector{Union{}}()` lets the first value set the
type. Used by fitted sessions.
"""
function push_value!(storage::Vector{T}, value) where {T}

    #If it has the type of the vector, add it
    if value isa T
        push!(storage, value)
        return storage
    end

    #Otherwise, move the values so far to a wider vector which can hold both types
    wider_storage = Vector{Union{T,typeof(value)}}(undef, length(storage) + 1)
    copyto!(wider_storage, 1, storage, 1, length(storage))
    wider_storage[end] = value

    return wider_storage
end

#The function and the number of NamedTuples are type parameters, since Julia doesn't specialize on varargs which are only passed on, and boxes them otherwise
#Always inlined, since Enzyme can't prove the types of the vectors it creates otherwise, and throws an EnzymeNoTypeError
"""
    map_saved(f, saved...)

Apply `f` to each kind of saved value in `saved`, and return the results arranged in the
same way: the cognitive model's `states`, `observations`, `actions` and
`action_distributions`, and under `environment` the environment's `states`, `observations`,
`actions` and `observation_distributions`, as [`simulate_session`](@ref) returns them. What
a fitted session without an environment saves has no `environment`, and is arranged without
one. With several, `f` takes the values of the same kind from each. Used to create, fill and
shorten the vectors of the storage of a simulation and of a fitted session.
"""
@inline function map_saved(f::F, saved::Vararg{NamedTuple,N}) where {F,N}

    #Whether there is an environment is read from the names, which are in the types
    if haskey(first(saved), :environment)
        environments = map(each -> each.environment, saved)
        return (;
            states=f(map(each -> each.states, saved)...),
            observations=f(map(each -> each.observations, saved)...),
            actions=f(map(each -> each.actions, saved)...),
            action_distributions=f(map(each -> each.action_distributions, saved)...),
            environment=(;
                states=f(map(each -> each.states, environments)...),
                observations=f(map(each -> each.observations, environments)...),
                actions=f(map(each -> each.actions, environments)...),
                observation_distributions=f(
                    map(each -> each.observation_distributions, environments)...
                ),
            ),
        )
    end
    return (;
        states=f(map(each -> each.states, saved)...),
        observations=f(map(each -> each.observations, saved)...),
        actions=f(map(each -> each.actions, saved)...),
        action_distributions=f(map(each -> each.action_distributions, saved)...),
    )
end

"""
    initialize_all_storage(saved, n_steps)

Create the vectors for saving `n_steps` timesteps, arranged as [`map_saved`](@ref) arranges
them, and typed by `saved`, what the first timestep saved. Used by
[`simulate_all_timesteps`](@ref) and by fitted sessions.
"""
function initialize_all_storage(saved, n_steps)
    return map_saved(value -> initialize_storage(value, n_steps), saved)
end

"""
    store_timestep_values!(storage, saved, t)

Store `saved`, what timestep `t` saved, as element `t` of each vector in `storage`, with
[`store_value!`](@ref), and return the vectors arranged in the same way, in which a vector
is wider when a value didn't fit it. Used by [`simulate_remaining_timesteps`](@ref),
[`simulate_remaining_timesteps_masked`](@ref) and fitted sessions.
"""
function store_timestep_values!(storage, saved, t)
    return map_saved((vector, value) -> store_value!(vector, value, t), storage, saved)
end

#Its own function, which isn't inlined, so that it is compiled for the types of what was saved, also when the compiler can't tell them where it is called. Inlined into such a simulation, it gave Enzyme.jl's forward mode a wrong gradient, with no error
"""
    saved_trajectories(storage, timestep_sizes, initial_timestep, parameters_valid,
                       n_timesteps, last_timestep,
                       submodel_states=(; cognitive_model=(;), environment=(;)))

Return the [`SessionTrajectories`](@ref) of a simulation or of a fitted session: the vectors
in `storage`, with the cognitive model's under `states`, `observations`, `actions` and
`action_distributions` and the environment's under `environment`, and then the other
arguments as given, `initial_timestep` with what was saved from before the first timestep,
or `nothing`, and with which states hold the state of a submodel, from
[`submodel_states_of`](@ref), for models with submodels. The `storage` of a fitted session
without an environment has no `environment`, and its trajectories have
[`NoEnvironment`](@ref) there. Used by [`simulate_session`](@ref),
[`simulate_session!`](@ref) and fitted sessions.
"""
@noinline function saved_trajectories(
    storage::NamedTuple,
    timestep_sizes,
    initial_timestep,
    parameters_valid,
    n_timesteps,
    last_timestep,
    submodel_states=(; cognitive_model=(;), environment=(;)),
)
    return SessionTrajectories(
        storage.states,
        storage.observations,
        storage.actions,
        storage.action_distributions,
        environment_trajectories(storage),
        timestep_sizes,
        initial_timestep,
        parameters_valid,
        n_timesteps,
        last_timestep,
        submodel_states,
    )
end

"""
    environment_trajectories(storage)

Return the trajectories of the environment in `storage`, the vectors with what a session
saved, as [`map_saved`](@ref) arranges them, and [`NoEnvironment`](@ref) when it has none,
as that of a fitted session without an environment. Used by [`saved_trajectories`](@ref).
"""
function environment_trajectories(storage::NamedTuple)

    #Whether there is an environment is read from the names, which are in the type
    return haskey(storage, :environment) ? storage.environment : NoEnvironment()
end

#A function of its own, called only when a simulation stops for invalid parameters, since a warning holds a try block, which Mooncake.jl can't differentiate
"""
    warn_of_invalid_parameters(last_timestep, cognitive_model, environment)

Warn that the parameters of `cognitive_model`, of `environment` or of both turned invalid on
the timestep in `last_timestep`, from [`record_of_timestep`](@ref), so that the simulation
stopped before it. Used by [`simulate_session`](@ref) and
[`simulate_session!`](@ref), unless they are told not to warn.
"""
@noinline function warn_of_invalid_parameters(last_timestep, cognitive_model, environment)
    models = String[]
    last_timestep.parameters_valid || push!(models, describe_model(cognitive_model))
    last_timestep.environment.parameters_valid || push!(models, describe_model(environment))
    t = last_timestep.timestep
    @warn "$(uppercasefirst(join(models, " and "))) set parameters_valid to false on timestep $t, so the simulation stopped after timestep $(t - 1). simulate_timestep shows what a model gives on a single timestep."
    return nothing
end
