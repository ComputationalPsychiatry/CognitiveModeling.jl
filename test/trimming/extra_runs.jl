#The runs that an executable holds beside the shared simulation cases, each a function without arguments that returns
#a number. The suite includes this file, and so does every entry file that it writes, so that the executable and the
#suite run the same code
using CognitiveModeling
using CommonTestFunctionality
using Distributions: Bernoulli, BernoulliLogit, logpdf
using Random: Xoshiro

### THE RESCORLA-WAGNER MODEL OF THE DOCSTRINGS OF THE SIMULATION FUNCTIONS, WITH DISTRIBUTIONS OF Distributions.jl ###
#A cognitive model which learns the expected reward
struct RescorlaWagner <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::RescorlaWagner, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    return ModelOutput((; choice=BernoulliLogit(Vₜ - 0.5)), (; expected_reward=Vₜ))
end
function CognitiveModeling.attribute_names(model::RescorlaWagner)
    return ModelAttributes(;
        parameters=:learning_rate, states=:expected_reward, inputs=:reward, outputs=:choice
    )
end

#An environment which takes the choice, and gives a reward with a fixed probability whatever it is
struct BernoulliRewards <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::BernoulliRewards, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    environment::BernoulliRewards, context::ModelContext
)
    return ModelOutput((; reward=Bernoulli(context.parameters.reward_probability)))
end
function CognitiveModeling.attribute_names(environment::BernoulliRewards)
    return ModelAttributes(;
        parameters=:reward_probability, states=(), inputs=:choice, outputs=:reward
    )
end

#The model simulated on one reward at a time with simulate_timestep, which passes its state and its choice on to the
#next timestep. Returns the sum of its expected rewards and its choices
function rescorla_wagner_on_single_rewards()
    rng = Xoshiro(42)
    parameters = (; learning_rate=0.5)
    choice, state = simulate_timestep(RescorlaWagner(), (; reward=1.0); parameters, rng)
    total = state.expected_reward + choice.choice
    for _ in 2:5
        choice, state = simulate_timestep(
            RescorlaWagner(),
            (; reward=1.0);
            parameters,
            rng,
            previous_state=state,
            previous_output=choice,
        )
        total += state.expected_reward + choice.choice
    end
    return total
end

#The model simulated with its environment with simulate_session, saving everything of both. Returns the sum of every
#number that was saved
function rescorla_wagner_in_a_session()
    trajectories = simulate_session(
        RescorlaWagner(),
        BernoulliRewards();
        who_starts=EnvironmentStarts(),
        n_steps=20,
        cognitive_parameters=(; learning_rate=0.3),
        environment_parameters=(; reward_probability=0.8),
        rng=Xoshiro(7),
        save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
        save_environment_trajectories=SaveTrajectories(SaveEverything()),
    )
    return sum_of_reals(trajectories)
end

#The log likelihood of given choices after given rewards, added up with the model's own functions, as the model of an
#inference backend adds it up
function rescorla_wagner_log_likelihood()
    model = RescorlaWagner()
    parameters = (; learning_rate=0.5)
    rewards = [1.0, 0.0, 1.0, 1.0, 0.0, 1.0]
    choices = [true, false, true, true, false, true]

    #The first timestep, which no choice came before
    state = CognitiveModeling.initialize_state(
        model, InitializationContext(parameters, Xoshiro(1))
    )
    context = ModelContext(
        (; reward=rewards[1]), state, (; choice=NoInitialValue()), parameters
    )
    model_output = CognitiveModeling.timestep_model(model, context)
    total = logpdf(model_output.output_distribution.choice, choices[1])

    #The timesteps after it
    for t in 2:length(rewards)
        context = ModelContext(
            (; reward=rewards[t]),
            model_output.new_state,
            (; choice=choices[t - 1]),
            parameters,
        )
        model_output = CognitiveModeling.timestep_model(model, context)
        total += logpdf(model_output.output_distribution.choice, choices[t])
    end
    return total
end

### A SELECTION OF MODELS THAT IS MADE WITHIN THE RUN ###
#A ModelSelection of two of the shared models, made where it is simulated, so that its constructor runs in the
#executable, where the shared cases make their selections before the executable is built. Returns the sum of every
#number that was saved
function selection_made_within_the_run()
    selection = ModelSelection((;
        learner=Baseline(ByHand()), reactive=WithoutStates(ByHand())
    ))
    trajectories = simulate_session(
        selection,
        BaselineEnvironment(ByHand());
        who_starts=EnvironmentStarts(),
        n_steps=10,
        cognitive_parameters=(;
            selection_probabilities=[0.7, 0.3],
            learner__learning_rate=0.3,
            learner__inverse_temperature=2.0,
            reactive__inverse_temperature=1.5,
        ),
        environment_parameters=(; reward_probability=0.8),
        rng=Xoshiro(3),
        save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
    )
    return sum_of_reals(trajectories)
end
