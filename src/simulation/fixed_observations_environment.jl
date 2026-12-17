## An environment which gives fixed observations ##

"""
    FixedObservationsEnvironment(observations; observation_priors=(;),
                                 impute_missing_observations=true)

An environment model which gives the observations in `observations` in order, an entry of
each on every timestep.

# Arguments
- `observations::NamedTuple`: a vector for each observation, with an entry for each
  timestep, such as `(; reward = [1.0, 0.0, 1.0])`. The vectors must have the same length.
  Each entry is given in a [`Deterministic`](@ref), so nothing is sampled. An entry that is
  [`NoValue`](@ref) is given as it is, for a timestep without that observation. An entry
  that is `missing` or [`ImputedMissingValue`](@ref) is an observation that was made but
  isn't known. The keyword arguments say what is given in its place.

# Keyword arguments
- `observation_priors::NamedTuple=(;)`: the distribution of each observation that has
  missing entries, such as `(; reward = Normal(0.5, 1))`. It is what the environment gives
  in place of a missing entry, so a simulation samples the observation from it, and a fitted
  session with the environment imputes it as a latent variable with that prior. The other
  observations don't inform it. Such a session scores the entries that aren't missing
  against what the environment gives, a [`Deterministic`](@ref), which it can when they are
  numbers or `Bool`s. An observation with a missing entry must have a prior, unless
  `impute_missing_observations` is `false`.
- `impute_missing_observations::Bool=true`: whether the missing entries are sampled from
  their priors. With `false`, each is given as [`UnimputedMissingValue`](@ref), which the
  cognitive model receives as it is, as with the keyword argument of the same name of
  [`SessionInfo`](@ref).

It takes no actions, so a simulation with a cognitive model that gives actions is given
`action_map = NameMap()`, which passes none of them on. Its [`attribute_names`](@ref) are
the observations as outputs, no inputs, no parameters, and the state
`n_observations_given`, the number of timesteps it has given its observations for. Its
[`stopping_criterion`](@ref) is met when every entry is given, so a simulation stops there
by itself, and `n_steps` is the most timesteps it can take. A timestep after the last entry
throws an error.

# Examples
```jldoctest
using CognitiveModeling

#A Rescorla-Wagner model which chooses when it expects more than half a reward
struct LearnsRewards <: AbstractCognitiveModel end
CognitiveModeling.initialize_state(model::LearnsRewards, context::InitializationContext) = (; expected_reward = 0.5)
function CognitiveModeling.timestep_model(model::LearnsRewards, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    return ModelOutput((; choice = Deterministic(Vₜ > 0.5)), (; expected_reward = Vₜ))
end
function CognitiveModeling.attribute_names(model::LearnsRewards)
    return ModelAttributes(; parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice)
end

#The rewards of three timesteps
environment = FixedObservationsEnvironment((; reward = [1.0, 0.0, 1.0]))

#The simulation stops after the three rewards, before it has simulated all of n_steps. The environment takes no actions, so the map passes none on
simulation = simulate_session(
    LearnsRewards(),
    environment;
    who_starts = EnvironmentStarts(),
    n_steps = 10,
    cognitive_parameters = (; learning_rate = 0.5),
    environment_parameters = (;),
    action_map = NameMap(),
    save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward, save_initial_timestep = false),
)

simulation.states

# output

3-element Vector{@NamedTuple{expected_reward::Float64}}:
 (expected_reward = 0.75,)
 (expected_reward = 0.375,)
 (expected_reward = 0.6875,)
```
"""
struct FixedObservationsEnvironment{
    Tobservations<:NamedTuple,Tobservation_priors<:NamedTuple
} <: AbstractEnvironmentModel
    observations::Tobservations
    observation_priors::Tobservation_priors

    #Takes a vector of the same length for each observation, and a prior for each with missing entries
    function FixedObservationsEnvironment(
        observations::NamedTuple;
        observation_priors::NamedTuple=(;),
        impute_missing_observations::Bool=true,
    )

        #There must be an observation to give, as a vector with an entry for each timestep
        if isempty(observations) ||
            !all(column -> column isa AbstractVector, values(observations))
            throw(
                ArgumentError(
                    "The observations of a FixedObservationsEnvironment must be a NamedTuple with a vector for each observation, such as (; reward = [1.0, 0.0, 1.0]), but they are $(repr(observations)).",
                ),
            )
        end

        #Every observation has an entry for every timestep
        n_entries = map(length, values(observations))
        if !all(==(first(n_entries)), n_entries)
            throw(
                DimensionMismatch(
                    "The observations of a FixedObservationsEnvironment must have an entry each for every timestep, but $(keys(observations)) have $n_entries entries.",
                ),
            )
        end

        #The missing entries become the marker for what is given in their place, and those to be sampled have a prior
        observations = map(
            column -> mark_missing_entries(column, impute_missing_observations),
            observations,
        )
        check_observation_priors(observations, observation_priors)

        #A name is only used once among the attributes, which ModelAttributes checks, so no observation can have the name of the state
        environment = new{typeof(observations),typeof(observation_priors)}(
            observations, observation_priors
        )
        attribute_names(environment)
        return environment
    end
end

#The observations are its outputs, it takes no actions, and it counts in its state how many timesteps it has given observations for
function attribute_names(
    ::FixedObservationsEnvironment{<:NamedTuple{observation_names}}
) where {observation_names}
    return ModelAttributes(;
        parameters=(), states=:n_observations_given, inputs=(), outputs=observation_names
    )
end

#Starts before the first entry
function initialize_state(::FixedObservationsEnvironment, context::InitializationContext)
    return (; n_observations_given=0)
end

#Gives the next entry of each observation
function timestep_model(environment::FixedObservationsEnvironment, context::ModelContext)
    n_observations_given = context.previous_state.n_observations_given + 1

    #Every entry is given once, and the environment doesn't start again from the first
    if n_observations_given > n_fixed_timesteps(environment)
        error(
            "The FixedObservationsEnvironment has given the observations of all its $(n_fixed_timesteps(environment)) timesteps, so it has none for another timestep. A simulation stops by itself after the last one, while a single timestep of simulate_timestep doesn't check that. A new call of simulate_session starts from the first again, and so does reset! of an InstantiatedModel.",
        )
    end

    #Give the entries of this timestep, each as fixed_observation wraps it, with its prior in place of a missing one
    entries = select_row(environment.observations, n_observations_given)
    observations = map(
        fixed_observation,
        entries,
        priors_of_observations(environment.observation_priors, entries),
    )
    return ModelOutput(observations, (; n_observations_given))
end

#A simulation stops when the last entry is given
function stopping_criterion(environment::FixedObservationsEnvironment, state, parameters)
    return state.n_observations_given >= n_fixed_timesteps(environment)
end

"""
    n_fixed_timesteps(environment)

Return the number of timesteps that `environment`, a
[`FixedObservationsEnvironment`](@ref), has observations for. Used by its timestep and by
its [`stopping_criterion`](@ref).
"""
function n_fixed_timesteps(environment::FixedObservationsEnvironment)
    return length(first(environment.observations))
end

"""
    fixed_observation(value, prior)

Return an entry of a [`FixedObservationsEnvironment`](@ref) as the environment gives it: in
a [`Deterministic`](@ref), so that nothing is sampled, as it is when it marks that there is
no value, such as [`NoValue`](@ref), or as `prior`, the prior of the observation, when it is
[`ImputedMissingValue`](@ref). Used by the timestep of a `FixedObservationsEnvironment`.
"""
function fixed_observation(value, prior)
    return value isa ImputedMissingValue ? prior : Deterministic(value)
end
fixed_observation(value::AbstractNoValue, prior) = value

"""
    priors_of_observations(observation_priors, observations)

Return a `NamedTuple` with the prior in `observation_priors` of each name of `observations`,
in their order, and `nothing` for a name without one. Used by the timestep of a
[`FixedObservationsEnvironment`](@ref).
"""
function priors_of_observations(
    observation_priors::NamedTuple, observations::NamedTuple{names}
) where {names}
    return NamedTuple{names}(map(name -> get(observation_priors, name, nothing), names))
end

#Decided by the element type, which the compiler knows, so that an environment without missing entries that is made inside a function has a known type, and keeps the vectors it was given
"""
    can_hold_missing_entry(column)

Return whether `column`, a vector with the entries of one observation of a
[`FixedObservationsEnvironment`](@ref), can hold an entry that is missing, `missing` or
[`ImputedMissingValue`](@ref), by its element type. Used by [`mark_missing_entries`](@ref)
and [`check_observation_priors`](@ref).
"""
function can_hold_missing_entry(column::AbstractVector)
    return Missing <: eltype(column) || ImputedMissingValue <: eltype(column)
end

#The markers stay among the entries, in a vector of the types that occur, and not beside them as in the data of a session: with a status for each timestep, Enzyme without runtime activity gives wrong gradients of a simulation whose observations aren't always given, and changes the observations, without an error. A vector of Any, as [1.0, NoValue()] is, gets its types here too
"""
    mark_missing_entries(column, impute)

Return `column`, a vector with the entries of one observation of a
[`FixedObservationsEnvironment`](@ref), with each missing entry as the marker for what is
given in its place, from [`missing_value_marker`](@ref): [`ImputedMissingValue`](@ref) for
the prior of the observation, when `impute` is `true`, and [`UnimputedMissingValue`](@ref)
otherwise. The element type of the vector has only the types that occur. A column that can't
hold a missing entry is returned as it is. Used by `FixedObservationsEnvironment`.
"""
function mark_missing_entries(column::AbstractVector, impute::Bool)
    can_hold_missing_entry(column) || return column
    marker = missing_value_marker(impute)
    marked = Any[
        is_missing_data_value(entry, (missing,)) ? marker : entry for entry in column
    ]
    return narrow_element_type(marked)
end

"""
    check_observation_priors(observations, observation_priors)

Throw an informative error when an observation in `observations` has an entry that is
[`ImputedMissingValue`](@ref) without a prior in `observation_priors`, or when a prior there
has a name that isn't an observation. Used by [`FixedObservationsEnvironment`](@ref).
"""
function check_observation_priors(observations::NamedTuple, observation_priors::NamedTuple)
    #Each prior is for one of the observations
    unknown_names = filter(name -> !haskey(observations, name), keys(observation_priors))
    if !isempty(unknown_names)
        throw(
            ArgumentError(
                "The observation_priors of a FixedObservationsEnvironment have $unknown_names, but its observations are $(keys(observations)).",
            ),
        )
    end

    #Each missing entry has a prior to be sampled from
    for name in keys(observations)
        column = observations[name]
        can_hold_missing_entry(column) || continue
        timestep = findfirst(value -> value isa ImputedMissingValue, column)
        if timestep !== nothing && !haskey(observation_priors, name)
            throw(
                ArgumentError(
                    "The observation $name of a FixedObservationsEnvironment is missing on timestep $timestep, but has no prior to be sampled from. Give one, such as observation_priors = (; $name = Normal(0, 1)), or let the cognitive model receive UnimputedMissingValue() in its place, with impute_missing_observations = false.",
                ),
            )
        end
    end
    return nothing
end
