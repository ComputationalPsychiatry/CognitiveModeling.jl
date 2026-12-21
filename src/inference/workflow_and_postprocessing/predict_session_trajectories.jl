## The trajectories of fitted sessions simulated again ##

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
every variable within the sessions drawn again, as data is in a predictive check: an action
imputed in the fit is simulated like the others, and so is what a model samples of its own,
at its start or within a timestep. The trajectories the sessions return are kept. The
sessions have at most the number of timesteps of their data, and fewer when a
[`stopping_criterion`](@ref) of a model is met, since no timestep of a predictive session
has data, or when the parameters of a model turn invalid on the simulated data, which ends
the trajectories before that timestep. For a prior predictive check, give a chain sampled
from the prior.

Each inference backend has methods for its own models and chains, which need its package to
be loaded. Which models they take, and the form of the chain they return, are described in
the documentation of the inference backend.
"""
function predict_session_trajectories end
