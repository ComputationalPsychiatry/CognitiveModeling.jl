## Functions that users call on the trajectories of a session ##

"""
    with_initial_timestep(trajectories::SessionTrajectories)
    with_initial_timestep(trajectories::TrajectoryHistory)

Return the fields of `trajectories` in a `NamedTuple`, with the initial timestep in front of
each vector, so that element `t + 1` is timestep `t`, as for a plot that starts at timestep
0, or for code that reads the states from before the first timestep with the others. The
vectors of the environment start with its initial timestep too, and a vector of timestep
sizes starts with [`BeforeFirstTimestep`](@ref), while a single size stays as it is. The
`NamedTuple` has every other field as it is, and no `initial_timestep`. The trajectories
of an instantiated model, a [`TrajectoryHistory`](@ref), are given in the same way.

The initial timestep usually has other types than the timesteps after it, as an action that
is `BeforeFirstTimestep()` before the first one, so the vectors hold a `Union` of both.
Trajectories without an initial timestep, as when their [`SaveTrajectories`](@ref) doesn't
save it, throw an `ArgumentError`.

# Examples
```jldoctest
julia> struct LearnsRewards <: AbstractCognitiveModel end

julia> CognitiveModeling.initialize_state(::LearnsRewards, context::InitializationContext) = (; expected_reward = 0.5);

julia> function CognitiveModeling.timestep_model(::LearnsRewards, context::ModelContext)
           V = context.previous_state.expected_reward
           V = V + context.parameters.learning_rate * (context.input.reward - V)
           return ModelOutput((; choice = Deterministic(V > 0.5)), (; expected_reward = V))
       end;

julia> CognitiveModeling.attribute_names(::LearnsRewards) = ModelAttributes(; parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice);

julia> trajectories = simulate_session(
           LearnsRewards(),
           FixedObservationsEnvironment((; reward = [1.0, 1.0]));
           who_starts = EnvironmentStarts(),
           n_steps = 2,
           cognitive_parameters = (; learning_rate = 0.5),
           environment_parameters = (;),
           action_map = NameMap(),
           save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward, outputs = :choice),
       );

julia> trajectories.states
2-element Vector{@NamedTuple{expected_reward::Float64}}:
 (expected_reward = 0.75,)
 (expected_reward = 0.875,)

julia> with_initial_timestep(trajectories).states
3-element Vector{@NamedTuple{expected_reward::Float64}}:
 (expected_reward = 0.5,)
 (expected_reward = 0.75,)
 (expected_reward = 0.875,)

julia> with_initial_timestep(trajectories).actions[1]
(choice = BeforeFirstTimestep(),)
```
"""
function with_initial_timestep(trajectories::SessionTrajectories)
    initial_timestep = trajectories.initial_timestep
    initial_timestep === nothing && throw_no_initial_timestep()

    #Put what was saved from before the first timestep in front of each vector, also those of an environment
    return (;
        states=with_value_in_front(initial_timestep.states, trajectories.states),
        observations=with_value_in_front(
            initial_timestep.observations, trajectories.observations
        ),
        actions=with_value_in_front(initial_timestep.actions, trajectories.actions),
        action_distributions=with_value_in_front(
            initial_timestep.action_distributions, trajectories.action_distributions
        ),
        environment=environment_with_initial_timestep(
            initial_timestep, trajectories.environment
        ),
        timestep_sizes=timestep_sizes_with_initial_timestep(
            trajectories.timestep_sizes, trajectories.states
        ),
        trajectories.parameters_valid,
        trajectories.n_timesteps,
        trajectories.last_timestep,
        trajectories.submodel_states,
    )
end

function with_initial_timestep(trajectories::TrajectoryHistory)
    initial_timestep = trajectories.initial_timestep
    initial_timestep === nothing && throw_no_initial_timestep()

    #Put where the model started in front of each vector, with BeforeFirstTimestep as the size of that timestep
    return (;
        states=with_value_in_front(initial_timestep.states, trajectories.states),
        inputs=with_value_in_front(initial_timestep.inputs, trajectories.inputs),
        outputs=with_value_in_front(initial_timestep.outputs, trajectories.outputs),
        output_distributions=with_value_in_front(
            initial_timestep.output_distributions, trajectories.output_distributions
        ),
        timestep_sizes=with_value_in_front(
            BeforeFirstTimestep(), trajectories.timestep_sizes
        ),
    )
end
