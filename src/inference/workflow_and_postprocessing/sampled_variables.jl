### THE TRAJECTORIES AND THE PARAMETERS OF FITTED SESSIONS, READ FROM A FIT ###

"""
    sampled_session_trajectories(returned_values, sessions_info::MultipleSessionsInfo;
                                 with_initial_timestep=true,
                                 iter_indices=1:size(returned_values, 1),
                                 chain_indices=1:size(returned_values, 2))
    sampled_session_trajectories(returned_values;
                                 with_initial_timestep=true,
                                 iter_indices=1:size(returned_values, 1),
                                 chain_indices=1:size(returned_values, 2))
    sampled_session_trajectories(model, chain;
                                 save_cognitive_trajectories=SaveTrajectories(),
                                 save_environment_trajectories=SaveTrajectories(),
                                 with_initial_timestep=true, sample_new_variables=false,
                                 rng=default_rng())

Return the trajectories that fitted sessions saved, for every sample, as a `FlexiChain` from
FlexiChains.jl with the same samples as the fit, so that they can be summarized and plotted
like the chain itself. The trajectories of a session are what changes over its timesteps:
the states, the observations and the actions of its models, and the distributions they
gave. This needs FlexiChains.jl to be loaded. The names of the entries are the `VarName`s
that FlexiChains.jl uses, written as `@varname(P1.expected_value)` with FlexiChains.jl 0.6,
and as `@vn(P1.expected_value)` with 0.7.

`returned_values` is a matrix with one element for each sample, iterations down and chains
across, with what an inference backend's model of the fitted sessions returned for that
sample. Its elements are what one of three models returns:
- The full model, given with its `MultipleSessionsInfo`. The entries of each session are
  named after its symbol name, such as `P1.expected_value`. The parameters of the sessions
  are a chain of their own, see [`sampled_session_parameters`](@ref), and what a downstream
  model returned isn't included.
- The model of several sessions, given with its `MultipleSessionsInfo`, named in the same
  way.
- The model of a single session, given without a session info, with no symbol name of a
  session in the names, such as `expected_value`.

A model of one's own around the model of several sessions or of a single session can return
what they return, and its returned values are then read in the same way.

The trajectories each session saved, as the [`SaveTrajectories`](@ref) of its models
selected, are one entry for each name, with the session's symbol name first. The cognitive
model's values are named after the attribute alone, since a model uses a name for one
attribute only: a state as `P1.expected_value`, an observation as `P1.reward` and an action
as `P1.choice`. An action distribution is named like its action, so it is under its kind, as
`P1.action_distributions.choice`. The environment's values are under `environment`, in the
same way: `P1.environment.level` for a state, `P1.environment.reward` for an observation it
gave, `P1.environment.choice` for an action it received and
`P1.environment.observation_distributions.reward`. A state, an observation or an action of
the cognitive model named `environment` is an error in a session whose environment has
entries too. The state of a submodel, which the trajectories name under `submodel_states`,
has an entry for each of its own states, named after the submodel too, as
`P1.perception.expected_value`. Each entry holds a vector over the timesteps for every
sample. With `with_initial_timestep = true`, the default, the vector starts with the initial
timestep when the session saved it, so that element `t + 1` is timestep `t`, and with
`false` it starts with the first timestep, so that element `t` is timestep `t`. The
observations, the actions and the distributions of the initial timestep are
[`NoInitialValue`](@ref) unless others were given, so a summary of those entries needs
it left out. The symbol name of a session with several session columns joins the name and
the value of each column, as in `id_S1__block_2`, as
[`CognitiveModeling.session_id_to_symbol`](@ref) gives it. Each session also has an entry
`parameters_valid`, as in `P1.parameters_valid`, which says whether its parameters stayed
valid in each sample, since a model can set `parameters_valid` in its [`ModelOutput`](@ref),
and a [`stopping_criterion`](@ref) met while the data continues makes them invalid too;
where they didn't, its trajectories end before the timestep on which they turned invalid.
`iter_indices` and `chain_indices` number the samples as the chain that was fitted does.

The third form takes one of the three models and a chain sampled from it, a `FlexiChain`. It
runs a copy of the model whose sessions save what the two `SaveTrajectories` select on every
sample, without the downstream model of a full model, and makes the chain of the returned
values, numbered as `chain` is. A fit is fastest when its sessions save nothing, and their
trajectories are then read afterwards in this way. Selecting anything in
`save_environment_trajectories` makes every session run its environment, see
[`SessionInfo`](@ref). Each inference backend has a method of this form for its own models,
which needs its package to be loaded, and its documentation says which models it takes.

With `sample_new_variables = true`, a variable of the model that `chain` has no value for, a
new variable, is sampled from the model with `rng`, given the values of the sample for the
others. Without it, a new variable is an error that names it. The sessions of a new table
from [`condition_sessions`](@ref) have new variables: those of a session that the model
doesn't have, the deviations of a level of varying effects that it doesn't have, and a value
missing in the table that the fit didn't impute. So do the sessions of
[`decondition_sessions`](@ref), whose actions are all simulated, and whose observations are
too when they have an environment, under names apart from those of the fit. With them,
`sample_new_variables = true` simulates the sessions again with the parameters of every
sample, for a prior or a posterior predictive check: everything within the sessions is
sampled again, as data is in a predictive check, so an action imputed in the fit is
simulated like the others, and so is what a model samples of its own, at its start or
within a timestep. The sessions have at most the number of timesteps of their data, and
fewer when a [`stopping_criterion`](@ref) of a model is met, since no timestep of a
predictive session has data, or when the parameters of a model turn invalid on the simulated
data, which ends the trajectories before that timestep. For a prior predictive check, give a
chain sampled from the prior.

# Examples
```julia
#The expected values of participant P2 over the timesteps, for every sample of a fit
session_trajectories = sampled_session_trajectories(model, chain; save_cognitive_trajectories = SaveTrajectories(; states = :expected_value))
session_trajectories[@varname(P2.expected_value)]

#A posterior predictive check: the choices of every session simulated again with the parameters of each sample
simulated = sampled_session_trajectories(decondition_sessions(model), chain; sample_new_variables = true, save_cognitive_trajectories = SaveTrajectories(; outputs = :choice))

#The parameters of the sessions, in the same chain
everything = merge(session_trajectories, sampled_session_parameters(model, chain))
```
"""
function sampled_session_trajectories end

"""
    sampled_session_parameters(returned_values, sessions_info::MultipleSessionsInfo;
                               iter_indices=1:size(returned_values, 1),
                               chain_indices=1:size(returned_values, 2))
    sampled_session_parameters(returned_values; iter_indices=1:size(returned_values, 1),
                               chain_indices=1:size(returned_values, 2))
    sampled_session_parameters(model, chain; sample_new_variables=false, rng=default_rng())

Return the parameters of every fitted session, for every sample, as a `FlexiChain` with the
same samples as the fit, named after the session: `P1.learning_rate` for a parameter of the
cognitive model, and `P1.environment.mean_reward` for one of the environment model. A
parameter of the cognitive model named `environment` is an error when the sessions have
parameters of the environment model too. This needs FlexiChains.jl to be loaded.

`returned_values` is a matrix with one element for each sample, with what one of three
models returned for it, as for [`sampled_session_trajectories`](@ref): the full model or the
model of several sessions, given with their `MultipleSessionsInfo`, or the model of a single
session, given without a session info, whose parameters are named without a session, as
`learning_rate` and `environment.mean_reward`. The parameters are those each session was
given, without the default values of its models. With a full model, they are those the
parameter model gave each session, so a parameter model other than
[`IndependentParameters`](@ref) gives parameters that aren't in the chain itself, such as
one value for every session from [`IdenticalParameters`](@ref), and values from
[`FixedParameters`](@ref) that were never sampled. A model of one's own around the model of
several sessions or of a single session gives the parameters it passed to the sessions, such
as transformations of its variables, when it returns what they return. The third form takes
one of the three models and a chain sampled from it, a `FlexiChain`, runs the model on every
sample, without the downstream model of a full model, and numbers the samples as the chain
does, with a method of each inference backend for its own models. It merges with the chain
of [`sampled_session_trajectories`](@ref), which has the same samples, with `merge`.

With `sample_new_variables = true`, a variable that the chain has no value for is sampled
from the model with `rng`, given the values of the sample for the others, as for
`sampled_session_trajectories`, and without it, such a variable is an error. For the
sessions of a new table from [`condition_sessions`](@ref), a session that the model has gets
the parameters that were sampled for it, and a session that the model doesn't have, such as
a new participant, gets parameters sampled from what each sample has for the population, as
a prediction for a new session. The deviations of a level of varying effects that the model
doesn't have are sampled in the same way.

# Examples
```julia
#The learning rate of participant P1, for every sample of a fit
parameters = sampled_session_parameters(model, chain)
parameters[@varname(P1.learning_rate)]
```
"""
function sampled_session_parameters end

### THE VARIABLES OF THE PARAMETER MODEL AND OF THE DOWNSTREAM MODEL, READ FROM A FIT ###

"""
    sampled_parameters_model(model, chain; with_additional_output=true,
                             sample_new_variables=false, rng=default_rng())

Return the variables that the parameter model of a full model sampled, for every sample, as
a `FlexiChain` from FlexiChains.jl with the same samples as `chain`, which was sampled from
the full model `model`. They are named as the parameter model names them, such as
`learning_rate.mean.group` for a [`HierarchicalGroupedParameters`](@ref), and
`environment__mean_reward.shared` for a parameter of the environment model with an
[`IdenticalParameters`](@ref).

The parameter model runs alone on every sample, with the values of the sample, and the
variables are those that it has. For a copy of the full model for a new table, from
[`condition_sessions`](@ref), they are those of the copy: the values of its sessions, under
the numbers that they have in the model, and the deviations of the levels of varying effects
that the model doesn't have, such as a new participant. A variable that the chain has no
value for is an error, and with `sample_new_variables = true` it is sampled from the model
with `rng`, given the values of the sample for the others, as for
[`sampled_session_parameters`](@ref).

When the parameter model computes something beside the parameters, the `additional_output`
of its [`ParametersModelOutput`](@ref), the chain has a variable for each of its entries
too, under `additional_output`, as in `additional_output.predicted_learning_rate`, with
whatever the entry holds, from the same runs. `with_additional_output = false` leaves them
out. A parameter model that computes nothing else, as those that come with the package, adds
nothing.

A full model whose parameter model samples nothing, such as [`FixedParameters`](@ref), and
adds nothing, is an error. The chain has the values of the variables only, without the
statistics of the sampler and the log densities, which stay in `chain`. This needs
FlexiChains.jl to be loaded, and each inference backend has a method for its own full
models, which needs its package to be loaded. [`sampled_session_parameters`](@ref) gives the
parameters that the parameter model gave each session.

# Examples
```julia
#The means of the learning rates of the groups, for every sample of a fit
parameters_model_variables = sampled_parameters_model(model, chain)
parameters_model_variables[@varname(learning_rate.mean.group)]
```
"""
function sampled_parameters_model end

"""
    sampled_downstream_model(model, chain)

Return the variables that the downstream model of a full model sampled, for every sample, as
a `FlexiChain` from FlexiChains.jl with the same samples as `chain`, which was sampled from
the full model `model`, named as the downstream model names them, such as `slope`. A
downstream model that samples nothing, such as [`NoDownstreamModel`](@ref), is an error. The
chain has the values of the variables only, without the statistics of the sampler and the
log densities, which stay in `chain`. This needs FlexiChains.jl to be loaded, and each
inference backend has a method for its own full models, which needs its package to be
loaded.

# Examples
```julia
#The slope of the regression of a downstream model, for every sample of a fit
downstream_variables = sampled_downstream_model(model, chain)
downstream_variables[@varname(slope)]
```
"""
function sampled_downstream_model end

"""
    sampled_downstream_values(downstream_values, downstream_model, sessions_info;
                              iter_indices=1:size(downstream_values, 1),
                              chain_indices=1:size(downstream_values, 2))
    sampled_downstream_values(model, chain; sample_new_variables=false,
                              rng=default_rng())

Return what the downstream model of a full model returned, for every sample, as a
`FlexiChain` from FlexiChains.jl with the same samples as the fit. The measurements of a
[`RegressionDownstreamModel`](@ref) or of a [`MeasurementDownstreamModel`](@ref) are an
entry for each measurement of each session, named after the session, such as `P1.rating`,
which holds for every sample the values of the session's rows: a vector over the timesteps
with a value of the measurement, for a regression with a row for each timestep and for a
measured column, and the value of the session for a regression with a row for each session.
What another downstream model returns is one entry, `downstream_values`. What the parts of
a [`CompositeDownstreamModel`](@ref) return are the entries of each part, under the name of
the part, such as `rating.P1.rating`. A sample whose parameters turned invalid in a session
has `nothing`, since the downstream model doesn't run for it. This needs FlexiChains.jl to
be loaded.

`downstream_values` is a matrix with what the downstream model returned for each sample,
iterations down and chains across, `downstream_model` the downstream model as it was
prepared for the sessions, and `sessions_info` the `MultipleSessionsInfo` of the full model.
The second form runs `model`, an inference backend's full model, on every sample of `chain`,
with its downstream model, and numbers the samples as the chain does, with a method of each
inference backend for its own full models, which needs its package to be loaded.
`sample_new_variables` and `rng` are as for [`sampled_session_trajectories`](@ref). Given a
copy of the model for a new table in which the measurement is missing, from
[`condition_sessions`](@ref), a [`RegressionDownstreamModel`](@ref) or a
[`MeasurementDownstreamModel`](@ref) with `impute_missing_data = true` has a row for every
timestep, and `sample_new_variables = true` samples the measurement of every row from its
regression or its family, with the variables of each sample: for the sessions of the fit,
as in a posterior predictive check, and for the sessions that the model doesn't have, whose
parameters are sampled too, as [`sampled_session_parameters`](@ref) samples them.

# Examples
```julia
#The ratings of participant P2, predicted for a table without them, for every sample of a fit
predicted = sampled_downstream_values(condition_sessions(model, without_ratings), chain; sample_new_variables = true)
predicted[@varname(P2.rating)]
```
"""
function sampled_downstream_values end

#Without a method for the arguments, FlexiChains.jl isn't loaded, or the inference backend has no method for them
function sampled_session_trajectories(arguments...; keywords...)
    return throw_no_sampled_method("sampled_session_trajectories", arguments)
end
function sampled_session_parameters(arguments...; keywords...)
    return throw_no_sampled_method("sampled_session_parameters", arguments)
end
function sampled_parameters_model(arguments...; keywords...)
    return throw_no_sampled_method("sampled_parameters_model", arguments)
end
function sampled_downstream_model(arguments...; keywords...)
    return throw_no_sampled_method("sampled_downstream_model", arguments)
end
function sampled_downstream_values(arguments...; keywords...)
    return throw_no_sampled_method("sampled_downstream_values", arguments)
end
