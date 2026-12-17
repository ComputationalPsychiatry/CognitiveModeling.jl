#Takes the name of the action by keyword, and keeps it in the type, so that reading the action by name costs nothing
function CognitiveModeling.CommonRLEnvironment(
    rl_env::CommonRLInterface.AbstractEnv; action_name::Symbol
)
    return CommonRLEnvironment{typeof(rl_env),action_name}(rl_env)
end

#The observations it gives are always the same three, the action it receives is the one named, and its one state is the
#environment from CommonRLInterface.jl
function CognitiveModeling.attribute_names(
    ::CommonRLEnvironment{Trl_env,action_name}
) where {Trl_env,action_name}
    return ModelAttributes(;
        parameters=(),
        states=:rl_env,
        inputs=action_name,
        outputs=(:observation, :reward, :terminated),
    )
end

#Resets the environment from CommonRLInterface.jl and uses the object itself as the state, in a NamedTuple
function CognitiveModeling.initialize_state(
    environment::CommonRLEnvironment, context::InitializationContext
)
    reset!(environment.rl_env)
    return (; rl_env=environment.rl_env)
end

#Gives the observation the environment is at when there is no action to take, and acts otherwise
function CognitiveModeling.timestep_model(
    environment::CommonRLEnvironment{Trl_env,action_name}, context::ModelContext
) where {Trl_env,action_name}
    rl_env = context.previous_state.rl_env
    action = getproperty(context.input, action_name)

    #Before the first action, and when the model takes none, the environment stays where it is
    if action isa AbstractNoValue
        return ModelOutput(observation_without_action(rl_env, action), (; rl_env))
    end

    #An episode that has ended can't take another action, and isn't started again here
    if terminated(rl_env)
        error(
            "The episode of the environment of type $(typeof(rl_env)) from CommonRLInterface.jl has ended, so it can't take the action $action_name. A simulation stops by itself when the episode ends. A new call of simulate_session starts a new episode, and so does reset! of an InstantiatedModel.",
        )
    end

    #Take the model's action, and give what follows from it, with nothing left to sample
    reward = act!(rl_env, action)
    return ModelOutput(
        (;
            observation=Deterministic(copied_observation(rl_env)),
            reward=Deterministic(reward),
            terminated=Deterministic(terminated(rl_env)),
        ),
        (; rl_env),
    )
end

#Copies the environment with its own clone, or with deepcopy if it has none
function CognitiveModeling.prepare_state_for_saving(environment::CommonRLEnvironment, state)
    rl_env = state.rl_env
    return (; rl_env=provided(clone, rl_env) ? clone(rl_env) : deepcopy(rl_env))
end

#A simulation stops when the episode of the environment from CommonRLInterface.jl has ended
function CognitiveModeling.stopping_criterion(
    environment::CommonRLEnvironment, state, parameters
)
    return terminated(state.rl_env)
end

#The observation when no action is taken, where there is no reward, and whether the episode has ended, as after an action
function observation_without_action(rl_env, action::AbstractNoValue)
    return (;
        observation=Deterministic(copied_observation(rl_env)),
        reward=reward_without_action(action),
        terminated=Deterministic(terminated(rl_env)),
    )
end

#There can't be a reward before the first action, and there is none on a timestep where the model takes no action
reward_without_action(::NoInitialValue) = NoInitialValue()
reward_without_action(::AbstractNoValue) = NoValue()

#What observe gives, copied unless it is plain data, such as a number, since an environment can give an object of its
#own, which it changes in place when it acts again
function copied_observation(rl_env)
    observation = observe(rl_env)
    return isbits(observation) ? observation : deepcopy(observation)
end
