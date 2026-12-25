### THE TRAJECTORIES OF FITTED SESSIONS SIMULATED AGAIN ###

"""
    predict_session_trajectories([rng,] model, chain;
                                 save_cognitive_trajectories=SaveTrajectories(),
                                 save_environment_trajectories=SaveTrajectories())

Simulate the sessions of `model`, an inference backend's model of fitted sessions, again
with the parameters of every sample in `chain`, and return the trajectories they saved for
every sample. This can be used for prior and posterior predictive checks.

The sessions are deconditioned with [`decondition_sessions`](@ref), so that every action is
simulated, and every observation too when the sessions have an environment, and they save
what the two `SaveTrajectories` select. The model of those sessions then runs once for each
sample, without the downstream model of a full model, with the sample's parameters, and with
every variable within the sessions sampled again, as data is in a predictive check: an
action imputed in the fit is simulated like the others, and so is what a model samples of
its own, at its start or within a timestep. The trajectories the sessions return are kept.
The sessions have at most the number of timesteps of their data, and fewer when a
[`stopping_criterion`](@ref) of a model is met, since no timestep of a predictive session
has data, or when the parameters of a model turn invalid on the simulated data, which ends
the trajectories before that timestep. For a prior predictive check, give a chain sampled
from the prior.

Each inference backend has methods for its own models and chains, which need its package to
be loaded. Which models they take, and the form of the chain they return, are described in
the documentation of the inference backend.
"""
function predict_session_trajectories end

### THE PARAMETERS OF SESSIONS THAT A CHAIN HAS NO VALUES FOR ###

"""
    predict_session_parameters([rng,] model, chain)

Return the parameters that each session of `model`, an inference backend's model of fitted
sessions, gets for every sample of `chain`, in the form that
[`sampled_session_parameters`](@ref) returns them in, where every variable that the chain
has no value for is sampled from the model, with the values of the sample for the others.
Useful for the sessions of another table than the model was fitted to, from
[`condition_sessions`](@ref): a session that the model has gets the parameters that were
sampled for it, and a session that the model doesn't have, such as a new participant, gets
parameters sampled from what each sample has for the population, as a prediction for a new
session. The deviations of a level of varying effects that the model doesn't have are
sampled in the same way. `sampled_session_parameters` is for the sessions of the fit: it
reads what was sampled, and a variable that the chain doesn't have is an error there.

Each inference backend has methods for its own models and chains, which need its package to
be loaded.
"""
function predict_session_parameters end

### WHAT A DOWNSTREAM MODEL RETURNS, WITH WHAT A CHAIN HAS NO VALUES FOR ###

"""
    predict_downstream_values([rng,] model, chain)

Return what the downstream model of `model`, an inference backend's full model, returns for
every sample of `chain`, where every variable that the chain has no value for is sampled
from the model, with the values of the sample for the others. Useful for predicting the
measurements of a [`RegressionDownstreamModel`](@ref) with `impute_missing_data = true`,
which returns the values of each measurement under its name, for every timestep. Given a
copy of the model for a table in which the measurement is missing, from
[`condition_sessions`](@ref), each sample has the measurement of every timestep sampled from
its regression, with the coefficients of the sample: for the sessions of the fit, as in a
posterior predictive check, and for sessions that the model doesn't have, whose parameters
are sampled too, as [`predict_session_parameters`](@ref) samples them. A sample whose
parameters are invalid in a session has `nothing`, since the downstream model doesn't run
for it.

Each inference backend has methods for its own models and chains, which need its package to
be loaded, and its documentation describes the form of what they return.
"""
function predict_downstream_values end
