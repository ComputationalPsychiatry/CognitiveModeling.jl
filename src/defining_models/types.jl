### SUPERTYPES OF MODELS ###

"""
    AbstractSubmodel

Supertype for submodels: parts of a model, held in its fields, with parameters and states of
their own, such as the perception and the response of a cognitive model. Every
[`AbstractTimestepModel`](@ref) is one, so that a cognitive model or an environment model can
be a submodel of another, and a part that is only ever a submodel, such as the hierarchy of
beliefs of a hierarchical Gaussian filter, subtypes this type directly.

A model says which of its fields hold submodels with [`submodel_fields`](@ref), and a
submodel can have submodels of its own. The parameters of a model with submodels are given
flat, under the names that [`CognitiveModeling.get_attribute_names`](@ref) gives, and the
model receives them bundled, in the contexts of [`timestep_model`](@ref) and
[`initialize_state`](@ref): its own under their names, and those of each submodel in a
`NamedTuple` under the submodel's name, as in `context.parameters.perception.learning_rate`.
Its state keeps the state of each submodel that has one in the same way, under the
submodel's name, and the model's own `timestep_model` builds it. Before the first timestep,
the model's `initialize_state` can leave the state of a submodel out, which then starts as
the submodel's own `initialize_state` gives it. The defaults and the domains of the
submodels' parameters are read from the submodels. A submodel has [`attribute_names`](@ref),
with the names of its own attributes only, [`initialize_state`](@ref),
[`default_parameters`](@ref), [`parameter_domains`](@ref), [`state_domains`](@ref),
[`prepare_state_for_saving`](@ref) and [`is_stochastic_at_initialization`](@ref), as a model
has them. What else it has, such as a function that updates it, and what that returns, is up
to the model that holds it. In the REPL, a submodel shows as a model does.

A submodel starts from a context with its own parameters, and the model's random number
generator and who starts, which [`InitializationContext`](@ref) makes from the model's
context and the submodel's name. A model that starts a submodel itself makes it in the same
way:
```julia
perception_state = initialize_state(
    model.perception, InitializationContext(context, :perception)
)
```
Passing on the model's random number generator keeps a simulation reproducible when a
submodel samples its initial state, which it otherwise samples from the default random
number generator, and who starts tells the submodel who moves first on each timestep.
"""
abstract type AbstractSubmodel end

"""
    AbstractTimestepModel

Supertype for timestep models: cognitive models and environment models, which every
function that a model implements or is used with takes. A model is a subtype of
[`AbstractCognitiveModel`](@ref) or of [`AbstractEnvironmentModel`](@ref), and generally not
of this type itself.

The two kinds work the same way, one timestep at a time: on each timestep a model receives
an input and gives an output, in a [`ModelContext`](@ref) and a [`ModelOutput`](@ref). In a
simulation or a fitted session, the outputs of the cognitive model are its actions, which
are the inputs of the environment model, and the outputs of the environment model are the
observations, which are the inputs of the cognitive model. A cognitive model can therefore
also serve as the environment of another. Every timestep model is also an
[`AbstractSubmodel`](@ref), so that it can be a submodel of another model.
"""
abstract type AbstractTimestepModel <: AbstractSubmodel end

"""
    AbstractCognitiveModel

Supertype for cognitive models, whose inputs are observations and whose outputs are actions.

In the REPL, a cognitive model shows its type, the values of its fields if it has any, its
submodels if it has any, and the names of its attributes, with those of its submodels as
[`CognitiveModeling.get_attribute_names`](@ref) collects them, or `not specified` if it has
no method of [`attribute_names`](@ref). A kind of attribute with more than five names shows only how many
there are, and `attribute_names` gives them. On one line, as inside a vector, a model shows
its type and its kind.

# Implementation
Create a subtype and add methods of [`timestep_model`](@ref), [`initialize_state`](@ref) and
[`attribute_names`](@ref) for it. A model can also add methods of
[`prepare_state_for_saving`](@ref), [`default_parameters`](@ref),
[`parameter_domains`](@ref), [`state_domains`](@ref), [`input_domains`](@ref),
[`output_domains`](@ref), [`stopping_criterion`](@ref), [`invalid_timestep`](@ref),
[`is_stochastic`](@ref) and [`is_stochastic_at_initialization`](@ref). An inference backend
can need methods of its own, which the documentation of that backend describes.

# Examples
```jldoctest
julia> struct ExampleModel <: AbstractCognitiveModel end

julia> function CognitiveModeling.attribute_names(model::ExampleModel)
           return ModelAttributes(;
               parameters = (:learning_rate, :noise),
               states = :expected_reward,
               inputs = :reward,
               outputs = (),
           )
       end;

julia> ExampleModel()
-- Cognitive model --
Type: ExampleModel
Parameters: learning_rate, noise
States: expected_reward
Inputs: reward
Outputs: none

julia> print(ExampleModel())
ExampleModel (cognitive model)
```
"""
abstract type AbstractCognitiveModel <: AbstractTimestepModel end

"""
    AbstractEnvironmentModel

Supertype for environment models, whose inputs are the actions of a cognitive model and
whose outputs are its observations.

An environment model shows in the REPL and on one line as a cognitive model does, with its
own kind.

# Implementation
Create a subtype and add the same methods as for an [`AbstractCognitiveModel`](@ref):
[`timestep_model`](@ref), [`initialize_state`](@ref) and [`attribute_names`](@ref), and
optionally [`prepare_state_for_saving`](@ref), [`default_parameters`](@ref),
[`parameter_domains`](@ref), [`state_domains`](@ref), [`input_domains`](@ref),
[`output_domains`](@ref), [`stopping_criterion`](@ref), [`invalid_timestep`](@ref),
[`is_stochastic`](@ref) and [`is_stochastic_at_initialization`](@ref). An inference backend
can need methods of its own, which the documentation of that backend describes.

See also [`simulate_session`](@ref), which has an example.

# Examples
```jldoctest
julia> struct ExampleEnvironment <: AbstractEnvironmentModel end

julia> function CognitiveModeling.attribute_names(environment::ExampleEnvironment)
           return ModelAttributes(;
               parameters = :reward_probability,
               states = (),
               inputs = :choice,
               outputs = :reward,
           )
       end;

julia> ExampleEnvironment()
-- Environment model --
Type: ExampleEnvironment
Parameters: reward_probability
States: none
Inputs: choice
Outputs: reward
```
"""
abstract type AbstractEnvironmentModel <: AbstractTimestepModel end

### MARKERS FOR A VALUE THAT ISN'T THERE ###

"""
    AbstractNoValue

Supertype for what stands in for a value that isn't there: [`NoValue`](@ref) for an
observation or an action on a timestep, [`NoInitialValue`](@ref) for a state, an observation
or an action that has no value yet, and in the data of a fitted session
[`UnimputedMissingValue`](@ref). A model which treats them all the same can check for
it, as in `context.input.reward isa AbstractNoValue`.
"""
abstract type AbstractNoValue end

"""
    NoValue()

Stand-in for an observation that isn't made, or an action that isn't taken, on a timestep,
as one entry of the observations or the actions `NamedTuple`, such as
`(; reward = NoValue())` or `(; choice = NoValue())`. Whether it is an observation or an
action is given by where it is. A model leaves an output out on a timestep with `no_output`
in its [`ModelOutput`](@ref). Before the first timestep, an observation or an action is
[`NoInitialValue`](@ref) instead.
"""
struct NoValue <: AbstractNoValue end

"""
    NoInitialValue()

Stand-in for a value that there is none of before the first timestep, as one entry of a
`NamedTuple`, such as `(; choice = NoInitialValue())`: a state of a model that has no value
before its first timestep, such as a prediction error, and an observation or an action from
before the first timestep.

A model starts with it for every state in its attributes that its
[`initialize_state`](@ref) leaves out. It receives it for every previous output on its
first timestep, and for every input too when the other side hasn't moved yet: a cognitive
model when the agent starts, and an environment model when the environment starts. An
environment model can also give it for an observation that follows from an action, such as a
reward, as long as there has been no action, as a [`CommonRLEnvironment`](@ref) does on the
first timestep. [`NoValue`](@ref) is different: it says that nothing was observed or done on
a timestep where there could have been something.

Before the first timestep is the initial timestep, timestep 0, which the trajectories of a
simulation, of an instantiated model and of a fitted session keep apart, under
`initial_timestep`, when their [`SaveTrajectories`](@ref) saves it, as it does by default.
Its observation and action are this marker unless others are given, and so is its size when
[`with_initial_timestep`](@ref) puts it in front of the others.
"""
struct NoInitialValue <: AbstractNoValue end

### TYPE FOR AN ACTION OR AN OBSERVATION THAT ISN'T RANDOM ###

"""
    Deterministic(value)

An action or an observation that is always `value`, for a cognitive model or an environment
model which gives it without any randomness, as in `(; reward = Deterministic(1.0))`.

A simulation samples every action and every observation with `rand`, and sampling from a
`Deterministic` gives `value` itself. The value is kept in the field `value`.

A simulation throws an error for a number, a string or a symbol that isn't wrapped, since
none of them is something to sample from. A vector, a tuple or a range that isn't wrapped is
sampled from as it is: `rand` picks one of its elements, with no error.

# Examples
```jldoctest
julia> using Random: Xoshiro

julia> rand(Xoshiro(1), Deterministic(1.0))
1.0

julia> ModelOutput((; choice = Deterministic(true))).output_distribution.choice.value
true
```
"""
struct Deterministic{T}
    value::T
end

#Sampling from it gives the value itself
function Base.rand(::AbstractRNG, deterministic::Deterministic)
    return deterministic.value
end

### TYPES FOR WHO MOVES FIRST ON A TIMESTEP ###

"""
    AgentStarts()

Make the agent move first on each timestep of a simulation or a fitted session.

On a timestep, the cognitive model updates and acts on the previous observation, and the
environment then responds to its action. On the first timestep, the cognitive model receives
an observation with every entry [`NoInitialValue`](@ref). Both models receive it as the
`who_starts` of their [`ModelContext`](@ref), so that a cognitive model can act before it
updates when that is what it means.

See also [`EnvironmentStarts`](@ref), [`UnknownWhoStarts`](@ref), [`simulate_session`](@ref)
and [`SessionInfo`](@ref).
"""
struct AgentStarts end

"""
    EnvironmentStarts()

Make the environment move first on each timestep of a simulation or a fitted session.

On a timestep, the environment gives an observation in response to the previous action, and
the cognitive model then updates and acts on it. On the first timestep, the environment
receives an action with every entry [`NoInitialValue`](@ref). Both models receive it as
the `who_starts` of their [`ModelContext`](@ref).

See also [`AgentStarts`](@ref), [`UnknownWhoStarts`](@ref), [`simulate_session`](@ref) and
[`SessionInfo`](@ref).
"""
struct EnvironmentStarts end

"""
    UnknownWhoStarts()

The `who_starts` of a [`ModelContext`](@ref) when neither side is known to move first on a
timestep, as when a model is simulated on a single input with [`simulate_timestep`](@ref),
or is used outside a simulation. [`AgentStarts`](@ref) and [`EnvironmentStarts`](@ref) are
the other two, which a simulation or a fitted session passes on from its own `who_starts`.
"""
struct UnknownWhoStarts end

### WHAT A MODEL RECEIVES AND RETURNS ###

"""
    ModelContext(; input, previous_state, previous_output, parameters, timestep_size=1,
                 rng=default_rng(), who_starts=UnknownWhoStarts())
    ModelContext(input, previous_state, previous_output, parameters, timestep_size=1,
                 rng=default_rng(), who_starts=UnknownWhoStarts())

Everything a model needs to run a single timestep, which [`timestep_model`](@ref) receives.
The arguments can be given by name, which says what each one is, or in this order.

Each argument is kept in a field of the same name, such as `context.input`. For a cognitive
model the input is its observation and the output its action, and for an environment model
the input is the action of the cognitive model and the output the observation it gives.

# Arguments
- `input`: what the model receives on this timestep, in a `NamedTuple` with the names the
  other side gave the entries, as in `context.input.reward`. An entry that isn't there on
  this timestep is [`NoValue`](@ref). On the first timestep, when the other side hasn't
  moved yet, every entry is [`NoInitialValue`](@ref).
- `previous_state`: the state of the model after the previous timestep. On the first
  timestep, this is the output of [`initialize_state`](@ref).
- `previous_output`: what the model gave on the previous timestep, in a `NamedTuple` with
  the names the model gave the entries, as in `context.previous_output.choice`. On the first
  timestep, each of them is [`NoInitialValue`](@ref).
- `parameters`: the parameters of the model, in a `NamedTuple`, with those of each of its
  submodels bundled under the submodel's name, as [`AbstractSubmodel`](@ref) describes.
- `timestep_size=1`: how much time this timestep covers; the difference between the end of
  the previous and the end of the current timestep.
- `rng=default_rng()`: the random number generator to sample from if anything in the model
  is random, so that a simulation can be reproduced.
- `who_starts=UnknownWhoStarts()`: who moves first on the timestep, [`AgentStarts`](@ref) or
  [`EnvironmentStarts`](@ref) as the simulation or the fitted session was told, or
  [`UnknownWhoStarts`](@ref) when neither is known. A model which can update before it acts
  or act before it updates can choose by it: for a cognitive model, with
  `EnvironmentStarts()` the input is this timestep's observation, and with `AgentStarts()`
  the previous timestep's.

# Examples
```jldoctest
julia> input = (; reward = 1.0);

julia> previous_state = (; expected_reward = 0.5);

julia> previous_output = (; choice = NoInitialValue());

julia> parameters = (; learning_rate = 0.1);

julia> ModelContext(; input, previous_state, previous_output, parameters).timestep_size
1

julia> ModelContext(; input, previous_state, previous_output, parameters, timestep_size = 0.5).timestep_size
0.5

julia> ModelContext(input, previous_state, previous_output, parameters).who_starts
UnknownWhoStarts()
```
"""
struct ModelContext{Tinput,Tstate,Toutput,Tparameters,Ttimestep_size,Trng,Twho_starts}
    input::Tinput
    previous_state::Tstate
    previous_output::Toutput
    parameters::Tparameters
    timestep_size::Ttimestep_size
    rng::Trng
    who_starts::Twho_starts
end

#Sets the timestep size to 1, the generator to the default one and who starts to unknown if they aren't specified
function ModelContext(
    input,
    previous_state,
    previous_output,
    parameters,
    timestep_size=1,
    rng::AbstractRNG=default_rng(),
    who_starts=UnknownWhoStarts(),
)
    return ModelContext{
        typeof(input),
        typeof(previous_state),
        typeof(previous_output),
        typeof(parameters),
        typeof(timestep_size),
        typeof(rng),
        typeof(who_starts),
    }(
        input, previous_state, previous_output, parameters, timestep_size, rng, who_starts
    )
end

#Takes the arguments by name, with the same defaults as the positional form
function ModelContext(;
    input,
    previous_state,
    previous_output,
    parameters,
    timestep_size=1,
    rng::AbstractRNG=default_rng(),
    who_starts=UnknownWhoStarts(),
)
    return ModelContext(
        input, previous_state, previous_output, parameters, timestep_size, rng, who_starts
    )
end

"""
    InitializationContext(parameters, rng=default_rng(), who_starts=UnknownWhoStarts())
    InitializationContext(; parameters, rng=default_rng(), who_starts=UnknownWhoStarts())
    InitializationContext(context::InitializationContext, name::Symbol)

Everything a model needs to create the state it has before its first timestep, which
[`initialize_state`](@ref) receives. The arguments can be given by name, which says what
each one is, or in this order.

Each argument is kept in a field of the same name, such as `context.parameters`.

The third form makes the context of the submodel `name` of a model whose context is
`context`, which the model gives the submodel's `initialize_state`: with the submodel's
parameters, which `context.parameters` has under `name`, and the model's random number
generator and who starts, as [`AbstractSubmodel`](@ref) shows.

# Arguments
- `parameters`: the parameters of the model, in a `NamedTuple`, with those of each of its
  submodels bundled under the submodel's name, as [`AbstractSubmodel`](@ref) describes,
  which also shows the context that a model gives each of its submodels.
- `rng=default_rng()`: the random number generator to sample from if the state that the
  model starts from is random, so that a simulation can be reproduced. A model which samples
  from it says so with [`is_stochastic_at_initialization`](@ref).
- `who_starts=UnknownWhoStarts()`: who moves first on each timestep, [`AgentStarts`](@ref)
  or [`EnvironmentStarts`](@ref) as the simulation or the fitted session was told, or
  [`UnknownWhoStarts`](@ref) when neither is known.

# Examples
```jldoctest
julia> context = InitializationContext(; parameters = (; initial_value = 0.5));

julia> context.parameters
(initial_value = 0.5,)

julia> InitializationContext((; initial_value = 0.5)).who_starts
UnknownWhoStarts()

julia> context = InitializationContext((; perception = (; initial_value = 0.5)));

julia> InitializationContext(context, :perception).parameters
(initial_value = 0.5,)
```
"""
struct InitializationContext{Tparameters,Trng,Twho_starts}
    parameters::Tparameters
    rng::Trng
    who_starts::Twho_starts
end

#Sets the generator to the default one and who starts to unknown if they aren't specified
function InitializationContext(
    parameters, rng::AbstractRNG=default_rng(), who_starts=UnknownWhoStarts()
)
    return InitializationContext{typeof(parameters),typeof(rng),typeof(who_starts)}(
        parameters, rng, who_starts
    )
end

#Takes the arguments by name, with the same defaults as the positional form
function InitializationContext(;
    parameters, rng::AbstractRNG=default_rng(), who_starts=UnknownWhoStarts()
)
    return InitializationContext(parameters, rng, who_starts)
end

#Makes the context of a submodel from that of its model, with the parameters under the submodel's name. The name is
#a constant where a model writes it out, so with constant propagation the parameters' type is inferred. Julia does
#that for small methods, so the error is thrown by a function of its own
function InitializationContext(context::InitializationContext, name::Symbol)
    parameters = context.parameters
    #A submodel's parameters are a NamedTuple, empty if it has none, so a name of anything else is a mistake
    if !(hasfield(typeof(parameters), name) && getfield(parameters, name) isa NamedTuple)
        throw_no_submodel_parameters(name, parameters)
    end
    return InitializationContext(
        getfield(parameters, name), context.rng, context.who_starts
    )
end

"""
    throw_no_submodel_parameters(name, parameters)

Throw the `ArgumentError` of [`InitializationContext`](@ref) for `name`, under which
`parameters`, the parameters of a model, have no `NamedTuple` of a submodel's parameters,
naming the parameters they have.
"""
@noinline function throw_no_submodel_parameters(name::Symbol, parameters)
    throw(
        ArgumentError(
            "InitializationContext(context, $(repr(name))) makes the context of a submodel named $name, but the parameters of the context have no NamedTuple of a submodel's parameters under that name. Their names are $(keys(parameters)).",
        ),
    )
end

"""
    ValidByDefault()

The default of `parameters_valid` in [`ModelOutput`](@ref), for a model whose parameters are
valid on every timestep. A model whose parameters can turn invalid gives a `Bool` instead.
Since the type says that the parameters are valid, a simulation or a fit of a model that
gives this checks nothing.
"""
struct ValidByDefault end

"""
    EveryOutputGiven()

The default of `no_output` in [`ModelOutput`](@ref), for a model that gives every one of its
outputs on every timestep. A model that leaves outputs out on some timesteps gives a `Bool`,
or a `NamedTuple` of them, instead. Since the type says that no output is left out, a
simulation or a fit of a model that gives this checks nothing.
"""
struct EveryOutputGiven end

"""
    NoStoppingCriterion()

What [`CognitiveModeling.stopping_criterion`](@ref) returns by default, for a model that
never signals for a session to stop before its last timestep. A model with a stopping
criterion returns a `Bool` instead. Since the type says that the criterion is never met, a
simulation or a fit of models that give this checks nothing.
"""
struct NoStoppingCriterion end

"""
    ModelOutput(output_distribution, new_state=(;); parameters_valid=ValidByDefault(),
                no_output=EveryOutputGiven())

The outputs of a model for a single timestep, which [`timestep_model`](@ref) returns.

Each argument is kept in a field of the same name, such as `output.new_state`.

# Arguments
- `output_distribution::NamedTuple`: what the model's outputs on this timestep are sampled
  from, in a `NamedTuple` with one entry for each output, such as
  `(; choice = Bernoulli(0.7))` for the action of a cognitive model, or
  `(; reward = Bernoulli(0.8))` for the observation an environment model gives. Each entry
  can be anything that works with `rand`, such as a distribution from Distributions.jl, or a
  [`Deterministic`](@ref) for an output that isn't random, and the sampled outputs keep the
  names. A model without outputs gives an empty `NamedTuple`, `(;)`.
- `new_state::NamedTuple=(;)`: the state of the model after this timestep, which is the
  `previous_state` of the next one, with one entry for each state in the model's
  attributes, also when the state is a single object, as in `(; rl_env)`. A model without a
  state gives an empty `NamedTuple`, `(;)`. The outputs are sampled after the state is made,
  so it can't depend on them: the model receives them as `context.previous_output` on the
  next timestep.
- `parameters_valid=ValidByDefault()`: whether the parameters are valid on this timestep,
  for a model whose parameters can turn invalid with the inputs it receives, such as a
  precision that becomes negative. Such a model gives a `Bool`, or a traced Bool under a
  compiler like Reactant.jl, on every timestep, also on the timesteps where its parameters
  are valid, as in `parameters_valid = precision > 0`. It never gives `ValidByDefault()` on
  some timesteps, and it must not depend on what the model samples within the timestep. When
  it is `false`, a simulation stops and leaves the timestep out, and a fit gives the
  parameters a probability of zero. The distributions of that timestep must still be ones
  that outputs can be sampled from, with finite parameters. A traced Bool masks the
  simulation instead of stopping it, as [`simulate_session`](@ref) describes. A model whose
  parameters are always valid leaves the default, [`ValidByDefault`](@ref).
- `no_output=EveryOutputGiven()`: whether the model leaves outputs out on this timestep, for
  a model that gives them on some timesteps only, such as a choice on go trials. Such a
  model gives a `Bool` for all of its outputs, as in `no_output = !is_go_trial`, or a
  `NamedTuple` with a `Bool` for each output that can be left out, as in
  `no_output = (; confidence = !is_asked)`, whose other outputs are always given. It gives
  it in the same form on every timestep. Where it is `true`, the output is
  [`NoValue`](@ref) for what receives it, the model itself on the next timestep and the
  other model, and in the trajectories, nothing is sampled for it, and a fit scores nothing
  for it. What `output_distribution` has for it then isn't used, but keep it of the same
  type as on the other timesteps, such as the distribution that the output would have had. A
  model that gives every output on every timestep leaves the default,
  [`EveryOutputGiven`](@ref).

# Examples
```jldoctest
julia> using Distributions: Bernoulli

julia> ModelOutput((; choice = Bernoulli(0.7)), (; expected_reward = 0.5)).new_state
(expected_reward = 0.5,)

julia> ModelOutput((; choice = Bernoulli(0.7))).new_state
NamedTuple()

julia> is_go_trial = false;

julia> ModelOutput((; choice = Bernoulli(0.7)); no_output = !is_go_trial).no_output
true
```
"""
struct ModelOutput{Toutput,Tstate,Tparameters_valid,Tno_output}
    output_distribution::Toutput
    new_state::Tstate
    parameters_valid::Tparameters_valid
    no_output::Tno_output

    #Only takes named output distributions and a named state, so that the model names every output and state. The flag is untyped, since a compiler like Reactant.jl gives the comparison that makes it a type of its own
    function ModelOutput(
        output_distribution::NamedTuple,
        new_state::NamedTuple=(;);
        parameters_valid=ValidByDefault(),
        no_output=EveryOutputGiven(),
    )
        check_no_output(no_output, output_distribution)
        return new{
            typeof(output_distribution),
            typeof(new_state),
            typeof(parameters_valid),
            typeof(no_output),
        }(
            output_distribution, new_state, parameters_valid, no_output
        )
    end
end

### THE NAMES OF A MODEL'S ATTRIBUTES ###

"""
    ModelAttributes(; parameters, states, inputs, outputs)

The names of the attributes of a model, which [`attribute_names`](@ref) returns.

For a cognitive model the inputs are its observations and the outputs its actions, and for
an environment model the inputs are the actions it receives and the outputs the observations
it gives.

Each argument is a `Tuple` of `Symbol`s, read as a property of the same name, such as
`attributes.parameters`. A single `Symbol` is put in a tuple, and a `Vector` of them is made
into one. All four must be given, and `()` means that the model has none of that kind. A
name can only be used once across the four kinds, so that it says which attribute of the
model is meant wherever the attributes are named together, and an `ArgumentError` is thrown
otherwise.

# Examples
```jldoctest
julia> attributes = ModelAttributes(;
           parameters = (:learning_rate, :inverse_temperature),
           states = :expected_reward,
           inputs = [:reward],
           outputs = (),
       )
ModelAttributes
Parameters: learning_rate, inverse_temperature
States: expected_reward
Inputs: reward
Outputs: none

julia> attributes.states
(:expected_reward,)

julia> ModelAttributes(; parameters = :choice, states = (), inputs = (), outputs = :choice)
ERROR: ArgumentError: The name choice is used for both a parameter and an output, but a model can only use a name for one attribute.
[...]
```
"""
struct ModelAttributes{Tparameters,Tstates,Tinputs,Toutputs} end

#Takes the names by keyword, puts a single name or a vector of names in a tuple, checks that each is used once, and keeps them in the type
function ModelAttributes(; parameters, states, inputs, outputs)
    attributes = ModelAttributes{
        as_tuple(parameters)::Tuple{Vararg{Symbol}},
        as_tuple(states)::Tuple{Vararg{Symbol}},
        as_tuple(inputs)::Tuple{Vararg{Symbol}},
        as_tuple(outputs)::Tuple{Vararg{Symbol}},
    }()
    check_unique_attribute_names(attributes)
    return attributes
end

"""
    as_tuple(values)

Return `values` as a `Tuple`: a tuple as it is, a vector as a tuple, and anything else in a
tuple of one. Used wherever an argument takes one value or several, such as the names given
to [`ModelAttributes`](@ref), which are then asserted to be `Symbol`s.
"""
as_tuple(values::Tuple) = values
as_tuple(values::AbstractVector) = Tuple(values)
as_tuple(value) = (value,)

"""
    check_unique_attribute_names(attributes)

Throw an `ArgumentError` if a name in `attributes`, a [`ModelAttributes`](@ref), is used for
more than one attribute, within a kind or across the kinds, and return nothing otherwise.
Whether the names are unique is decided by [`unique_names`](@ref), and the message is only
made when they aren't. Used by the constructor of `ModelAttributes` and by
[`check_submodels`](@ref).
"""
function check_unique_attribute_names(attributes::ModelAttributes)
    all_names = (
        attributes.parameters...,
        attributes.states...,
        attributes.inputs...,
        attributes.outputs...,
    )
    unique_names(all_names) || throw_duplicate_attribute_name(attributes)
    return nothing
end

"""
    unique_names(names)

Return whether no name in the tuple `names` appears twice. It is unrolled over the names
with [`has_name`](@ref). Used by [`check_unique_attribute_names`](@ref).
"""
unique_names(::Tuple{}) = true
function unique_names(names::Tuple)
    return !has_name(first(names), Base.tail(names)) && unique_names(Base.tail(names))
end

"""
    throw_duplicate_attribute_name(attributes)

Throw the `ArgumentError` of [`check_unique_attribute_names`](@ref), naming the first name
of `attributes` that is used twice and the kinds it is used for.
"""
@noinline function throw_duplicate_attribute_name(attributes::ModelAttributes)
    kinds = (
        ("a parameter", "parameters", attributes.parameters),
        ("a state", "states", attributes.states),
        ("an input", "inputs", attributes.inputs),
        ("an output", "outputs", attributes.outputs),
    )
    for (i, (kind, kinds_name, names)) in enumerate(kinds)
        allunique(names) || throw(
            ArgumentError(
                "The $kinds_name are named $names, but a model can only use a name for one attribute.",
            ),
        )
        for (other_kind, _, other_names) in kinds[(i + 1):end], name in names
            if name in other_names
                throw(
                    ArgumentError(
                        "The name $name is used for both $kind and $other_kind, but a model can only use a name for one attribute.",
                    ),
                )
            end
        end
    end
    return nothing
end

#Reads the names in the type as properties
function Base.getproperty(
    attributes::ModelAttributes{Tparameters,Tstates,Tinputs,Toutputs}, name::Symbol
) where {Tparameters,Tstates,Tinputs,Toutputs}
    if name === :parameters
        return Tparameters
    elseif name === :states
        return Tstates
    elseif name === :inputs
        return Tinputs
    elseif name === :outputs
        return Toutputs
    else
        throw(FieldError(typeof(attributes), name))
    end
end

Base.propertynames(::ModelAttributes) = (:parameters, :states, :inputs, :outputs)

### KINDS OF ATTRIBUTES ###

"""
    AbstractAttributeKind

Supertype of the kinds of attributes of a model: [`ParameterKind`](@ref) for its parameters,
[`StateKind`](@ref) for its states, and the subtypes of
[`AbstractObservableAttributeKind`](@ref), [`ObservationKind`](@ref) for the observations
and [`ActionKind`](@ref) for the actions. Used to say which kind of attribute something is.
"""
abstract type AbstractAttributeKind end

"""
    AbstractObservableAttributeKind

Supertype of the kinds of attributes that the data of a session has:
[`ObservationKind`](@ref) for the observations, which are the inputs in the attributes of
its cognitive model, and [`ActionKind`](@ref) for the actions, which are its outputs. Used
when a table is split into sessions and when the data of a session is named, to say which
of the two a column or a vector of data is.
"""
abstract type AbstractObservableAttributeKind <: AbstractAttributeKind end

"""
    ObservationKind()

The kind of attribute that the observations of a session are, see
[`AbstractObservableAttributeKind`](@ref).
"""
struct ObservationKind <: AbstractObservableAttributeKind end

"""
    ActionKind()

The kind of attribute that the actions of a session are, see
[`AbstractObservableAttributeKind`](@ref).
"""
struct ActionKind <: AbstractObservableAttributeKind end

"""
    ParameterKind()

The kind of attribute that the parameters of a model are, see
[`AbstractAttributeKind`](@ref).
"""
struct ParameterKind <: AbstractAttributeKind end

"""
    StateKind()

The kind of attribute that the states of a model are, see [`AbstractAttributeKind`](@ref).
"""
struct StateKind <: AbstractAttributeKind end

### PASSING NAMES BETWEEN MODELS ###

"""
    NameMap(names...)

Which outputs of one side of a simulation the other side receives, and under which names.

Each argument is `:given => :received`, for an output which has another name in the
receiver's attributes, or a single `Symbol`, for one which keeps its name. Outputs that
aren't in the map aren't passed on, and each name can only be there once.

[`simulate_session`](@ref) and [`simulate_session!`](@ref) take one as `observation_map`,
from the observations the environment model gives to those in the cognitive model's
attributes, and one as `action_map`, from the actions the cognitive model gives to those in
the environment model's attributes. A cognitive model and an environment which name things
differently, or where one gives something that isn't in the other's attributes, can then be
used together, and the map says which outputs the receiver gets: it must give exactly the
names in the receiver's attributes, from [`attribute_names`](@ref). `NameMap()` passes
nothing on, for a receiver without inputs in its attributes. Without a map, the two must
have the same names in their attributes.

[`ModelSelection`](@ref) takes maps too, for the inputs that each of its models receives
and the outputs that it gives.

# Examples
```jldoctest
julia> NameMap(:payoff => :reward, :cue)
NameMap(:payoff => :reward, :cue)

julia> NameMap(:payoff => :reward, :cue => :reward)
ERROR: ArgumentError: A NameMap can only give each name once, but it gives (:reward, :reward).
[...]
```
"""
struct NameMap{Tgiven,Treceived} end

#Takes the names one by one, and puts those given and those received in the type
function NameMap(names::Union{Symbol,Pair{Symbol,Symbol}}...)
    given = map(given_name, names)
    received = map(received_name, names)
    allunique(given) ||
        throw(ArgumentError("A NameMap can only take each name once, but it takes $given."))
    allunique(received) || throw(
        ArgumentError("A NameMap can only give each name once, but it gives $received.")
    )
    return NameMap{given,received}()
end

"""
    given_name(name)
    received_name(name)

Return the name an output is given under and the name it is received under, from one
argument of a [`NameMap`](@ref): the two sides of a `:given => :received` pair, or a single
`Symbol`, which is received under the name it is given with. Used by the constructor of
[`NameMap`](@ref).
"""
given_name(name::Symbol) = name
given_name(names::Pair{Symbol,Symbol}) = first(names)
received_name(name::Symbol) = name
received_name(names::Pair{Symbol,Symbol}) = last(names)

### THE VALUES A PARAMETER, A STATE, AN INPUT OR AN OUTPUT CAN TAKE ###

"""
    Domain(; type=Real, lower=-Inf, upper=Inf, possible_values=nothing, constraint=nothing)

The values that a parameter, a state, an input or an output of a cognitive model or an
environment model can take, which the model gives for it in [`parameter_domains`](@ref),
[`state_domains`](@ref), [`input_domains`](@ref) or [`output_domains`](@ref): values of
`type`, with the numbers in them between `lower` and `upper`, or among `possible_values`,
which satisfy `constraint`.

# Keyword arguments
- `type=Real`: the type of the values, `Real` unless it is given, or the type of the
  possible values when there are some. An abstract type takes every type of its kind, so
  with `Real` a value can be a `Float32`, a `Float64` or a number of an automatic
  differentiation package alike, and no value is converted. A type of whole numbers, such as
  `Integer`, takes every whole number, also in another number type, such as `3.0`, and
  `Bool` takes `true`, `false`, 0 and 1. A type that isn't a type of numbers, such as
  `AbstractString` or `Symbol`, is for a parameter such as the name of a strategy. An array
  type, such as `AbstractVector{Real}` or `AbstractMatrix{Integer}`, takes every array with
  as many dimensions, and a tuple type, such as `NTuple{3,Real}` or `Tuple{Vararg{Real}}`,
  takes tuples of its length, with each element a value of the type of the elements, so that
  `AbstractVector{Real}` takes a `Vector{Float64}` and a vector of numbers of automatic
  differentiation alike. An array type or a tuple type that leaves the type of its elements
  open, such as `AbstractVector{<:Real}` or `NTuple{3}`, is an error: give the type of the
  elements, as `AbstractVector{Real}` does. A type of floating-point numbers, such as
  `Float64` or `AbstractVector{Float64}`, is an error too: give `Real` or
  `AbstractVector{Real}`, which take them all.
- `lower=-Inf` and `upper=Inf`: the smallest and the largest value that is a real number,
  or element of an array or a tuple of real numbers, which are both in the domain. Values of
  another type have no bounds.
- `possible_values=nothing`: the values that a value, or each element of an array or a
  tuple, can take, in a tuple, such as `(:greedy, :random)` or `(2, 4, 8)`, or in a range,
  such as `1:4`. A number is compared by its value, so `4.0` is among `(2, 4, 8)`. Without
  `type`, the type is that of the possible values: `Symbol` for symbols, `Bool` for `true`
  and `false`, `Integer` for whole numbers, `Real` for other numbers and `AbstractString`
  for strings. A domain with possible values has no bounds.
- `constraint=nothing`: a function of the whole value which returns `true` when the value is
  in the domain, such as `sums_to_one(values) = sum(values) ≈ 1` for the
  probabilities of the options of a choice. It is called after the type, the bounds and the
  possible values are checked, and a named function names the constraint in errors and in
  the display of a model.

A parameter is discrete when it has possible values, or when its type, or the type of its
elements, is a type of whole numbers, or isn't a type of real numbers, and continuous
otherwise, as [`CognitiveModeling.discrete_parameter_names`](@ref) and
[`CognitiveModeling.continuous_parameter_names`](@ref) read it. The arguments are kept as
`domain.type`, `domain.lower`, `domain.upper`, `domain.possible_values` and
`domain.constraint`.

# Examples
```jldoctest
julia> learning_rate = Domain(; lower = 0, upper = 1)
Domain(; lower = 0, upper = 1)

julia> learning_rate.type, learning_rate.lower, learning_rate.upper
(Real, 0, 1)

julia> Domain(; type = Integer, lower = 1)
Domain(; type = Integer, lower = 1)

julia> Domain(; type = AbstractVector{Real}, lower = 0, upper = 1)
Domain(; type = AbstractVector{Real}, lower = 0, upper = 1)

julia> strategy = Domain(; possible_values = (:greedy, :random));

julia> strategy.type, strategy.possible_values
(Symbol, (:greedy, :random))

julia> sums_to_one(values) = sum(values) ≈ 1;

julia> Domain(; type = AbstractVector{Real}, constraint = sums_to_one)
Domain(; type = AbstractVector{Real}, constraint = sums_to_one)
```
"""
struct Domain{Ttype,Telement,Tlower<:Real,Tupper<:Real,Tpossible_values,Tconstraint}
    lower::Tlower
    upper::Tupper
    possible_values::Tpossible_values
    constraint::Tconstraint

    #Takes the type of the values, the bounds, the possible values and the constraint, and checks that they fit together. The type and the type of its elements are kept in the type of the domain, so that a value is checked against them without looking them up when a model runs
    function Domain(;
        type::Union{Type,Nothing}=nothing,
        lower::Real=(-Inf),
        upper::Real=Inf,
        possible_values=nothing,
        constraint=nothing,
    )

        #The possible values are in a tuple or a range, which are the same objects each time parameter_domains runs. A vector would be made again each time, and its length isn't known when the code is compiled
        if !(possible_values isa Union{Nothing,Tuple,AbstractRange})
            throw(
                ArgumentError(
                    "A Domain takes its possible values in a tuple, such as (:greedy, :random), or in a range, such as 1:4, but it was given possible_values = $(repr(possible_values)).",
                ),
            )
        elseif possible_values !== nothing && isempty(possible_values)
            throw(
                ArgumentError(
                    "A Domain takes at least one possible value, but it was given possible_values = $(repr(possible_values)).",
                ),
            )
        end

        #Without a type, the type is that of the possible values, or Real
        type = something(type, type_of_possible_values(possible_values))

        #An array type or a tuple type that leaves the type of its elements open, as AbstractVector{<:Real} does, is a new type each time parameter_domains runs, which makes every check slow, and which Mooncake.jl can't differentiate through
        if has_open_element_type(type)
            throw(
                ArgumentError(
                    "A Domain was given type = $type, which leaves the type of its elements open. Give the type of the elements, as in AbstractVector{Real}, which takes arrays with elements of every real number type, NTuple{3,Real}, or AbstractVector{Any} for elements of any type.",
                ),
            )
        end

        #The type of the elements of an array or a tuple, and of a single value the type itself
        element_type = type_of_elements(type)

        #A type of floating-point numbers would leave out the other ones, and the numbers of automatic differentiation packages, also as the type of the elements
        if type <: AbstractFloat
            throw(
                ArgumentError(
                    "A Domain was given type = $type, but a type of floating-point numbers leaves out the others, and the numbers of automatic differentiation packages. Give Real, the default, for a parameter that is a real number.",
                ),
            )
        elseif element_type <: AbstractFloat
            throw(
                ArgumentError(
                    "A Domain was given type = $type, whose elements are floating-point numbers, but these leave out the others, and the numbers of automatic differentiation packages. Give elements of type Real, as in AbstractVector{Real} or NTuple{3,Real}.",
                ),
            )
        end

        #Only real numbers have bounds, also as the elements of an array or a tuple
        if !(element_type <: Real) && (lower != -Inf || upper != Inf)
            throw(
                ArgumentError(
                    "A Domain with type = $type was given the bounds lower = $lower and upper = $upper, but only a parameter that is a real number, or an array or a tuple of real numbers, has bounds.",
                ),
            )
        end

        #The bounds are numbers, with the lower one at most the upper one
        if isnan(lower) || isnan(upper) || lower > upper
            throw(
                ArgumentError(
                    "The lower bound of a Domain is at most its upper bound, but it was given lower = $lower and upper = $upper.",
                ),
            )
        end

        #Possible values say what the parameter takes, which bounds would only repeat or contradict
        if possible_values !== nothing && (lower != -Inf || upper != Inf)
            throw(
                ArgumentError(
                    "A Domain takes possible values or bounds, but it was given possible_values = $(repr(possible_values)) and the bounds lower = $lower and upper = $upper.",
                ),
            )
        end

        #Each possible value is a value of the type of the elements
        if possible_values !== nothing &&
            !all(value -> is_value_of_type(value, element_type), possible_values)
            throw(
                ArgumentError(
                    "A Domain with type = $type was given possible_values = $(repr(possible_values)), but each of them must be a value of type $element_type.",
                ),
            )
        end
        return new{
            type,
            element_type,
            typeof(lower),
            typeof(upper),
            typeof(possible_values),
            typeof(constraint),
        }(
            lower, upper, possible_values, constraint
        )
    end
end

"""
    type_of_possible_values(possible_values)

Return the type that a [`Domain`](@ref) with `possible_values` and no type has:
`Real` without possible values, and otherwise the type of the possible values, widened to
`Integer` for whole numbers, `Real` for other numbers and `AbstractString` for strings, so
that `(2, 4, 8)` is `Integer` and `(:greedy, :random)` is `Symbol`.
"""
type_of_possible_values(::Nothing) = Real
function type_of_possible_values(possible_values::Union{Tuple,AbstractRange})
    type = eltype(possible_values)
    type <: Bool && return Bool
    type <: Integer && return Integer
    type <: Real && return Real
    type <: AbstractString && return AbstractString
    return type
end

"""
    is_value_of_type(value, type)

Return whether `value` is a value of `type`, as a [`Domain`](@ref) takes it: a real
number as [`takes_value`](@ref) decides, and any other value when it is of the type. Used by
`Domain` for its possible values.
"""
is_value_of_type(value::Real, type::Type) = type <: Real && takes_value(type, value)
is_value_of_type(value, type::Type) = value isa type

"""
    type_of_elements(type)

Return the type of the elements of `type` when it is an array type or a tuple type, such as
`Real` for `AbstractVector{Real}` or `NTuple{3,Real}`, and `type` itself otherwise. Used by
[`Domain`](@ref).
"""
function type_of_elements(type::Type)
    type <: Union{AbstractArray,Tuple} && return eltype(type)
    return type
end

#Julia's eltype gives Any for an array type whose element type is open, as for AbstractVector{<:Real}, and also for AbstractVector{Any}, which is the only one of them whose elements are all of type Any
"""
    has_open_element_type(type)

Return whether `type` is an array type which leaves the type of its elements open, such as
`AbstractVector{<:Real}` or `AbstractVector`, or a tuple type with a type variable, such as
`NTuple{3}`. Used by [`Domain`](@ref).
"""
function has_open_element_type(type::Type)
    type <: AbstractArray && return eltype(type) === Any && !(type <: AbstractArray{Any})
    type <: Tuple && return !(type isa DataType)
    return false
end

#Reads the type of the values, which is in the type of the domain, as a property next to the bounds
function Base.getproperty(domain::Domain{Ttype}, name::Symbol) where {Ttype}
    name === :type && return Ttype
    return getfield(domain, name)
end

function Base.propertynames(::Domain)
    return (:type, :lower, :upper, :possible_values, :constraint)
end

#Shows the domain as it is written, with the arguments that aren't the defaults
function Base.show(io::IO, domain::Domain)
    arguments = String[]
    domain.type === type_of_possible_values(domain.possible_values) ||
        push!(arguments, "type = $(domain.type)")
    domain.lower == -Inf || push!(arguments, "lower = $(domain.lower)")
    domain.upper == Inf || push!(arguments, "upper = $(domain.upper)")
    domain.possible_values === nothing ||
        push!(arguments, "possible_values = $(repr(domain.possible_values))")
    if domain.constraint !== nothing
        name = something(name_of_constraint(domain.constraint), "an anonymous function")
        push!(arguments, "constraint = $name")
    end
    print(io, "Domain(")
    isempty(arguments) || print(io, "; ", join(arguments, ", "))
    print(io, ")")
    return nothing
end

"""
    is_discrete(domain)

Return whether a parameter with `domain`, a [`Domain`](@ref), is discrete: when it has
possible values, or when its type, or the type of its elements when it is an array type or a
tuple type, is a type of whole numbers, or isn't a type of real numbers. Used by
[`discrete_parameter_names`](@ref).
"""
function is_discrete(
    ::Domain{Ttype,Telement,Tlower,Tupper,Tpossible_values}
) where {Ttype,Telement,Tlower,Tupper,Tpossible_values}
    return Tpossible_values !== Nothing || !(Telement <: Real) || Telement <: Integer
end

"""
    name_of_constraint(constraint)

Return the name of `constraint`, the constraint of a [`Domain`](@ref), as errors and
the display of a model write it: the name of a function, such as `sums_to_one`, `nothing` for
an anonymous function, and the object as it is shown otherwise.
"""
function name_of_constraint(constraint::Function)
    name = string(nameof(constraint))
    return startswith(name, "#") ? nothing : name
end
name_of_constraint(constraint) = repr(constraint)

### ERRORS ###

"""
    ParameterDomainError(message)

The error that is thrown when a parameter of a cognitive model or an environment model has a
value outside its domain in [`parameter_domains`](@ref): of another type than the domain's,
below its lower bound or above its upper bound, not one of its possible values, or not
satisfying its constraint.

A simulation and a fit stop with it. Give the parameters priors or transformations that stay
within the domains, or leave the check out with `check_parameter_domains = false` in
[`simulate_session`](@ref), [`simulate_timestep`](@ref), [`InstantiatedModel`](@ref) or
[`SessionInfo`](@ref).

# Examples
```jldoctest
julia> sprint(showerror, ParameterDomainError("The parameter learning_rate is 1.5, which is outside its domain, from 0 to 1."))
"ParameterDomainError: The parameter learning_rate is 1.5, which is outside its domain, from 0 to 1."
```
"""
struct ParameterDomainError <: Exception
    message::AbstractString
end

#Prints the message when the error isn't caught
function Base.showerror(io::IO, error::ParameterDomainError)
    print(io, "ParameterDomainError: ", error.message)
    return nothing
end
