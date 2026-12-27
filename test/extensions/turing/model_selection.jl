#Uses the models of CommonTestFunctionality with the distributions of Distributions.jl: Baseline, WithoutStates,
#WithoutParameters, ContinuousOutput, SamplingWithinTimestep and SampledInitialState

#The distribution of several outputs of a timestep together, which the scoring and the imputation of fitted sessions are
#compared with
include("joint_mixture_of_outputs.jl")

### THE DATA OF A SESSION, AND THE LIKELIHOODS OF ITS CHOICES UNDER EACH MODEL BY HAND ###
const REWARDS_OF_COMBINED_MODELS = [1.0, 0.0, 1.0, 1.0, 0.0, 1.0]
const CHOICES_OF_COMBINED_MODELS = [true, false, true, true, true, false]

#The likelihood of each choice under the baseline, which learns from the reward of the timestep before it chooses, with the noise that is added to its expected reward on each timestep, and where it starts
function likelihoods_of_learner(
    learning_rate,
    inverse_temperature;
    rewards=REWARDS_OF_COMBINED_MODELS,
    choices=CHOICES_OF_COMBINED_MODELS,
    noise=zeros(length(rewards)),
    initial_value=0.5,
)
    expected_reward = initial_value
    likelihoods = Float64[]
    for t in eachindex(rewards)
        #A timestep without a reward, as the first one when the agent starts, leaves the expected reward as it is
        if rewards[t] !== nothing
            expected_reward += learning_rate * (rewards[t] - expected_reward)
        end
        expected_reward += noise[t]
        logit = inverse_temperature * (expected_reward - 0.5)
        push!(likelihoods, pdf(BernoulliLogit(logit), choices[t]))
    end
    return likelihoods
end

#The likelihood of each choice under the model without states, which chooses by the reward of the timestep, and as with half a reward without one
function likelihoods_of_reactive(
    inverse_temperature;
    rewards=REWARDS_OF_COMBINED_MODELS,
    choices=CHOICES_OF_COMBINED_MODELS,
)
    return map(eachindex(rewards)) do t
        reward = rewards[t] === nothing ? 0.5 : rewards[t]
        return pdf(BernoulliLogit(inverse_temperature * (reward - 0.5)), choices[t])
    end
end

#The likelihood of each choice under the model without parameters, which learns with a rate of a half and chooses with its expected reward as the probability
function likelihoods_without_parameters(;
    rewards=REWARDS_OF_COMBINED_MODELS, choices=CHOICES_OF_COMBINED_MODELS
)
    expected_reward = 0.5
    return map(eachindex(rewards)) do t
        expected_reward = (expected_reward + rewards[t]) / 2
        return pdf(Bernoulli(expected_reward), choices[t])
    end
end

#The session of a combined model on the data, and its Turing.jl model with parameters
function session_of_combined_model(
    model; choices=CHOICES_OF_COMBINED_MODELS, who_starts=EnvironmentStarts(), keywords...
)
    #A choice that a test marks as missing is imputed on purpose, unless the test says otherwise
    return SessionInfo(
        model,
        (; reward=REWARDS_OF_COMBINED_MODELS),
        (; choice=choices);
        who_starts,
        impute_missing_actions=true,
        keywords...,
    )
end
function turing_session_of_combined_model(model, parameters; keywords...)
    return session_model(
        TuringBackend(), session_of_combined_model(model; keywords...), parameters
    )
end

### MODELS WITH OUTPUTS OF OTHER KINDS ###
#Gives a choice and a rating on every timestep, which belong together: both from the value of the model
struct ChoiceAndRatingFromValue <: AbstractCognitiveModel
    value::Float64
end
function CognitiveModeling.attribute_names(model::ChoiceAndRatingFromValue)
    return ModelAttributes(;
        parameters=(), states=(), inputs=:reward, outputs=(:choice, :rating)
    )
end
function CognitiveModeling.initialize_state(
    model::ChoiceAndRatingFromValue, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    model::ChoiceAndRatingFromValue, context::ModelContext
)
    return ModelOutput((;
        choice=BernoulliLogit(model.value), rating=Normal(model.value, 1.0)
    ))
end

#The ratings of a session beside its choices, and the values of the two models which give both in the tests
const RATINGS_OF_COMBINED_MODELS = [0.2, -0.4, 1.1, 0.7, 0.9, -0.1]
const VALUES_OF_RATERS = (-0.5, 1.0)

#The likelihood of the outputs of one timestep under a mixture of models which give a choice and a rating, by hand: the sum over the models of the weight of the model times the likelihoods of the choice and of the rating under it, so that both are from the same model. An output that isn't recorded, nothing, is left out
function likelihood_of_choice_and_rating(weights, choice, rating; values=VALUES_OF_RATERS)
    return sum(zip(weights, values)) do (weight, value)
        of_choice = choice === nothing ? 1.0 : pdf(BernoulliLogit(value), choice)
        of_rating = rating === nothing ? 1.0 : pdf(Normal(value, 1.0), rating)
        return weight * of_choice * of_rating
    end
end

#The Turing.jl model of a session of a model which gives a choice and a rating
function turing_session_of_raters(
    model,
    parameters;
    choices=CHOICES_OF_COMBINED_MODELS,
    ratings=RATINGS_OF_COMBINED_MODELS,
)
    return session_model(
        TuringBackend(),
        SessionInfo(
            model,
            (; reward=REWARDS_OF_COMBINED_MODELS),
            (; choice=choices, rating=ratings);
            who_starts=EnvironmentStarts(),
            impute_missing_actions=true,
        ),
        parameters,
    )
end

#Gives a choice on every timestep, and a rating only on a timestep with a reward, both from the value of the model
struct RatesAfterReward <: AbstractCognitiveModel
    value::Float64
end
function CognitiveModeling.attribute_names(model::RatesAfterReward)
    return ModelAttributes(;
        parameters=(), states=(), inputs=:reward, outputs=(:choice, :rating)
    )
end
function CognitiveModeling.initialize_state(
    model::RatesAfterReward, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(model::RatesAfterReward, context::ModelContext)
    rating = context.input.reward > 0 ? Normal(model.value, 1.0) : NoValue()
    return ModelOutput((; choice=BernoulliLogit(model.value), rating))
end

#The same with no_output for the rating, and what it gives in place of its distribution then: the distribution itself, or nothing, which no mixture takes
struct RatesAfterRewardWithFlag{Tstand_in} <: AbstractCognitiveModel
    value::Float64
    stand_in::Tstand_in
end
function CognitiveModeling.attribute_names(model::RatesAfterRewardWithFlag)
    return ModelAttributes(;
        parameters=(), states=(), inputs=:reward, outputs=(:choice, :rating)
    )
end
function CognitiveModeling.initialize_state(
    model::RatesAfterRewardWithFlag, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    model::RatesAfterRewardWithFlag, context::ModelContext
)
    rates = context.input.reward > 0
    rating = rates ? Normal(model.value, 1.0) : model.stand_in
    return ModelOutput(
        (; choice=BernoulliLogit(model.value), rating); no_output=(; rating=(!rates))
    )
end

#Always chooses true, without randomness
struct AlwaysChoosesTrue <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::AlwaysChoosesTrue)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end
function CognitiveModeling.initialize_state(
    model::AlwaysChoosesTrue, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(model::AlwaysChoosesTrue, context::ModelContext)
    return ModelOutput((; choice=Deterministic(true)))
end

#Chooses true with a probability of 0.6, and has valid parameters for as many timesteps as its parameter says
struct TurnsInvalid <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::TurnsInvalid)
    return ModelAttributes(;
        parameters=:n_while_valid, states=:n_timesteps, inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.initialize_state(
    model::TurnsInvalid, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(model::TurnsInvalid, context::ModelContext)
    n_timesteps = context.previous_state.n_timesteps + 1
    return ModelOutput(
        (; choice=Bernoulli(0.6)),
        (; n_timesteps);
        parameters_valid=n_timesteps <= context.parameters.n_while_valid,
    )
end

#Chooses with a logit of its parameter while its parameters are valid, for as many timesteps as its other parameter says, and with a logit that isn't a number after that
struct TurnsInvalidAndNotANumber <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::TurnsInvalidAndNotANumber)
    return ModelAttributes(;
        parameters=(:slope, :n_while_valid),
        states=:n_timesteps,
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.initialize_state(
    model::TurnsInvalidAndNotANumber, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(
    model::TurnsInvalidAndNotANumber, context::ModelContext
)
    n_timesteps = context.previous_state.n_timesteps + 1
    parameters_valid = n_timesteps <= context.parameters.n_while_valid
    logit = context.parameters.slope * (parameters_valid ? 1.0 : NaN)
    return ModelOutput((; choice=BernoulliLogit(logit)), (; n_timesteps); parameters_valid)
end

#Chooses true with a probability of 0.6, counts its timesteps, and has valid parameters only on a timestep with a reward
struct InvalidWithoutReward <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::InvalidWithoutReward)
    return ModelAttributes(;
        parameters=(), states=:n_timesteps, inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.initialize_state(
    model::InvalidWithoutReward, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(
    model::InvalidWithoutReward, context::ModelContext
)
    return ModelOutput(
        (; choice=Bernoulli(0.6)),
        (; n_timesteps=context.previous_state.n_timesteps + 1);
        parameters_valid=context.input.reward > 0,
    )
end

#Chooses true with a probability of 0.6, counts its timesteps, and stops after as many timesteps as its parameter says.
#The second, once a selection has ruled it out, gives the same choice from the state that the selection keeps for it,
#without counting
struct StopsAfterSomeTimesteps <: AbstractCognitiveModel end
struct StopsAndKeepsItsState <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(
    model::Union{StopsAfterSomeTimesteps,StopsAndKeepsItsState}
)
    return ModelAttributes(;
        parameters=:n_until_stopping, states=:n_timesteps, inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.initialize_state(
    model::Union{StopsAfterSomeTimesteps,StopsAndKeepsItsState},
    context::InitializationContext,
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(
    model::Union{StopsAfterSomeTimesteps,StopsAndKeepsItsState}, context::ModelContext
)
    return ModelOutput(
        (; choice=Bernoulli(0.6)), (; n_timesteps=context.previous_state.n_timesteps + 1)
    )
end
function CognitiveModeling.stopping_criterion(
    model::Union{StopsAfterSomeTimesteps,StopsAndKeepsItsState}, state, parameters
)
    return state.n_timesteps >= parameters.n_until_stopping
end

#How many times a model below has run invalid_timestep or turing_invalid_timestep, set to 0 by a test before it runs
const INVALID_TIMESTEPS_RUN = Ref(0)
function CognitiveModeling.invalid_timestep(
    model::StopsAndKeepsItsState, context::ModelContext
)
    INVALID_TIMESTEPS_RUN[] += 1
    return ModelOutput((; choice=Bernoulli(0.6)), context.previous_state)
end

#Samples noise within its timesteps, on which its choice depends, counts its timesteps, and stops after as many timesteps
#as its parameter says. The second, once a selection has ruled it out, samples the same noise without counting
struct SamplesAndStops <: AbstractCognitiveModel end
struct SamplesAndKeepsItsState <: AbstractCognitiveModel end
function CognitiveModeling.is_stochastic(
    model::Union{SamplesAndStops,SamplesAndKeepsItsState}
)
    return true
end
function CognitiveModeling.attribute_names(
    model::Union{SamplesAndStops,SamplesAndKeepsItsState}
)
    return ModelAttributes(;
        parameters=:n_until_stopping, states=:n_timesteps, inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.initialize_state(
    model::Union{SamplesAndStops,SamplesAndKeepsItsState}, context::InitializationContext
)
    return (; n_timesteps=0)
end
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::Union{SamplesAndStops,SamplesAndKeepsItsState}, context::ModelContext
)
    noise ~ Normal(0, 1)
    return ModelOutput(
        (; choice=BernoulliLogit(noise)),
        (; n_timesteps=context.previous_state.n_timesteps + 1),
    )
end
Turing.@model function CognitiveModeling.turing_invalid_timestep(
    model::SamplesAndKeepsItsState, context::ModelContext
)
    INVALID_TIMESTEPS_RUN[] += 1
    noise ~ Normal(0, 1)
    return ModelOutput((; choice=BernoulliLogit(noise)), context.previous_state)
end
function CognitiveModeling.stopping_criterion(
    model::Union{SamplesAndStops,SamplesAndKeepsItsState}, state, parameters
)
    return state.n_timesteps >= parameters.n_until_stopping
end

@testset "Selections of models" begin
    extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
    distributions = DistributionsJl()
    per_timestep(models) = ModelSelection(models, SelectedPerTimestep())
    sampled_selection(models) = ModelSelection(models, SampledFitting())
    #A selection of a model with a stopping criterion and no method of invalid_timestep, which it warns of when it is made
    selection_that_warns(models, markers...) =
        @test_logs (:warn, r"no method of CognitiveModeling.invalid_timestep") match_mode =
            :any ModelSelection(models, markers...)
    selected_variable = @varname(initial_state.selected_model)
    learner_and_reactive = (;
        learner=Baseline(distributions), reactive=WithoutStates(distributions)
    )
    parameters_of_models = (;
        learner__learning_rate=0.3,
        learner__inverse_temperature=2.0,
        reactive__inverse_temperature=1.5,
    )
    learner = likelihoods_of_learner(0.3, 2.0)
    reactive = likelihoods_of_reactive(1.5)

    #Two models which give a choice and a rating, with the values of VALUES_OF_RATERS
    raters = (; low=ChoiceAndRatingFromValue(-0.5), high=ChoiceAndRatingFromValue(1.0))

    @testset "The log density of a session of a ModelSelection per timestep is the sum over its timesteps of the logarithm of the weighted sum of the models' likelihoods" begin
        mixture = per_timestep(learner_and_reactive)
        with_weights(weights) =
            merge((; selection_probabilities=weights), parameters_of_models)
        model = turing_session_of_combined_model(mixture, with_weights([0.7, 0.3]))
        @test logjoint(model, (;)) ≈ sum(log.(0.7 .* learner .+ 0.3 .* reactive))

        #It samples nothing of its own, where a simulation samples the model of each timestep
        @test isempty(keys(rand(Xoshiro(1), model)))

        #With all the weight on one model, it is that model's
        @test logjoint(
            turing_session_of_combined_model(mixture, with_weights([1.0, 0.0])), (;)
        ) ≈ sum(log.(learner))
        @test logjoint(
            turing_session_of_combined_model(mixture, with_weights([0.0, 1.0])), (;)
        ) ≈ sum(log.(reactive))
        @test sum(log.(learner)) ≈ logjoint(
            session_model(
                TuringBackend(),
                session_of_combined_model(Baseline(distributions)),
                (; learning_rate=0.3, inverse_temperature=2.0),
            ),
            (;),
        )

        #Three models, which give distributions of different types
        three_models = per_timestep((;
            learner_and_reactive..., halves=WithoutParameters(distributions)
        ))
        @test logjoint(
            turing_session_of_combined_model(three_models, with_weights([0.2, 0.5, 0.3])),
            (;),
        ) ≈ sum(
            log.(
                0.2 .* learner .+ 0.5 .* reactive .+ 0.3 .* likelihoods_without_parameters()
            ),
        )

        #When the agent starts, every model receives the reward of the timestep before, and none on the first
        previous_rewards = [nothing; REWARDS_OF_COMBINED_MODELS[1:5]]
        @test logjoint(
            turing_session_of_combined_model(
                mixture, with_weights([0.7, 0.3]); who_starts=AgentStarts()
            ),
            (;),
        ) ≈ sum(
            log.(
                0.7 .* likelihoods_of_learner(0.3, 2.0; rewards=previous_rewards) .+
                0.3 .* likelihoods_of_reactive(1.5; rewards=previous_rewards),
            ),
        )

        #Weights that aren't a probability for each model are outside their domain
        @test_throws ParameterDomainError logjoint(
            turing_session_of_combined_model(mixture, with_weights([0.7, 0.4])), (;)
        )
    end

    @testset "The log density of a session of a ModelSelection per session which a fit sums out is the logarithm of the sum over the models of each one's probability times its likelihood of the whole session" begin
        selection = ModelSelection(learner_and_reactive)
        with_probabilities(probabilities) =
            merge((; selection_probabilities=probabilities), parameters_of_models)
        model = turing_session_of_combined_model(selection, with_probabilities([0.3, 0.7]))
        whole = log(0.3 * prod(learner) + 0.7 * prod(reactive))
        @test logjoint(model, (;)) ≈ whole
        @test !(whole ≈ sum(log.(0.3 .* learner .+ 0.7 .* reactive)))

        #It samples nothing of its own, where a simulation samples the model of the session
        @test isempty(keys(rand(Xoshiro(1), model)))

        #With all the probability on one model, it is that model's, also with probabilities that are integers
        for (probabilities, likelihoods) in (
            ([1.0, 0.0], learner),
            ([0.0, 1.0], reactive),
            ([1, 0], learner),
            ([0, 1], reactive),
        )
            @test logjoint(
                turing_session_of_combined_model(
                    selection, with_probabilities(probabilities)
                ),
                (;),
            ) ≈ sum(log.(likelihoods))
        end

        #By default each model is as probable as the other
        @test logjoint(
            turing_session_of_combined_model(selection, parameters_of_models), (;)
        ) ≈ log(0.5 * prod(learner) + 0.5 * prod(reactive))

        #When the agent starts, every model receives the reward of the timestep before, and none on the first
        previous_rewards = [nothing; REWARDS_OF_COMBINED_MODELS[1:5]]
        @test logjoint(
            turing_session_of_combined_model(
                selection, with_probabilities([0.3, 0.7]); who_starts=AgentStarts()
            ),
            (;),
        ) ≈ log(
            0.3 * prod(likelihoods_of_learner(0.3, 2.0; rewards=previous_rewards)) +
            0.7 * prod(likelihoods_of_reactive(1.5; rewards=previous_rewards)),
        )

        #A choice that isn't recorded is left out of the likelihood of every model
        left_out = [true, false, UnimputedMissingValue(), true, true, false]
        recorded = [t for t in 1:6 if t != 3]
        @test logjoint(
            turing_session_of_combined_model(
                selection, with_probabilities([0.3, 0.7]); choices=left_out
            ),
            (;),
        ) ≈ log(0.3 * prod(learner[recorded]) + 0.7 * prod(reactive[recorded]))

        #Probabilities that aren't a probability for each model are outside their domain
        @test_throws ParameterDomainError logjoint(
            turing_session_of_combined_model(selection, with_probabilities([0.7, 0.4])), (;)
        )
    end

    @testset "The state of a ModelSelection per session which a fit sums out has the posterior probability of each model given the outputs up to each timestep" begin
        selection = ModelSelection(learner_and_reactive)
        parameters = merge((; selection_probabilities=[0.3, 0.7]), parameters_of_models)
        model = session_model(
            TuringBackend(),
            session_of_combined_model(
                selection;
                save_cognitive_trajectories=SaveTrajectories(;
                    states=(:selected_model, :log_model_selection_posterior)
                ),
            ),
            parameters,
        )
        states = with_initial_timestep(model().saved_trajectories).states

        #Before the first timestep, the probabilities before the data, and after each timestep those given the choices up to it
        @test first(states).log_model_selection_posterior ===
            (; learner=log(0.3), reactive=log(0.7))
        for t in 1:6
            of_learner = 0.3 * prod(learner[1:t])
            of_reactive = 0.7 * prod(reactive[1:t])
            posterior = states[t + 1].log_model_selection_posterior
            @test keys(posterior) === (:learner, :reactive)
            @test exp(posterior.learner) ≈ of_learner / (of_learner + of_reactive)
            @test exp(posterior.reactive) ≈ of_reactive / (of_learner + of_reactive)
        end
        @test all(state -> state.selected_model === NoValue(), states)

        #A model with a probability of zero keeps it after every timestep
        zero_model = session_model(
            TuringBackend(),
            session_of_combined_model(
                selection;
                save_cognitive_trajectories=SaveTrajectories(;
                    states=:log_model_selection_posterior
                ),
            ),
            merge((; selection_probabilities=[0, 1]), parameters_of_models),
        )
        @test all(
            state ->
                state.log_model_selection_posterior === (; learner=(-Inf), reactive=0.0),
            zero_model().saved_trajectories.states,
        )
    end

    @testset "A missing choice of a ModelSelection per session which a fit sums out is imputed from the mixture with the posterior probabilities of the models, and then updates them as a choice in the data" begin
        selection = ModelSelection(learner_and_reactive)
        choices = [true, false, ImputedMissingValue(), true, true, false]
        imputed = @varname(timesteps[3].choice.imputed)
        model = turing_session_of_combined_model(
            selection,
            merge((; selection_probabilities=[0.3, 0.7]), parameters_of_models);
            choices,
        )
        @test collect(keys(rand(Xoshiro(1), model))) == [imputed]
        for value in (true, false)
            filled = [true, false, value, true, true, false]
            of_learner = prod(likelihoods_of_learner(0.3, 2.0; choices=filled))
            of_reactive = prod(likelihoods_of_reactive(1.5; choices=filled))
            @test logjoint(model, Dict(imputed => value)) ≈
                log(0.3 * of_learner + 0.7 * of_reactive)

            #The imputed choice has the probability of the mixture with the models' probabilities given the choices before it
            before_learner = 0.3 * prod(learner[1:2])
            before_reactive = 0.7 * prod(reactive[1:2])
            learner_of_value = likelihoods_of_learner(0.3, 2.0; choices=filled)[3]
            reactive_of_value = likelihoods_of_reactive(1.5; choices=filled)[3]
            @test logprior(model, Dict(imputed => value)) ≈ log(
                (before_learner * learner_of_value + before_reactive * reactive_of_value) /
                (before_learner + before_reactive),
            )
        end
    end

    @testset "The gradient of a ModelSelection per session which a fit sums out is a number, also when the probability of a model rounds to zero, or is zero" begin
        DynamicPPL = Turing.DynamicPPL
        selection = ModelSelection(learner_and_reactive)

        #A session whose learning rate is a variable, as a sampler differentiates it, on the unconstrained value of the learning rate
        Turing.@model function with_learning_rate(model, parameters_of)
            learning_rate ~ Beta(2, 2)
            session ~ to_submodel(
                session_model(
                    TuringBackend(),
                    session_of_combined_model(model),
                    parameters_of(learning_rate),
                ),
                false,
            )
            return nothing
        end
        function log_density_and_gradient(model, parameters_of)
            turing_model = with_learning_rate(model, parameters_of)
            log_density_function = DynamicPPL.LogDensityFunction(
                turing_model,
                DynamicPPL.getlogjoint_internal,
                DynamicPPL.VarInfo(
                    Xoshiro(1),
                    turing_model,
                    DynamicPPL.InitFromPrior(),
                    DynamicPPL.LinkAll(),
                );
                adtype=AutoForwardDiff(),
            )
            return DynamicPPL.LogDensityProblems.logdensity_and_gradient(
                log_density_function, [0.2]
            )
        end
        function of_selection(probabilities, reactive_inverse_temperature)
            return learning_rate -> (;
                selection_probabilities=probabilities,
                learner__learning_rate=learning_rate,
                learner__inverse_temperature=2.0,
                reactive__inverse_temperature=reactive_inverse_temperature,
            )
        end

        #A reactive model so sure of itself that it is very unlikely: its probability given the choices is far below the smallest floating-point number, so the log density and its gradient are the learner's, with the logarithm of its probability added
        unlikely = log_density_and_gradient(selection, of_selection([0.5, 0.5], 1000.0))
        learner_alone = log_density_and_gradient(
            Baseline(distributions),
            learning_rate -> (; learning_rate, inverse_temperature=2.0),
        )
        @test all(isfinite, unlikely[2])
        @test unlikely[1] ≈ learner_alone[1] + log(0.5)
        @test unlikely[2] ≈ learner_alone[2]

        #A probability of zero, which leaves the learner's parameters out of the log density when it is the learner's
        on_learner = log_density_and_gradient(selection, of_selection([1, 0], 1.5))
        @test on_learner[1] ≈ learner_alone[1]
        @test on_learner[2] ≈ learner_alone[2]
        on_reactive = log_density_and_gradient(selection, of_selection([0.0, 1.0], 1.5))
        @test all(isfinite, on_reactive[2])
        @test on_reactive[2] ≈ log_density_and_gradient(
            WithoutStates(distributions), learning_rate -> (; inverse_temperature=1.5)
        )[2]
    end

    @testset "A ModelSelection per session which a fit samples has its selected model as a variable of the session, and the log density of that model" begin
        selection = sampled_selection(learner_and_reactive)
        model = turing_session_of_combined_model(
            selection, merge((; selection_probabilities=[0.3, 0.7]), parameters_of_models)
        )
        @test collect(keys(rand(Xoshiro(1), model))) == [selected_variable]
        @test rand(Xoshiro(1), model)[selected_variable] in (1, 2)
        for (selected, probability, likelihoods) in ((1, 0.3, learner), (2, 0.7, reactive))
            given = Dict(selected_variable => selected)
            @test logjoint(model, given) ≈ log(probability) + sum(log.(likelihoods))
            @test loglikelihood(model, given) ≈ sum(log.(likelihoods))
        end
        @test sum(log.(learner)) != sum(log.(reactive))

        #A model with a probability of zero is never sampled, and has a log density of -Inf
        certain = turing_session_of_combined_model(
            selection, merge((; selection_probabilities=[0, 1]), parameters_of_models)
        )
        @test all(seed -> rand(Xoshiro(seed), certain)[selected_variable] == 2, 1:20)
        @test logjoint(certain, Dict(selected_variable => 1)) == -Inf

        #The state has the sampled model, and no posterior
        saving = session_model(
            TuringBackend(),
            session_of_combined_model(
                selection;
                save_cognitive_trajectories=SaveTrajectories(;
                    states=(:selected_model, :log_model_selection_posterior)
                ),
            ),
            merge((; selection_probabilities=[0.3, 0.7]), parameters_of_models),
        )
        states = returned(saving, Dict(selected_variable => 2)).saved_trajectories.states
        @test all(
            state ->
                state === (; selected_model=2, log_model_selection_posterior=NoValue()),
            states,
        )
    end

    @testset "A ModelSelection per timestep which a fit samples has the model of each timestep as a variable of the timestep" begin
        selection = ModelSelection(
            learner_and_reactive, SelectedPerTimestep(), SampledFitting()
        )
        model = turing_session_of_combined_model(
            selection, merge((; selection_probabilities=[0.3, 0.7]), parameters_of_models)
        )
        variables = [@varname(timesteps[t].selected_model) for t in 1:6]
        @test Set(keys(@test_logs match_mode = :any rand(Xoshiro(1), model))) ==
            Set(variables)
        selected = [1, 2, 2, 1, 2, 1]
        given = Dict(variables[t] => selected[t] for t in 1:6)
        by_hand = sum(1:6) do t
            return if selected[t] == 1
                log(0.3) + log(learner[t])
            else
                log(0.7) + log(reactive[t])
            end
        end
        @test logjoint(model, given) ≈ by_hand
    end

    @testset "A model of a fitted ModelSelection whose parameters are invalid can't give the outputs: a fit which sums out the selected model gives it a weight of zero for the rest of the session, and in a fit which samples it, it can't be the selected model from then on" begin
        #The second model's parameters turn invalid on the fourth of the six timesteps. It chooses true with a probability of 0.6
        learner_and_invalid = (; learner=Baseline(distributions), invalid=TurnsInvalid())
        invalid = [choice ? 0.6 : 0.4 for choice in CHOICES_OF_COMBINED_MODELS]
        parameters_of_these(n_while_valid; probabilities=[0.5, 0.5]) = (;
            selection_probabilities=probabilities,
            learner__learning_rate=0.3,
            learner__inverse_temperature=2.0,
            invalid__n_while_valid=n_while_valid,
        )
        session_of(selection, n_while_valid; probabilities=[0.5, 0.5], keywords...) =
            turing_session_of_combined_model(
                selection, parameters_of_these(n_while_valid; probabilities); keywords...
            )

        #A fit which sums out the selected model of a selection per session: the log density of the session is the logarithm of the sum over the models of each model's selection probability times its likelihood, which is zero for the model whose parameters turn invalid
        summed_out = session_of(ModelSelection(learner_and_invalid), 3)
        @test logjoint(summed_out, (;)) ≈ log(0.5) + sum(log.(learner))
        saved = returned(summed_out, (;)).saved_trajectories
        @test saved.parameters_valid === true && saved.n_timesteps == 6
        @test logjoint(session_of(ModelSelection(learner_and_invalid), 6), (;)) ≈
            log(0.5 * prod(learner) + 0.5 * prod(invalid))
        @test logjoint(
            session_of(ModelSelection(learner_and_invalid), 3; probabilities=[1.0, 0.0]),
            (;),
        ) ≈ sum(log.(learner))

        #The posterior probability of that model is zero from the timestep where its parameters turn invalid on
        states = with_initial_timestep(
            session_of(
                ModelSelection(learner_and_invalid),
                3;
                save_cognitive_trajectories=SaveTrajectories(;
                    states=:log_model_selection_posterior
                ),
            )().saved_trajectories,
        ).states
        for t in 4:6
            @test states[t + 1].log_model_selection_posterior.invalid == -Inf
            @test states[t + 1].log_model_selection_posterior.learner ≈ 0.0 atol = 1e-12
        end
        @test states[4].log_model_selection_posterior.invalid > -Inf

        #Its parameters are invalid when those of no model with a weight above zero are valid, and the session then ends before that timestep
        only_invalid = session_of(
            ModelSelection(learner_and_invalid), 3; probabilities=[0.0, 1.0]
        )
        @test logjoint(only_invalid, (;)) == -Inf
        saved = returned(only_invalid, (;)).saved_trajectories
        @test saved.parameters_valid === false && saved.n_timesteps == 3

        #A missing choice after the model turned invalid is imputed from the other model alone
        imputed = @varname(timesteps[5].choice.imputed)
        with_missing = session_of(
            ModelSelection(learner_and_invalid),
            3;
            choices=[true, false, true, true, ImputedMissingValue(), false],
        )
        for value in (true, false)
            filled = [true, false, true, true, value, false]
            of_learner = likelihoods_of_learner(0.3, 2.0; choices=filled)
            @test logprior(with_missing, Dict(imputed => value)) ≈ log(of_learner[5])
            @test logjoint(with_missing, Dict(imputed => value)) ≈
                log(0.5) + sum(log.(of_learner))
        end

        #A fit which samples it needs only the parameters of the selected model to be valid, and its log density summed over the selected models is that of the fit which sums it out
        sampled = session_of(sampled_selection(learner_and_invalid), 3)
        @test logjoint(sampled, Dict(selected_variable => 1)) ≈
            log(0.5) + sum(log.(learner))
        @test logjoint(sampled, Dict(selected_variable => 2)) == -Inf
        @test log(
            sum(exp, [logjoint(sampled, Dict(selected_variable => k)) for k in 1:2])
        ) ≈ logjoint(summed_out, (;))

        #A selection per timestep which a fit sums out gives the model a weight of zero from the timestep where its parameters turn invalid to the end of the session
        summed_out_per_timestep = session_of(per_timestep(learner_and_invalid), 3)
        @test logjoint(summed_out_per_timestep, (;)) ≈
            sum(log.(0.5 .* learner[1:3] .+ 0.5 .* invalid[1:3])) +
              sum(log.(0.5 .* learner[4:6]))

        #A fit which samples the model of each timestep needs only the parameters of the selected model of the timestep to be valid, and its log density summed over every sequence of selected models is that of the fit which sums them out
        sampled_per_timestep = session_of(
            ModelSelection(learner_and_invalid, SelectedPerTimestep(), SampledFitting()), 3
        )
        selected_in(sequence) =
            Dict(@varname(timesteps[t].selected_model) => sequence[t] for t in 1:6)
        @test logjoint(sampled_per_timestep, selected_in(fill(1, 6))) ≈
            6 * log(0.5) + sum(log.(learner))
        @test logjoint(sampled_per_timestep, selected_in([2, 2, 2, 1, 1, 1])) ≈
            6 * log(0.5) + sum(log.(invalid[1:3])) + sum(log.(learner[4:6]))
        @test logjoint(sampled_per_timestep, selected_in([1, 1, 1, 2, 1, 1])) == -Inf
        @test log(
            sum(
                sequence -> exp(logjoint(sampled_per_timestep, selected_in(sequence))),
                Iterators.product(ntuple(_ -> 1:2, 6)...),
            ),
        ) ≈ logjoint(summed_out_per_timestep, (;))

        #A model whose parameters are invalid on the second timestep, which has no reward, is ruled out from then on, also on the timesteps where they are valid on their own, and keeps the state it had before
        learner_and_without_reward = (;
            learner=Baseline(distributions), without_reward=InvalidWithoutReward()
        )
        parameters_without_reward = (;
            selection_probabilities=[0.5, 0.5],
            learner__learning_rate=0.3,
            learner__inverse_temperature=2.0,
        )
        summed_out_without_reward = turing_session_of_combined_model(
            per_timestep(learner_and_without_reward), parameters_without_reward
        )
        @test logjoint(summed_out_without_reward, (;)) ≈
            log(0.5 * learner[1] + 0.5 * invalid[1]) + sum(log.(0.5 .* learner[2:6]))
        sampled_without_reward = turing_session_of_combined_model(
            ModelSelection(
                learner_and_without_reward, SelectedPerTimestep(), SampledFitting()
            ),
            parameters_without_reward,
        )
        @test logjoint(sampled_without_reward, selected_in([2, 1, 1, 1, 1, 1])) ≈
            6 * log(0.5) + log(invalid[1]) + sum(log.(learner[2:6]))
        @test logjoint(sampled_without_reward, selected_in([1, 1, 2, 1, 1, 1])) == -Inf
        @test log(
            sum(
                sequence -> exp(logjoint(sampled_without_reward, selected_in(sequence))),
                Iterators.product(ntuple(_ -> 1:2, 6)...),
            ),
        ) ≈ logjoint(summed_out_without_reward, (;))
        states = with_initial_timestep(
            session_model(
                TuringBackend(),
                session_of_combined_model(
                    per_timestep(learner_and_without_reward);
                    save_cognitive_trajectories=SaveTrajectories(;
                        states=(:invalid_models, :without_reward)
                    ),
                ),
                parameters_without_reward,
            )().saved_trajectories,
        ).states
        @test [state.invalid_models for state in states] == [
            fill((; learner=0, without_reward=0), 2)
            fill((; learner=0, without_reward=1), 5)
        ]
        @test [state.without_reward.n_timesteps for state in states] == [0, 1, 1, 1, 1, 1, 1]

        #Per session, the model's likelihood is zero, as for a model whose parameters stay invalid
        @test logjoint(
            turing_session_of_combined_model(
                ModelSelection(learner_and_without_reward), parameters_without_reward
            ),
            (;),
        ) ≈ log(0.5) + sum(log.(learner))
    end

    @testset "A model of a fitted ModelSelection whose stopping criterion is met while the data goes on can't give the outputs after it: a fit which sums out the selected model gives it a weight of zero from the next timestep on, and in a fit which samples it, it can't be the selected model from then on" begin
        #The second model stops after the third of the six timesteps. It chooses true with a probability of 0.6
        learner_and_stops = (;
            learner=Baseline(distributions), stops=StopsAfterSomeTimesteps()
        )
        stops = [choice ? 0.6 : 0.4 for choice in CHOICES_OF_COMBINED_MODELS]
        parameters_of_these(n_until_stopping; probabilities=[0.5, 0.5]) = (;
            selection_probabilities=probabilities,
            learner__learning_rate=0.3,
            learner__inverse_temperature=2.0,
            stops__n_until_stopping=n_until_stopping,
        )
        session_of(selection, n_until_stopping; probabilities=[0.5, 0.5], keywords...) =
            turing_session_of_combined_model(
                selection, parameters_of_these(n_until_stopping; probabilities); keywords...
            )
        selected_in(sequence) =
            Dict(@varname(timesteps[t].selected_model) => sequence[t] for t in 1:6)

        #A fit which sums out the selected model of a selection per session: the likelihood of the model that stops before the data ends is zero, and the session goes on with the other model. A model that stops when the data ends gives it as any other
        summed_out = session_of(selection_that_warns(learner_and_stops), 3)
        @test logjoint(summed_out, (;)) ≈ log(0.5) + sum(log.(learner))
        saved = returned(summed_out, (;)).saved_trajectories
        @test saved.parameters_valid === true && saved.n_timesteps == 6
        @test logjoint(session_of(selection_that_warns(learner_and_stops), 6), (;)) ≈
            log(0.5 * prod(learner) + 0.5 * prod(stops))

        #A fit which samples it: a session whose selected model stops before the data ends has a log density of -Inf, and the log density summed over the selected models is that of the fit which sums it out
        sampled = session_of(selection_that_warns(learner_and_stops, SampledFitting()), 3)
        @test logjoint(sampled, Dict(selected_variable => 1)) ≈
            log(0.5) + sum(log.(learner))
        @test logjoint(sampled, Dict(selected_variable => 2)) == -Inf
        @test log(
            sum(exp, [logjoint(sampled, Dict(selected_variable => k)) for k in 1:2])
        ) ≈ logjoint(summed_out, (;))

        #A selection per timestep which a fit sums out gives the model a weight of zero from the timestep after it stops
        summed_out_per_timestep = session_of(
            selection_that_warns(learner_and_stops, SelectedPerTimestep()), 3
        )
        @test logjoint(summed_out_per_timestep, (;)) ≈
            sum(log.(0.5 .* learner[1:3] .+ 0.5 .* stops[1:3])) +
              sum(log.(0.5 .* learner[4:6]))

        #A fit which samples the model of each timestep: a sequence which selects the model after it stopped has a log density of -Inf, and the log density summed over every sequence is that of the fit which sums them out
        sampled_per_timestep = session_of(
            selection_that_warns(
                learner_and_stops, SelectedPerTimestep(), SampledFitting()
            ),
            3,
        )
        @test logjoint(sampled_per_timestep, selected_in([2, 2, 2, 1, 1, 1])) ≈
            6 * log(0.5) + sum(log.(stops[1:3])) + sum(log.(learner[4:6]))
        @test logjoint(sampled_per_timestep, selected_in([1, 1, 1, 2, 1, 1])) == -Inf
        @test log(
            sum(
                sequence -> exp(logjoint(sampled_per_timestep, selected_in(sequence))),
                Iterators.product(ntuple(_ -> 1:2, 6)...),
            ),
        ) ≈ logjoint(summed_out_per_timestep, (;))

        #The state has the model as ruled out from the timestep after it stopped, and keeps its count of timesteps
        states = with_initial_timestep(
            session_of(
                selection_that_warns(learner_and_stops, SelectedPerTimestep()),
                3;
                save_cognitive_trajectories=SaveTrajectories(;
                    states=(:invalid_models, :stops)
                ),
            )().saved_trajectories,
        ).states
        @test [state.invalid_models.stops for state in states] == [0, 0, 0, 0, 1, 1, 1]
        @test [state.stops.n_timesteps for state in states] == [0, 1, 2, 3, 3, 3, 3]

        #When every model with a weight above zero has stopped before the data ends, the session can't give the data, in both timings
        for selection in (
            selection_that_warns(learner_and_stops),
            selection_that_warns(learner_and_stops, SelectedPerTimestep()),
        )
            @test logjoint(session_of(selection, 3; probabilities=[0.0, 1.0]), (;)) == -Inf
        end

        #Nor when every model is out before the data ends, one because its parameters turned invalid on the third timestep and the other because it stopped after it
        invalid_and_stops = (; invalid=TurnsInvalid(), stops=StopsAfterSomeTimesteps())
        parameters_of_both = (;
            selection_probabilities=[0.5, 0.5],
            invalid__n_while_valid=2,
            stops__n_until_stopping=3,
        )
        for selection in (
            selection_that_warns(invalid_and_stops),
            selection_that_warns(invalid_and_stops, SelectedPerTimestep()),
        )
            session = turing_session_of_combined_model(selection, parameters_of_both)
            @test logjoint(session, (;)) == -Inf
            @test returned(session, (;)).saved_trajectories.n_timesteps == 3
        end
    end

    @testset "A ModelSelection of models whose parameters are always valid and which have no stopping criterion gives ValidByDefault, and a fit which sums out its selected model leaves the weights of the models as they are" begin
        parameters = merge((; selection_probabilities=[0.7, 0.3]), parameters_of_models)
        for selection in (
            ModelSelection(learner_and_reactive),
            per_timestep(learner_and_reactive),
            sampled_selection(learner_and_reactive),
            ModelSelection(learner_and_reactive, SelectedPerTimestep(), SampledFitting()),
        )
            bundled = CognitiveModeling.bundle_parameters(selection, parameters)
            context = ModelContext(
                (; reward=1.0),
                turing_initialize_state(
                    selection, InitializationContext(bundled, Xoshiro(1))
                )(),
                CognitiveModeling.output_before_first_timestep(selection),
                bundled,
                1,
                Xoshiro(1),
                EnvironmentStarts(),
            )
            @test turing_timestep_model(selection, context)().parameters_valid ===
                ValidByDefault()
        end
        weights = extension.weights_of_valid_models(
            log.((0.7, 0.3)), (ValidByDefault(), ValidByDefault())
        )
        @test weights.parameters_valid === ValidByDefault()
        @test weights.log_weights === log.((0.7, 0.3))
    end

    @testset "A model that a fitted ModelSelection has ruled out gives what invalid_timestep gives from the timestep after, and a model that samples within its timesteps samples the same variables" begin
        #The second model stops after the third of the six timesteps, and gives what invalid_timestep gives on the three after, with the same log density as with its update, since the selection gives it a weight of zero
        parameters = (;
            selection_probabilities=[0.5, 0.5],
            learner__learning_rate=0.3,
            learner__inverse_temperature=2.0,
            stops__n_until_stopping=3,
        )
        learner_and(stops) = (; learner=Baseline(distributions), stops)
        log_density_and_runs(selection, given) =
            let session = turing_session_of_combined_model(selection, parameters)
                INVALID_TIMESTEPS_RUN[] = 0
                (logjoint(session, given), INVALID_TIMESTEPS_RUN[])
            end
        selected_in(sequence) =
            Dict(@varname(timesteps[t].selected_model) => sequence[t] for t in 1:6)
        @testset "$form" for (form, selection_of, given) in (
            ("summed out per session", ModelSelection, (;)),
            ("summed out per timestep", per_timestep, (;)),
            (
                "sampled per session",
                models -> ModelSelection(models, SampledFitting()),
                Dict(selected_variable => 1),
            ),
            (
                "sampled per timestep",
                models -> ModelSelection(models, SelectedPerTimestep(), SampledFitting()),
                selected_in(ones(Int, 6)),
            ),
        )
            log_density, runs = log_density_and_runs(
                selection_of(learner_and(StopsAndKeepsItsState())), given
            )
            @test runs == 3
            @test log_density == first(
                log_density_and_runs(
                    (@test_logs (
                        :warn, r"no method of CognitiveModeling.invalid_timestep"
                    ) match_mode = :any selection_of(
                        learner_and(StopsAfterSomeTimesteps())
                    )),
                    given,
                ),
            )
        end

        #A model that samples within its timesteps samples its noise on every timestep, by default with its update and otherwise with its own turing_invalid_timestep
        noise_on_every_timestep = Set(@varname(timesteps[t].stops.noise) for t in 1:6)
        for (stops, runs) in ((SamplesAndStops(), 0), (SamplesAndKeepsItsState(), 3))
            session = turing_session_of_combined_model(
                selection_that_warns(learner_and(stops)), parameters
            )
            INVALID_TIMESTEPS_RUN[] = 0
            @test Set(keys(rand(Xoshiro(1), session))) == noise_on_every_timestep
            @test INVALID_TIMESTEPS_RUN[] == runs
        end
    end

    @testset "A selection per timestep that is a model of another selection per timestep is ruled out only when every one of its models is, so that the fit which samples the selected models of both, summed over every sequence of them, gives the log density of the fit which sums them out" begin
        #The inner selection's second model has valid parameters only on a timestep with a reward, so it is ruled out from the second of the five timesteps on, and the inner selection then samples it on some timesteps where the outer one selects the other model
        nested(fitting) = ModelSelection(
            (;
                inner=ModelSelection(
                    (;
                        learner=Baseline(distributions),
                        without_reward=InvalidWithoutReward(),
                    ),
                    SelectedPerTimestep(),
                    fitting,
                ),
                reactive=WithoutStates(distributions),
            ),
            SelectedPerTimestep(),
            fitting,
        )
        parameters = (;
            selection_probabilities=[0.6, 0.4],
            inner__selection_probabilities=[0.3, 0.7],
            inner__learner__learning_rate=0.3,
            inner__learner__inverse_temperature=2.0,
            reactive__inverse_temperature=1.5,
        )
        session(fitting) = session_model(
            TuringBackend(),
            SessionInfo(
                nested(fitting),
                (; reward=REWARDS_OF_COMBINED_MODELS[1:5]),
                (; choice=CHOICES_OF_COMBINED_MODELS[1:5]);
                who_starts=EnvironmentStarts(),
            ),
            parameters,
        )
        sampled = session(SampledFitting())
        selected_in(outer, inner) = Dict(
            (@varname(timesteps[t].selected_model) => outer[t] for t in 1:5)...,
            (@varname(timesteps[t].inner.selected_model) => inner[t] for t in 1:5)...,
        )
        sequences = vec(collect(Iterators.product(ntuple(_ -> 1:2, 5)...)))
        @test log(
            sum(
                exp(logjoint(sampled, selected_in(outer, inner))) for
                outer in sequences, inner in sequences
            ),
        ) ≈ logjoint(session(MarginalizedFitting()), (;))
    end

    @testset "A model of a ModelSelection which a fit sums out adds nothing once it has a weight of zero, also when its densities aren't numbers, and the gradient with ForwardDiff is then a number" begin
        DynamicPPL = Turing.DynamicPPL
        selection = ModelSelection((;
            learner=Baseline(distributions), not_a_number=TurnsInvalidAndNotANumber()
        ))

        #The slope of the second model is a variable, with a standard normal prior, and the model's logit isn't a number once its parameters are invalid, from the fourth timestep on
        Turing.@model function with_slope(model)
            slope ~ Normal(0, 1)
            session ~ to_submodel(
                session_model(
                    TuringBackend(),
                    session_of_combined_model(model),
                    (;
                        selection_probabilities=[0.5, 0.5],
                        learner__learning_rate=0.3,
                        learner__inverse_temperature=2.0,
                        not_a_number__slope=slope,
                        not_a_number__n_while_valid=3,
                    ),
                ),
                false,
            )
            return nothing
        end
        turing_model = with_slope(selection)
        @test logjoint(turing_model, (; slope=0.5)) ≈
            logpdf(Normal(0, 1), 0.5) + log(0.5) + sum(log.(learner))

        #The likelihood of the session doesn't depend on the slope, whose model has a likelihood of zero, so the gradient is that of the prior
        log_density_function = DynamicPPL.LogDensityFunction(
            turing_model, DynamicPPL.getlogjoint_internal; adtype=AutoForwardDiff()
        )
        log_density, gradient = DynamicPPL.LogDensityProblems.logdensity_and_gradient(
            log_density_function, [0.5]
        )
        @test log_density ≈ logpdf(Normal(0, 1), 0.5) + log(0.5) + sum(log.(learner))
        @test gradient ≈ [-0.5]
    end

    @testset "A selection per timestep which a fit sums out, nested in another selection, has in its state the posterior probability of each of its models given the outputs of each timestep, on the hypothesis that they came from it" begin
        inner() = per_timestep(learner_and_reactive)
        parameters = (;
            selection_probabilities=[0.6, 0.4],
            inner__selection_probabilities=[0.3, 0.7],
            inner__learner__learning_rate=0.3,
            inner__learner__inverse_temperature=2.0,
            inner__reactive__inverse_temperature=1.5,
        )
        saving = SaveTrajectories(; states=(:inner => :log_model_selection_posterior,))
        for (outer, values_of_variables) in (
            (
                ModelSelection((; inner=inner(), without=WithoutParameters(distributions))),
                (;),
            ),
            (
                sampled_selection((;
                    inner=inner(), without=WithoutParameters(distributions)
                )),
                Dict(selected_variable => 1),
            ),
            (
                per_timestep((; inner=inner(), without=WithoutParameters(distributions))),
                (;),
            ),
        )
            model = session_model(
                TuringBackend(),
                session_of_combined_model(outer; save_cognitive_trajectories=saving),
                parameters,
            )
            states = with_initial_timestep(
                returned(model, values_of_variables).saved_trajectories
            ).states
            for t in 1:6
                of_learner = 0.3 * learner[t]
                of_reactive = 0.7 * reactive[t]
                posterior = states[t + 1].inner.log_model_selection_posterior
                @test exp(posterior.learner) ≈ of_learner / (of_learner + of_reactive)
                @test exp(posterior.reactive) ≈ of_reactive / (of_learner + of_reactive)
            end
        end
    end

    @testset "A selection per session which a fit sums out, nested in another selection per session as a family of models, gives the log density of the selection of all the models with the products of their probabilities, also with a missing choice and with a model whose parameters turn invalid" begin
        without = likelihoods_without_parameters()
        invalid = [choice ? 0.6 : 0.4 for choice in CHOICES_OF_COMBINED_MODELS]
        of_family(family) =
            ModelSelection((; family, without=WithoutParameters(distributions)))
        family_parameters = (;
            selection_probabilities=[0.6, 0.4],
            family__selection_probabilities=[0.3, 0.7],
            family__learner__learning_rate=0.3,
            family__learner__inverse_temperature=2.0,
        )
        nested = turing_session_of_combined_model(
            of_family(ModelSelection(learner_and_reactive)),
            merge(family_parameters, (; family__reactive__inverse_temperature=1.5)),
        )
        @test logjoint(nested, (;)) ≈ log(
            0.6 * 0.3 * prod(learner) + 0.6 * 0.7 * prod(reactive) + 0.4 * prod(without)
        )

        #A missing choice is imputed from the mixture of all three, with the weights of the family's models times the family's
        imputed = @varname(timesteps[3].choice.imputed)
        with_missing = turing_session_of_combined_model(
            of_family(ModelSelection(learner_and_reactive)),
            merge(family_parameters, (; family__reactive__inverse_temperature=1.5));
            choices=[true, false, ImputedMissingValue(), true, true, false],
        )
        for value in (true, false)
            filled = [true, false, value, true, true, false]
            of_learner = prod(likelihoods_of_learner(0.3, 2.0; choices=filled))
            of_reactive = prod(likelihoods_of_reactive(1.5; choices=filled))
            of_without = prod(likelihoods_without_parameters(; choices=filled))
            @test logjoint(with_missing, Dict(imputed => value)) ≈
                log(0.18 * of_learner + 0.42 * of_reactive + 0.4 * of_without)
        end

        #A model of the family whose parameters turn invalid on the fourth timestep has a likelihood of zero within the family, and only there
        with_invalid = turing_session_of_combined_model(
            of_family(
                ModelSelection((; learner=Baseline(distributions), invalid=TurnsInvalid()))
            ),
            merge(family_parameters, (; family__invalid__n_while_valid=3)),
        )
        @test logjoint(with_invalid, (;)) ≈ log(0.18 * prod(learner) + 0.4 * prod(without))
        @test logjoint(
            turing_session_of_combined_model(
                of_family(
                    ModelSelection((;
                        learner=Baseline(distributions), invalid=TurnsInvalid()
                    )),
                ),
                merge(family_parameters, (; family__invalid__n_while_valid=6)),
            ),
            (;),
        ) ≈ log(0.18 * prod(learner) + 0.42 * prod(invalid) + 0.4 * prod(without))
    end

    @testset "What a selection whose selected model a fit sums out gives for parameters_valid is combined with what the other model of a session gives, as the probability that a model which can give the outputs gives them" begin
        LogProbabilityOfValidModels = extension.LogProbabilityOfValidModels
        flag = LogProbabilityOfValidModels(log(0.25))
        @test CognitiveModeling.parameters_are_valid(flag)
        @test !CognitiveModeling.parameters_are_valid(LogProbabilityOfValidModels(-Inf))
        @test CognitiveModeling.combine_parameters_valid(flag, ValidByDefault()) === flag
        @test CognitiveModeling.combine_parameters_valid(ValidByDefault(), flag) === flag
        @test CognitiveModeling.combine_parameters_valid(flag, true) === flag
        @test CognitiveModeling.combine_parameters_valid(false, flag) ===
            LogProbabilityOfValidModels(-Inf)
        @test CognitiveModeling.combine_parameters_valid(
            flag, LogProbabilityOfValidModels(log(0.5))
        ).log_probability ≈ log(0.125)
        @test extension.log_probability_of_valid_models(flag) === log(0.25)
        @test extension.log_probability_of_valid_models(true) === nothing
    end

    @testset "A session of a ModelSelection calls nothing whose type the compiler doesn't know, so that its timesteps cost what those of its models do" begin
        #A Turing.jl model which calls itself for the models after the first hides the types of what it returns, and the session then looks up every call of a timestep while it runs. The methods with a statement for each model don't
        for (model, parameters) in (
            (
                per_timestep(learner_and_reactive),
                merge((; selection_probabilities=[0.7, 0.3]), parameters_of_models),
            ),
            (
                ModelSelection(learner_and_reactive),
                merge((; selection_probabilities=[0.3, 0.7]), parameters_of_models),
            ),
        )
            session = turing_session_of_combined_model(model, parameters)
            result = JET.report_opt(
                logjoint,
                (typeof(session), typeof((;)));
                target_modules=(CognitiveModeling, extension),
            )
            @test isempty(JET.get_reports(result))
        end

        #A selection per timestep which a fit samples, whose model of each timestep is a variable that the outputs of the timestep are chosen by
        sampled_per_timestep = turing_session_of_combined_model(
            ModelSelection(learner_and_reactive, SelectedPerTimestep(), SampledFitting()),
            merge((; selection_probabilities=[0.3, 0.7]), parameters_of_models),
        )
        result = JET.report_opt(
            rand,
            (Xoshiro, typeof(sampled_per_timestep));
            target_modules=(CognitiveModeling, extension),
        )
        @test isempty(JET.get_reports(result))

        #Models which give more than one output, of different types, a choice and a rating: the outputs of each timestep of a selection which a fit sums out are kept and scored together. Also with a rating that isn't recorded on some timesteps
        some_ratings = [
            0.2, UnimputedMissingValue(), 1.1, 0.7, UnimputedMissingValue(), -0.1
        ]
        for (model, parameters, ratings) in (
            (
                per_timestep(raters),
                (; selection_probabilities=[0.3, 0.7]),
                RATINGS_OF_COMBINED_MODELS,
            ),
            (per_timestep(raters), (; selection_probabilities=[0.3, 0.7]), some_ratings),
            (
                ModelSelection(raters),
                (; selection_probabilities=[0.3, 0.7]),
                RATINGS_OF_COMBINED_MODELS,
            ),
            (ModelSelection(raters), (; selection_probabilities=[0.3, 0.7]), some_ratings),
        )
            session = turing_session_of_raters(model, parameters; ratings)
            result = JET.report_opt(
                logjoint,
                (typeof(session), typeof((;)));
                target_modules=(CognitiveModeling, extension),
            )
            @test isempty(JET.get_reports(result))
        end

        #Models which leave every output out together on some timesteps, with one flag: what a selection mixes or selects has the same types on those timesteps
        leaving_out = map(model -> LeavesOutputsOut(model, 2), raters)
        left_out_in(values) =
            [isodd(t) ? value : NoValue() for (t, value) in enumerate(values)]
        for markers in ((SelectedPerTimestep(),), (SelectedPerSession(),))
            session = turing_session_of_raters(
                ModelSelection(leaving_out, markers...),
                (; selection_probabilities=[0.3, 0.7]);
                choices=left_out_in(CHOICES_OF_COMBINED_MODELS),
                ratings=left_out_in(RATINGS_OF_COMBINED_MODELS),
            )
            result = JET.report_opt(
                logjoint,
                (typeof(session), typeof((;)));
                target_modules=(CognitiveModeling, extension),
            )
            @test isempty(JET.get_reports(result))
        end

        #A missing value among three outputs of a selection per timestep, which is imputed with the weights of the models given the other outputs of its timestep: the weights have one type whichever outputs are in the data
        session = session_model(
            TuringBackend(),
            SessionInfo(
                SELECTION_PER_TIMESTEP_WITH_SEVERAL_OUTPUTS_PAIR.model(distributions),
                (;
                    reward=[true, false, true, true],
                    cue=[0.2, 0.4, 0.6, 0.8],
                    bonus=[0.0, 0.1, 0.0, 0.1],
                ),
                (;
                    choice=[true, false, true, true],
                    confidence=[0.6, ImputedMissingValue(), 0.7, 0.5],
                    report=[1.0, 0.0, 1.0, 1.0],
                );
                who_starts=EnvironmentStarts(),
            ),
            SELECTION_PER_TIMESTEP_WITH_SEVERAL_OUTPUTS_PAIR.cognitive_parameters,
        )
        @test collect(keys(@test_logs match_mode = :any rand(Xoshiro(1), session))) ==
            [@varname(timesteps[2].confidence.imputed)]
        result = JET.report_opt(
            rand, (Xoshiro, typeof(session)); target_modules=(CognitiveModeling, extension)
        )
        @test isempty(JET.get_reports(result))
    end

    @testset "More models than have a method with a statement for each are run too, with the first taken off until that many are left" begin
        #Nine copies of the model without states, of which the last has all the probability, with an inverse temperature of its own
        n_models = extension.MOST_MODELS_WRITTEN_OUT + 1
        names = ntuple(index -> Symbol(:reactive_, index), n_models)
        nine_models = NamedTuple{names}(ntuple(_ -> WithoutStates(distributions), n_models))
        inverse_temperatures = NamedTuple{
            map(name -> Symbol(name, :__inverse_temperature), names)
        }(
            ntuple(index -> index / 2, n_models)
        )
        model = turing_session_of_combined_model(
            ModelSelection(nine_models),
            merge(
                (; selection_probabilities=[zeros(n_models - 1); 1.0]), inverse_temperatures
            ),
        )
        @test logjoint(model, (;)) ≈ sum(log.(likelihoods_of_reactive(n_models / 2)))

        #A selection per timestep of them with all the probability on the first and the last, in halves
        weights = [0.5; zeros(n_models - 2); 0.5]
        mixture = turing_session_of_combined_model(
            per_timestep(nine_models),
            merge((; selection_probabilities=weights), inverse_temperatures),
        )
        @test logjoint(mixture, (;)) ≈ sum(
            log.(
                0.5 .* likelihoods_of_reactive(0.5) .+
                0.5 .* likelihoods_of_reactive(n_models / 2),
            ),
        )
    end

    @testset "A missing choice is a latent variable with the distribution of the selection" begin
        choices = [true, false, ImputedMissingValue(), true, true, false]
        imputed = @varname(timesteps[3].choice.imputed)
        mixture_model = turing_session_of_combined_model(
            per_timestep(learner_and_reactive),
            merge((; selection_probabilities=[0.7, 0.3]), parameters_of_models);
            choices,
        )
        selection_model = turing_session_of_combined_model(
            ModelSelection(learner_and_reactive),
            merge((; selection_probabilities=[0.0, 1.0]), parameters_of_models);
            choices,
        )
        for model in (mixture_model, selection_model)
            @test collect(keys(rand(Xoshiro(1), model))) == [imputed]
            @test rand(Xoshiro(1), model)[imputed] isa Bool
        end
        for value in (true, false)
            filled = [true, false, value, true, true, false]
            learner_filled = likelihoods_of_learner(0.3, 2.0; choices=filled)
            reactive_filled = likelihoods_of_reactive(1.5; choices=filled)
            @test logjoint(mixture_model, Dict(imputed => value)) ≈
                sum(log.(0.7 .* learner_filled .+ 0.3 .* reactive_filled))
            @test logjoint(selection_model, Dict(imputed => value)) ≈
                sum(log.(reactive_filled))
        end
    end

    @testset "A model which samples within its timesteps or at its start has its variables under its name, whether its outputs are used or not" begin
        models = (;
            noisy=SamplingWithinTimestep(distributions),
            start=SampledInitialState(distributions),
        )
        parameters_of_these = (;
            noisy__learning_rate=0.3,
            noisy__inverse_temperature=2.0,
            noisy__update_noise=0.1,
            start__learning_rate=0.4,
            start__inverse_temperature=1.5,
            start__initial_value=0.6,
            start__initial_noise=0.2,
        )
        noise = [0.05, -0.1, 0.02, 0.0, 0.08, -0.03]
        initial_offset = 0.1
        values = Dict(
            @varname(initial_state.start.initial_offset) => initial_offset,
            (@varname(timesteps[t].noisy.noise) => noise[t] for t in 1:6)...,
        )
        noisy = likelihoods_of_learner(0.3, 2.0; noise)
        start = likelihoods_of_learner(0.4, 1.5; initial_value=0.6 + initial_offset)
        log_density_of_latents =
            sum(logpdf.(Normal(0, 0.1), noise)) + logpdf(Normal(0, 0.2), initial_offset)

        mixture_model = turing_session_of_combined_model(
            per_timestep(models),
            merge((; selection_probabilities=[0.4, 0.6]), parameters_of_these),
        )
        @test Set(keys(rand(Xoshiro(1), mixture_model))) == Set(keys(values))
        @test logjoint(mixture_model, values) ≈
            sum(log.(0.4 .* noisy .+ 0.6 .* start)) + log_density_of_latents

        #A selection per session has the variables of every model, also of one without probability
        for (probabilities, likelihoods) in (([1.0, 0.0], noisy), ([0.0, 1.0], start))
            selection_model = turing_session_of_combined_model(
                ModelSelection(models),
                merge((; selection_probabilities=probabilities), parameters_of_these),
            )
            @test Set(keys(rand(Xoshiro(1), selection_model))) == Set(keys(values))
            @test logjoint(selection_model, values) ≈
                sum(log.(likelihoods)) + log_density_of_latents
        end
    end

    @testset "The log density of a session of a ModelSelection per timestep whose models give more than one output is the sum over its timesteps of the logarithm of the weighted sum of the models' likelihoods of the outputs of the timestep together" begin
        mixture = per_timestep(raters)
        model = turing_session_of_raters(mixture, (; selection_probabilities=[0.3, 0.7]))
        together = sum(
            log.(
                likelihood_of_choice_and_rating.(
                    Ref((0.3, 0.7)), CHOICES_OF_COMBINED_MODELS, RATINGS_OF_COMBINED_MODELS
                ),
            ),
        )
        @test logjoint(model, (;)) ≈ together

        #Each output under a mixture of its own would let the choice and the rating of a timestep be from different models, which has another log density
        each_on_its_own =
            sum(
                log.(
                    likelihood_of_choice_and_rating.(
                        Ref((0.3, 0.7)), CHOICES_OF_COMBINED_MODELS, nothing
                    ),
                ),
            ) + sum(
                log.(
                    likelihood_of_choice_and_rating.(
                        Ref((0.3, 0.7)), nothing, RATINGS_OF_COMBINED_MODELS
                    ),
                ),
            )
        @test !(together ≈ each_on_its_own)

        #It samples nothing of its own, where a simulation samples the model of each timestep
        @test isempty(keys(rand(Xoshiro(1), model)))

        #With all the weight on one model, it is that model's
        for (weights, value) in (([1.0, 0.0], -0.5), ([0.0, 1.0], 1.0))
            @test logjoint(
                turing_session_of_raters(mixture, (; selection_probabilities=weights)), (;)
            ) ≈
                sum(logpdf.(BernoulliLogit(value), CHOICES_OF_COMBINED_MODELS)) +
                  sum(logpdf.(Normal(value, 1.0), RATINGS_OF_COMBINED_MODELS))
        end

        #Three models
        three_raters = per_timestep((; raters..., middle=ChoiceAndRatingFromValue(0.2)))
        @test logjoint(
            turing_session_of_raters(
                three_raters, (; selection_probabilities=[0.2, 0.5, 0.3])
            ),
            (;),
        ) ≈ sum(
            log.(
                likelihood_of_choice_and_rating.(
                    Ref((0.2, 0.5, 0.3)),
                    CHOICES_OF_COMBINED_MODELS,
                    RATINGS_OF_COMBINED_MODELS;
                    values=(-0.5, 1.0, 0.2),
                ),
            ),
        )
    end

    @testset "An output of a ModelSelection per timestep which isn't recorded on a timestep is left out of the likelihood of that timestep" begin
        mixture = per_timestep(raters)
        left_out = UnimputedMissingValue()
        recorded(values) = [value === left_out ? nothing : value for value in values]

        #The rating of the second timestep and the choice of the third aren't recorded, and neither is on the fifth, which adds nothing
        choices = [true, false, left_out, true, left_out, false]
        ratings = [0.2, left_out, 1.1, 0.7, left_out, -0.1]
        model = turing_session_of_raters(
            mixture, (; selection_probabilities=[0.3, 0.7]); choices, ratings
        )
        @test logjoint(model, (;)) ≈ sum(
            log.(
                likelihood_of_choice_and_rating.(
                    Ref((0.3, 0.7)), recorded(choices), recorded(ratings)
                ),
            ),
        )
        @test isempty(keys(rand(Xoshiro(1), model)))

        #An output that is recorded on no timestep is left out of every one, and the other is under its own mixture
        @test logjoint(
            turing_session_of_raters(
                mixture, (; selection_probabilities=[0.3, 0.7]); ratings=fill(left_out, 6)
            ),
            (;),
        ) ≈ sum(
            log.(
                likelihood_of_choice_and_rating.(
                    Ref((0.3, 0.7)), CHOICES_OF_COMBINED_MODELS, nothing
                ),
            ),
        )

        #Without a recorded output on any timestep, the session scores nothing
        @test logjoint(
            turing_session_of_raters(
                mixture,
                (; selection_probabilities=[0.3, 0.7]);
                choices=Union{Bool,UnimputedMissingValue}[left_out for _ in 1:6],
                ratings=Union{Float64,UnimputedMissingValue}[left_out for _ in 1:6],
            ),
            (;),
        ) == 0
    end

    @testset "An output which no model of a ModelSelection per timestep gives on some timesteps is left out of them, beside an output of every timestep" begin
        #The models rate on the timesteps with a reward only, which the data has no rating on the others for
        mixture = per_timestep((; low=RatesAfterReward(-0.5), high=RatesAfterReward(1.0)))
        ratings = [0.2, NoValue(), 1.1, 0.7, NoValue(), -0.1]
        by_hand = sum(
            log.(
                likelihood_of_choice_and_rating.(
                    Ref((0.3, 0.7)),
                    CHOICES_OF_COMBINED_MODELS,
                    [0.2, nothing, 1.1, 0.7, nothing, -0.1],
                ),
            ),
        )
        @test logjoint(
            turing_session_of_raters(
                mixture, (; selection_probabilities=[0.3, 0.7]); ratings
            ),
            (;),
        ) ≈ by_hand

        #A missing rating on a timestep where no model rates stays the marker of the models, and isn't a latent variable
        with_missing = [0.2, ImputedMissingValue(), 1.1, 0.7, NoValue(), -0.1]
        model = turing_session_of_raters(
            mixture, (; selection_probabilities=[0.3, 0.7]); ratings=with_missing
        )
        @test isempty(keys(rand(Xoshiro(1), model)))
        @test logjoint(model, (;)) ≈ by_hand

        #A rating in the data on a timestep where no model rates is an error
        @test_throws "A ModelSelection of the models low and high gave no output rating on a timestep where the data has -0.4 for it." logjoint(
            turing_session_of_raters(mixture, (; selection_probabilities=[0.3, 0.7])), (;)
        )
    end

    @testset "A session of a ModelSelection whose models leave an output out with no_output is the same as one of models which give NoValue for it: its log density, its variables and what it saves" begin
        low, high = -0.5, 1.0
        with_no_value = (; low=RatesAfterReward(low), high=RatesAfterReward(high))
        models_with_flag = (
            #A distribution in place of the rating that is left out, which is mixed, and is never scored
            (;
                low=RatesAfterRewardWithFlag(low, Normal(low, 1.0)),
                high=RatesAfterRewardWithFlag(high, Normal(high, 1.0)),
            ),

            #What no mixture takes, from one model or from both
            (;
                low=RatesAfterRewardWithFlag(low, nothing),
                high=RatesAfterRewardWithFlag(high, Normal(high, 1.0)),
            ),
            (;
                low=RatesAfterRewardWithFlag(low, nothing),
                high=RatesAfterRewardWithFlag(high, NoValue()),
            ),
        )
        ratings = [0.2, NoValue(), 1.1, 0.7, NoValue(), -0.1]
        missing_where_left_out = [0.2, missing, 1.1, missing, NoValue(), -0.1]
        for markers in (
                (SelectedPerTimestep(),),
                (SelectedPerSession(),),
                (SelectedPerTimestep(), SampledFitting()),
                (SelectedPerSession(), SampledFitting()),
            ),
            ratings_in_data in (ratings, missing_where_left_out)

            session_of(models) = session_model(
                TuringBackend(),
                SessionInfo(
                    ModelSelection(models, markers...),
                    (; reward=REWARDS_OF_COMBINED_MODELS),
                    (; choice=CHOICES_OF_COMBINED_MODELS, rating=ratings_in_data);
                    who_starts=EnvironmentStarts(),
                    save_cognitive_trajectories=SaveTrajectories(;
                        states=SaveEverything(), outputs=SaveEverything()
                    ),
                ),
                (; selection_probabilities=[0.3, 0.7]),
            )
            expected = session_of(with_no_value)
            given = rand(Xoshiro(2), expected)
            for models in models_with_flag
                session = session_of(models)
                values = rand(Xoshiro(2), session)
                @test isequal(values, given)
                @test isfinite(logjoint(session, given))
                @test logjoint(session, given) ≈ logjoint(expected, given)
                saved = returned(session, given).saved_trajectories
                saved_of_other = returned(expected, given).saved_trajectories
                @test isequal(collect(saved.actions), collect(saved_of_other.actions))
                @test isequal(
                    map(
                        state -> state.log_model_selection_posterior, collect(saved.states)
                    ),
                    map(
                        state -> state.log_model_selection_posterior,
                        collect(saved_of_other.states),
                    ),
                )
                @test saved.actions[2].rating === NoValue()
            end
        end
    end

    @testset "The models of a ModelSelection which a fit sums out must leave an output out on the same timesteps, apart from a model that can't give the outputs, and the selected model decides in a fit which samples it" begin
        always = ChoiceAndRatingFromValue(-0.5)
        sometimes = LeavesOutputsOut(ChoiceAndRatingFromValue(1.0), 2)
        parameters(probability) = (; selection_probabilities=[probability, 1 - probability])
        every_second(values) =
            [isodd(t) ? value : NoValue() for (t, value) in enumerate(values)]
        session_of(model, probability) = turing_session_of_raters(
            model,
            parameters(probability);
            choices=every_second(CHOICES_OF_COMBINED_MODELS),
            ratings=every_second(RATINGS_OF_COMBINED_MODELS),
        )
        by_hand(value) = sum(
            logpdf(BernoulliLogit(value), CHOICES_OF_COMBINED_MODELS[t]) +
            logpdf(Normal(value, 1.0), RATINGS_OF_COMBINED_MODELS[t]) for t in 1:2:5
        )
        for timing in (SelectedPerTimestep(), SelectedPerSession())
            mixture = ModelSelection((; always, sometimes), timing)
            @test_throws "On a timestep, some models of a ModelSelection left an output out, with no_output in their ModelOutput, and others gave it, but a fit which sums the selected model out mixes the output from what every model gives for it, or leaves it out when all of them do." logjoint(
                session_of(mixture, 0.4), (;)
            )

            #A model with a probability of zero can't give the outputs, so the other one decides
            @test logjoint(session_of(mixture, 0.0), (;)) ≈ by_hand(1.0)
            @test logjoint(session_of(mixture, 1.0), (;)) ≈ by_hand(-0.5)
        end

        #The selected model decides, so there is a value in the data that it left out, or none
        sampled = session_of(ModelSelection((; always, sometimes), SampledFitting()), 0.4)
        @test logjoint(sampled, Dict(selected_variable => 1)) ≈ log(0.4) + by_hand(-0.5)
        @test logjoint(sampled, Dict(selected_variable => 2)) ≈ log(0.6) + by_hand(1.0)

        #Which flag the models agree on, where the weights of the models are theirs, and where no model has one
        agreed_flag = extension.agreed_flag
        @test agreed_flag(log.((0.5, 0.5)), (true, true)) === true
        @test agreed_flag(log.((0.5, 0.5)), (false, false)) === false
        @test agreed_flag((0.0, -Inf), (true, false)) === true
        @test agreed_flag((-Inf, 0.0), (true, false)) === false
        @test agreed_flag((-Inf, -Inf), (true, false)) === true
        @test agreed_flag((-Inf, -Inf), (false, true)) === false
    end

    @testset "A missing output of a ModelSelection per timestep whose models give more than one output is a latent variable with the distribution of the output given the other outputs of its timestep" begin
        mixture = per_timestep(raters)
        weights = (0.3, 0.7)
        parameters = (; selection_probabilities=[0.3, 0.7])
        by_hand(choices, ratings) =
            sum(log.(likelihood_of_choice_and_rating.(Ref(weights), choices, ratings)))

        #A missing rating beside a recorded choice: the session has the log density of all its outputs together with the value of the latent variable, whose own log density is that of the rating given the choice
        rating = @varname(timesteps[3].rating.imputed)
        model = turing_session_of_raters(
            mixture, parameters; ratings=[0.2, -0.4, ImputedMissingValue(), 0.7, 0.9, -0.1]
        )
        @test collect(keys(rand(Xoshiro(1), model))) == [rating]
        for value in (0.45, -1.3)
            @test logjoint(model, Dict(rating => value)) ≈
                by_hand(CHOICES_OF_COMBINED_MODELS, [0.2, -0.4, value, 0.7, 0.9, -0.1])
            @test logprior(model, Dict(rating => value)) ≈
                log(likelihood_of_choice_and_rating(weights, true, value)) -
                  log(likelihood_of_choice_and_rating(weights, true, nothing))
        end

        #A missing choice beside a recorded rating, whose two values have probabilities given the rating that sum to one
        choice = @varname(timesteps[2].choice.imputed)
        model = turing_session_of_raters(
            mixture,
            parameters;
            choices=[true, ImputedMissingValue(), true, true, true, false],
        )
        @test collect(keys(rand(Xoshiro(1), model))) == [choice]
        @test rand(Xoshiro(1), model)[choice] isa Bool
        for value in (true, false)
            @test logjoint(model, Dict(choice => value)) ≈ by_hand(
                [true, value, true, true, true, false], RATINGS_OF_COMBINED_MODELS
            )
        end
        @test sum(value -> exp(logprior(model, Dict(choice => value))), (true, false)) ≈ 1
        @test logprior(model, Dict(choice => true)) ≈
            log(likelihood_of_choice_and_rating(weights, true, -0.4)) -
              log(likelihood_of_choice_and_rating(weights, nothing, -0.4))

        #Both outputs of a timestep missing: the choice is imputed first, with the weights of the mixture, and the rating given the choice, so that together they are from one model
        choice = @varname(timesteps[4].choice.imputed)
        rating = @varname(timesteps[4].rating.imputed)
        model = turing_session_of_raters(
            mixture,
            parameters;
            choices=[true, false, true, ImputedMissingValue(), true, false],
            ratings=[0.2, -0.4, 1.1, ImputedMissingValue(), 0.9, -0.1],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([choice, rating])
        values = Dict(choice => false, rating => 0.3)
        @test logjoint(model, values) ≈ by_hand(
            [true, false, true, false, true, false], [0.2, -0.4, 1.1, 0.3, 0.9, -0.1]
        )
        @test logprior(model, values) ≈
            log(likelihood_of_choice_and_rating(weights, false, 0.3))

        #A missing choice beside a rating that isn't recorded and isn't imputed has the mixture of the choices alone
        choice = @varname(timesteps[1].choice.imputed)
        model = turing_session_of_raters(
            mixture,
            parameters;
            choices=[ImputedMissingValue(), false, true, true, true, false],
            ratings=[UnimputedMissingValue(), -0.4, 1.1, 0.7, 0.9, -0.1],
        )
        @test collect(keys(rand(Xoshiro(1), model))) == [choice]
        @test logprior(model, Dict(choice => true)) ≈
            log(likelihood_of_choice_and_rating(weights, true, nothing))
        @test logjoint(model, Dict(choice => true)) ≈
            by_hand(CHOICES_OF_COMBINED_MODELS, [nothing, -0.4, 1.1, 0.7, 0.9, -0.1])

        #Values to simulate are latent variables in the same way, under their own names
        choice = @varname(timesteps[1].choice.simulated)
        rating = @varname(timesteps[1].rating.simulated)
        model = turing_session_of_raters(
            mixture,
            parameters;
            choices=[SimulatedMissingValue(), false, true, true, true, false],
            ratings=[SimulatedMissingValue(), -0.4, 1.1, 0.7, 0.9, -0.1],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([choice, rating])
        @test logjoint(model, Dict(choice => true, rating => 0.2)) ≈
            by_hand(CHOICES_OF_COMBINED_MODELS, RATINGS_OF_COMBINED_MODELS)
    end

    @testset "The missing outputs of a timestep of a ModelSelection per timestep are imputed with log densities which add up to that of all its outputs together minus that of those in the data, also with more outputs than have a method with a statement for each" begin
        weights = (0.3, 0.7)
        for n_outputs in (3, extension.MOST_VALUES_WRITTEN_OUT + 1)
            names = ntuple(index -> Symbol(:output_, index), n_outputs)

            #Each output has a normal distribution from each of two models, around its number and around minus it
            distributions_of_models = NamedTuple{names}(
                ntuple(index -> (Normal(index, 1.0), Normal(-index, 2.0)), n_outputs)
            )
            outputs = map(
                distributions -> extension.JointlyMixedOutput(log.(weights), distributions),
                distributions_of_models,
            )

            #The second and the last output are missing in the data
            is_missing_output(index) = index in (2, n_outputs)
            data = NamedTuple{names}(
                ntuple(
                    index -> is_missing_output(index) ? ImputedMissingValue() : index / 2,
                    n_outputs,
                ),
            )
            model = extension.turing_impute_missing_values(
                statuses_of_values(data), data, outputs, EveryOutputGiven()
            )
            variables = collect(keys(rand(Xoshiro(1), model)))
            variable_named(name) =
                only(filter(variable -> string(variable) == name, variables))
            @test Set(string.(variables)) ==
                Set(["output_2.imputed", "output_$n_outputs.imputed"])
            given = Dict{Turing.DynamicPPL.VarName,Any}(
                variable_named("output_2.imputed") => -0.4,
                variable_named("output_$n_outputs.imputed") => 1.3,
            )

            #The outputs of the timestep with the imputed values, and those in the data
            values_of_outputs = [index / 2 for index in 1:n_outputs]
            values_of_outputs[2] = -0.4
            values_of_outputs[n_outputs] = 1.3
            completed = NamedTuple{names}(Tuple(values_of_outputs))
            names_in_data = Tuple(
                name for (index, name) in enumerate(names) if !is_missing_output(index)
            )
            joint = JointMixtureOfOutputs(log.(weights), distributions_of_models)
            of_those_in_data = marginal_distribution(joint, Val(names_in_data))
            @test logjoint(model, given) ≈
                logpdf(joint, completed) -
                  logpdf(of_those_in_data, NamedTuple{names_in_data}(completed))
            @test returned(model, given) == completed
        end
    end

    @testset "The log-likelihood of each output of a ModelSelection per timestep whose models give more than one is that of its value given the outputs before it on its timestep, which add up to that of the session" begin
        #Three sessions with a choice and a rating, where a rating of the first and a choice of the third aren't recorded
        table = (;
            id=["S1", "S1", "S1", "S2", "S2", "S3", "S3", "S3", "S3"],
            reward=[1.0, 0.0, 1.0, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0],
            choice=[true, false, true, false, true, true, missing, false, true],
            rating=[0.2, missing, 1.1, 0.7, 0.9, -0.1, 0.4, 1.3, -0.6],
        )
        sessions_info = MultipleSessionsInfo(
            per_timestep(raters),
            table;
            observation_columns=:reward,
            action_columns=(:choice, :rating),
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        )
        model = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters((; selection_probabilities=Dirichlet([2.0, 2.0]))),
        )
        chain = sample(Xoshiro(1), model, Prior(), 3; progress=false)
        pointwise = pointwise_loglikelihoods(model, chain; factorize=true)
        whole = pointwise_loglikelihoods(model, chain)
        recorded(value) = value === missing ? nothing : value
        for (session, id) in enumerate(unique(table.id)), iteration in 1:3
            name = @varname(sessions[session].session_info.actions_to_condition_on)
            weights = returned(model, chain)[iteration, 1].parameters_model_output.cognitive_parameters.selection_probabilities[session]
            rows = findall(==(id), table.id)
            each_value = pointwise[name][iteration, 1]

            #A value for each recorded choice, under the mixture of the choices, and for each recorded rating, given the choice of its timestep when that is recorded
            @test each_value.choice ≈ [
                log(likelihood_of_choice_and_rating(weights, table.choice[row], nothing))
                for row in rows if table.choice[row] !== missing
            ]
            @test each_value.rating ≈ [
                log(
                    likelihood_of_choice_and_rating(
                        weights, recorded(table.choice[row]), table.rating[row]
                    ),
                ) - log(
                    likelihood_of_choice_and_rating(
                        weights, recorded(table.choice[row]), nothing
                    ),
                ) for row in rows if table.rating[row] !== missing
            ]

            #Together they are the log-likelihood of the session
            @test sum(each_value.choice) + sum(each_value.rating) ≈
                whole[name][iteration, 1]
        end
    end

    @testset "The observations of an environment which is a ModelSelection of environments with more than one output are scored and imputed together too, beside the actions of such a cognitive model, per timestep and per session" begin
        #The model with three of each attribute and its environment, each as a selection of two, in a session of the shared cases, whose log density by hand has the outputs of each timestep of each selection together
        environment_parameters = (;
            selection_probabilities=[0.3, 0.7],
            generous__reward_probability=0.9,
            generous__noise=0.2,
            generous__bonus_size=0.8,
            stingy__reward_probability=0.4,
            stingy__noise=0.3,
            stingy__bonus_size=0.2,
        )
        environments(distributions, markers...) = ModelSelection(
            (;
                generous=ManyAttributesEnvironment(distributions),
                stingy=ManyAttributesEnvironment(distributions),
            ),
            markers...,
        )
        pairs_of_forms = (
            (;
                name="ModelSelection per timestep with several outputs, with such an environment",
                model=SELECTION_PER_TIMESTEP_WITH_SEVERAL_OUTPUTS_PAIR.model,
                environment=distributions ->
                    environments(distributions, SelectedPerTimestep()),
                cognitive_parameters=SELECTION_PER_TIMESTEP_WITH_SEVERAL_OUTPUTS_PAIR.cognitive_parameters,
                environment_parameters,
            ),
            (;
                name="ModelSelection with several outputs, with such an environment",
                model=SELECTION_WITH_SEVERAL_OUTPUTS_PAIR.model,
                environment=distributions -> environments(distributions),
                cognitive_parameters=SELECTION_WITH_SEVERAL_OUTPUTS_PAIR.cognitive_parameters,
                environment_parameters,
            ),
        )

        #Without missing values, with a missing action or a missing observation, with several of both, also on one timestep, and with a missing choice and a missing reward, which aren't numbers
        for pair in pairs_of_forms,
            who_starts in (EnvironmentStarts(), AgentStarts()),
            (missing_actions, missing_observations) in (
                ((;), (;)),
                ((; confidence=(3,)), (;)),
                ((;), (; cue=(4,))),
                ((; confidence=(3,), report=(3, 5)), (; cue=(4,), bonus=(4, 6))),
                ((; choice=(2,)), (; reward=(5,), cue=(5,))),
            )

            case = CommonTestFunctionality.session_case(
                pair.name,
                distributions;
                pair,
                who_starts,
                missing_actions,
                missing_observations,
                include_environment=true,
            )
            model = session_model(
                TuringBackend(),
                case.session_info,
                case.cognitive_parameters,
                case.environment_parameters,
            )

            #A latent variable for each missing value, and the log density by hand with their values
            sampled = rand(Xoshiro(2), model)
            @test length(keys(sampled)) ==
                sum(length, missing_actions; init=0) +
                  sum(length, missing_observations; init=0)
            @test logjoint(model, sampled) ≈ session_log_density_by_hand(
                case,
                case.cognitive_parameters,
                case.environment_parameters,
                variables_of(sampled),
            )
        end

        #An environment which is a selection is included by default, so that its observations inform which of its models it is
        session_info = SessionInfo(
            Baseline(distributions),
            (; reward=REWARDS_OF_COMBINED_MODELS),
            (; choice=CHOICES_OF_COMBINED_MODELS);
            who_starts=EnvironmentStarts(),
            environment=ModelSelection((;
                steady=BaselineEnvironment(distributions),
                other=BaselineEnvironment(distributions),
            )),
        )
        @test session_info.includes_environment
    end

    @testset "A ModelSelection which a fit samples, of models which give more than one output, scores each output under the distribution of the selected model" begin
        model = turing_session_of_raters(
            sampled_selection(raters), (; selection_probabilities=[0.4, 0.6])
        )
        for (selected, value) in ((1, -0.5), (2, 1.0))
            @test loglikelihood(model, Dict(selected_variable => selected)) ≈
                sum(logpdf.(BernoulliLogit(value), CHOICES_OF_COMBINED_MODELS)) +
                  sum(logpdf.(Normal(value, 1.0), RATINGS_OF_COMBINED_MODELS))
        end

        #A sampled selection of two selections per timestep of such models scores the outputs of each timestep together, under the selected one
        other_values = (0.2, 2.0)
        selections = sampled_selection((;
            one=per_timestep(raters),
            other=per_timestep((;
                low=ChoiceAndRatingFromValue(0.2), high=ChoiceAndRatingFromValue(2.0)
            )),
        ))
        model = turing_session_of_raters(
            selections,
            (;
                selection_probabilities=[0.5, 0.5],
                one__selection_probabilities=[0.3, 0.7],
                other__selection_probabilities=[0.6, 0.4],
            ),
        )
        for (selected, weights, values) in
            ((1, (0.3, 0.7), VALUES_OF_RATERS), (2, (0.6, 0.4), other_values))
            @test loglikelihood(model, Dict(selected_variable => selected)) ≈ sum(
                log.(
                    likelihood_of_choice_and_rating.(
                        Ref(weights),
                        CHOICES_OF_COMBINED_MODELS,
                        RATINGS_OF_COMBINED_MODELS;
                        values,
                    ),
                ),
            )
        end

        #A selection per session which a fit sums out, of such models, has the logarithm of the sum over the models of each one's probability times its likelihood of all the outputs of the session
        summed_out = turing_session_of_raters(
            ModelSelection(raters), (; selection_probabilities=[0.4, 0.6])
        )
        of_each = map(VALUES_OF_RATERS) do value
            return sum(logpdf.(BernoulliLogit(value), CHOICES_OF_COMBINED_MODELS)) +
                   sum(logpdf.(Normal(value, 1.0), RATINGS_OF_COMBINED_MODELS))
        end
        @test logjoint(summed_out, (;)) ≈ log(0.4 * exp(of_each[1]) + 0.6 * exp(of_each[2]))
    end

    @testset "The outputs of a ModelSelection which a fit sums out are mixed whatever kind they are: numbers, a choice without randomness, and no output" begin
        #Ratings from normal distributions
        ratings = [0.2, 0.4, 0.6, 0.7, 0.5, 0.8]
        raters = per_timestep((;
            slow=ContinuousOutput(distributions), fast=ContinuousOutput(distributions)
        ))
        rating_model = session_model(
            TuringBackend(),
            SessionInfo(
                raters,
                (; reward=REWARDS_OF_COMBINED_MODELS),
                (; rating=ratings);
                who_starts=EnvironmentStarts(),
            ),
            (;
                selection_probabilities=[0.25, 0.75],
                slow__learning_rate=0.1,
                slow__noise=0.3,
                fast__learning_rate=0.8,
                fast__noise=0.2,
            ),
        )
        expected_rewards(learning_rate) = accumulate(
            (expected, reward) -> expected + learning_rate * (reward - expected),
            REWARDS_OF_COMBINED_MODELS;
            init=0.5,
        )
        @test logjoint(rating_model, (;)) ≈ sum(
            log.(
                0.25 .* pdf.(Normal.(expected_rewards(0.1), 0.3), ratings) .+
                0.75 .* pdf.(Normal.(expected_rewards(0.8), 0.2), ratings),
            ),
        )

        #A choice that a model gives without randomness is mixed as a point mass
        with_point_mass = per_timestep((;
            learner=Baseline(distributions), always=AlwaysChoosesTrue()
        ))
        all_true = fill(true, 6)
        @test logjoint(
            turing_session_of_combined_model(
                with_point_mass,
                (;
                    selection_probabilities=[0.6, 0.4],
                    learner__learning_rate=0.3,
                    learner__inverse_temperature=2.0,
                );
                choices=all_true,
            ),
            (;),
        ) ≈ sum(log.(0.6 .* likelihoods_of_learner(0.3, 2.0; choices=all_true) .+ 0.4))
        @test logjoint(
            turing_session_of_combined_model(
                with_point_mass,
                (;
                    selection_probabilities=[0.6, 0.4],
                    learner__learning_rate=0.3,
                    learner__inverse_temperature=2.0,
                ),
            ),
            (;),
        ) ≈ sum(log.(0.6 .* learner .+ 0.4 .* CHOICES_OF_COMBINED_MODELS))

        #What the models gave for an output, made into what the mixture gives for it
        @test extension.mixture_output(log.((0.5, 0.5)), (NoValue(), NoValue())) ===
            NoValue()
        @test extension.mixture_output(
            log.((0.5, 0.5)), (Deterministic(1.0), Normal(0, 1))
        ).distributions_of_models === (Dirac(1.0), Normal(0, 1))
        #Also a vector and a NamedTuple without randomness, with distributions of the same form
        identity_matrix = [1.0 0.0; 0.0 1.0]
        mixed_vectors = extension.mixture_output(
            log.((0.4, 0.6)),
            (Deterministic([1.0, 2.0]), MvNormal([0.0, 0.0], identity_matrix)),
        )
        @test logpdf(mixed_vectors, [1.0, 2.0]) ≈
            log(0.4 + 0.6 * pdf(MvNormal([0.0, 0.0], identity_matrix), [1.0, 2.0]))
        @test logpdf(mixed_vectors, [1.0, 1.0]) ≈
            log(0.6 * pdf(MvNormal([0.0, 0.0], identity_matrix), [1.0, 1.0]))
        choice_and_rating = product_distribution((;
            choice=Bernoulli(0.8), rating=Normal(0, 1)
        ))
        mixed_responses = extension.mixture_output(
            log.((0.4, 0.6)),
            (Deterministic((; choice=true, rating=0.5)), choice_and_rating),
        )
        @test logpdf(mixed_responses, (; choice=true, rating=0.5)) ≈
            log(0.4 + 0.6 * 0.8 * pdf(Normal(0, 1), 0.5))
        @test logpdf(mixed_responses, (; choice=true, rating=0.2)) ≈
            log(0.6 * 0.8 * pdf(Normal(0, 1), 0.2))
        @test extension.can_be_mixed((Deterministic([1.0, 2.0]), Normal(0, 1)))
        @test !extension.can_be_mixed((Deterministic(:left), Normal(0, 1)))
        @test_throws "On a timestep, some models of a ModelSelection gave an output and others gave none for it, NoValue(), but a fit which sums the selected model out mixes the output from what every model gives for it, or leaves it out when none of them gives it." extension.mixture_output(
            log.((0.5, 0.5)), (NoValue(), Normal(0, 1))
        )
        @test_throws "A model of a ModelSelection gave Deterministic{Symbol}(:left), of type Deterministic{Symbol}, for an output, but a fit which sums the selected model out mixes distributions of Distributions.jl, and a Deterministic with a number, a Bool, an array of them, or a NamedTuple of those as a point mass." extension.mixture_output(
            log.((0.5, 0.5)), (Deterministic(:left), Normal(0, 1))
        )
        @test_throws "The models of a ModelSelection gave distributions of different forms for one output on a timestep, Univariate and Multivariate, such as a number from one model and a vector from another, which can't be one output." extension.mixture_output(
            log.((0.5, 0.5)), (Normal(0, 1), MvNormal([0.0, 0.0], [1.0 0.0; 0.0 1.0]))
        )
    end

    @testset "MixtureOfOutputs scores a value under the weighted sum of the densities of its models' distributions, and samples from one of them" begin
        mixture = extension.MixtureOfOutputs(
            log.((0.7, 0.3)), (BernoulliLogit(0.2), Bernoulli(0.9))
        )
        @test mixture isa Distribution{Univariate,Discrete}
        @test @inferred(logpdf(mixture, true)) ≈
            log(0.7 * pdf(BernoulliLogit(0.2), true) + 0.3 * 0.9)
        @test logpdf(mixture, false) ≈
            log(0.7 * pdf(BernoulliLogit(0.2), false) + 0.3 * 0.1)

        #A sample is from the distribution that a uniform number chooses with the weights, as by hand with the same generator
        rng = Xoshiro(7)
        sampled = [rand(rng, mixture) for _ in 1:200]
        by_hand = Xoshiro(7)
        expected = map(1:200) do _
            chosen_distribution = rand(by_hand) < 0.7 ? BernoulliLogit(0.2) : Bernoulli(0.9)
            return rand(by_hand, chosen_distribution)
        end
        @test sampled == expected

        #The kind of values is that of the models' distributions, and continuous when a point mass is mixed with a continuous one
        continuous = extension.MixtureOfOutputs(
            log.((0.5, 0.5)), (Normal(0, 1), LogNormal(0, 1))
        )
        @test continuous isa Distribution{Univariate,Continuous}
        @test extension.MixtureOfOutputs(log.((0.5, 0.5)), (Dirac(1.0), Normal(0, 1))) isa
            Distribution{Univariate,Continuous}
        @test logpdf(continuous, -1.0) ≈ log(0.5 * pdf(Normal(0, 1), -1.0))
        @test (minimum(continuous), maximum(continuous)) == (-Inf, Inf)
        @test (minimum(mixture), maximum(mixture)) == (false, true)
        @test insupport(continuous, -1.0) && insupport(mixture, true)
        @test !insupport(
            extension.MixtureOfOutputs(log.((0.5, 0.5)), (LogNormal(0, 1), Exponential(1))),
            -1.0,
        )

        #Vectors under a mixture of distributions of vectors, and values that aren't numbers, such as a choice and a time together
        identity_matrix = [1.0 0.0; 0.0 1.0]
        vectors = extension.MixtureOfOutputs(
            log.((0.4, 0.6)),
            (MvNormal([0.0, 0.0], identity_matrix), MvNormal([1.0, 1.0], identity_matrix)),
        )
        @test vectors isa Distribution{Multivariate,Continuous}
        @test length(vectors) == 2 && size(vectors) == (2,)
        @test logpdf(vectors, [0.5, 0.2]) ≈ log(
            0.4 * pdf(MvNormal([0.0, 0.0], identity_matrix), [0.5, 0.2]) +
            0.6 * pdf(MvNormal([1.0, 1.0], identity_matrix), [0.5, 0.2]),
        )
        @test length(rand(Xoshiro(1), vectors)) == 2
        responses = extension.MixtureOfOutputs(
            log.((0.4, 0.6)),
            (
                choice_and_time(distributions, 0.3, 2.0),
                choice_and_time(distributions, 0.8, 1.0),
            ),
        )
        response = (; choice=1, time=0.4)
        @test logpdf(responses, response) ≈ log(
            0.4 * exp(logpdf(choice_and_time(distributions, 0.3, 2.0), response)) +
            0.6 * exp(logpdf(choice_and_time(distributions, 0.8, 1.0), response)),
        )
        @test keys(rand(Xoshiro(1), responses)) === (:choice, :time)
    end

    @testset "SelectedOutput scores and samples the distribution of the selected model, and keeps its type whichever is selected" begin
        distributions_of_models = (BernoulliLogit(0.2), Bernoulli(0.9))
        first_selected = extension.selected_output(1, distributions_of_models)
        second_selected = extension.selected_output(2, distributions_of_models)
        @test typeof(first_selected) === typeof(second_selected)
        @test first_selected isa Distribution{Univariate,Discrete}
        @test @inferred(logpdf(first_selected, true)) ≈ logpdf(BernoulliLogit(0.2), true)
        @test logpdf(second_selected, false) ≈ log(0.1)
        @test [rand(Xoshiro(seed), second_selected) for seed in 1:20] == [rand(Xoshiro(seed), Bernoulli(0.9)) for seed in 1:20]
        of_two_kinds = extension.selected_output(2, (Normal(0, 1), LogNormal(0, 1)))
        @test (minimum(of_two_kinds), maximum(of_two_kinds)) == (0.0, Inf)
        @test insupport(of_two_kinds, 1.0) && !insupport(of_two_kinds, -1.0)

        #When a model gives something else than a distribution, the selected model's is given as it is
        @test extension.selected_output(1, (Deterministic(true), Bernoulli(0.9))) ===
            Deterministic(true)
        @test extension.selected_output(2, (Bernoulli(0.9), NoValue())) === NoValue()
        @test extension.selected_output(1, (Bernoulli(0.9), NoValue())) === Bernoulli(0.9)
    end

    @testset "A ModelSelection which a fit sums out gives the mixture of its one output on a timestep, and with more outputs what the models gave for each, which isn't scored or sampled on its own" begin
        weights = (0.3, 0.7)
        one_output = @inferred extension.mix_each_output(
            log.(weights),
            ((; choice=BernoulliLogit(-0.5)), (; choice=BernoulliLogit(1.0))),
            EveryOutputGiven(),
        )
        @test one_output.choice === extension.MixtureOfOutputs(
            log.(weights), (BernoulliLogit(-0.5), BernoulliLogit(1.0))
        )

        #The outputs of models which give a choice and a rating, of different types, with the weights in each
        two_outputs = @inferred extension.mix_each_output(
            log.(weights),
            (
                (; choice=BernoulliLogit(-0.5), rating=Normal(-0.5, 1.0)),
                (; choice=BernoulliLogit(1.0), rating=Normal(1.0, 1.0)),
            ),
            EveryOutputGiven(),
        )
        @test keys(two_outputs) === (:choice, :rating)
        @test two_outputs.choice === extension.JointlyMixedOutput(
            log.(weights), (BernoulliLogit(-0.5), BernoulliLogit(1.0))
        )
        @test two_outputs.rating === extension.JointlyMixedOutput(
            log.(weights), (Normal(-0.5, 1.0), Normal(1.0, 1.0))
        )
        @test two_outputs isa extension.JointlyMixedOutputs
        @test !(two_outputs.choice isa Distribution)
        @test_throws "An output of a ModelSelection which a fit sums out, and whose models give more than one output, can't be scored on its own: every output of a timestep is from the same model, so the outputs of a timestep are scored together, as a fitted session does." logpdf(
            two_outputs.choice, true
        )
        @test_throws "An output of a ModelSelection which a fit sums out, and whose models give more than one output, can't be sampled on its own: every output of a timestep is from the same model, so the outputs of a timestep are sampled together, as a fitted session does." rand(
            Xoshiro(1), two_outputs.choice
        )

        #An output that no model gives, a number without randomness, and what can't be mixed, as for the one output of a mixture
        @test extension.jointly_mixed_output(log.(weights), (NoValue(), NoValue())) ===
            NoValue()
        @test extension.jointly_mixed_output(
            log.(weights), (Deterministic(1.0), Normal(0, 1))
        ).distributions_of_models === (Dirac(1.0), Normal(0, 1))
        @test_throws "On a timestep, some models of a ModelSelection gave an output and others gave none for it, NoValue(), but a fit which sums the selected model out mixes the output from what every model gives for it, or leaves it out when none of them gives it." extension.jointly_mixed_output(
            log.(weights), (NoValue(), Normal(0, 1))
        )
        @test_throws "A model of a ModelSelection gave Deterministic{Symbol}(:left), of type Deterministic{Symbol}, for an output, but a fit which sums the selected model out mixes distributions of Distributions.jl, and a Deterministic with a number, a Bool, an array of them, or a NamedTuple of those as a point mass." extension.jointly_mixed_output(
            log.(weights), (Deterministic(:left), Normal(0, 1))
        )
        @test_throws "The models of a ModelSelection gave distributions of different forms for one output on a timestep, Univariate and Multivariate, such as a number from one model and a vector from another, which can't be one output." extension.jointly_mixed_output(
            log.(weights), (Normal(0, 1), MvNormal([0.0, 0.0], [1.0 0.0; 0.0 1.0]))
        )

        #An output that is left out is mixed like any other when it can be, and is NoValue otherwise, also when the others are given
        given = ((; choice=Normal(0.0, 1.0)), (; choice=Normal(1.0, 1.0)))
        @test (@inferred extension.mix_each_output(log.(weights), given, true)) ===
            extension.mix_each_output(log.(weights), given, EveryOutputGiven())
        @test (@inferred extension.mix_each_output(
            log.(weights), ((; choice=nothing), (; choice=Normal(1.0, 1.0))), true
        )) === (; choice=NoValue())
        mixed = @inferred extension.mix_each_output(
            log.(weights),
            (
                (; choice=BernoulliLogit(-0.5), rating=:none),
                (; choice=BernoulliLogit(1.0), rating=Normal(1.0, 1.0)),
            ),
            (; rating=true),
        )
        @test mixed === (; two_outputs.choice, rating=NoValue())
        @test_throws "A model of a ModelSelection gave nothing, of type Nothing, for an output" extension.mix_each_output(
            log.(weights), ((; choice=nothing), (; choice=Normal(1.0, 1.0))), false
        )

        #A model which is itself a selection of models with more than one output, which a fit sums out, isn't mixed with others
        @test_throws "A model of a ModelSelection which a fit sums out is itself such a ModelSelection whose models give more than one output, whose outputs are scored together, and a mixture of such mixtures isn't fitted. Give the models of all of them in one ModelSelection." extension.jointly_mixed_output(
            log.(weights), (two_outputs.choice, two_outputs.choice)
        )
    end

    @testset "JointMixtureOfOutputs scores and samples several outputs of a timestep together, and gives the distribution of some of them, and of one given others, by their names" begin
        weights = (0.3, 0.7)
        distributions_of_models = (;
            choice=(BernoulliLogit(-0.5), BernoulliLogit(1.0)),
            rating=(Normal(-0.5, 1.0), Normal(1.0, 1.0)),
            time=(Exponential(1.0), Exponential(2.0)),
        )
        joint = JointMixtureOfOutputs(log.(weights), distributions_of_models)
        @test joint isa Distribution{
            Turing.Distributions.NamedTupleVariate{(:choice, :rating, :time)}
        }

        #The density of the values of some outputs by hand: the sum over the models of the weight of the model times the densities of the values under its distributions
        density(values) = sum(1:2) do model
            return weights[model] * prod(
                pdf(distributions_of_models[name][model], values[name]) for
                name in keys(values)
            )
        end
        values = (; choice=true, rating=0.4, time=1.2)
        @test @inferred(logpdf(joint, values)) ≈ log(density(values))

        #A sample has every output from the distributions of the model that a uniform number chooses with the weights, as by hand with the same generator
        rng = Xoshiro(7)
        sampled = [rand(rng, joint) for _ in 1:200]
        by_hand = Xoshiro(7)
        expected = map(1:200) do _
            model = rand(by_hand) < 0.3 ? 1 : 2
            return map(
                distributions -> rand(by_hand, distributions[model]),
                distributions_of_models,
            )
        end
        @test sampled == expected

        #Some of the outputs together, with the others marginalized
        marginal = @inferred marginal_distribution(joint, Val((:time, :choice)))
        @test marginal isa JointMixtureOfOutputs
        @test logpdf(marginal, (; time=1.2, choice=true)) ≈
            log(density((; time=1.2, choice=true)))
        @test keys(rand(Xoshiro(1), marginal)) === (:time, :choice)

        #One output given the values of others: the mixture of the distributions that the models gave for it, with the probability of each model given the values as its weight
        conditional = @inferred conditional_distribution(
            joint, Val(:rating), (; choice=true)
        )
        @test conditional isa extension.MixtureOfOutputs
        @test conditional.distributions_of_models === distributions_of_models.rating
        of_models = [
            0.3 * pdf(BernoulliLogit(-0.5), true), 0.7 * pdf(BernoulliLogit(1.0), true)
        ]
        @test collect(exp.(conditional.log_weights)) ≈ of_models ./ sum(of_models)
        @test logpdf(conditional, 0.4) ≈
            log(density((; choice=true, rating=0.4))) - log(density((; choice=true)))

        #The density of all the values is that of the first, times that of each of the others given those before it
        @test logpdf(marginal_distribution(joint, Val((:choice,))), (; choice=true)) +
              logpdf(conditional, 0.4) +
              logpdf(
                  conditional_distribution(joint, Val(:time), (; choice=true, rating=0.4)),
                  1.2,
              ) ≈ logpdf(joint, values)

        #Given no values, an output has the weights of the mixture
        @test conditional_distribution(joint, Val(:time), (;)) ===
            extension.MixtureOfOutputs(log.(weights), distributions_of_models.time)

        #A value that only one model gives leaves all the weight on that model, and one that no model gives leaves the weights as they are, where its log density is -Inf
        points = JointMixtureOfOutputs(
            log.(weights),
            (; side=(Dirac(1.0), Dirac(2.0)), rating=(Normal(-0.5, 1.0), Normal(1.0, 1.0))),
        )
        @test conditional_distribution(points, Val(:rating), (; side=2.0)).log_weights ==
            (-Inf, 0.0)
        @test conditional_distribution(points, Val(:rating), (; side=3.0)).log_weights ===
            log.(weights)
        @test logpdf(points, (; side=3.0, rating=0.4)) == -Inf

        #Names that aren't outputs, a name that isn't in a tuple, and an output given itself are errors
        @test_throws "The outputs (:choice, :speed) of a JointMixtureOfOutputs were asked for, but its outputs are (:choice, :rating, :time). Name them in a Val: several in a tuple, as in Val((:choice, :rating)), for marginal_distribution, and one for conditional_distribution, as in Val(:rating), with the known ones in a NamedTuple." marginal_distribution(
            joint, Val((:choice, :speed))
        )
        @test_throws "The outputs :choice of a JointMixtureOfOutputs were asked for, but its outputs are (:choice, :rating, :time)." marginal_distribution(
            joint, Val(:choice)
        )
        @test_throws "The outputs (:speed, :choice) of a JointMixtureOfOutputs were asked for, but its outputs are (:choice, :rating, :time)." conditional_distribution(
            joint, Val(:speed), (; choice=true)
        )
        @test_throws "The distribution of the output choice of a JointMixtureOfOutputs was asked for given the outputs (:choice,), which it is among: an output is given others than itself." conditional_distribution(
            joint, Val(:choice), (; choice=true)
        )
    end

    @testset "A session keeps the outputs of each timestep of a ModelSelection per timestep whose models give more than one output together, and scores them in a ProductOfJointlyMixedOutputs" begin
        weights = (0.3, 0.7)
        outputs_with_values(low, high) = extension.mix_each_output(
            log.(weights),
            (
                (; choice=BernoulliLogit(low), rating=Normal(low, 1.0)),
                (; choice=BernoulliLogit(high), rating=Normal(high, 1.0)),
            ),
            EveryOutputGiven(),
        )
        initialize = CognitiveModeling.initialize_output_distributions_for_conditioning
        store = CognitiveModeling.store_output_distributions_for_conditioning
        to_score = CognitiveModeling.output_distributions_to_score
        kept_type(output) = extension.JointlyMixedOutputForConditioning{typeof(output)}

        #A vector for each output, of what the mixture gave for it as it is kept, with a place for each timestep and nothing kept yet
        first_timestep = outputs_with_values(-0.5, 1.0)
        stored = initialize(first_timestep, 4)
        @test stored.vectors.choice isa Vector{kept_type(first_timestep.choice)}
        @test stored.vectors.rating isa Vector{kept_type(first_timestep.rating)}
        @test map(length, stored.vectors) === (; choice=4, rating=4)
        @test stored.n_stored === (; choice=0, rating=0)

        #A timestep where both outputs have a value to condition on, one where only the rating has, one where neither has, which isn't kept, and one where only the choice has
        timesteps = (
            (outputs_with_values(-0.5, 1.0), (; choice=true, rating=true)),
            (outputs_with_values(-0.4, 0.9), (; choice=false, rating=true)),
            (outputs_with_values(-0.3, 0.8), (; choice=false, rating=false)),
            (outputs_with_values(-0.2, 0.7), (; choice=true, rating=false)),
        )
        for (outputs, to_condition_on) in timesteps
            stored = @inferred store(stored, outputs, to_condition_on)
        end
        kept = @inferred to_score(stored)
        @test length(kept.choice) == length(kept.rating) == 3
        @test [output.to_condition_on for output in kept.choice] == [true, false, true]
        @test [output.to_condition_on for output in kept.rating] == [true, true, false]
        @test kept.rating[2].output === timesteps[2][1].rating

        #The log density of the values that are there, each timestep by hand, with the values of each output in the order of its timesteps
        values = (; choice=[true, false], rating=[0.2, -0.4])
        product = @inferred extension.product_of_outputs(kept, values)
        @test product isa extension.ProductOfJointlyMixedOutputs
        of_timesteps = [
            likelihood_of_choice_and_rating(weights, true, 0.2; values=(-0.5, 1.0)),
            likelihood_of_choice_and_rating(weights, nothing, -0.4; values=(-0.4, 0.9)),
            likelihood_of_choice_and_rating(weights, false, nothing; values=(-0.2, 0.7)),
        ]
        @test @inferred(logpdf(product, values)) ≈ sum(log.(of_timesteps))
        @test loglikelihood(product, values) ≈ sum(log.(of_timesteps))

        #The log density of each value given the outputs before it on its timestep: the rating of the first timestep given its choice, and the others alone
        pointwise = extension.PartitionedDistributions.pointwise_conditional_logpdfs(
            product, values
        )
        of_first_choice = likelihood_of_choice_and_rating(
            weights, true, nothing; values=(-0.5, 1.0)
        )
        @test pointwise.choice ≈ [log(of_first_choice), log(of_timesteps[3])]
        @test pointwise.rating ≈
            [log(of_timesteps[1]) - log(of_first_choice), log(of_timesteps[2])]
        @test sum(pointwise.choice) + sum(pointwise.rating) ≈ logpdf(product, values)

        #A sample: a model for each timestep that was kept, sampled with the weights, and then the values of each output from the distributions of the models of its timesteps, as by hand with the same generator
        by_hand = Xoshiro(7)
        models = [rand(by_hand) < 0.3 ? 1 : 2 for _ in 1:3]
        values_of_models = ((-0.5, 1.0), (-0.4, 0.9), (-0.2, 0.7))
        expected = (;
            choice=[
                rand(by_hand, BernoulliLogit(values_of_models[t][models[t]])) for
                t in (1, 3)
            ],
            rating=[
                rand(by_hand, Normal(values_of_models[t][models[t]], 1.0)) for t in (1, 2)
            ],
        )
        @test rand(Xoshiro(7), product) == expected

        #Without a timestep kept, the values are none, with a log density of zero
        no_values = (; choice=Bool[], rating=Float64[])
        nothing_kept = extension.product_of_outputs(
            to_score(initialize(first_timestep, 4)), no_values
        )
        @test logpdf(nothing_kept, no_values) == 0
        @test rand(Xoshiro(1), nothing_kept) == (; choice=[], rating=[])
        @test extension.PartitionedDistributions.pointwise_conditional_logpdfs(
            nothing_kept, no_values
        ) == (; choice=[], rating=[])

        #An output that no model gave on a timestep is kept as its marker, so that the vectors still have the same timesteps, and adds nothing
        without_rating = (; choice=timesteps[2][1].choice, rating=NoValue())
        stored = initialize(without_rating, 2)
        @test stored.vectors.rating isa Vector{Union{}}
        stored = store(stored, without_rating, (; choice=true, rating=false))
        stored = store(stored, first_timestep, (; choice=true, rating=true))
        kept = to_score(stored)
        @test kept.rating == [
            NoValue(),
            extension.JointlyMixedOutputForConditioning(first_timestep.rating, true),
        ]
        values = (; choice=[false, true], rating=[0.2])
        product = extension.product_of_outputs(kept, values)
        @test product isa extension.ProductOfJointlyMixedOutputs
        @test logpdf(product, values) ≈
            log(
            likelihood_of_choice_and_rating(weights, false, nothing; values=(-0.4, 0.9))
        ) + log(of_timesteps[1])
        pointwise = extension.PartitionedDistributions.pointwise_conditional_logpdfs(
            product, values
        )
        @test sum(pointwise.choice) + sum(pointwise.rating) ≈ logpdf(product, values)
        @test length.(Tuple(rand(Xoshiro(1), product))) == (2, 1)

        #A value that no model gives has a log density of -Inf, and the values after it on the timestep that of the mixture before it
        points = extension.mix_each_output(
            log.(weights),
            (
                (; side=Dirac(1.0), rating=Normal(-0.5, 1.0)),
                (; side=Dirac(2.0), rating=Normal(1.0, 1.0)),
            ),
            EveryOutputGiven(),
        )
        kept = to_score(store(initialize(points, 1), points, (; side=true, rating=true)))
        values = (; side=[3.0], rating=[0.2])
        product = extension.product_of_outputs(kept, values)
        @test logpdf(product, values) == -Inf
        pointwise = extension.PartitionedDistributions.pointwise_conditional_logpdfs(
            product, values
        )
        @test pointwise.side == [-Inf]
        @test pointwise.rating ≈
            [log(likelihood_of_choice_and_rating(weights, nothing, 0.2))]

        #The outputs of any other model have the type of those of a mixture on a timestep where it gives none of them: nothing is kept of it, as before, and vectors that never got a type score no values as zero
        untyped = initialize((; choice=NoValue()), 1)
        @test untyped.vectors.choice isa Vector{Union{}}
        @test store(untyped, (; choice=NoValue()), (; choice=false)) === untyped
        @test logpdf(
            extension.product_of_outputs(to_score(untyped), (; choice=Bool[])),
            (; choice=Bool[]),
        ) == 0
    end

    @testset "A full model samples the selection probabilities of a ModelSelection per timestep with the parameters of its models, with NUTS" begin
        sessions_info = sessions_for_test(
            per_timestep(learner_and_reactive); impute_missing_actions=false
        )
        model = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters((;
                selection_probabilities=Dirichlet([2.0, 2.0]),
                learner__learning_rate=Beta(2, 2),
                learner__inverse_temperature=LogNormal(0, 0.5),
                reactive__inverse_temperature=LogNormal(0, 0.5),
            )),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(parameters_model.selection_probabilities.sessions),
            @varname(parameters_model.learner__learning_rate.sessions),
            @varname(parameters_model.learner__inverse_temperature.sessions),
            @varname(parameters_model.reactive__inverse_temperature.sessions),
        ])
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test size(chain, 1) == 20
        @test all(
            sampled -> all(
                weights -> length(weights) == 2 && sum(weights) ≈ 1,
                sampled.parameters_model_output.cognitive_parameters.selection_probabilities,
            ),
            returned(model, chain),
        )
        parameters = sampled_session_parameters(model, chain)
        @test @varname(S1.selection_probabilities) in
            Turing.FlexiChains.parameters(parameters)

        #The log-likelihood of each choice is that of the mixture
        pointwise = pointwise_loglikelihoods(model, chain; factorize=true)
        whole = pointwise_loglikelihoods(model, chain)
        name = @varname(sessions[1].session_info.actions_to_condition_on)
        @test length(pointwise[name][1, 1].choice) == 3
        @test sum(pointwise[name][1, 1].choice) ≈ whole[name][1, 1]
    end

    #The likelihood of the choices of each session of FULL_TABLE under each model, with the parameters of the models, and the probability of each model given them, when each session samples one model with the probabilities
    table = (; FULL_TABLE..., choice=coalesce.(FULL_TABLE.choice, true))
    function log_likelihoods_of_sessions(parameters; table=table)
        return map(unique(table.id)) do id
            rows = findall(==(id), table.id)
            rewards = table.reward[rows]
            choices = table.choice[rows]
            return (
                sum(
                    log.(
                        likelihoods_of_learner(
                            parameters.learner__learning_rate,
                            parameters.learner__inverse_temperature;
                            rewards,
                            choices,
                        ),
                    ),
                ),
                sum(
                    log.(
                        likelihoods_of_reactive(
                            parameters.reactive__inverse_temperature; rewards, choices
                        ),
                    ),
                ),
            )
        end
    end
    function posterior_of_learner(log_likelihoods, probabilities)
        of_learner = probabilities[1] * exp(log_likelihoods[1])
        of_reactive = probabilities[2] * exp(log_likelihoods[2])
        return of_learner / (of_learner + of_reactive)
    end
    priors_of_models = (;
        learner__learning_rate=Beta(2, 2),
        learner__inverse_temperature=LogNormal(0, 0.5),
        reactive__inverse_temperature=LogNormal(0, 0.5),
    )
    of_models = (
        @varname(parameters_model.learner__learning_rate.sessions),
        @varname(parameters_model.learner__inverse_temperature.sessions),
        @varname(parameters_model.reactive__inverse_temperature.sessions),
    )
    selected_of_sessions = [
        @varname(sessions[session].initial_state.selected_model) for session in 1:3
    ]

    @testset "A full model samples the selected model of each session of a ModelSelection which a fit samples without gradients, and the parameters of its models with them" begin
        sessions_info = sessions_for_test(sampled_selection(learner_and_reactive), table)
        model = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters(priors_of_models);
            fixed_parameters=(; selection_probabilities=[0.4, 0.6]),
        )
        #A model with a variable in each session, which DynamicPPL warns about each time it makes the vector of the sessions, so the warnings are absorbed here and below
        @test Set(keys(@test_logs match_mode = :any rand(Xoshiro(1), model))) ==
            Set([of_models..., selected_of_sessions...])

        #The first session is the learner's, and the other two the reactive model's
        values_of_models = (;
            learner__learning_rate=0.3,
            learner__inverse_temperature=2.0,
            reactive__inverse_temperature=1.5,
        )
        given = Dict(
            of_models[1] => fill(0.3, 3),
            of_models[2] => fill(2.0, 3),
            of_models[3] => fill(1.5, 3),
            (
                selected_of_sessions[session] => selected for
                (session, selected) in enumerate((1, 2, 2))
            )...,
        )
        log_prior =
            log(0.4) +
            2 * log(0.6) +
            3 * (
                logpdf(Beta(2, 2), 0.3) +
                logpdf(LogNormal(0, 0.5), 2.0) +
                logpdf(LogNormal(0, 0.5), 1.5)
            )
        of_sessions = log_likelihoods_of_sessions(values_of_models)
        @test logjoint(model, given) ≈
            log_prior + of_sessions[1][1] + of_sessions[2][2] + of_sessions[3][2]

        #The selected models with MH, each session's on its own, and with PG, which takes every variable of the sessions together, and the parameters of the models with NUTS, which only adapts inside Gibbs when sample is given the number of adaptation steps
        for discrete_components in (
            Tuple(selected => MH() for selected in selected_of_sessions),
            (@varname(sessions) => PG(10),),
        )
            chain = @test_logs match_mode = :any sample(
                Xoshiro(1),
                model,
                Gibbs(of_models => NUTS(), discrete_components...),
                10;
                nadapts=10,
                discard_initial=10,
                progress=false,
            )
            @test size(chain, 1) == 10

            #The probability of each model for each session is the share of the samples in which the session selects it
            probabilities = @test_logs match_mode = :any model_selection_posterior(
                model, chain
            )
            @test keys(probabilities) == (:session_id, :learner, :reactive)
            @test probabilities.session_id == ["S1", "S2", "S3"]
            @test probabilities.learner == [
                count(==(1), vec(chain[selected])) / 10 for selected in selected_of_sessions
            ]
            @test probabilities.learner .+ probabilities.reactive == ones(3)
        end

        #A chain of another kind is an error, which says what to give
        @test_throws "model_selection_posterior(model, chain) takes a FlexiChain, but the chain is of type" model_selection_posterior(
            model, [1.0 2.0]
        )
    end

    @testset "A full model of a ModelSelection which a fit sums out has no discrete variable, and its posterior is the mean over the samples of each session's probability of each model given its choices" begin
        sessions_info = sessions_for_test(ModelSelection(learner_and_reactive), table)
        model = full_model(
            TuringBackend(), sessions_info, IndependentParameters(priors_of_models)
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(of_models)
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test size(chain, 1) == 20

        #The probability of each session's models given its choices, with the equal probabilities by default, by hand for each sample
        posterior = model_selection_posterior(model, chain)
        samples = returned(model, chain)
        by_hand = zeros(3)
        for sampled in samples, session in 1:3
            parameters = map(
                values -> values[session],
                sampled.parameters_model_output.cognitive_parameters,
            )
            by_hand[session] +=
                posterior_of_learner(
                    log_likelihoods_of_sessions(parameters)[session], (0.5, 0.5)
                ) / length(samples)
        end
        @test posterior.learner ≈ by_hand
        @test posterior.learner .+ posterior.reactive ≈ ones(3)

        #A downstream model which reads the posterior of the learner, which the sessions of its fit save, doesn't run when the posterior is read, which is then that of the model without it
        runs = Ref(0)
        with_downstream = full_model(
            TuringBackend(),
            MultipleSessionsInfo(
                sessions_info;
                save_cognitive_trajectories=SaveTrajectories(;
                    states=:log_model_selection_posterior
                ),
            ),
            IndependentParameters(priors_of_models);
            downstream_model=CountsItsRuns(
                runs, saved -> exp(saved.states[end].log_model_selection_posterior.learner)
            ),
        )
        fitted = sample(Xoshiro(1), with_downstream, NUTS(), 20; progress=false)
        runs[] = 0
        @test model_selection_posterior(with_downstream, fitted) ==
            model_selection_posterior(model, fitted)
        @test runs[] == 0

        #How common each model is, as a Dirichlet prior shared by the sessions, which NUTS samples with the rest
        how_common = full_model(
            TuringBackend(),
            sessions_info,
            (
                IdenticalParameters((; selection_probabilities=Dirichlet([1.0, 1.0]))),
                IndependentParameters(priors_of_models),
            ),
        )
        chain = sample(Xoshiro(2), how_common, NUTS(), 10; progress=false)
        @test all(
            sampled -> all(
                probabilities -> sum(probabilities) ≈ 1,
                sampled.parameters_model_output.cognitive_parameters.selection_probabilities,
            ),
            returned(how_common, chain),
        )
        @test length(model_selection_posterior(how_common, chain).learner) == 3

        #The returned values of sessions which save the posterior give the same
        saving = MultipleSessionsInfo(
            sessions_info;
            save_cognitive_trajectories=SaveTrajectories(;
                states=:log_model_selection_posterior
            ),
        )
        saving_model = full_model(
            TuringBackend(), saving, IndependentParameters(priors_of_models)
        )
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test model_selection_posterior(returned(saving_model, chain), saving) ==
            model_selection_posterior(model, chain)
        #and those of sessions which don't are the error that says how to save it
        @test_throws "Save it with save_cognitive_trajectories = SaveTrajectories(; states = :log_model_selection_posterior)" model_selection_posterior(
            returned(model, chain), sessions_info
        )
    end

    @testset "A fit which samples the selected model and one which sums it out give the same posterior of each session" begin
        #With the parameters of the models fixed, so that the sampled fit has only the selected models, and the posterior given them is known exactly
        values_of_models = (;
            learner__learning_rate=0.3,
            learner__inverse_temperature=2.0,
            reactive__inverse_temperature=1.5,
        )
        parameters = merge((; selection_probabilities=[0.4, 0.6]), values_of_models)
        exact = [
            posterior_of_learner(log_likelihoods, (0.4, 0.6)) for
            log_likelihoods in log_likelihoods_of_sessions(values_of_models)
        ]

        summed_out = full_model(
            TuringBackend(),
            sessions_for_test(ModelSelection(learner_and_reactive), table),
            FixedParameters(parameters),
        )
        @test isempty(keys(rand(Xoshiro(1), summed_out)))
        chain = sample(Xoshiro(1), summed_out, Prior(), 5; progress=false)
        @test model_selection_posterior(summed_out, chain).learner ≈ exact

        sampled = full_model(
            TuringBackend(),
            sessions_for_test(sampled_selection(learner_and_reactive), table),
            FixedParameters(parameters),
        )
        chain = @test_logs match_mode = :any sample(
            Xoshiro(1),
            sampled,
            Gibbs((selected => MH() for selected in selected_of_sessions)...),
            4000;
            progress=false,
        )
        sampled_posterior = @test_logs match_mode = :any model_selection_posterior(
            sampled, chain
        )
        @test isapprox(sampled_posterior.learner, exact; atol=0.05)
    end

    @testset "A full model samples the selected model of each timestep of a ModelSelection per timestep which a fit samples" begin
        sessions_info = sessions_for_test(
            ModelSelection(learner_and_reactive, SelectedPerTimestep(), SampledFitting()),
            table,
        )
        model = full_model(
            TuringBackend(),
            sessions_info,
            FixedParameters(
                merge((; selection_probabilities=[0.4, 0.6]), parameters_of_models)
            ),
        )
        variables = collect(keys(@test_logs match_mode = :any rand(Xoshiro(1), model)))
        @test length(variables) == length(table.id)
        @test @varname(sessions[3].timesteps[4].selected_model) in variables
        chain = @test_logs match_mode = :any sample(
            Xoshiro(1), model, Prior(), 20; progress=false
        )
        table_of_timesteps = @test_logs match_mode = :any model_selection_posterior(
            model, chain
        )
        @test keys(table_of_timesteps) == (:session_id, :timestep, :learner, :reactive)
        @test table_of_timesteps.session_id == table.id
        @test table_of_timesteps.timestep == [1, 2, 3, 1, 2, 1, 2, 3, 4]
        @test table_of_timesteps.learner .+ table_of_timesteps.reactive ≈ ones(9)
    end
end
