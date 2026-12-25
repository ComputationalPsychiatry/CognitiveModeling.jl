### SIMULATING A COGNITIVE MODEL WITH AN ENVIRONMENT ###
"""
    simulate_session(cognitive_model, environment; <keyword arguments>)

Simulate `cognitive_model` interacting with `environment`, and return the trajectories that
were saved, which are what changed over the timesteps, in a [`SessionTrajectories`](@ref):
`states`, `observations`, `actions` and `action_distributions` of the cognitive model,
`environment` with the `states`, `observations`, `actions` and `observation_distributions`
of the environment, and `timestep_sizes`. Each is a vector with one element for each
timestep, so that element `t` is timestep `t`. After them come `initial_timestep`, what was
saved from before the first timestep, `parameters_valid`, whether the parameters of both
models stayed valid, `n_timesteps`, the number of timesteps in the trajectories, and
`last_timestep`, the number of the last timestep that was simulated and whether the
parameters of each model stayed valid on it, for models that can set `parameters_valid`, and
`nothing` for others.

Each element is what happened on that timestep, and the states are those after it. The
observations are those the cognitive model received, and the actions those it gave, and
under `environment` the observations are those the environment gave and the actions those it
received, which differ from the cognitive model's when a [`NameMap`](@ref) selects or
renames them. The action distributions are what the cognitive model gave its actions to be
sampled from, and the observation distributions what the environment gave its observations
to be sampled from. The initial timestep, timestep 0, has one value of each kind, under the
same names: the states before the first timestep, the previous observation and action, which
are [`NoInitialValue`](@ref) unless others are given, and `NoInitialValue()` for
every distribution. [`with_initial_timestep`](@ref) puts it in front of the vectors, so that
element `t + 1` is timestep `t`, as for a plot that starts at timestep 0.

`save_cognitive_trajectories` and `save_environment_trajectories` select what is kept of
each element of each model, which is nothing by default: give
`SaveTrajectories(SaveEverything())` to keep everything, and
`SaveTrajectories(SaveEverything(); save_initial_timestep = false)` to leave out the initial
timestep, so that `initial_timestep` is `nothing`. Whether it is saved follows
`save_cognitive_trajectories`, for both models. The sizes of the timesteps are returned as
they were given: a single size as it is, and a vector of sizes with the sizes of the
timesteps that were simulated.

Parameters that aren't given take the values in [`default_parameters`](@ref), if
`cognitive_model` or `environment` provides defaults for them. The parameters of a model
with submodels are given flat, and the model receives them bundled, as
[`AbstractSubmodel`](@ref) describes. The names of the parameters, the states, the previous
action and the previous observation must be those in [`attribute_names`](@ref), with those
of the submodels as [`CognitiveModeling.get_attribute_names`](@ref) collects them, and the
outputs of each model must be the inputs of the other, or an `ArgumentError` is thrown
before the first timestep. When the two name things
differently, or one gives something that isn't in the other's attributes, `observation_map`
and `action_map` say which outputs of one the other receives, and under which names.

The simulation stops before `n_steps` timesteps if [`stopping_criterion`](@ref) of either
model is met, and everything returned then has the timesteps that were simulated. A model
whose criterion is met already, before the first timestep, can't be simulated, and throws an
error.

The simulation also stops when either model sets `parameters_valid` to `false` in its
[`ModelOutput`](@ref), and that timestep is left out of the trajectories. `parameters_valid`
is then `false`, and `last_timestep` is that timestep: its number, under `timestep`, and
whether the parameters of each model stayed valid on it, the cognitive model's under
`parameters_valid` and the environment's under `environment`. A warning says so, unless
`warn_on_invalid_parameters` is `false`. What the models gave on that timestep isn't kept.
To look at it, simulate the timestep alone with [`simulate_timestep`](@ref): give the model
the input of that timestep, with the last state in its trajectories as `previous_state` and
its last output as `previous_output`, and it returns the output it sampled, its new state
and whether its parameters are valid.

Under a compiler like Reactant.jl, `parameters_valid` and what `stopping_criterion` returns
can be traced Bools, whose values aren't known when the code is compiled, so nothing can
branch on them. From the first timestep where one is, the simulation is masked instead of
stopped: every one of the `n_steps` timesteps is simulated, and once the simulation has
ended, each starts from the values of the last timestep that was kept. The vectors then
have every timestep, of which the first `n_timesteps` were kept, and the sizes of the
timesteps are those of every timestep. `parameters_valid`, `n_timesteps` and
`last_timestep` are what they are when the simulation stops, as traced
values. There is no warning, and a stopping criterion that is met before the first timestep
isn't an error, but leaves no timestep kept. A model whose parameters can turn invalid must
then keep its values finite on the timestep that turns invalid, as with
`ifelse(parameters_valid, new_value, previous_value)`, since the timesteps after it are
still differentiated.

# Arguments
- `cognitive_model::AbstractTimestepModel`: the cognitive model, usually an
  [`AbstractCognitiveModel`](@ref).
- `environment::AbstractTimestepModel`: the environment model, usually an
  [`AbstractEnvironmentModel`](@ref). A cognitive model can serve as the environment of
  another when its outputs are the inputs in the other's attributes, and vice versa.
- `who_starts::Union{AgentStarts, EnvironmentStarts}`: who moves first on each timestep. It
  has no default, because a wrong choice shifts the model by a timestep without any error.
- `n_steps::Int`: the number of timesteps to simulate, which must be at least 1. It is the
  most timesteps there can be when a model has a `stopping_criterion`.
- `timestep_sizes=1`: how much time each timestep covers, which both `cognitive_model` and
  `environment` receive. A value that isn't a vector, such as a single number, is the size
  of every timestep. A vector has one size for each timestep, so its length must be
  `n_steps`.
- `cognitive_parameters::NamedTuple`: the parameters of `cognitive_model`, with its default
  values for those that aren't given, if it provides any.
- `environment_parameters::NamedTuple`: the parameters of `environment`, with its default
  values for those that aren't given, if it provides any.
- `rng::AbstractRNG=default_rng()`: the random number generator to sample actions and
  observations from, which `cognitive_model` and `environment` also receive in their
  contexts.
- `save_cognitive_trajectories::SaveTrajectories=SaveTrajectories()`: which states, inputs,
  outputs and output distributions of `cognitive_model` are saved, by name, and whether
  the initial timestep is. Nothing is saved by default, and
  `SaveTrajectories(SaveEverything())` saves everything. See [`SaveTrajectories`](@ref).
- `save_environment_trajectories::SaveTrajectories=SaveTrajectories()`: the same for
  `environment`, whose inputs are the actions it receives and whose outputs are the
  observations it gives. Whether the initial timestep is saved follows
  `save_cognitive_trajectories`.
- `observation_map::Union{Nothing, NameMap}=nothing`: which observations of `environment`
  are passed on to `cognitive_model`, and under which names, as a [`NameMap`](@ref) from the
  names `environment` gives to exactly those in the attributes of `cognitive_model`. Without
  one, the two must have the same observations in their attributes, which `cognitive_model`
  receives under the same names.
- `action_map::Union{Nothing, NameMap}=nothing`: which actions of `cognitive_model` are
  passed on to `environment`, and under which names, as a `NameMap` from the names
  `cognitive_model` gives to exactly those in the attributes of `environment`. Without one,
  the two must have the same actions in their attributes, which `environment` receives under
  the same names.
- `check_parameter_domains::Bool=true`: whether the parameters of the two models are checked
  against their domains in [`parameter_domains`](@ref) before the simulation, where a value
  outside its domain throws a [`ParameterDomainError`](@ref).
- `warn_on_invalid_parameters::Bool=true`: whether a warning says when the parameters of
  either model turn invalid, which stops the simulation.
- `previous_cognitive_state=initialize_state(cognitive_model, ...)`: the state of
  `cognitive_model` before the first timestep, by default its initial state from the full
  parameters, `rng` and `who_starts`, in an [`InitializationContext`](@ref). A state that
  `cognitive_model` changes in place will be changed.
- `previous_action=output_before_first_timestep(cognitive_model)`: the action before the
  first timestep. By default every action is [`NoInitialValue`](@ref), with the names
  from [`attribute_names`](@ref).
- `previous_environment_state=initialize_state(environment, ...)`: the state of
  `environment` before the first timestep, by default its initial state from the full
  parameters, `rng` and `who_starts`.
- `previous_observation=output_before_first_timestep(environment)`: the observation before
  the first timestep. By default every observation is `NoInitialValue()`, with the
  names from `attribute_names` of `environment`.

See also [`simulate_session!`](@ref), which continues from where the last simulation left
off.

# Examples
```jldoctest
using CognitiveModeling
using Distributions: Bernoulli, BernoulliLogit

#A cognitive model which learns the expected reward
struct RescorlaWagner <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(model::RescorlaWagner, context::InitializationContext)
    return (; expected_reward = 0.5)
end

function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    return ModelOutput((; choice = BernoulliLogit(Vₜ - 0.5)), (; expected_reward = Vₜ))
end

function CognitiveModeling.attribute_names(model::RescorlaWagner)
    return ModelAttributes(; parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice)
end

#An environment which takes the choice, and gives a reward with a fixed probability whatever it is
struct BernoulliRewards <: AbstractEnvironmentModel end

function CognitiveModeling.initialize_state(environment::BernoulliRewards, context::InitializationContext)
    return (;)
end

function CognitiveModeling.timestep_model(environment::BernoulliRewards, context::ModelContext)
    return ModelOutput((; reward = Bernoulli(context.parameters.reward_probability)))
end

function CognitiveModeling.attribute_names(environment::BernoulliRewards)
    return ModelAttributes(; parameters = :reward_probability, states = (), inputs = :choice, outputs = :reward)
end

simulation = simulate_session(
    RescorlaWagner(),
    BernoulliRewards();
    who_starts = EnvironmentStarts(),
    n_steps = 3,
    cognitive_parameters = (; learning_rate = 0.5),
    environment_parameters = (; reward_probability = 1.0),
    save_cognitive_trajectories = SaveTrajectories(SaveEverything()),
)

#The state after each timestep. The initial state is in simulation.initial_timestep.states
simulation.states

# output

3-element Vector{@NamedTuple{expected_reward::Float64}}:
 (expected_reward = 0.75,)
 (expected_reward = 0.875,)
 (expected_reward = 0.9375,)
```

# Extended help
The return type is concrete as long as the types of the outputs don't change between
timesteps. If they do, like an observation with an entry that is sometimes
[`NoValue`](@ref), the vector for that output holds a `Union` of the types. The initial
timestep usually has other types than the timesteps after it, as the observations and
actions are `NoInitialValue()` there, and it is kept apart, so that it doesn't widen
the types of the vectors.

Nothing is copied when outputs are saved. A model or environment which changes an object in
its state in place, instead of returning a new one, must add a method of
[`prepare_state_for_saving`](@ref), or all the saved states show the final values, with no
error. Observations and actions have no such function, so they must be new objects on each
timestep.
"""
function simulate_session(
    cognitive_model::AbstractTimestepModel,
    environment::AbstractTimestepModel;
    who_starts::Union{AgentStarts,EnvironmentStarts},
    n_steps::Int,
    timestep_sizes=1,
    cognitive_parameters::NamedTuple,
    environment_parameters::NamedTuple,
    rng::AbstractRNG=default_rng(),
    save_cognitive_trajectories::SaveTrajectories=SaveTrajectories(),
    save_environment_trajectories::SaveTrajectories=SaveTrajectories(),
    observation_map::Union{Nothing,NameMap}=nothing,
    action_map::Union{Nothing,NameMap}=nothing,
    check_parameter_domains::Bool=true,
    warn_on_invalid_parameters::Bool=true,
    previous_cognitive_state=initial_state(
        cognitive_model,
        InitializationContext(
            bundle_parameters(
                cognitive_model,
                merge_default_parameters(cognitive_model, cognitive_parameters),
            ),
            rng,
            who_starts,
        ),
    ),
    previous_action=output_before_first_timestep(cognitive_model),
    previous_environment_state=initial_state(
        environment,
        InitializationContext(
            bundle_parameters(
                environment, merge_default_parameters(environment, environment_parameters)
            ),
            rng,
            who_starts,
        ),
    ),
    previous_observation=output_before_first_timestep(environment),
)

    #Check what can be checked of each model alone: its attributes, its submodels, and that its domains and its default parameters are under names in its attributes
    check_model(cognitive_model)
    check_model(environment)

    #Fill in the default parameters
    cognitive_parameters = merge_default_parameters(cognitive_model, cognitive_parameters)
    environment_parameters = merge_default_parameters(environment, environment_parameters)

    #Check the names of everything against attribute_names, and that the cognitive model and the environment fit together
    check_match_attribute_names(
        cognitive_model, cognitive_parameters, previous_cognitive_state, previous_action
    )
    check_match_attribute_names(
        environment,
        environment_parameters,
        previous_environment_state,
        previous_observation,
    )
    check_names_fit(cognitive_model, environment, observation_map, action_map)

    #Check that each parameter is within its domain, unless the check is left out
    if check_parameter_domains
        check_parameters_in_domains(cognitive_model, cognitive_parameters)
        check_parameters_in_domains(environment, environment_parameters)
    end
    check_save_trajectories_selection_names(save_cognitive_trajectories, cognitive_model)
    check_save_trajectories_selection_names(save_environment_trajectories, environment)

    #The parameters of a model with submodels are bundled, as the model reads them
    cognitive_parameters = bundle_parameters(cognitive_model, cognitive_parameters)
    environment_parameters = bundle_parameters(environment, environment_parameters)

    #Collect the values from before the first timestep, each side's in its own names
    previous_timestep_values = (;
        state=previous_cognitive_state,
        action=previous_action,
        environment=(; state=previous_environment_state, observation=previous_observation),
    )

    #Save what is kept from before the first timestep, when save_cognitive_trajectories saves the initial timestep, before the first timestep is simulated, since it can change a state in place
    initial_timestep = collect_initial_timestep_values(
        Val(saves_initial_timestep(save_cognitive_trajectories)),
        previous_timestep_values,
        cognitive_model,
        environment,
        observation_map,
        action_map,
        save_cognitive_trajectories,
        save_environment_trajectories,
    )

    #Simulate the timesteps
    simulation = simulate_all_timesteps(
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
        Val(false),
    )

    #Warn when the parameters of either model turned invalid, which stopped the simulation early. A masked simulation can't branch on whether they did
    if warn_on_invalid_parameters &&
        simulation.masked === Val(false) &&
        !simulation.parameters_valid
        warn_of_invalid_parameters(simulation.last_record, cognitive_model, environment)
    end

    #The sizes of the timesteps that were simulated, since a model can stop the simulation early, or of every timestep, which a masked simulation keeps
    n_timesteps_stored = simulation.masked === Val(true) ? n_steps : simulation.n_timesteps
    timestep_sizes_stored = returned_timestep_sizes(timestep_sizes, n_timesteps_stored)

    #Return the trajectories that were saved, with what was saved from before the first timestep, how the simulation ended and which states hold those of submodels
    return saved_trajectories(
        simulation.storage,
        timestep_sizes_stored,
        initial_timestep,
        simulation.parameters_valid,
        simulation.n_timesteps,
        simulation.last_record,
        submodel_states_of(cognitive_model, environment),
    )
end

"""
    simulate_session!(agent::InstantiatedModel, environment::InstantiatedModel;
                      <keyword arguments>)

Simulate `agent` interacting with `environment` from where they are, update them both, and
return the trajectories of this call in a [`SessionTrajectories`](@ref), as
[`simulate_session`](@ref) does, without an initial timestep: what `agent.save_trajectories`
selects of the states, observations, actions and action distributions on each timestep, what
`environment.save_trajectories` selects of the environment's under `environment`, and the
sizes of the timesteps. What the two select is also added to `agent.trajectories` and
`environment.trajectories`, in each model's own names, together with the sizes of the
timesteps, unless a selection is empty. The trajectories of an instantiated model have their
initial timestep from where it started, when its [`SaveTrajectories`](@ref) saves it.

The two models must fit together, as for `simulate_session`, directly or through
`observation_map` and `action_map`. The agent's trajectories hold the observations as its
model received them, and the environment's trajectories the actions as its model did.

The simulation stops before `n_steps` timesteps if [`stopping_criterion`](@ref) of either
model is met. A model where it is met already can't be simulated further, and throws an
error until it is [`reset!`](@ref). The simulation also stops when either model sets
`parameters_valid` to `false`, as for `simulate_session`: that timestep is left out, the
agent and the environment stay where they were after the timestep before, and its number is
under `last_timestep` in what is returned. A simulation that must be masked, as under a
compiler like Reactant.jl, is an error, since the trajectories of an instantiated model
can't grow by a number of timesteps that isn't known: use `simulate_session`.

An instantiated model isn't type stable, as [`InstantiatedModel`](@ref) describes. Use
`simulate_session` where that matters, or if most calls are for a single timestep.

# Arguments
- `who_starts::Union{AgentStarts, EnvironmentStarts}`: who moves first on each timestep.
- `n_steps::Int`: the number of timesteps to simulate, which must be at least 1. It is the
  most timesteps there can be when a model has a `stopping_criterion`.
- `timestep_sizes=1`: how much time each timestep covers. A value that isn't a vector, such
  as a single number, is the size of every timestep of this call. A vector has one size for
  each timestep of this call, so its length must be `n_steps`.
- `rng::AbstractRNG=default_rng()`: the random number generator to sample from.
- `observation_map::Union{Nothing, NameMap}=nothing`: which observations of the environment
  the agent receives, and under which names, as for `simulate_session`.
- `action_map::Union{Nothing, NameMap}=nothing`: which actions of the agent the environment
  receives, and under which names, as for `simulate_session`.
- `warn_on_invalid_parameters::Bool=true`: whether a warning says when the parameters of
  either model turn invalid, as for `simulate_session`.

# Examples
```jldoctest
using CognitiveModeling
using Distributions: Bernoulli

struct RandomChoices <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(model::RandomChoices, context::InitializationContext)
    return (;)
end

function CognitiveModeling.timestep_model(model::RandomChoices, context::ModelContext)
    return ModelOutput((; choice = Bernoulli(0.5)))
end

function CognitiveModeling.attribute_names(model::RandomChoices)
    return ModelAttributes(; parameters = (), states = (), inputs = :timestep, outputs = :choice)
end

struct TimestepCounter <: AbstractEnvironmentModel end

function CognitiveModeling.initialize_state(model::TimestepCounter, context::InitializationContext)
    return (; n_timesteps = 0)
end

function CognitiveModeling.timestep_model(model::TimestepCounter, context::ModelContext)
    n_timesteps = context.previous_state.n_timesteps + 1
    return ModelOutput((; timestep = Deterministic(n_timesteps)), (; n_timesteps))
end

function CognitiveModeling.attribute_names(model::TimestepCounter)
    return ModelAttributes(; parameters = (), states = :n_timesteps, inputs = :choice, outputs = :timestep)
end

agent = InstantiatedModel(RandomChoices(), (;))
environment = InstantiatedModel(TimestepCounter(), (;))

simulate_session!(agent, environment; who_starts = EnvironmentStarts(), n_steps = 2)
simulate_session!(agent, environment; who_starts = EnvironmentStarts(), n_steps = 3)

environment.state

# output

(n_timesteps = 5,)
```
"""
function simulate_session!(
    agent::InstantiatedModel,
    environment::InstantiatedModel;
    who_starts::Union{AgentStarts,EnvironmentStarts},
    n_steps::Int,
    timestep_sizes=1,
    rng::AbstractRNG=default_rng(),
    observation_map::Union{Nothing,NameMap}=nothing,
    action_map::Union{Nothing,NameMap}=nothing,
    warn_on_invalid_parameters::Bool=true,
)

    #Check that the two models fit together
    check_names_fit(agent.model, environment.model, observation_map, action_map)

    #Collect where the agent and the environment are, each in its own names
    previous_timestep_values = (;
        state=agent.state,
        action=agent.previous_output,
        environment=(; state=environment.state, observation=environment.previous_output),
    )

    #Simulate the timesteps. The trajectories of the agent and of the environment have the initial timestep from where they started
    simulation = simulate_all_timesteps(
        previous_timestep_values,
        who_starts,
        agent.model,
        environment.model,
        bundle_parameters(agent.model, agent.parameters),
        bundle_parameters(environment.model, environment.parameters),
        agent.save_trajectories,
        environment.save_trajectories,
        observation_map,
        action_map,
        rng,
        timestep_sizes,
        n_steps,
    )

    #The trajectories and the counts of the models grow by the number of timesteps that were kept, which a masked simulation doesn't know
    if simulation.masked === Val(true)
        throw(
            ArgumentError(
                "simulate_session! can't simulate models whose parameters_valid or stopping criterion must be masked, such as a Bool that a compiler like Reactant.jl traces, since the number of timesteps that their trajectories and counts grow by isn't known. Use simulate_session, which returns every timestep and the number of them that were kept.",
            ),
        )
    end
    storage = simulation.storage

    #Warn when the parameters of either model turned invalid, which stopped the simulation early
    if warn_on_invalid_parameters && !simulation.parameters_valid
        warn_of_invalid_parameters(simulation.last_record, agent.model, environment.model)
    end

    #Update agent and environment to the last timestep that was kept, when there is one
    if simulation.n_timesteps > 0
        last_kept_values = simulation.last_kept_values
        agent.state = last_kept_values.state
        agent.previous_output = last_kept_values.action
        environment.state = last_kept_values.environment.state
        environment.previous_output = last_kept_values.environment.observation
    end

    #The sizes of the timesteps that were kept, since a model can stop the simulation early
    n_timesteps_kept = simulation.n_timesteps
    timestep_sizes_kept = returned_timestep_sizes(timestep_sizes, n_timesteps_kept)
    sizes_for_trajectories = each_timestep_size(timestep_sizes_kept, n_timesteps_kept)

    #Count the timesteps that were kept in both
    agent.n_timesteps += n_timesteps_kept
    environment.n_timesteps += n_timesteps_kept

    #Add to the agent's trajectories, in its own names
    if !saves_nothing(agent.save_trajectories)
        append!(agent.trajectories.states, storage.states)
        append!(agent.trajectories.inputs, storage.observations)
        append!(agent.trajectories.outputs, storage.actions)
        append!(agent.trajectories.output_distributions, storage.action_distributions)
        append!(agent.trajectories.timestep_sizes, sizes_for_trajectories)
    end

    #Add to the environment's trajectories, in its own names
    if !saves_nothing(environment.save_trajectories)
        append!(environment.trajectories.states, storage.environment.states)
        append!(environment.trajectories.inputs, storage.environment.actions)
        append!(environment.trajectories.outputs, storage.environment.observations)
        append!(
            environment.trajectories.output_distributions,
            storage.environment.observation_distributions,
        )
        append!(environment.trajectories.timestep_sizes, sizes_for_trajectories)
    end

    #Return the trajectories that were saved, with how the simulation ended and which states hold those of submodels
    return saved_trajectories(
        storage,
        timestep_sizes_kept,
        nothing,
        simulation.parameters_valid,
        simulation.n_timesteps,
        simulation.last_record,
        submodel_states_of(agent.model, environment.model),
    )
end

### SIMULATING A MODEL ON A SINGLE INPUT ###
#Its code is put into the code that calls it, so that a call with warn_on_invalid_parameters = false holds no warning at all: the compiler then drops the branch that warns, which a GPU kernel can't compile, where it otherwise depends on the model whether it does
"""
    simulate_timestep(model, input; <keyword arguments>)

Simulate a single timestep of `model`, a cognitive model or an environment model, on
`input`, without the other side of a simulation, and return the sampled output, the new
state of the model, and whether its parameters are valid, as a `Bool`, which is `true`
unless the model sets `parameters_valid` to `false` in its [`ModelOutput`](@ref). A warning
then says so. Under a compiler like Reactant.jl, the flag can be a traced Bool, which is
returned without a warning.

Nothing is kept between calls, so pass the returned state and output on as `previous_state`
and `previous_output` to simulate the next timestep. [`simulate_timestep!`](@ref) does the
same for an [`InstantiatedModel`](@ref), which keeps them. This is type stable, which an
instantiated model isn't, so it is the faster of the two.

The output is in a `NamedTuple` with the names the model gave it, as in `output.choice`. The
input must be a `NamedTuple` with every input in the model's attributes, from
[`attribute_names`](@ref), or an `ArgumentError` is thrown. Parameters that aren't given
take the values in [`default_parameters`](@ref), if `model` provides defaults for them, and
the names of the parameters, the state and the previous output are checked as in a full
simulation.

# Arguments
- `model::AbstractTimestepModel`: the model.
- `input::NamedTuple`: what the model receives on this timestep, such as `(; reward = 1.0)`
  for a cognitive model. An entry that isn't there is [`NoValue`](@ref).
- `parameters::NamedTuple`: the parameters of `model`, with its default values for those
  that aren't given, if it provides any.
- `timestep_size=1`: how much time this timestep covers.
- `rng::AbstractRNG=default_rng()`: the random number generator to sample from.
- `previous_state=initialize_state(model, ...)`: the state of `model` before this timestep,
  by default its initial state from the full parameters and `rng`, in an
  [`InitializationContext`](@ref). A state that `model` changes in place will be changed.
- `previous_output=output_before_first_timestep(model)`: the output before this timestep.
  By default every output is [`NoInitialValue`](@ref).
- `check_parameter_domains::Bool=true`: whether the parameters are checked against their
  domains in [`parameter_domains`](@ref), as for a whole simulation.
- `warn_on_invalid_parameters::Bool=true`: whether a warning says when the parameters turn
  invalid on the timestep.

# Examples
```jldoctest
using CognitiveModeling
using Distributions: Bernoulli

struct RescorlaWagner <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(model::RescorlaWagner, context::InitializationContext)
    return (; expected_reward = 0.5)
end

function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    return ModelOutput((; choice = Bernoulli(Vₜ)), (; expected_reward = Vₜ))
end

function CognitiveModeling.attribute_names(model::RescorlaWagner)
    return ModelAttributes(; parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice)
end

parameters = (; learning_rate = 0.5)

#The first timestep starts from the initial state
action, state = simulate_timestep(RescorlaWagner(), (; reward = 1.0); parameters)

#The next one continues from what the first returned
action, state = simulate_timestep(
    RescorlaWagner(),
    (; reward = 1.0);
    parameters,
    previous_state = state,
    previous_output = action,
)

state

# output

(expected_reward = 0.875,)
```
"""
@inline function simulate_timestep(
    model::AbstractTimestepModel,
    input;
    parameters::NamedTuple,
    timestep_size=1,
    rng::AbstractRNG=default_rng(),
    previous_state=initial_state(
        model,
        InitializationContext(
            bundle_parameters(model, merge_default_parameters(model, parameters)), rng
        ),
    ),
    previous_output=output_before_first_timestep(model),
    check_parameter_domains::Bool=true,
    warn_on_invalid_parameters::Bool=true,
)

    #Check what can be checked of the model alone: its attributes, its submodels, and that its domains and its default parameters are under names in its attributes
    check_model(model)

    #Fill in the default parameters
    parameters = merge_default_parameters(model, parameters)

    #Check the names of the parameters, the state and the previous output against attribute_names, and that each parameter is within its domain, unless that check is left out
    check_match_attribute_names(model, parameters, previous_state, previous_output)
    check_parameter_domains && check_parameters_in_domains(model, parameters)

    #Simulate the timestep, where nothing is selected for saving, since everything is returned, with the parameters of a model with submodels bundled
    timestep_values = simulate_timestep_one_model(
        model,
        input,
        previous_state,
        previous_output,
        bundle_parameters(model, parameters),
        timestep_size,
        rng,
        SaveTrajectories(),
    )

    #Warn when the parameters turned invalid, which nothing can branch on when the flag must be masked
    parameters_valid = parameters_are_valid(timestep_values.parameters_valid)
    if warn_on_invalid_parameters && !must_be_masked(parameters_valid) && !parameters_valid
        warn_of_invalid_parameters_on_timestep(model, "")
    end

    return timestep_values.output, timestep_values.state, parameters_valid
end

"""
    simulate_timestep!(instantiated_model::InstantiatedModel, input; timestep_size=1,
                       rng=default_rng(), warn_on_invalid_parameters=true)

Simulate a single timestep of `instantiated_model` on `input`, update it, and return the
sampled output. What `instantiated_model.save_trajectories` selects of the state, the input,
the output and the output distribution is added to `instantiated_model.trajectories`,
together with the size of the timestep.

When the model sets `parameters_valid` to `false` in its [`ModelOutput`](@ref), the
instantiated model is left as it was before the timestep, nothing is added to its
trajectories, and a warning says so, unless `warn_on_invalid_parameters` is `false`. The
output is still returned. [`simulate_timestep`](@ref) gives the new state of such a
timestep. A flag that must be masked, as under a compiler like Reactant.jl, is an error,
since whether the instantiated model is updated depends on it: use `simulate_timestep`.

The output is in a `NamedTuple` with the names the model gave it, as in `output.choice`, as
for [`simulate_timestep`](@ref). The input must be a `NamedTuple` with every input in the
model's attributes, from [`attribute_names`](@ref), or an `ArgumentError` is thrown.

# Arguments
- `instantiated_model::InstantiatedModel`: the model to update.
- `input::NamedTuple`: what the model receives on this timestep, such as `(; reward = 1.0)`
  for a cognitive model. An entry that isn't there is [`NoValue`](@ref).
- `timestep_size=1`: how much time this timestep covers.
- `rng::AbstractRNG=default_rng()`: the random number generator to sample from.
- `warn_on_invalid_parameters::Bool=true`: whether a warning says when the parameters turn
  invalid on the timestep.

# Examples
```jldoctest
using CognitiveModeling
using Distributions: Bernoulli

struct RescorlaWagner <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(model::RescorlaWagner, context::InitializationContext)
    return (; expected_reward = 0.5)
end

function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    return ModelOutput((; choice = Bernoulli(Vₜ)), (; expected_reward = Vₜ))
end

function CognitiveModeling.attribute_names(model::RescorlaWagner)
    return ModelAttributes(; parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice)
end

agent = InstantiatedModel(RescorlaWagner(), (; learning_rate = 0.5); save_trajectories = SaveTrajectories(SaveEverything()))

simulate_timestep!(agent, (; reward = 1.0))
simulate_timestep!(agent, (; reward = 1.0))

with_initial_timestep(agent.trajectories).states

# output

3-element Vector{Any}:
 (expected_reward = 0.5,)
 (expected_reward = 0.75,)
 (expected_reward = 0.875,)
```
"""
function simulate_timestep!(
    instantiated_model::InstantiatedModel,
    input;
    timestep_size=1,
    rng::AbstractRNG=default_rng(),
    warn_on_invalid_parameters::Bool=true,
)

    #Simulate the timestep
    timestep_values = simulate_timestep_one_model(
        instantiated_model.model,
        input,
        instantiated_model.state,
        instantiated_model.previous_output,
        bundle_parameters(instantiated_model.model, instantiated_model.parameters),
        timestep_size,
        rng,
        instantiated_model.save_trajectories,
    )

    #Whether the instantiated model is updated depends on the flag, which nothing can branch on when it must be masked
    if flag_must_be_masked(timestep_values.parameters_valid)
        throw(
            ArgumentError(
                "simulate_timestep! can't simulate a model whose parameters_valid must be masked, such as a Bool that a compiler like Reactant.jl traces, since whether the instantiated model is updated depends on it. Use simulate_timestep, which returns the flag.",
            ),
        )
    end

    #When the parameters turned invalid, the instantiated model stays as it was before the timestep
    if !parameters_are_valid(timestep_values.parameters_valid)
        if warn_on_invalid_parameters
            warn_of_invalid_parameters_on_timestep(
                instantiated_model.model,
                ", so the instantiated model was left as it was before the timestep",
            )
        end
        return timestep_values.output
    end

    #Update the instantiated model
    instantiated_model.state = timestep_values.state
    instantiated_model.previous_output = timestep_values.output
    instantiated_model.n_timesteps += 1

    #Add to its trajectories
    if !saves_nothing(instantiated_model.save_trajectories)
        push!(instantiated_model.trajectories.states, timestep_values.saved.states)
        push!(instantiated_model.trajectories.inputs, timestep_values.saved.inputs)
        push!(instantiated_model.trajectories.outputs, timestep_values.saved.outputs)
        push!(
            instantiated_model.trajectories.output_distributions,
            timestep_values.saved.output_distributions,
        )
        push!(instantiated_model.trajectories.timestep_sizes, timestep_size)
    end

    return timestep_values.output
end
