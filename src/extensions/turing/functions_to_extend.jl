### FUNCTIONS THAT A COGNITIVE MODEL OR AN ENVIRONMENT MODEL CAN IMPLEMENT ###

"""
    turing_timestep_model(model::AbstractTimestepModel, context::ModelContext)

Create a Turing.jl model for a single timestep of `model`, a cognitive model or an
environment model, to be used as a submodel, which returns a [`ModelOutput`](@ref). This
needs Turing.jl to be loaded.

# Implementation
A model can add a method of this function. The default calls [`timestep_model`](@ref). A
model which samples within a timestep must add one, and so must a model that does anything
else differently in a Turing.jl model. It samples with `~` instead of from `context.rng`,
since the model otherwise has a different log density each time it is evaluated. Such a
model says that it samples with a method of [`CognitiveModeling.is_stochastic`](@ref), and
the default then throws an error instead of running it. The same holds for an environment
model, which fitting uses to fill in observations that are [`ImputedMissingValue`](@ref) in
the data: what it samples itself, such as a change of its state, must be sampled with `~`,
while fitting samples the observations from what it returns. A variable that is sampled on
some timesteps only must be chosen by the timestep or the data, and not by the parameters or
the state, since samples with different variables keep a sampler of Turing.jl from starting,
or give a wrong posterior, as the page [Fitting with Turing.jl](@ref) describes.

# Examples
```julia
using CognitiveModeling
using Turing

struct NoisyRescorlaWagner <: AbstractCognitiveModel end

#It samples noise within its timesteps
CognitiveModeling.is_stochastic(model::NoisyRescorlaWagner) = true

Turing.@model function CognitiveModeling.turing_timestep_model(
        model::NoisyRescorlaWagner,
        context::ModelContext,
    )

    ## Unpack the context ##
    #Reward observed on this timestep
    r = context.input.reward
    #Expected reward from the previous state
    V₋₁ = context.previous_state.expected_reward
    #Learning rate parameter
    α = context.parameters.learning_rate

    ## Update state ##
    #Sample the noise in the update
    ϵ ~ Normal(0, context.parameters.noise)
    #Update expected reward using the Rescorla-Wagner rule
    Vₜ = V₋₁ + α * (r - V₋₁) + ϵ

    return ModelOutput((; choice = BernoulliLogit(Vₜ - 0.5)), (; expected_reward = Vₜ))
end
```
"""
function turing_timestep_model end

"""
    turing_invalid_timestep(model::AbstractTimestepModel, context::ModelContext)

Create a Turing.jl model for a timestep of `model`, a cognitive model or an environment
model, after a [`ModelSelection`](@ref) has ruled it out, to be used as a submodel, which
returns a [`ModelOutput`](@ref), as [`CognitiveModeling.invalid_timestep`](@ref) does in a
simulation. This needs Turing.jl to be loaded.

# Implementation
A model can add a method of this function. The default calls `invalid_timestep` for a model
that doesn't sample within its timesteps, and runs [`turing_timestep_model`](@ref) for one
that does, as its method of [`CognitiveModeling.is_stochastic`](@ref) says. A method for a
model which samples within its timesteps must sample the same variables as its
`turing_timestep_model`, so that every sample of a fit has the same variables, and give a
`ModelOutput` of the same types. A model with a method of `turing_timestep_model` of its own
which doesn't sample within its timesteps needs a method of this function too, since the
default calls `invalid_timestep` for it.
"""
function turing_invalid_timestep end

"""
    turing_initialize_state(model::AbstractSubmodel, context::InitializationContext)

Create a Turing.jl model which gives the state of `model`, a cognitive model, an environment
model or a submodel, before the first timestep, to be used as a submodel, as
[`initialize_state`](@ref) does with the same [`InitializationContext`](@ref). As in a
simulation, every state that it leaves out starts as [`NoInitialValue`](@ref), and the state
of a submodel that it leaves out comes from the submodel's own method of this function.
This needs Turing.jl to be loaded.

# Implementation
A model can add a method of this function. The default calls `initialize_state`, which is
enough for most models, since a starting state that is fitted is simply one that is copied
from a parameter there: a fitted session runs it with the parameters of each evaluation, so
a prior on the parameter is a prior on the starting state. A model which samples something
of its own when it initializes, as its method of
[`is_stochastic_at_initialization`](@ref) says, needs to add a method, and sample it with
`~`, as for [`turing_timestep_model`](@ref), and a fit of such a model without one is an
error. Its variables are named under `initial_state`, or `initial_state.environment` for an
environment model, and those of a submodel whose state the model leaves out under the
submodel's name too, as in `initial_state.perception.V₀`.

# Examples
```julia
using CognitiveModeling
using Turing

struct UncertainStart <: AbstractCognitiveModel end

CognitiveModeling.is_stochastic_at_initialization(model::UncertainStart) = true

#Where the expected reward starts, sampled around the parameter for it in a simulation
function CognitiveModeling.initialize_state(
        model::UncertainStart,
        context::InitializationContext,
    )
    (; initial_value, initial_noise) = context.parameters
    return (; expected_reward = initial_value + initial_noise * randn(context.rng))
end

Turing.@model function CognitiveModeling.turing_initialize_state(
        model::UncertainStart,
        context::InitializationContext,
    )

    #Sample where the expected reward starts, around the parameter for it
    V₀ ~ Normal(context.parameters.initial_value, context.parameters.initial_noise)

    return (; expected_reward = V₀)
end
```
"""
function turing_initialize_state end

### FUNCTIONS THAT A PARAMETER MODEL IMPLEMENTS ###

"""
    turing_parameters_model(parameters_model, sessions_info::MultipleSessionsInfo)

Create the Turing.jl model of `parameters_model`, a parameter model, which gives or samples
the parameters of every session in `sessions_info`, for the cognitive model and the
environment model of a [`turing_full_model`](@ref), whose parameters are named with the
prefix `environment__`. This needs Turing.jl to be loaded.

The model must return a [`ParametersModelOutput`](@ref), with a `NamedTuple` that has one
entry for each parameter, named as the model names it, and a vector in each with one value
for every session, in the order of the sessions, as in `ParametersModelOutput(parameters)`.
Anything else that it computes goes in its `additional_output`, a `NamedTuple` with a name
for each value. The full model returns the whole output as `parameters_model_output`, and
gives it to the downstream model. Each subtype of [`AbstractParametersModel`](@ref) that
comes with CognitiveModeling.jl has a method.

# Implementation
A parameter model of one's own is a subtype of `AbstractParametersModel` with a method of
this function. It can read [`n_sessions`](@ref) and the data identifiers of the sessions
from `sessions_info`, and anything else from its own fields. The sessions of a full model
come without the table they were split from, so what it needs from the table, such as the
predictors of a regression, it reads when the full model is prepared, with
[`CognitiveModeling.session_column_values`](@ref) in a method of
[`CognitiveModeling.prepare_parameters_model`](@ref), which returns the parameter model that
this function then receives. When it gives parameters of the environment, a method of
[`CognitiveModeling.parameter_names`](@ref) which names them lets the full model run the
environment of every session, so that the observations in the data inform them. A method
can take `sessions_info` with its type, [`MultipleSessionsInfo`](@ref), or without it.
"""
function turing_parameters_model end

### FUNCTIONS THAT A DOWNSTREAM MODEL IMPLEMENTS ###

"""
    turing_downstream_model(downstream_model, sessions_info::MultipleSessionsInfo,
                            parameters_model_output, saved_trajectories)

Create the Turing.jl model of `downstream_model`, the final submodel of a
[`turing_full_model`](@ref), which is run after the sessions, with the sessions'
`sessions_info`, what the parameter model returned, and the trajectories the sessions saved.
`parameters_model_output` is the [`ParametersModelOutput`](@ref) of the parameter model: the
parameters of every session under `cognitive_parameters` and `environment_parameters`, and
what the parameter model computed beside them under `additional_output`, a `NamedTuple`
which is empty when it computed nothing else. This needs Turing.jl to be loaded.

The model can return anything, which the full model returns as its `downstream_values`.
[`NoDownstreamModel`](@ref) is the default, with a method which samples nothing and returns
`nothing`.

# Implementation
A downstream model is a subtype of [`AbstractDownstreamModel`](@ref) with a method of this
function, which can ignore any of the arguments. A regression of some measurement on a state
of the cognitive model, for instance, reads the state from `saved_trajectories`, a vector
with the [`SessionTrajectories`](@ref) of each session, as
[`turing_behavioral_session`](@ref) returns them, so the sessions must save that state: a
method of [`CognitiveModeling.trajectories_to_save`](@ref) for the downstream model says
which trajectories it reads, and the full model makes its sessions save them. What it reads
from the table of the sessions, it reads when the full model is prepared, in a method of
[`CognitiveModeling.prepare_downstream_model`](@ref), which returns the downstream model
that this function then receives. A method can take `sessions_info` with its type,
[`MultipleSessionsInfo`](@ref), or without it.
"""
function turing_downstream_model end
