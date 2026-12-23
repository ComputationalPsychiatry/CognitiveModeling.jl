## Functions that a model must implement ##

"""
    timestep_model(model::AbstractTimestepModel, context::ModelContext)::ModelOutput

Run a single timestep of `model`: update its state, and return what its outputs are sampled
from. For a cognitive model the outputs are its actions, and for an environment model the
observations it gives.

# Implementation
Every model must add a method of this function, which throws an error otherwise. A
simulation samples the outputs itself, from the `output_distribution` of the
[`ModelOutput`](@ref) that the method returns, so an output that isn't random is wrapped in
a [`Deterministic`](@ref). In simulations, anything else that is random, such as a change of
the state, should be sampled from `context.rng`. If states are mutated in place, a
[`prepare_state_for_saving`](@ref) method must be added. For use within PPLs, this function
can also have special implementations, and there may be special constraints: see the
documentation for the specific PPL for details.

# Examples
```jldoctest
using CognitiveModeling
using Distributions: BernoulliLogit

struct RescorlaWagner <: AbstractCognitiveModel end

function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)

    ## Unpack the context ##
    #Reward observed on this timestep
    r = context.input.reward
    #Expected reward from the previous state
    V₋₁ = context.previous_state.expected_reward
    #Learning rate parameter
    α = context.parameters.learning_rate
    #Inverse temperature parameter
    β = context.parameters.inverse_temperature

    ## Update state ##
    #Update expected reward using the Rescorla-Wagner rule
    Vₜ = V₋₁ + α * (r - V₋₁)

    ## Compute action probabilities ##
    #Softmax function, instantiated as a Bernoulli logit distribution
    Pₜ = BernoulliLogit(β * (Vₜ - 0.5))

    return ModelOutput((; choice = Pₜ), (; expected_reward = Vₜ))
end

parameters = (; learning_rate = 0.1, inverse_temperature = 2.0)
context = ModelContext(; input = (; reward = 1.0), previous_state = (; expected_reward = 0.5), previous_output = (; choice = NoValue()), parameters)

CognitiveModeling.timestep_model(RescorlaWagner(), context).new_state

# output

(expected_reward = 0.55,)
```
"""
function timestep_model(model::AbstractTimestepModel, context)
    return error(
        "There is no timestep_model method for $(describe_model(model)) with a context of type $(typeof(context)). Each model must define CognitiveModeling.timestep_model(model::$(typeof(model)), context::CognitiveModeling.ModelContext).",
    )
end

"""
    initialize_state(model::AbstractSubmodel, context::InitializationContext)

Create the initial state that `model` has before its first timestep, which can depend on
its parameters, in `context.parameters`, as [`InitializationContext`](@ref) describes. A
submodel has one too, as an [`AbstractSubmodel`](@ref), and a model with submodels gives
each a context with its own parameters, as `AbstractSubmodel` shows.

# Implementation
Every model must add a method of this function, which throws an error otherwise. It returns
a `NamedTuple` with an entry for each state in the model's attributes that has a value
before the first timestep, also when the state is a single object, as in `(; rl_env)`. Every
other state starts as [`NoInitialValue`](@ref), such as a prediction error, so that
`(; expected_reward = 0.5)` starts a model with the states `expected_reward` and
`prediction_error` as `(; expected_reward = 0.5, prediction_error = NoInitialValue())`, and
a model without such a state returns an empty `NamedTuple`, `(;)`. The state of a submodel
that it leaves out starts as the submodel's own `initialize_state` gives it, completed in the
same way, with the context that [`InitializationContext`](@ref) makes for the submodel. A
name that isn't a state in the model's attributes is an error. A model whose initial state
is random samples it from `context.rng`, and says so with
[`is_stochastic_at_initialization`](@ref). For use within PPLs, this function can also have
special implementations: see the documentation for the specific PPL for details.

# Examples
```jldoctest
julia> struct RescorlaWagner <: AbstractCognitiveModel end

julia> function CognitiveModeling.initialize_state(
           model::RescorlaWagner, context::InitializationContext
       )
           return (; expected_reward = context.parameters.initial_value)
       end;

julia> CognitiveModeling.initialize_state(
           RescorlaWagner(), InitializationContext((; initial_value = 0.5))
       )
(expected_reward = 0.5,)
```
"""
function initialize_state(model::AbstractSubmodel, context)
    return error(
        "There is no initialize_state method for $(describe_model(model)) with a context of type $(typeof(context)). Each model must define CognitiveModeling.initialize_state(model::$(typeof(model)), context::CognitiveModeling.InitializationContext), which returns (;) if the model has no state.",
    )
end

"""
    attribute_names(model::AbstractSubmodel)::ModelAttributes

Return the names of the parameters, states, inputs and outputs of `model`, in a
[`ModelAttributes`](@ref). These are the names of the model's own attributes: those of its
submodels, which [`submodel_fields`](@ref) names, are their own.

The names define the model, so they must match what the model uses. The parameters are the
names that [`timestep_model`](@ref) and [`initialize_state`](@ref) read from the parameters.
The states are the names in the state that `initialize_state` returns and in `new_state`,
which `timestep_model` reads from `context.previous_state`. The inputs are the names that
`timestep_model` reads from `context.input`, and the outputs are the names in
`output_distribution`, which are also those in `context.previous_output`. For a cognitive
model the inputs are its observations and the outputs its actions, and for an environment
model the inputs are the actions it receives and the outputs the observations it gives.
Nothing checks that they match while the model runs.

# Implementation
Every model must add a method of this function, which throws an error otherwise. A model
without one kind of attribute gives `()` for it. [`simulate_session`](@ref) and
[`InstantiatedModel`](@ref) use the output names for the output before the first timestep,
and check the parameters, the previous output and the state against the names. A simulation
with an environment also checks that the two models fit together: the outputs of each must
be the inputs of the other, unless a [`NameMap`](@ref) says which of them are passed on, and
under which names.

# Examples
```jldoctest
julia> struct RescorlaWagner <: AbstractCognitiveModel end

julia> function CognitiveModeling.attribute_names(model::RescorlaWagner)
           return ModelAttributes(;
               parameters = (:learning_rate, :inverse_temperature),
               states = :expected_reward,
               inputs = :reward,
               outputs = :choice,
           )
       end;

julia> CognitiveModeling.attribute_names(RescorlaWagner()).parameters
(:learning_rate, :inverse_temperature)
```
"""
function attribute_names(model::AbstractSubmodel)
    return error(
        "There is no attribute_names method for $(describe_model(model)). Each model must define CognitiveModeling.attribute_names(model::$(typeof(model))), which returns a ModelAttributes with the names of its parameters, states, inputs and outputs.",
    )
end

## Functions that a model can implement ##

"""
    prepare_state_for_saving(model::AbstractSubmodel, state)

Return what a simulation saves of `state`, the state of a cognitive model or of an
environment model, as it is about to save it. The state that the next timestep starts from
isn't affected.

# Implementation
A model can add a method of this function. The default returns `state` as it is, so nothing
is copied, apart from the state of each submodel, which the submodel's own method prepares.
One which changes an object in its state in place must add a method which copies it, or all
the saved states show the final values, with no error. The method must return the state with
the names in the model's attributes, since a [`SaveTrajectories`](@ref) selects states by
those names. Nothing checks this while the model runs.

# Examples
```jldoctest
julia> struct LearnsInPlace <: AbstractCognitiveModel end

julia> function CognitiveModeling.prepare_state_for_saving(model::LearnsInPlace, state)
           return (; values = copy(state.values))
       end;

julia> state = (; values = [0.5, 0.5]);

julia> CognitiveModeling.prepare_state_for_saving(LearnsInPlace(), state).values === state.values
false
```
"""
function prepare_state_for_saving(model::AbstractSubmodel, state)
    return prepare_submodel_states_for_saving(model, state)
end

"""
    default_parameters(model::AbstractSubmodel)

Return the default parameter values of a cognitive model or of an environment model, such as
`(; learning_rate = 0.1)`, which [`InstantiatedModel`](@ref) and [`simulate_session`](@ref)
use for the parameters they aren't given. A default value under a name that isn't one of
the model's parameters throws an `ArgumentError` when the model is first used, as
[`CognitiveModeling.check_timestep_model`](@ref) describes. The display of a model shows
each default value after the name of its parameter, and
[`CognitiveModeling.get_default_parameters`](@ref) gives them together with those of the
model's submodels.

# Implementation
A model can add a method of this function. The default is an empty `NamedTuple`, `(;)`, so
there are no default values.
"""
function default_parameters(model::AbstractSubmodel)
    return (;)
end

"""
    parameter_domains(model::AbstractSubmodel)

Return the values that the parameters of `model`, a cognitive model or an environment
model, can take: a `NamedTuple` with a [`Domain`](@ref) under the name of each
parameter that has one. A parameter without a domain can take any value.

The parameters of a simulation and of a fitted session are checked against their domains
before anything runs, and a value outside its domain throws a
[`ParameterDomainError`](@ref), unless [`simulate_session`](@ref),
[`InstantiatedModel`](@ref) or [`SessionInfo`](@ref) is given
`check_parameter_domains = false`. A domain under a name that isn't one of the model's
parameters throws an `ArgumentError` when the model is first used, with or without that
check, as [`CognitiveModeling.check_timestep_model`](@ref) describes.
[`CognitiveModeling.discrete_parameter_names`](@ref) gives the discrete parameters, and
[`CognitiveModeling.continuous_parameter_names`](@ref) the continuous ones, which are
sampled in different ways. The display of a model shows each domain after the name of its
parameter, and [`CognitiveModeling.get_parameter_domains`](@ref) gives them together with
those of the model's submodels.

# Implementation
A model can add a method of this function. The default is an empty `NamedTuple`, `(;)`, so
that every parameter can take any value. A domain is best kept to the values the model
can't run without, since a value outside it stops a fit.

# Examples
```jldoctest
julia> struct CountsOptions <: AbstractCognitiveModel end

julia> function CognitiveModeling.attribute_names(model::CountsOptions)
           return ModelAttributes(; parameters = (:learning_rate, :n_options, :bias), states = (), inputs = (), outputs = ())
       end;

julia> function CognitiveModeling.parameter_domains(model::CountsOptions)
           return (;
               learning_rate = Domain(; lower = 0, upper = 1),
               n_options = Domain(; type = Integer, lower = 1),
           )
       end;

julia> CognitiveModeling.discrete_parameter_names(CountsOptions())
(:n_options,)

julia> CountsOptions()
-- Cognitive model --
Type: CountsOptions
Parameters:
  learning_rate ∈ [0, 1]
  n_options ∈ {1, 2, …}
  bias
States: none
Inputs: none
Outputs: none
```
"""
function parameter_domains(model::AbstractSubmodel)
    return (;)
end

"""
    input_domains(model::AbstractTimestepModel)

Return the values that the inputs of `model`, a cognitive model or an environment model, can
take: a `NamedTuple` with a [`Domain`](@ref) under the name of each input that has one. An
input without a domain can take any value. [`output_domains`](@ref) gives the domains of
the outputs in the same way.

The data of a fitted session is checked against the domains of its cognitive model once,
when it is read: the observations against the input domains, and the actions against the
output domains. A value outside its domain throws an `ArgumentError` that names its row in
the table, or its timestep in the session, and markers such as [`ImputedMissingValue`](@ref)
aren't checked. A domain under a name that isn't one of the model's inputs, or one of its
outputs for `output_domains`, throws an `ArgumentError` when the model is first used, as
[`CognitiveModeling.check_timestep_model`](@ref) describes. The display of a model shows
each domain after the name of its input or output.

# Implementation
A model can add a method of this function and of `output_domains`. The defaults are an empty
`NamedTuple`, `(;)`, so that every input and every output can take any value.

# Examples
```jldoctest
julia> struct ChoosesOption <: AbstractCognitiveModel end

julia> function CognitiveModeling.attribute_names(model::ChoosesOption)
           return ModelAttributes(; parameters = (), states = (), inputs = :reward, outputs = :choice)
       end;

julia> CognitiveModeling.input_domains(model::ChoosesOption) = (; reward = Domain(; lower = 0, upper = 1));

julia> CognitiveModeling.output_domains(model::ChoosesOption) = (; choice = Domain(; possible_values = (1, 2)));

julia> ChoosesOption()
-- Cognitive model --
Type: ChoosesOption
Parameters: none
States: none
Inputs:
  reward ∈ [0, 1]
Outputs:
  choice ∈ {1, 2}

julia> SessionInfo(ChoosesOption(), [0.5, 1.0], [1, 3]; who_starts = EnvironmentStarts())
ERROR: ArgumentError: The action choice at timestep 2 is 3, which isn't one of its possible values, (1, 2).
```
"""
function input_domains(model::AbstractTimestepModel)
    return (;)
end

"""
    output_domains(model::AbstractTimestepModel)

Return the values that the outputs of `model`, a cognitive model or an environment model,
can take: a `NamedTuple` with a [`Domain`](@ref) under the name of each output that has one,
as [`input_domains`](@ref) does for the inputs, which also tells how the actions in the data
are checked against them and gives an example. The default is an empty `NamedTuple`, `(;)`,
so that every output can take any value.
"""
function output_domains(model::AbstractTimestepModel)
    return (;)
end

"""
    state_domains(model::AbstractSubmodel)

Return the values that the states of `model`, a cognitive model, an environment model or a
submodel, can take: a `NamedTuple` with a [`Domain`](@ref) under the name of each state that
has one. A state without a domain can take any value.

The domains tell which values the states of a model take, such as those of a state with a
few possible values. The states of a model aren't checked against them while it runs. A
domain under a name that isn't one of the model's states throws an `ArgumentError` when the
model is first used, as [`CognitiveModeling.check_timestep_model`](@ref) describes. The
display of a model shows each domain after the name of its state, and
[`CognitiveModeling.get_state_domains`](@ref) gives the domains of a model together with
those of its submodels.

# Implementation
A model can add a method of this function. The default is an empty `NamedTuple`, `(;)`, so
that every state can take any value.

# Examples
```jldoctest
julia> struct SwitchesStrategy <: AbstractCognitiveModel end

julia> function CognitiveModeling.attribute_names(model::SwitchesStrategy)
           return ModelAttributes(; parameters = (), states = (:strategy, :expected_reward), inputs = :reward, outputs = :choice)
       end;

julia> function CognitiveModeling.state_domains(model::SwitchesStrategy)
           return (;
               strategy = Domain(; possible_values = (:explore, :exploit)),
               expected_reward = Domain(; lower = 0, upper = 1),
           )
       end;

julia> SwitchesStrategy()
-- Cognitive model --
Type: SwitchesStrategy
Parameters: none
States:
  strategy ∈ {:explore, :exploit}
  expected_reward ∈ [0, 1]
Inputs: reward
Outputs: choice
```
"""
function state_domains(model::AbstractSubmodel)
    return (;)
end

"""
    stopping_criterion(model::AbstractTimestepModel, state, parameters)

Return whether `model`, a cognitive model or an environment model, with `state` as its state
after a timestep and its `parameters`, has signaled for a simulation to stop there instead
of simulating all of `n_steps`.

[`simulate_session`](@ref) and [`simulate_session!`](@ref) check it for both models before
each timestep, with the states that the timestep before left. When it returns `true` for
either, no further timestep is simulated, and what is returned, and added to the
trajectories of instantiated models, has the timesteps that were simulated. When the
environment starts, the cognitive model has then made its last observation and acted on it,
and the environment doesn't receive that action. When the cognitive model starts, the
environment has then responded to the last action with an observation, and the cognitive
model doesn't receive that observation. A model whose criterion is already met before the
first timestep can't be simulated, and throws an error: a new simulation starts from the
initial state, and [`reset!`](@ref) puts an [`InstantiatedModel`](@ref) back there. A fitted
session checks it before every timestep too, and throws the same error when it is met before
the first, as [`SessionInfo`](@ref) describes. Under a compiler like Reactant.jl, a
criterion on traced values returns a traced Bool, and the simulation is then masked instead
of stopped, as `simulate_session` describes.

# Implementation
A model can add a method of this function, which returns a `Bool`, or a traced Bool under a
compiler like Reactant.jl. The default returns [`NoStoppingCriterion`](@ref), so a
simulation never stops early, and nothing checks the criterion.

# Examples
```jldoctest
julia> struct Maze <: AbstractEnvironmentModel end

julia> function CognitiveModeling.stopping_criterion(environment::Maze, state, parameters)
           return state.position == parameters.goal
       end;

julia> CognitiveModeling.stopping_criterion(Maze(), (; position = 4), (; goal = 4))
true
```
"""
function stopping_criterion(model::AbstractTimestepModel, state, parameters)
    return NoStoppingCriterion()
end

"""
    invalid_timestep(model::AbstractTimestepModel, context::ModelContext)

Return what `model`, a cognitive model or an environment model, gives on a timestep after a
[`ModelSelection`](@ref) has ruled it out, in a [`ModelOutput`](@ref): after its parameters
turned invalid on a timestep, or its [`CognitiveModeling.stopping_criterion`](@ref) was met,
as the state `invalid_models` of the selection says for both. `context` is the model's own
[`ModelContext`](@ref), as for [`timestep_model`](@ref), and its `previous_state` is the
state that the selection keeps for the model. The selection gives the outputs a weight of
zero, and keeps that state whatever this gives as the new state.

# Implementation
A model can add a method of this function. The default calls `timestep_model`, so a model
that is ruled out runs from the state that the selection keeps for it on every timestep
after. A model whose parameters can turn invalid, or which has a stopping criterion, can add
a method which gives its outputs from that state without running its update. The method must
give a `ModelOutput` of the same types as `timestep_model` gives, including numbers that
automatic differentiation tracks, or the timesteps of the selection have no single type. A
selection calls it from its second timestep on, and also on the first for a model without
outputs: on the first, any other model that is ruled out before it runs `timestep_model`. A
fit with Turing.jl calls [`CognitiveModeling.turing_invalid_timestep`](@ref), which calls
this function for a model that doesn't sample within its timesteps. A
[`ModelSelection`](@ref) warns, when it is made, of a model of it that has its own stopping
criterion but no method of this function.

# Examples
```jldoctest
julia> struct Shrinking <: AbstractCognitiveModel end

julia> function CognitiveModeling.invalid_timestep(model::Shrinking, context::ModelContext)
           level = context.previous_state.level
           return ModelOutput((; choice = level), context.previous_state)
       end;

julia> context = ModelContext(
           (; reward = 1.0), (; level = 0.2), (; choice = 0.3), (; rate = 0.5)
       );

julia> CognitiveModeling.invalid_timestep(Shrinking(), context).output_distribution
(choice = 0.2,)
```
"""
function invalid_timestep(model::AbstractTimestepModel, context::ModelContext)
    return timestep_model(model, context)
end

"""
    is_stochastic(model::AbstractTimestepModel)

Return whether `model`, a cognitive model or an environment model, samples randomly within
its timesteps, from the random number generator in its context, such as noise in how its
state changes. The outputs that it gives distributions for are sampled whatever this
returns.

# Implementation
A model which samples within its timesteps must add a method of this function which returns
`true`. The default returns `false`. Such a model also needs, for each inference backend it
is fitted with, a method of that backend's version of [`timestep_model`](@ref), such as
[`CognitiveModeling.turing_timestep_model`](@ref), which samples the same values as
variables of the fit. A fit of a model which returns `true` without one is an error.

# Examples
```jldoctest
julia> struct LearnsWithNoise <: AbstractCognitiveModel end

julia> CognitiveModeling.is_stochastic(model::LearnsWithNoise) = true;

julia> CognitiveModeling.is_stochastic(LearnsWithNoise())
true
```
"""
function is_stochastic(model::AbstractTimestepModel)
    return false
end

"""
    is_stochastic_at_initialization(model::AbstractSubmodel)

Return whether `model`, a cognitive model, an environment model or a submodel, samples
randomly when it creates the state it starts from, from the random number generator in the
context that [`initialize_state`](@ref) receives, such as a starting value drawn around a
parameter. A model says so for what its own `initialize_state` samples, and a submodel whose
state the model leaves out says so for its own.

# Implementation
A model which samples when it initializes must add a method of this function which returns
`true`. The default returns `false`. Such a model also needs, for each inference backend it
is fitted with, a method of that backend's version of [`initialize_state`](@ref), such as
[`CognitiveModeling.turing_initialize_state`](@ref), which samples the same values as
variables of the fit. A fit of a model which returns `true` without one is an error.

# Examples
```jldoctest
julia> struct StartsUncertain <: AbstractCognitiveModel end

julia> CognitiveModeling.is_stochastic_at_initialization(model::StartsUncertain) = true;

julia> CognitiveModeling.is_stochastic_at_initialization(StartsUncertain())
true
```
"""
function is_stochastic_at_initialization(model::AbstractSubmodel)
    return false
end

## Functions that a model with submodels implements ##

"""
    submodel_fields(model::AbstractSubmodel)::Tuple{Vararg{Symbol}}

Return the names of the fields of `model` that hold its submodels, each an
[`AbstractSubmodel`](@ref), as a tuple of `Symbol`s. The names are also those under which the
parameters and the state of each submodel are bundled. [`CognitiveModeling.submodels`](@ref)
reads the submodels from these fields.

# Implementation
A model with submodels adds a method of this function, which returns the names as a literal
tuple, so that they are known when the code is compiled. The default returns `()`, for a
model without submodels. A model whose submodels aren't fields of its own adds a method of
`submodels` instead.

# Examples
```jldoctest
julia> struct Perception <: AbstractSubmodel end

julia> struct Response <: AbstractSubmodel end

julia> struct PerceptionAndResponse <: AbstractCognitiveModel
           perception::Perception
           response::Response
       end

julia> CognitiveModeling.submodel_fields(model::PerceptionAndResponse) = (:perception, :response);

julia> CognitiveModeling.submodels(PerceptionAndResponse(Perception(), Response()))
(perception = Perception (submodel), response = Response (submodel))
```
"""
function submodel_fields(model::AbstractSubmodel)
    return ()
end

"""
    submodels(model::AbstractSubmodel)::NamedTuple

Return the submodels of `model` in a `NamedTuple`, each under the name that its parameters
and its state are bundled under. A model without submodels returns an empty `NamedTuple`,
`(;)`.

# Implementation
The default reads the fields that [`CognitiveModeling.submodel_fields`](@ref) names, which is
how most models declare their submodels. A model can add a method of this function instead,
when its submodels aren't fields of its own, such as a model that keeps them in a
`NamedTuple`. The method must return the same names whenever it is called on a model of the
same type, so that they are known when the code is compiled.
"""
function submodels(model::AbstractSubmodel)
    return fields_as_named_tuple(model, Val(submodel_fields(model)))
end

"""
    uses_submodel_prefixes(model::AbstractSubmodel)::Bool

Return whether the flat names of the parameters of the submodels of `model` start with the
name of their submodel and `__`, as in `perception__learning_rate`, so that two submodels can
have parameters of the same name. Without prefixes, the flat names are the submodels' own
names, as in `learning_rate`, and must then differ.

# Implementation
A model with submodels can add a method of this function. The default returns `false`. A
model whose submodels are chosen by its users, such as a generic combination of a perceptual
model and a response model, can take the choice as a keyword of its constructor and keep it
in its type, so that its own method returns it.
"""
function uses_submodel_prefixes(model::AbstractSubmodel)
    return false
end
