### Turing.jl MODELS WHICH USERS CALL, DEFINED IN THE TURING EXTENSION ###

"""
    TuringBackend()

Marker of Turing.jl as the inference backend, which [`full_model`](@ref),
[`session_model`](@ref) and [`multiple_sessions_model`](@ref) take to make Turing.jl
models. This needs Turing.jl to be loaded.
"""
struct TuringBackend <: AbstractInferenceBackend end

"""
    turing_behavioral_session(session_info::SessionInfo, cognitive_parameters)
    turing_behavioral_session(session_info::SessionInfo, cognitive_parameters,
                              environment_parameters=(;))

Create a Turing.jl model of one session: the cognitive model in `session_info` goes through
the timesteps of its data with `cognitive_parameters`, and the actions in the data are
scored against the action distributions it gives. The second form is for a session with an
environment model, which takes its parameters too. This needs Turing.jl to be loaded.

[`session_model`](@ref) with `TuringBackend()` makes this model. It is a building block for
a Turing.jl model which samples the parameters, as a submodel with its own prefix:
`to_submodel(prefix(session_model(TuringBackend(), ...), @varname(session)), false)`.
[`multiple_sessions_model`](@ref) runs one for each of several sessions, and
[`full_model`](@ref) samples their parameters too.

# Arguments
- `session_info::SessionInfo`: the data, the models and the settings of the session,
  prepared once with [`SessionInfo`](@ref).
- `cognitive_parameters::NamedTuple`: the parameters of the cognitive model, usually the
  random variables of the model around this one. Those it doesn't have take the values in
  [`default_parameters`](@ref), if the model provides defaults for them.
- `environment_parameters::NamedTuple=(;)`: the parameters of the environment model, with
  its default values for those that aren't given, if it provides any. A session without an
  environment takes none.

# What it does
In outline, the model of a session without an environment looks like this. It is not the
actual code, which also checks the names and the parameters, and saves what is selected:

```julia
#The state where the session starts, which a model can sample
state ~ to_submodel(
    turing_initialize_state(cognitive_model, InitializationContext(cognitive_parameters))
)

for t in 1:n_timesteps

    #The cognitive model gives a distribution for each action, under the prefix timesteps[t]
    output ~ to_submodel(turing_timestep_model(cognitive_model, context))

    #An action that is missing in the data is a latent variable with that distribution
    choice.imputed ~ output.output_distribution.choice
end

#The actions in the data are scored once, against the distributions of their timesteps
actions_to_condition_on ~ product_distribution(action_distributions)

#The parameters as they were given, and the trajectories over the timesteps that the SaveTrajectories select
return (; cognitive_parameters, environment_parameters, saved_trajectories)
```

A session which includes its environment runs the environment model in the same way on each
timestep, before the cognitive model when the environment starts and after it when the agent
starts, and scores the observations in the data like the actions.

The states where the session starts come from [`turing_initialize_state`](@ref) of each
model with the parameters in an [`InitializationContext`](@ref), so that a starting state
which is a parameter is fitted like any other, and a model can sample its start. Both models
are treated the same way on each timestep: [`turing_timestep_model`](@ref) of the cognitive
model runs as a submodel with the prefix `timesteps[t]`, so a model which samples within a
timestep has its own variables for each timestep, such as `timesteps[3].noise`, and an
environment model runs with the prefix `timesteps[t].environment`. The outputs of each, the
actions and the observations, are then taken from the data where they are recorded, and
where the data has [`ImputedMissingValue`](@ref) they are imputed from what the model gave:
as a latent variable with that distribution, named `timesteps[3].choice.imputed` or
`timesteps[3].environment.reward.imputed`, or as the value itself if it is a
[`Deterministic`](@ref). Where the data has [`SimulatedMissingValue`](@ref), as in a session
from [`decondition_sessions`](@ref), they are simulated in the same way, as latent variables
named `timesteps[3].choice.simulated`. Where the data has [`UnimputedMissingValue`](@ref),
or a marker for nothing happening, the models receive the marker as it is, and nothing is
sampled or scored for it. The actions in the data are scored at the end as observed values,
in one product over every action and timestep, against the distributions the cognitive model
gave for them, which Turing.jl's `pointwise_loglikelihoods` with `factorize = true` splits
into the log-likelihood of each action, also of outputs whose values aren't numbers. The
observations in the data are scored the same way against the distributions the environment
gave, so that they inform the missing values and the environment's parameters. A
`Deterministic` is scored as a point mass, with a log density of 0 for its value and `-Inf`
for any other, and only a number, a `Bool`, an array of them, or a `NamedTuple` of those can
be, so a value in the data that the model gives as another kind of `Deterministic` is an
error, and so is one where the model gave nothing, [`NoValue`](@ref). When the session
doesn't include its environment, as the `include_environment` of `session_info` decides,
which by default is when no observation in the data, and no action that the environment
receives, is `ImputedMissingValue()` or `SimulatedMissingValue()`, and the environment's
trajectories aren't saved, the session is the same as one without an environment, with the
same variables. The [`stopping_criterion`](@ref) of the models is checked before every
timestep, as [`SessionInfo`](@ref) describes, so that a session from
[`decondition_sessions`](@ref) can end early, as a simulation does.

# What it returns
A `NamedTuple` with `cognitive_parameters` and `environment_parameters`, the parameters as
they were given, without the default values of the models, and `saved_trajectories`, the
trajectories that the `SaveTrajectories` of `session_info` select, which `returned(model,
chain)` gives for each sample. The trajectories are a [`SessionTrajectories`](@ref), as
[`simulate_session`](@ref) returns: `states`, `observations`, `actions` and
`action_distributions` of the cognitive model, `environment` with the `states`,
`observations`, `actions` and `observation_distributions` of the environment when the
session has one, which are empty when it didn't run, and [`NoEnvironment`](@ref) when it has
none, and `timestep_sizes`. Each is a vector with one element for each timestep that ran, so
that element `t` is timestep `t`. What is saved from before the first timestep is under
`initial_timestep`: the previous observation and action, which are
[`NoInitialValue`](@ref) unless others are given, `NoInitialValue()` for every
distribution, and the initial states, which can depend on the parameters. A
[`SaveTrajectories`](@ref) with `save_initial_timestep = false` leaves it out, as `nothing`,
and [`with_initial_timestep`](@ref) puts it in front of the vectors. The returned actions
and observations are those the models received, with the imputed values. `timestep_sizes`
has the size of each timestep when anything is selected, and is empty otherwise.
`n_timesteps` is the number of timesteps that ran, and `last_timestep` is `nothing`.
`parameters_valid` is a `Bool`, whether the parameters stayed valid, also for models that
can't set it in their [`ModelOutput`](@ref), since a [`stopping_criterion`](@ref) met while
the data continues counts as parameters that turned invalid. When a model sets it to
`false`, or such a criterion is met, the session gives the parameters a log density of
`-Inf`, ends before that timestep and scores nothing, so the trajectories end before it, and
the variables of the later timesteps don't exist for that sample, which can keep a sampler
from starting, as [`turing_full_model`](@ref) describes. Any latent variable in a session,
imputed or from a model which samples within a timestep, greatly increases the amount of
estimated variables, which will generally make fitting the model much slower.

# Examples
```julia
using CognitiveModeling
using Turing

#The model to fit, a Rescorla-Wagner model with a softmax choice
struct RescorlaWagner <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(model::RescorlaWagner, context::InitializationContext)
    return (; expected_reward = context.parameters.initial_value)
end

function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    Pₜ = BernoulliLogit(context.parameters.inverse_temperature * (Vₜ - 0.5))
    return ModelOutput((; choice = Pₜ), (; expected_reward = Vₜ))
end

function CognitiveModeling.attribute_names(model::RescorlaWagner)
    return ModelAttributes(;
        parameters = (:learning_rate, :inverse_temperature, :initial_value),
        states = :expected_reward,
        inputs = :reward,
        outputs = :choice,
    )
end

CognitiveModeling.default_parameters(model::RescorlaWagner) = (; initial_value = 0.5)

#The data of one session, where the third choice wasn't recorded, prepared once
session_info = SessionInfo(
    RescorlaWagner(),
    (; reward = [1.0, 0.0, 1.0, 1.0]),
    (; choice = [true, false, ImputedMissingValue(), true]);
    who_starts = EnvironmentStarts(),
    impute_missing_actions = true,
    save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward),
)

#Priors on the parameters, and the session as a submodel
@model function fit_one_session(session_info)
    learning_rate ~ Beta(2, 2)
    inverse_temperature ~ LogNormal(0, 1)
    session ~ to_submodel(
        prefix(
            session_model(
                TuringBackend(), session_info, (; learning_rate, inverse_temperature)
            ),
            @varname(session),
        ),
        false,
    )
    return session
end

chain = sample(fit_one_session(session_info), NUTS(), 1000)

#The parameters and the expected rewards on each timestep, for each sample
returned_values = returned(fit_one_session(session_info), chain)
returned_values[1].saved_trajectories.states

#The same as chains, which merge into one
parameters = sampled_session_parameters(returned_values)
trajectories = sampled_session_trajectories(returned_values)
merge(parameters, trajectories)
```
"""
function turing_behavioral_session end

"""
    turing_multiple_behavioral_sessions(sessions_info::MultipleSessionsInfo,
                                        cognitive_parameters, environment_parameters=(;),
                                        parallelization=SerialSessions())

Create a Turing.jl model which runs [`turing_behavioral_session`](@ref) for every session in
`sessions_info`, each with its own cognitive parameters, as a submodel with the prefix
`sessions[i]`, so that a latent variable of the third session is named like
`sessions[3].timesteps[2].choice.imputed`. Sessions whose data the model simulates, such as
those that [`decondition_sessions`](@ref) gives, have the prefix `simulated_sessions[i]`
instead, as in `simulated_sessions[3].timesteps[2].choice.simulated`. Which session `i` is
stands in `sessions_info.session_ids[i]`, and [`session_index`](@ref) gives `i` for a data
identifier. Environment parameters can only be given when the sessions have an environment
model. With [`ParallelSessions`](@ref)`()` as `parallelization`, after the environment
parameters, which are `(;)` for sessions without an environment, the sessions run over the
threads Julia was started with. **The model that is evaluated, which is the outermost one,
must then be marked with `setthreadsafe(model, true)` from DynamicPPL**, since the log
density of a threaded model that isn't is wrong with no error; the sessions throw an error
when it isn't marked. See `parallelization` in [`full_model`](@ref) with `TuringBackend()`.
This needs Turing.jl to be loaded.

`cognitive_parameters` is a `NamedTuple` with one vector for each parameter, with one value
for every session in the order of `sessions_info`, which is what a parameter model returns,
see [`turing_parameters_model`](@ref), and `environment_parameters` is in the same form. It
returns a `NamedTuple` with `cognitive_parameters` and `environment_parameters` as they were
given, and `saved_trajectories`, a vector with the trajectories each session saved, in the
same order, as [`turing_behavioral_session`](@ref) returns them.
[`multiple_sessions_model`](@ref) with `TuringBackend()` makes this model, and takes
`parallelization` as a keyword. It is a building block for a Turing.jl model which samples
the parameters of the sessions in some way of its own, as a submodel without a prefix:
`to_submodel(multiple_sessions_model(TuringBackend(), sessions_info, parameters), false)`.
[`full_model`](@ref) does this with parameter models. A model of one's own can return
the same `NamedTuple`, and [`sampled_session_trajectories`](@ref) and
[`sampled_session_parameters`](@ref) then read what it returns too, also when it transforms
its variables into the parameters.
"""
function turing_multiple_behavioral_sessions end

#The docstring of the method that the Turing.jl extension adds, attached to its signature below, since the method can't be defined here
"""
    full_model(::TuringBackend, sessions_info::MultipleSessionsInfo, parameters_model;
               downstream_model=NoDownstreamModel(), fixed_parameters=(;),
               parallelization=SerialSessions())

Create the Turing.jl model which fits a cognitive model to several sessions, in three parts:
`parameters_model` gives or samples the parameters of every session, for the cognitive model
and for the environment model, the sessions in `sessions_info` run with them as
[`turing_multiple_behavioral_sessions`](@ref), and `downstream_model` can do something with
the trajectories they saved, such as a regression of a measurement on a state. The parts are
prepared with [`prepare_full_model`](@ref), and the model is [`turing_full_model`](@ref) of
the prepared parts. This needs Turing.jl to be loaded.

# Arguments
- `sessions_info::MultipleSessionsInfo`: the sessions, prepared once with
  [`MultipleSessionsInfo`](@ref).
- `parameters_model`: the parameter model, which gives or estimates the parameters of every
  session, for the cognitive model and for the environment model: a subtype of
  [`AbstractParametersModel`](@ref), such as [`IndependentParameters`](@ref) with a prior
  for each parameter. A tuple of parameter models, or a `NamedTuple` of them, is made into a
  [`CompositeParameters`](@ref) of them, with each part of a `NamedTuple` under its name.
  The parameters of the environment model are named with the prefix `environment__`, as in
  `environment__reward_probability`, and the environment model gets them without it. Those
  that the parameter model doesn't give take the environment's default values. When it
  estimates any of them, every session includes its environment, also those with nothing to
  impute, so that the observations in the data inform them, which is an error for a session
  prepared with `include_environment = false`. Sessions without an environment take no
  parameters of one.
- `downstream_model=NoDownstreamModel()`: a final submodel which is run after the sessions,
  such as for correlations with other kinds of data: a subtype of
  [`AbstractDownstreamModel`](@ref). The default samples nothing. A `NamedTuple` of
  downstream models is made into a [`CompositeDownstreamModel`](@ref) of them, which runs
  them one after the other, each under its name.
- `fixed_parameters::NamedTuple=(;)`: values which every session gets for the parameters
  they name, such as `(; initial_value = 0.3)`, or `(; environment__reward_probability =
  0.7)` for a parameter of the environment model, while the parameter model gives the
  others. A parameter is either fixed here or given by the parameter model, and a fixed
  parameter must be one in the attributes of its model.
- `parallelization=SerialSessions()`: whether the sessions run over the threads Julia was
  started with, with `ParallelSessions()`. **The model must then be marked with
  `setthreadsafe(model, true)` from DynamicPPL before it is sampled**: without the mark, a
  threaded model has a wrong log density with no error, so the sessions throw an error
  instead.

The variables of the parameter model are under `parameters_model`, named after the
parameters, such as `parameters_model.learning_rate.sessions` with `IndependentParameters`,
where `parameters_model.learning_rate.sessions[3]` is the learning rate of the third
session, and `parameters_model.environment__reward_probability.sessions` for a parameter of
the environment model. Those of the downstream model are under `downstream_model`, as in
`downstream_model.slope`. A part of a [`CompositeParameters`](@ref) that is given with a
name has its variables under that name too, as in `parameters_model.noise.bias.sessions`,
and so has each part of a [`CompositeDownstreamModel`](@ref), as in
`downstream_model.rating.slope`. The variables of the sessions are under
`sessions[i]`. `rand(model)` shows every variable's name.

The model can be conditioned on values of these variables with Turing.jl's `condition` or
`|`, as in `model | (@varname(parameters_model.learning_rate.sessions) => [0.2, 0.4],)`, and
a fit then samples the others. A variable is conditioned on as a whole: a value for a part
of it, such as `parameters_model.learning_rate.sessions[2]`, is left out without an error.

The model returns a `NamedTuple` with `parameters_model_output`, `saved_trajectories` and
`downstream_values`: the [`ParametersModelOutput`](@ref) that the parameter model returned,
with the parameters of every session split into those of the cognitive model and those of
the environment model, without the prefix, and what the parameter model computed beside
them, the trajectories each session saved, as [`turing_multiple_behavioral_sessions`](@ref)
returns them, and what the downstream model returned. `returned(model, chain)` gives them for each sample, so a
fitted state is read from the chain without simulating again.

When a cognitive model or an environment model sets `parameters_valid` to `false` in its
[`ModelOutput`](@ref), or a [`stopping_criterion`](@ref) is met while the data of a session
continues, as [`SessionInfo`](@ref) describes, the session gives the parameters a log
density of `-Inf`, so that a sampler rejects them, and
ends before that timestep without scoring the data. The trajectories of that session then
end before the timestep, its `saved_trajectories` has `parameters_valid = false`, and the
downstream model doesn't run, so `downstream_values` is `nothing`. A criterion that is met
already before the first timestep of a session is an error instead, which stops a fit.

Such a sample doesn't have the variables that come after that timestep: the values that the
later timesteps impute, simulate or sample, and the variables of the downstream model. A fit
of a model with such variables can then fail when it starts, since Turing.jl takes the
variables of a model from one sample from the prior, whatever `initial_params` it is given.
A chain sampled from the prior, and the predictions of `predict`, have `missing` for those
variables in such samples. A model that samples a variable within a timestep on some
timesteps only, chosen by its parameters or its state, can fail in the same way, or give a
wrong posterior without an error. The page [Fitting with Turing.jl](@ref) describes when
this happens, and what to do.

Saving states adds a cost to gradient calculations. Without a downstream model that needs
them, a fit is fastest with sessions that save nothing, and the trajectories are then read
from the chain afterwards with [`sampled_session_trajectories`](@ref), or with `returned` on
the model of a copy of the sessions that saves them, `MultipleSessionsInfo(sessions_info;
save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward))`, since the two
models have the same variables. A warning says so when the sessions save anything and there
is no downstream model.

# Examples
```julia
using CognitiveModeling
using Turing

#The data of two sessions, as a table with one vector for each column
table = (;
    id = ["S1", "S1", "S1", "S2", "S2", "S2"],
    reward = [1.0, 0.0, 1.0, 0.0, 0.0, 1.0],
    choice = [true, false, true, false, missing, true],
)

#The sessions, with the RescorlaWagner model of turing_behavioral_session
sessions_info = MultipleSessionsInfo(
    RescorlaWagner(),
    table;
    observation_columns = :reward,
    action_columns = :choice,
    session_columns = :id,
    who_starts = EnvironmentStarts(),
    save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward),
)

#Each session has its own parameters, from the same priors
parameters_model = IndependentParameters((;
    learning_rate = Beta(2, 2),
    inverse_temperature = LogNormal(0, 1),
))

model = full_model(TuringBackend(), sessions_info, parameters_model)
chain = sample(model, NUTS(), 1000)

#The parameters and the expected rewards of every session, for each sample
returned_values = returned(model, chain)
returned_values[1].parameters_model_output.cognitive_parameters.learning_rate
returned_values[1].saved_trajectories[2].states

#The same fit without saving, and the states read from the chain afterwards
sessions_without_saving = MultipleSessionsInfo(
    sessions_info; save_cognitive_trajectories = SaveTrajectories(),
)
unsaved = full_model(TuringBackend(), sessions_without_saving, parameters_model)
chain = sample(unsaved, NUTS(), 1000)
returned_values = returned(model, chain)
```
"""
full_model(::TuringBackend, sessions_info::MultipleSessionsInfo, parameters_model)

#The parts are prepared by full_model, outside the model's body, which is differentiated
"""
    turing_full_model(prepared_full_model::PreparedFullModel;
                      parallelization=SerialSessions())

Create the Turing.jl model of a full model from `prepared_full_model`, the parts that
[`prepare_full_model`](@ref) prepared, a [`CognitiveModeling.PreparedFullModel`](@ref): the
parameter model gives or samples the parameters of every session, which its
[`ParametersModelOutput`](@ref) has split into those of the cognitive model and those of the
environment model, the sessions run with them as
[`turing_multiple_behavioral_sessions`](@ref), and the downstream model runs after them, as
[`full_model`](@ref) with [`TuringBackend`](@ref) describes, which prepares the parts and
returns this model. The sessions come without the table they were split from, which the
parameter model and the downstream model read when they were prepared. The two models as
they were before they were prepared are kept in `prepared_full_model` too, and the model
doesn't read them: [`condition_sessions`](@ref) prepares them again for the sessions of a
new table. This needs Turing.jl to be loaded.
"""
function turing_full_model end

#A parameter model of one's own which samples a value for each session does it with this, so that it takes the sessions of a new table, as the parameter models of the package do
"""
    turing_variable_per_session(distributions, sessions_info)

Create a Turing.jl model which samples a value for each session in `sessions_info`, a
[`MultipleSessionsInfo`](@ref), from its distribution in `distributions`, a vector with the
distribution of each session, and returns the value of each session in a vector. The values
of the sessions that a model was made with are one variable, `sessions`, with the value of
each session along its last dimension. For the sessions of a new table, which
[`condition_sessions`](@ref) gives the numbers that they have in the model, each value is a
variable of its own at the place that the session has in that variable, such as
`sessions[3]`, so that a chain of the model has the value of every one of its sessions, and
a session that the model doesn't have is sampled from its distribution when the chain's
values are used for the rest. This needs Turing.jl to be loaded.

Useful for the Turing.jl model of a parameter model of one's own, which samples the values
of its sessions with it as a submodel, and then has
[`CognitiveModeling.supports_new_tables`](@ref) return `true`:
```julia
values ~ to_submodel(
    CognitiveModeling.turing_variable_per_session(distributions, sessions_info), false
)
```
"""
function turing_variable_per_session end
