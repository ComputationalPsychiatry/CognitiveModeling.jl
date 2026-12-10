## Selecting what is saved ##
"""
    SaveEverything()

Marker for saving every attribute of a kind, used in [`SaveTrajectories`](@ref).
"""
struct SaveEverything end

"""
    SaveTrajectories(; states=(), inputs=(), outputs=(), output_distributions=(),
                     save_initial_timestep=true)
    SaveTrajectories(SaveEverything(); save_initial_timestep=true)

Which states, inputs, outputs and output distributions of a model a simulation or a fitted
session saves, by name, and whether it saves them from before the first timestep too.

`states`, `inputs`, `outputs` and `output_distributions` are each the names of that kind to
save, in a `Tuple` of `Symbol`s, a single `Symbol` or a `Vector` of them, or
[`SaveEverything`](@ref) for all of them. The names are those in the model's attributes,
from [`attribute_names`](@ref): for a cognitive model the inputs are its observations and
the outputs its actions, and for an environment model the inputs are the actions it receives
and the outputs the observations it gives. The output distributions are what the model gave
its outputs to be sampled from, named like the outputs. A kind that isn't given saves
nothing, so `SaveTrajectories()` saves nothing, which is the default everywhere, and
`SaveTrajectories(SaveEverything())` saves everything. The selections are read as
properties, such as `save_trajectories.states`.

A model with submodels keeps the state of each submodel under the submodel's name, which
selects all of that state. Some of its states are selected with the name of the submodel,
`=>`, and their names, as in `states = (:surprise, :perception => :expected_reward)`.
Several states go in a tuple, as in `:perception => (:expected_reward, :prediction_error)`,
and the states of a submodel of the submodel are selected in the same way, as in
`:perception => :learning => :expected_reward`. They are saved under the name of the
submodel, as the state keeps them, such as
`(; surprise = 0.1, perception = (; expected_reward = 0.5))`.

`save_initial_timestep` is whether the initial timestep is saved, timestep 0, before the
first timestep: the initial states, and the previous input and output, which are
[`BeforeFirstTimestep`](@ref) unless others are given. It is `true` by default, which
matters when the initial state depends on parameters that are fitted. The trajectories of a
session and of an instantiated model keep it apart from the timesteps, under
`initial_timestep`, so that element `t` of each vector is timestep `t` either way.

Saving some names of a kind gives a `NamedTuple` with those names on each timestep, and
saving none gives an empty one, `(;)`. Before the first timestep there is no output
distribution, so the initial timestep has `BeforeFirstTimestep()` for each name that is
saved.

Each model of a simulation has one: [`simulate_session`](@ref) and [`SessionInfo`](@ref)
take `save_cognitive_trajectories` and `save_environment_trajectories`, and an
[`InstantiatedModel`](@ref) takes `save_trajectories`. The trajectories that a simulation or
a session returns are named by their role: the cognitive model's inputs as `observations`
and outputs as `actions`, and the environment's inputs as `actions` and outputs as
`observations` under `environment`, as [`simulate_session`](@ref) describes.

# Examples
```jldoctest
julia> save_trajectories = SaveTrajectories(; outputs = :choice, states = (:expected_reward, :surprise))
SaveTrajectories
States: expected_reward, surprise
Inputs: none
Outputs: choice
Output distributions: none
Initial timestep: saved

julia> save_trajectories.states
(:expected_reward, :surprise)

julia> SaveTrajectories(SaveEverything()).inputs
SaveEverything()

julia> SaveTrajectories(SaveEverything(); save_initial_timestep = false).save_initial_timestep
false

julia> SaveTrajectories(; states = (:surprise, :perception => :expected_reward))
SaveTrajectories
States: surprise, perception.expected_reward
Inputs: none
Outputs: none
Output distributions: none
Initial timestep: saved
```
"""
struct SaveTrajectories{
    Tstates,Tinputs,Toutputs,Toutput_distributions,Tsave_initial_timestep
} end

#Takes the names by keyword, and puts each selection in the type, and whether the initial timestep is saved
function SaveTrajectories(;
    states=(),
    inputs=(),
    outputs=(),
    output_distributions=(),
    save_initial_timestep::Bool=true,
)
    return SaveTrajectories{
        as_state_selection(states),
        as_selection(inputs),
        as_selection(outputs),
        as_selection(output_distributions),
        save_initial_timestep,
    }()
end

#Saves everything of every kind
function SaveTrajectories(::SaveEverything; save_initial_timestep::Bool=true)
    return SaveTrajectories(;
        states=SaveEverything(),
        inputs=SaveEverything(),
        outputs=SaveEverything(),
        output_distributions=SaveEverything(),
        save_initial_timestep,
    )
end

"""
    as_selection(names)

Return `names` as a selection, which is how a [`SaveTrajectories`](@ref) keeps it:
[`SaveEverything`](@ref) as it is, and otherwise a `Tuple` of `Symbol`s, as
[`as_tuple`](@ref) makes it. Used by the constructor of [`SaveTrajectories`](@ref).
"""
as_selection(::SaveEverything) = SaveEverything()
as_selection(names) = as_tuple(names)::Tuple{Vararg{Symbol}}

#A Pair can't be in a type, so the states of a submodel are kept as a tuple of its name and the selection of them
"""
    as_state_selection(states)

Return `states` as the selection of states that a [`SaveTrajectories`](@ref) keeps:
[`SaveEverything`](@ref) as it is, and otherwise a `Tuple` with an entry for each of them,
as [`as_state_entries`](@ref) makes them: a `Symbol` for a state that is saved whole, and
for a submodel that some states are saved of, a `Tuple` of its name and the selection of
its states, in the same form. `(:surprise, :perception => :expected_reward)` is kept as
`(:surprise, (:perception, (:expected_reward,)))`. Used by the constructor of
[`SaveTrajectories`](@ref).
"""
as_state_selection(::SaveEverything) = SaveEverything()
as_state_selection(states::Union{Symbol,Tuple{Vararg{Symbol}}}) = as_tuple(states)
as_state_selection(states) = as_state_entries(as_tuple(states))

#One at a time off the front of the tuple, so that a selection from literals is inferred
"""
    as_state_entries(states::Tuple)
    as_state_entry(state)

Return the entries of a selection of states, as a [`SaveTrajectories`](@ref) keeps them, for
`states`, and for one of them, `state`, in a tuple: a `Symbol` as it is, for a state that
is saved whole, and `:submodel => states` as a `Tuple` of the name of the submodel and the
selection of its states, from [`as_state_selection`](@ref). A submodel with
[`SaveEverything`](@ref) is saved whole, and one that nothing is selected of is left out.
Anything else is a `TypeError`. Used by [`as_state_selection`](@ref).
"""
as_state_entries(::Tuple{}) = ()
function as_state_entries(states::Tuple)
    return (as_state_entry(first(states))..., as_state_entries(Base.tail(states))...)
end
as_state_entry(name::Symbol) = (name,)
as_state_entry(states::Pair{Symbol,SaveEverything}) = (first(states),)
function as_state_entry(states::Pair{Symbol})
    selection = as_state_selection(last(states))
    return isempty(selection) ? () : ((first(states), selection),)
end
as_state_entry(state) = (state::Union{Symbol,Pair{Symbol}},)

"""
    state_selection_as_given(selection)
    state_entry_as_given(entry)

Return the selection of states that a [`SaveTrajectories`](@ref) keeps, `selection`, and one
entry of it, `entry`, in the form that they are given in: the states of a submodel as
`:submodel => states`, from the tuple that [`as_state_selection`](@ref) keeps them as. Used
to read `save_trajectories.states`, and to display a `SaveTrajectories`.
"""
state_selection_as_given(selection::SaveEverything) = selection
state_selection_as_given(selection::Tuple{Vararg{Symbol}}) = selection
state_selection_as_given(selection::Tuple) = map(state_entry_as_given, selection)
state_entry_as_given(name::Symbol) = name
function state_entry_as_given(entry::Tuple{Symbol,Any})
    return first(entry) => state_selection_as_given(last(entry))
end

#Reads the selections in the type as properties, and whether the initial timestep is saved
function Base.getproperty(
    save_trajectories::SaveTrajectories{
        Tstates,Tinputs,Toutputs,Toutput_distributions,Tsave_initial_timestep
    },
    name::Symbol,
) where {Tstates,Tinputs,Toutputs,Toutput_distributions,Tsave_initial_timestep}
    if name === :states
        return state_selection_as_given(Tstates)
    elseif name === :inputs
        return Tinputs
    elseif name === :outputs
        return Toutputs
    elseif name === :output_distributions
        return Toutput_distributions
    elseif name === :save_initial_timestep
        return Tsave_initial_timestep
    else
        throw(FieldError(typeof(save_trajectories), name))
    end
end

function Base.propertynames(::SaveTrajectories)
    return (:states, :inputs, :outputs, :output_distributions, :save_initial_timestep)
end

## What was saved of an instantiated model ##

"""
    TrajectoryHistory(states, inputs, outputs, output_distributions, timestep_sizes,
                      initial_timestep)

The trajectories that an [`InstantiatedModel`](@ref) has saved so far, which
[`simulate_session!`](@ref) and [`simulate_timestep!`](@ref) add to.

Each argument is kept in a field of the same name, such as `trajectories.states`. The names
are the model's own: for a cognitive model the inputs are its observations and the outputs
its actions, and for an environment model the inputs are the actions it received and the
outputs the observations it gave. The model's [`SaveTrajectories`](@ref) selects what is
kept of each kind, and when it selects nothing at all, the vectors stay empty. Each vector
has one element for each timestep, so that element `t` is timestep `t`. Where the model
started, the initial timestep, is kept apart, under `initial_timestep`, when the
`SaveTrajectories` saves it, which it does by default, and [`with_initial_timestep`](@ref)
puts it in front of the vectors.

The vectors hold values of any type, since what is saved can change type from one timestep
to the next, as an output that is [`NoValue`](@ref) on some timesteps does. The initial
timestep is kept with its own type, which is the type parameter of the trajectories.

# Arguments
- `states::Vector{Any}`: the states of the model after each timestep, as returned by
  [`prepare_state_for_saving`](@ref).
- `inputs::Vector{Any}`: what the model received on each timestep.
- `outputs::Vector{Any}`: what the model gave on each timestep.
- `output_distributions::Vector{Any}`: what the model gave each output to be sampled from.
- `timestep_sizes::Vector{Any}`: how much time each timestep covered.
- `initial_timestep::Union{Nothing,NamedTuple}`: where the model started, in a `NamedTuple`
  with its initial state under `states`, every input in the model's attributes as
  [`BeforeFirstTimestep`](@ref) under `inputs`, since it has received nothing yet, its
  previous output under `outputs`, which by default has every output as
  `BeforeFirstTimestep()`, and `BeforeFirstTimestep()` for every output under
  `output_distributions`, since nothing was given yet, each as the `SaveTrajectories`
  selects it. It is `nothing` when the `SaveTrajectories` selects nothing, or doesn't save
  the initial timestep.
"""
struct TrajectoryHistory{Tinitial_timestep<:Union{Nothing,NamedTuple}}
    #Not typed, because what is saved can change type from one timestep to the next
    states::Vector{Any}
    inputs::Vector{Any}
    outputs::Vector{Any}
    output_distributions::Vector{Any}
    timestep_sizes::Vector{Any}
    #Typed, since where the model started is known when its trajectories are made
    initial_timestep::Tinitial_timestep
end

## What was saved of a session ##

"""
    SessionTrajectories(states, observations, actions, action_distributions, environment,
                        timestep_sizes, initial_timestep, parameters_valid, n_timesteps,
                        last_timestep,
                        submodel_states=(; cognitive_model=(;), environment=(;)))

The trajectories of one session, which are what changed over its timesteps, and how the
session ended. [`simulate_session`](@ref) and [`simulate_session!`](@ref) return one, and a
fitted session returns one for each sample.

Each argument is kept in a field of the same name, such as `trajectories.states`. The
trajectories of each kind are a vector with one element for each timestep, so that element
`t` is timestep `t`. Each element is a `NamedTuple` with what the [`SaveTrajectories`](@ref)
of its model selects of that kind, which is empty when it selects nothing. What is saved
from before the first timestep, the initial timestep, is kept apart, under
`initial_timestep`, and [`with_initial_timestep`](@ref) puts it in front of the vectors.
`NamedTuple(trajectories)` gives the fields in a `NamedTuple`.

In the REPL, the trajectories of a session show the number of timesteps, the names of what
was saved of each kind, for the cognitive model and for the environment, with the states of
a submodel after its name, as in `perception.expected_reward`, and whether the parameters
stayed valid. On one line, as inside a vector, they show the number of timesteps.

# Arguments
- `states`: the states of the cognitive model after each timestep, as returned by
  [`prepare_state_for_saving`](@ref).
- `observations`: the observations the cognitive model received.
- `actions`: the actions the cognitive model gave.
- `action_distributions`: what the cognitive model gave its actions to be sampled from.
- `environment`: the trajectories of the environment model in a `NamedTuple`, each in the
  environment's own names: its `states`, the `observations` it gave, the `actions` it
  received, and the `observation_distributions` it gave its observations to be sampled
  from. A fitted session without an environment has [`NoEnvironment`](@ref) instead.
- `timestep_sizes`: how much time each timestep covered: a single size for all of them, or a
  vector with the size of each.
- `initial_timestep`: what is saved from before the first timestep, timestep 0, when the
  `SaveTrajectories` of the cognitive model saves the initial timestep, in a `NamedTuple`
  with one value for each kind of trajectory, under the names of the vectors: the `states`
  before the first timestep, the previous `observations` and `actions`, which are
  [`BeforeFirstTimestep`](@ref) unless others are given, `BeforeFirstTimestep()` for each of
  the `action_distributions`, and the same of the environment under `environment`. Otherwise
  `nothing`.
- `parameters_valid`: whether the parameters of both models stayed valid on every timestep.
  With `false`, the trajectories end before the timestep on which a model set
  `parameters_valid` to `false` in its [`ModelOutput`](@ref), or, in a fitted session, before
  a [`stopping_criterion`](@ref) that was met while the data continues. It is a `Bool`, also
  for models that can't set it, except in a simulation that a compiler like Reactant.jl
  masked, where it can be a traced `Bool`.
- `n_timesteps`: the number of timesteps in the trajectories. A
  simulation that was masked, under a compiler like Reactant.jl, has every timestep in the
  vectors, of which the first `n_timesteps` were kept, as [`simulate_session`](@ref)
  describes.
- `last_timestep`: the last timestep that was simulated, from a simulation of models that
  can set `parameters_valid`, which is the timestep that turned invalid when
  `parameters_valid` is `false`: its number, under `timestep`, and whether the parameters of
  each model stayed valid on it, the cognitive model's under `parameters_valid` and the
  environment's under `environment`. Otherwise `nothing`.
- `submodel_states`: which of the states hold the state of a submodel, under
  `cognitive_model` for the cognitive model and under `environment` for the environment: the
  name of each submodel with a state, with those of its own submodels with a state in a
  `NamedTuple`, as [`CognitiveModeling.submodel_state_names`](@ref) gives them, so that
  `(; perception = (;))` says that `states[t].perception` is the state of the submodel
  `perception`. A model without submodels has `(;)`.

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
           FixedObservationsEnvironment((; reward = [1.0, 1.0, 0.0]));
           who_starts = EnvironmentStarts(),
           n_steps = 3,
           cognitive_parameters = (; learning_rate = 0.5),
           environment_parameters = (;),
           action_map = NameMap(),
           save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward, outputs = :choice),
       )
SessionTrajectories
Timesteps: 3, after the initial timestep
States: expected_reward
Observations: none
Actions: choice
Action distributions: none
Environment states: none
Environment observations: none
Environment actions: none
Environment observation distributions: none
Parameters valid: true

julia> trajectories.states
3-element Vector{@NamedTuple{expected_reward::Float64}}:
 (expected_reward = 0.75,)
 (expected_reward = 0.875,)
 (expected_reward = 0.4375,)

julia> trajectories.initial_timestep.states
(expected_reward = 0.5,)

julia> print(trajectories)
SessionTrajectories (3 timesteps)
```
"""
struct SessionTrajectories{
    Tstates,
    Tobservations,
    Tactions,
    Taction_distributions,
    Tenvironment,
    Ttimestep_sizes,
    Tinitial_timestep,
    Tparameters_valid,
    Tn_timesteps,
    Tlast_timestep,
    Tsubmodel_states,
}
    states::Tstates
    observations::Tobservations
    actions::Tactions
    action_distributions::Taction_distributions
    environment::Tenvironment
    timestep_sizes::Ttimestep_sizes
    initial_timestep::Tinitial_timestep
    parameters_valid::Tparameters_valid
    n_timesteps::Tn_timesteps
    last_timestep::Tlast_timestep
    submodel_states::Tsubmodel_states
end

#Trajectories of models without submodels, which keep no state of a submodel
function SessionTrajectories(
    states,
    observations,
    actions,
    action_distributions,
    environment,
    timestep_sizes,
    initial_timestep,
    parameters_valid,
    n_timesteps,
    last_timestep,
)
    return SessionTrajectories(
        states,
        observations,
        actions,
        action_distributions,
        environment,
        timestep_sizes,
        initial_timestep,
        parameters_valid,
        n_timesteps,
        last_timestep,
        (; cognitive_model=(;), environment=(;)),
    )
end

#The fields in a NamedTuple, for what a NamedTuple offers and the type doesn't, such as keys and merge
function Base.NamedTuple(trajectories::SessionTrajectories)
    return (;
        trajectories.states,
        trajectories.observations,
        trajectories.actions,
        trajectories.action_distributions,
        trajectories.environment,
        trajectories.timestep_sizes,
        trajectories.initial_timestep,
        trajectories.parameters_valid,
        trajectories.n_timesteps,
        trajectories.last_timestep,
        trajectories.submodel_states,
    )
end

#Two are equal when their fields are, as for a NamedTuple, since a type with vectors in its fields is otherwise only equal to itself
function Base.:(==)(
    first_trajectories::SessionTrajectories, second_trajectories::SessionTrajectories
)
    return NamedTuple(first_trajectories) == NamedTuple(second_trajectories)
end
function Base.isequal(
    first_trajectories::SessionTrajectories, second_trajectories::SessionTrajectories
)
    return isequal(NamedTuple(first_trajectories), NamedTuple(second_trajectories))
end

#Equal trajectories have the same hash, as isequal requires
function Base.hash(trajectories::SessionTrajectories, seed::UInt)
    return hash(NamedTuple(trajectories), hash(SessionTrajectories, seed))
end
