# # Mixtures and selections of models
#
# *This page is a sketch of a tutorial. Its samplers take very few samples, and the sections
# that are marked as planned describe what isn't in the package yet.*
#
# A participant may use more than one strategy in a task, and it may be unknown which of
# several strategies a participant uses. Two models combine other models for this. A
# [`ModelMixture`](@ref) gives the outputs of one of its models on each timestep, so that a
# fit gives how often each strategy is used. A [`ModelSelection`](@ref) gives the outputs of
# the same model on every timestep of a session, so that a fit gives the probability that
# the session used each strategy, which compares the models.

using CognitiveModeling
using DataFrames: DataFrame
using Random: Xoshiro
using Statistics: mean
using Turing
using Turing: DynamicPPL

# ## Two strategies
#
# The models that are combined are cognitive models like any other, which receive the same
# inputs and give the same outputs. A learner updates the expected reward of an option after
# each reward, and chooses the option more often the higher it is:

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

# Both are simulated and fitted in the same way on this page. Four participants see 100
# rewards each, which come with a probability of 0.8, and the parameters of each participant
# are given by a function:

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
                inputs=:reward, outputs=:choice, save_initial_timestep_values=false
            ),
            rng=Xoshiro(participant),
        )
    end
    return (;
        participant=repeat(["P1", "P2", "P3", "P4"]; inner=100),
        reward=[observation.reward for s in simulations for observation in s.observations],
        choice=[action.choice for s in simulations for action in s.actions],
    )
end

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

# ## A strategy for each trial
#
# A [`ModelMixture`](@ref) takes the models under names:

mixture = ModelMixture((; learner=Learner(), guesser=Guesser()))

# Its parameters are those of its models, each with the name of its model before it, and
# its own `mixture_weights`: the probability of each model on a timestep, in the order of
# the models.

mixture_parameter_names = CognitiveModeling.get_parameter_names(mixture)

# Every model runs on every timestep, so the learner also learns from the rewards of the
# trials on which the guesser chooses. In a simulation the model of each timestep is drawn
# with the weights. The four participants learn on a smaller and smaller share of their
# trials:

weights_of_learner = [0.9, 0.7, 0.5, 0.3]
mixture_table = simulate_participants(
    mixture,
    participant -> (;
        mixture_weights=[
            weights_of_learner[participant], 1 - weights_of_learner[participant]
        ],
        learner__learning_rate=0.3,
        learner__inverse_temperature=6.0,
        guesser__bias=-1.5,
    ),
)

# The weights get a prior over probabilities which sum to 1, such as a `Dirichlet`. A fitted
# mixture has no discrete variables: the likelihood of a choice is the sum over the models
# of the weight of the model times the likelihood of the choice under it. So NUTS samples
# all of it:

priors_of_models = (;
    learner__learning_rate=Beta(2, 2),
    learner__inverse_temperature=LogNormal(1, 0.5),
    guesser__bias=Normal(0, 1),
)
mixture_model = full_model(
    TuringBackend(),
    sessions_of(mixture, mixture_table),
    IndependentParameters(
        merge((; mixture_weights=Dirichlet([1.0, 1.0])), priors_of_models)
    ),
)
mixture_chain = sample(Xoshiro(1), mixture_model, NUTS(), 50; progress=false)

# The weight of the learner for the first and for the last participant, averaged over the
# samples:

mixture_parameters = sampled_session_parameters(mixture_model, mixture_chain)
weight_of_learner_P1 = mean(first, mixture_parameters[@varname(P1.mixture_weights)])
weight_of_learner_P4 = mean(first, mixture_parameters[@varname(P4.mixture_weights)])

# ## The strategy of each trial
#
# A fitted mixture also says which strategy each trial is likely to be from. The probability
# that a model made the choice of a trial is its weight times the likelihood of the choice
# under it, divided by the sum of that over the models. The trajectories of the fit have the
# distribution that each choice was scored under, for every sample, when the distributions
# of the outputs are saved:

mixture_trajectories = sampled_session_trajectories(
    mixture_model,
    mixture_chain;
    save_cognitive_trajectories=SaveTrajectories(;
        output_distributions=:choice, save_initial_timestep_values=false
    ),
)
distributions_of_P4 = mixture_trajectories[@varname(P4.action_distributions.choice)]

# Each of those distributions has the weights of the models, and the distributions that the
# models gave on the trial, in the order of the models. This gives the probability that the
# first model, the learner, made a choice:

function probability_of_first_model(distribution, choice)
    weighted_likelihoods =
        distribution.weights .* pdf.(distribution.distributions_of_models, choice)
    return first(weighted_likelihoods) / sum(weighted_likelihoods)
end

# Averaged over the samples, it is the probability that the learner made each choice of the
# last participant:

choices_of_P4 = mixture_table.choice[mixture_table.participant .== "P4"]
probability_of_learner_on_each_trial = mean(distributions_of_P4) do distributions_of_sample
    return probability_of_first_model.(distributions_of_sample, choices_of_P4)
end

# ## A strategy for each session
#
# A [`ModelSelection`](@ref) takes the models in the same way. Its own parameter,
# `selected_model`, is the number of the model whose outputs it gives, on every timestep of
# a session:

selection = ModelSelection((; learner=Learner(), guesser=Guesser()))

# The first two participants are simulated as learners, and the other two as guessers:

selected_models = [1, 1, 2, 2]
selection_table = simulate_participants(
    selection,
    participant -> (;
        selected_model=selected_models[participant],
        learner__learning_rate=0.3,
        learner__inverse_temperature=6.0,
        guesser__bias=-1.5,
    ),
)

# The selected model is a discrete parameter, whose prior has the probability of each model
# before the data, such as a `Categorical`. With a prior for every session, the fit compares
# the models for each participant:

selection_model = full_model(
    TuringBackend(),
    sessions_of(selection, selection_table),
    IndependentParameters(
        merge((; selected_model=Categorical([0.5, 0.5])), priors_of_models)
    ),
)

# A discrete variable needs a sampler of its own, which the tutorial on discrete parameters
# describes:

priors = DynamicPPL.extract_priors(selection_model)
variable_names = collect(keys(priors))
discrete = filter(name -> priors[name] isa DiscreteDistribution, variable_names)
continuous = filter(name -> !(priors[name] isa DiscreteDistribution), variable_names)
selection_chain = sample(
    Xoshiro(1),
    selection_model,
    Gibbs(continuous => NUTS(), discrete => MH()),
    100;
    nadapts=50,
    discard_initial=50,
    progress=false,
)

# The share of the samples in which a session selects a model is the posterior probability
# of that model for the session. [`model_selection_posterior`](@ref) gives it for every
# session and model, as a table with a row for each session and a column for each model:

probabilities_of_models = model_selection_posterior(selection_model, selection_chain)

# The table is a `NamedTuple` of vectors, which a `DataFrame` takes as it is, for summaries
# and plots:

probabilities_data_frame = DataFrame(probabilities_of_models)

# !!! warning "The selected models are hard to sample"
#     The selected models of all the sessions are one variable, which `MH` proposes anew
#     for every session at once. Such a proposal is seldom as good for every session as
#     the current values, and less often the more sessions there are, so with more than a
#     handful of sessions a chain can keep the wrong model for some of them in every
#     sample. While a model isn't selected, the data also doesn't inform its parameters,
#     which then move through their priors, where the model fits badly, so that switching
#     to it gets rarer still. Run several chains, and check that they agree. The planned
#     sections below are ways around it.

# ## One strategy for everyone
#
# The selected model can be sampled once for all the sessions, with an
# [`IdenticalParameters`](@ref), while the parameters of the models still differ between
# the participants. The fit then compares the models for the group as a whole:

group_parameters_model = CompositeParameters(
    IdenticalParameters((; selected_model=Categorical([0.5, 0.5]))),
    IndependentParameters(priors_of_models),
)
group_model = full_model(
    TuringBackend(), sessions_of(selection, selection_table), group_parameters_model
)

# The selected model is then a single value among the variables of the full model, which
# `MH` samples on its own:

group_variable_names = string.(collect(keys(DynamicPPL.extract_priors(group_model))))

# ## Models with several outputs
#
# The models can give more than one output, such as a choice and a response time. Every
# output of a timestep of a mixture is then from the same model, in a simulation and in a
# fit, which scores the outputs of a timestep together. An output that is missing in the
# data on a timestep is imputed given the other outputs of the timestep.

# ## Parallel tempering (planned)
#
# Parallel tempering runs chains at several temperatures and lets them swap. The warmer
# ones switch between the models easily, which helps the selected model move. Pigeons.jl
# takes a Turing.jl model, and its estimate of the evidence of each model fitted alone gives
# Bayes factors too. An example comes here when a version of Pigeons.jl allows the version
# of DynamicPPL.jl that the package runs on.

# ## Without sampling the selected model (planned)
#
# The selected model of a session can be marginalized: the likelihood of the session is then
# the sum over the models of the prior probability of the model times the likelihood of the
# whole session under it. The full model then has no discrete variables, so NUTS samples
# all of it, and the probability of each model for a session is computed from the samples.

# ## How common each strategy is (planned)
#
# With the probabilities of the models as a parameter which the sessions share, a fit gives
# how common each strategy is among the participants, and the probability that each is the
# most common one, as in random-effects Bayesian model selection.

# ## Predictors of the strategy (planned)
#
# A regression on the selected model or on the weights, such as a strategy which gets more
# common with age, needs a regression for each model but one, with a softmax across them.
