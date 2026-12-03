# # Selecting between models
#
# *This page is a sketch of a tutorial. Its samplers take very few samples, and the sections
# that are marked as planned describe what isn't in the package yet.*
#
# A participant may use one of several strategies in a task, and which one is often what a
# study asks about. A [`ModelSelection`](@ref) holds several models, one for each strategy,
# and gives the outputs of one of them. Which one is unknown, and a fit gives the
# probability of each.
#
# ## Which question, which setup
#
# The questions that are asked about strategies, and how each is set up on this page:
#
# | Question | Model | `selection_probabilities` |
# |:---------|:------|:--------------------------|
# | Which model does each session use? | `ModelSelection(models)` | the default: every model as probable as the others |
# | The same, with other prior probabilities | `ModelSelection(models)` | fixed to other values |
# | How common is each model among the participants? | `ModelSelection(models)` | estimated, with a `Dirichlet` prior that the sessions share |
# | Does that depend on group or age? | `ModelSelection(models)` | a regression with a softmax (planned) |
# | Does everyone use the same model? | | planned: separate fits compared by their evidence, and one fit with parallel tempering |
# | Does the strategy change from trial to trial? | `ModelSelection(models, SelectedPerTimestep())` | any of the above |
#
# Two terms have one meaning each on this page:
# - **Selection probabilities** are the parameter `selection_probabilities`: the probability
#   of each model *before* the data.
# - **Posterior probabilities** are what a fit concludes: the probability of each model
#   *given* the data.

using CognitiveModeling
using DataFrames: DataFrame
using Random: Xoshiro
using Statistics: mean
using Turing

# ## Two strategies
#
# The models that are selected between are cognitive models like any other, which receive
# the same inputs and give the same outputs. A learner updates the expected reward of an
# option after each reward, and chooses the option more often the higher it is:

struct Learner <: AbstractCognitiveModel end

function CognitiveModeling.attribute_names(model::Learner)
    return ModelAttributes(;
        parameters=(:learning_rate, :inverse_temperature),
        states=:expected_reward,
        inputs=:reward,
        outputs=:choice,
    )
end

function CognitiveModeling.initialize_state(model::Learner, context::InitializationContext)
    return (; expected_reward=0.5)
end

function CognitiveModeling.timestep_model(model::Learner, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    logit = context.parameters.inverse_temperature * (Vₜ - 0.5)
    return ModelOutput((; choice=BernoulliLogit(logit)), (; expected_reward=Vₜ))
end

# A guesser ignores its rewards, and chooses the option with log odds of its own, its bias:

struct Guesser <: AbstractCognitiveModel end

function CognitiveModeling.attribute_names(model::Guesser)
    return ModelAttributes(; parameters=:bias, states=(), inputs=:reward, outputs=:choice)
end

CognitiveModeling.initialize_state(model::Guesser, context::InitializationContext) = (;)

function CognitiveModeling.timestep_model(model::Guesser, context::ModelContext)
    return ModelOutput((; choice=BernoulliLogit(context.parameters.bias)), (;))
end

# ## The selection, and what it draws
#
# A [`ModelSelection`](@ref) takes the models under names:

models = (; learner=Learner(), guesser=Guesser())
selection = ModelSelection(models)

# Its parameters are those of its models, each with the name of its model before it, and its
# own `selection_probabilities`, with the probability of each model in the order of the
# models:

parameter_names = CognitiveModeling.get_parameter_names(selection)

# Unless they are given, every model is as probable as the others:

default_parameters = CognitiveModeling.get_default_parameters(selection)

# A simulation draws a model when the session starts, and every choice of the session is
# that model's. Its number, in the order of the models, is in the state `selected_model`.
# Every model runs on every timestep, so the learner learns from the rewards also when the
# guesser chooses. Four participants see 100 rewards each, which come with a probability of
# 0.8, and the parameters of each participant are given by a function:

function simulate_participants(model, parameters_of_participant)
    simulations = map(1:4) do participant
        rewards = Float64.(rand(Xoshiro(participant), 100) .< 0.8)
        return simulate_session(
            model,
            FixedObservationsEnvironment((; reward=rewards));
            who_starts=EnvironmentStarts(),
            n_steps=100,
            cognitive_parameters=parameters_of_participant(participant),
            environment_parameters=(;),
            action_map=NameMap(),
            save_cognitive_trajectories=SaveTrajectories(;
                states=:selected_model,
                inputs=:reward,
                outputs=:choice,
                save_initial_timestep_values=false,
            ),
            rng=Xoshiro(participant),
        )
    end
    table = (;
        participant=repeat(["P1", "P2", "P3", "P4"]; inner=100),
        reward=[observation.reward for s in simulations for observation in s.observations],
        choice=[action.choice for s in simulations for action in s.actions],
    )
    return (; table, simulations)
end

# The first two participants are learners and the other two guessers: a selection
# probability of 1 for a model always draws it.

parameters_of_models = (;
    learner__learning_rate=0.3, learner__inverse_temperature=6.0, guesser__bias=-1.5
)
learners_and_guessers = [[1, 0], [1, 0], [0, 1], [0, 1]]
per_session = simulate_participants(
    selection,
    participant -> merge(
        (; selection_probabilities=learners_and_guessers[participant]),
        parameters_of_models,
    ),
)
drawn_models = [first(s.states).selected_model for s in per_session.simulations]

# The same model throughout each session:

same_model_throughout = all(
    s -> all(state -> state.selected_model == first(s.states).selected_model, s.states),
    per_session.simulations,
)

# A [`SelectedPerTimestep`](@ref) marker makes a selection that draws a model on every
# timestep instead, as for a participant who switches between the strategies from trial to
# trial. With selection probabilities of 0.7 and 0.3, the models of the first ten trials of
# a simulation are:

switching = ModelSelection(models, SelectedPerTimestep())
switching_simulation = simulate_participants(
    switching,
    participant -> merge((; selection_probabilities=[0.7, 0.3]), parameters_of_models),
)
models_of_first_trials = [
    state.selected_model for state in first(switching_simulation.simulations).states[1:10]
]

# ## Which model does each session use?
#
# A fit is set up as for any model. The selection probabilities aren't given here, so they
# have their default, and each session's posterior probabilities come from its data alone:

function sessions_of(model, table)
    return MultipleSessionsInfo(
        model,
        table;
        observation_columns=:reward,
        action_columns=:choice,
        session_columns=:participant,
        who_starts=EnvironmentStarts(),
    )
end

priors_of_models = (;
    learner__learning_rate=Beta(2, 2),
    learner__inverse_temperature=LogNormal(1, 0.5),
    guesser__bias=Normal(0, 1),
)
selection_model = full_model(
    TuringBackend(),
    sessions_of(selection, per_session.table),
    IndependentParameters(priors_of_models),
)

# A fit doesn't know which model each session used. By default it sums the selected model
# out, as [`MarginalizedFitting`](@ref) says. Each choice is scored under the mixture of the
# models' distributions for it, each weighted by the posterior probability of the model
# given the choices before it, and those probabilities are then updated with the choice.
# Over a session this gives the sum over the models of each one's selection probability
# times its likelihood of the whole session. The fit then has no discrete variables, so NUTS
# samples all of it:

selection_chain = sample(Xoshiro(1), selection_model, NUTS(), 50; progress=false)

# [`model_selection_posterior`](@ref) gives the posterior probability of each model for each
# session, as a table with a row for each session and a column for each model: for each
# sample, the probabilities given all of the session's choices, averaged over the samples.

posterior = model_selection_posterior(selection_model, selection_chain)

# The table is a `NamedTuple` of vectors, which a `DataFrame` takes as it is, for summaries
# and plots:

posterior_data_frame = DataFrame(posterior)

# The posterior probabilities are kept in the state `log_model_selection_posterior`, as
# logarithms, after each trial. Saving that state shows how the evidence for each model
# builds up over a session. The posterior probability of the learner for the first
# participant after each trial, averaged over the samples:

trajectories = sampled_session_trajectories(
    selection_model,
    selection_chain;
    save_cognitive_trajectories=SaveTrajectories(;
        states=:log_model_selection_posterior, save_initial_timestep_values=false
    ),
)
posteriors_of_P1 = trajectories[@varname(P1.log_model_selection_posterior)]
learner_after_each_trial_P1 = mean(posteriors_of_P1) do posteriors_of_sample
    return [exp(posterior.learner) for posterior in posteriors_of_sample]
end
learner_after_trials_1_to_5 = learner_after_each_trial_P1[1:5]

# ## The same, with other prior probabilities
#
# Selection probabilities other than the default are given as for any parameter, here as a
# fixed parameter of every session, which makes the guesser four times as probable as the
# learner before the data:

with_other_prior = full_model(
    TuringBackend(),
    sessions_of(selection, per_session.table),
    IndependentParameters(priors_of_models);
    fixed_cognitive_parameters=(; selection_probabilities=[0.2, 0.8]),
)
other_prior_chain = sample(Xoshiro(1), with_other_prior, NUTS(), 50; progress=false)
posterior_with_other_prior = model_selection_posterior(with_other_prior, other_prior_chain)

# A hundred choices are much more evidence than the prior, so the posterior probabilities
# barely move. With fewer trials per session, the prior counts for more.

# ## Sampling the selected model instead
#
# With a [`SampledFitting`](@ref) marker, a fit samples the selected model of each session
# as a discrete variable, in place of summing it out. A simulation is the same either way.

sampled_selection = ModelSelection(models, SampledFitting())
sampled_model = full_model(
    TuringBackend(),
    sessions_of(sampled_selection, per_session.table),
    IndependentParameters(priors_of_models),
)

# The selected model of each session is a variable of the session. A discrete variable needs
# a sampler of its own, which the tutorial on discrete parameters describes. Here `MH` takes
# each session's selected model on its own, and NUTS the parameters:

selected_of_sessions = [
    @varname(sessions[session].initial_cognitive_state.selected_model) for session in 1:4
]
parameters_of_sessions = [
    @varname(cognitive_parameters_model.learner__learning_rate.sessions),
    @varname(cognitive_parameters_model.learner__inverse_temperature.sessions),
    @varname(cognitive_parameters_model.guesser__bias.sessions),
]
sampled_chain = sample(
    Xoshiro(1),
    sampled_model,
    Gibbs(
        parameters_of_sessions => NUTS(),
        (selected => MH() for selected in selected_of_sessions)...,
    ),
    100;
    nadapts=50,
    discard_initial=50,
    progress=false,
)

# The posterior probability of a model for a session is then the share of the samples in
# which the session selects it. The two fits agree:

sampled_posterior = model_selection_posterior(sampled_model, sampled_chain)

# Summing the selected model out is the default, since NUTS then samples everything, and
# each sample gives the probability of every model rather than one model, which needs fewer
# samples. A sampler of the selected model only moves to another model when the other
# model's parameters already fit the session, while those parameters follow their priors as
# long as the model isn't selected, so it can keep the wrong model for a long time. Run
# several chains, and check that they agree.

# ## How common is each model among the participants?
#
# Selection probabilities that the sessions share, with a prior, are estimated from all of
# them: how common each strategy is among the participants, while each participant's
# posterior probabilities come from their own choices weighed by it. This is random-effects
# model selection, as in Stephan et al. (2009), here in one fit. An
# [`IdenticalParameters`](@ref) gives every session the same selection probabilities, from a
# `Dirichlet` prior, beside the parameters of each session:

how_common_model = full_model(
    TuringBackend(),
    sessions_of(selection, per_session.table),
    (
        IdenticalParameters((; selection_probabilities=Dirichlet([1.0, 1.0]))),
        IndependentParameters(priors_of_models),
    ),
)
how_common_chain = sample(Xoshiro(1), how_common_model, NUTS(), 50; progress=false)

# The share of participants who learn, as the mean of the learner's selection probability
# over the samples, is read with the parameters of any session, since they all have the
# same:

session_parameters = sampled_session_parameters(how_common_model, how_common_chain)
share_of_learners = mean(first, session_parameters[@varname(P1.selection_probabilities)])

# With four participants it is uncertain, near a half.

# ## Does the strategy change from trial to trial?
#
# A selection per timestep draws a model for each trial, so its selection probabilities are
# how often each strategy is used. The four participants learn on a smaller and smaller
# share of their trials:

learner_share = [0.9, 0.7, 0.5, 0.3]
per_trial = simulate_participants(
    switching,
    participant -> merge(
        (;
            selection_probabilities=[
                learner_share[participant], 1 - learner_share[participant]
            ]
        ),
        parameters_of_models,
    ),
)

# Each participant gets selection probabilities of their own, from a `Dirichlet` prior. A
# fit sums the model of each trial out, so that each choice is scored under the mixture of
# the models' distributions, weighted by the selection probabilities. NUTS samples all of
# it:

switching_model = full_model(
    TuringBackend(),
    sessions_of(switching, per_trial.table),
    IndependentParameters(
        merge((; selection_probabilities=Dirichlet([1.0, 1.0])), priors_of_models)
    ),
)
switching_chain = sample(Xoshiro(1), switching_model, NUTS(), 50; progress=false)

# How often the first and the last participant use the learner, averaged over the samples:

switching_parameters = sampled_session_parameters(switching_model, switching_chain)
learner_share_P1 = mean(first, switching_parameters[@varname(P1.selection_probabilities)])
learner_share_P4 = mean(first, switching_parameters[@varname(P4.selection_probabilities)])

# [`model_selection_posterior`](@ref) gives the posterior probability of each model for
# every trial of a selection per timestep, as a table with a row for each trial of each
# session: the probability that the learner made that choice, given the choice and the
# selection probabilities:

trial_posterior = DataFrame(model_selection_posterior(switching_model, switching_chain))
first_trials_of_P4 = trial_posterior[trial_posterior.session_id .== "P4", :][1:5, :]

# ## Models with several outputs
#
# The models can give more than one output, such as a choice and a response time. Every
# output of a timestep is then from the same model, in a simulation and in a fit, which
# scores the outputs of a timestep together. An output that is missing in the data on a
# timestep is imputed given the other outputs of the timestep.

# ## Does everyone use the same model? (planned)
#
# That every participant uses the same strategy is another question, fixed-effects model
# selection. It isn't one of the selections above, whose sessions each have their own
# selected model. Two ways are planned:
#
# - **Separate fits compared by their evidence.** Each model is fitted to all the sessions
#   on its own, and the logarithm of its evidence, its marginal likelihood, is estimated,
#   such as with bridge sampling or with the stepping stone estimate of parallel tempering.
#   The posterior probability of each model is then the softmax of those logarithms, with
#   the prior probabilities of the models.
# - **One fit with parallel tempering.** One model is drawn for all the sessions, whose
#   selection probabilities then have all their probability on that one model. A sampler
#   can only move from one model to the other when the other model's parameters already fit
#   every session, so this needs a sampler that can move between such distant states, as
#   parallel tempering does. It runs chains at several temperatures and lets them swap: the
#   warmer ones switch between the models easily, which helps the selected model move.
#   Pigeons.jl takes a Turing.jl model, and its estimate of the evidence of each model gives
#   the first way too. An example comes here when a version of Pigeons.jl allows the version
#   of DynamicPPL.jl that the package runs on.

# ## Does it depend on group or age? (planned)
#
# Selection probabilities which depend on predictors, such as a strategy which gets more
# common with age, need a regression for each model but one, with a softmax across them, in
# place of the `Dirichlet` prior above.
