## Models and environments for the sessions ##
#Two continuous actions, so that missing ones can be imputed
struct TwoContinuousActions <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::TwoContinuousActions, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(
    model::TwoContinuousActions, context::ModelContext
)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    return ModelOutput(
        (; choice=Normal(Vₜ, 1.0), bet=Normal(2Vₜ, 0.5)), (; expected_reward=Vₜ)
    )
end
function CognitiveModeling.attribute_names(model::TwoContinuousActions)
    return ModelAttributes(;
        parameters=:learning_rate,
        states=:expected_reward,
        inputs=:reward,
        outputs=(:choice, :bet),
    )
end

#Acts only on every second timestep, and saves the timestep size
struct ActsEverySecondTimestep <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::ActsEverySecondTimestep, context::InitializationContext
)
    return (; n_timesteps=0, timestep_size=0)
end
function CognitiveModeling.timestep_model(
    model::ActsEverySecondTimestep, context::ModelContext
)
    n_timesteps = context.previous_state.n_timesteps + 1
    choice = iseven(n_timesteps) ? Bernoulli(context.parameters.probability) : NoValue()
    return ModelOutput((; choice), (; n_timesteps, timestep_size=context.timestep_size))
end
function CognitiveModeling.attribute_names(model::ActsEverySecondTimestep)
    return ModelAttributes(;
        parameters=:probability,
        states=(:n_timesteps, :timestep_size),
        inputs=(),
        outputs=:choice,
    )
end

#Samples noise within each timestep in Turing
struct NoisySessionModel <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::NoisySessionModel, context::InitializationContext
)
    return (; expected_reward=0.5)
end
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::NoisySessionModel, context::ModelContext
)
    noise ~ Normal(0, context.parameters.noise_scale)
    Vₜ =
        context.previous_state.expected_reward +
        0.5 * (context.input.reward - context.previous_state.expected_reward) +
        noise
    return ModelOutput((; choice=Normal(Vₜ, 1.0)), (; expected_reward=Vₜ))
end
function CognitiveModeling.attribute_names(model::NoisySessionModel)
    return ModelAttributes(;
        parameters=:noise_scale, states=:expected_reward, inputs=:reward, outputs=:choice
    )
end

#Repeats its previous choice with a probability of 0.9, and chooses at random when there is none
struct RepeatsPreviousChoice <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::RepeatsPreviousChoice, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    model::RepeatsPreviousChoice, context::ModelContext
)
    previous = context.previous_output.choice
    return ModelOutput((; choice=Bernoulli(
        if previous isa AbstractNoValue
            0.5
        elseif previous
            0.9
        else
            0.1
        end,
    )))
end
function CognitiveModeling.attribute_names(model::RepeatsPreviousChoice)
    return ModelAttributes(; parameters=(), states=(), inputs=(), outputs=:choice)
end

#Keeps who started as its state, to check what the model is told
struct RecordsWhoStarts <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::RecordsWhoStarts, context::InitializationContext
)
    return (; who_starts=UnknownWhoStarts())
end
function CognitiveModeling.timestep_model(model::RecordsWhoStarts, context::ModelContext)
    return ModelOutput((; choice=Deterministic(true)), (; who_starts=context.who_starts))
end
function CognitiveModeling.attribute_names(model::RecordsWhoStarts)
    return ModelAttributes(;
        parameters=(), states=:who_starts, inputs=:reward, outputs=:choice
    )
end

#Sets parameters_valid to false once its expected reward is above 0.99, which a high learning rate gives after rewards
struct RejectsHighExpectedReward <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::RejectsHighExpectedReward, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(
    model::RejectsHighExpectedReward, context::ModelContext
)
    Vₜ =
        context.previous_state.expected_reward +
        context.parameters.learning_rate *
        (context.input.reward - context.previous_state.expected_reward)
    return ModelOutput(
        (; choice=Normal(Vₜ, 1.0)), (; expected_reward=Vₜ); parameters_valid=Vₜ <= 0.99
    )
end
function CognitiveModeling.attribute_names(model::RejectsHighExpectedReward)
    return ModelAttributes(;
        parameters=:learning_rate, states=:expected_reward, inputs=:reward, outputs=:choice
    )
end

#Adds noise to its expected reward on the timesteps where the expected reward is above 0.6, so that whether it samples
#the noise, and on which timesteps, depends on its learning rate
struct NoisyWhenExpectingHighReward <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::NoisyWhenExpectingHighReward, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(
    model::NoisyWhenExpectingHighReward, context::ModelContext
)
    Vₜ =
        context.previous_state.expected_reward +
        context.parameters.learning_rate *
        (context.input.reward - context.previous_state.expected_reward)
    return ModelOutput((; choice=Normal(Vₜ, 1.0)), (; expected_reward=Vₜ))
end
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::NoisyWhenExpectingHighReward, context::ModelContext
)
    Vₜ =
        context.previous_state.expected_reward +
        context.parameters.learning_rate *
        (context.input.reward - context.previous_state.expected_reward)
    if Vₜ > 0.6
        noise ~ Normal(0, 0.1)
        Vₜ += noise
    end
    return ModelOutput((; choice=Normal(Vₜ, 1.0)), (; expected_reward=Vₜ))
end
function CognitiveModeling.attribute_names(model::NoisyWhenExpectingHighReward)
    return ModelAttributes(;
        parameters=:learning_rate, states=:expected_reward, inputs=:reward, outputs=:choice
    )
end

#Adds noise to its choices when its attention is below 0.5, so that whether it samples the noise depends on a parameter.
#The noise hardly changes how likely the choices are, so the posterior of the attention is about its prior
struct NoisyWhenInattentive <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::NoisyWhenInattentive, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    model::NoisyWhenInattentive, context::ModelContext
)
    return ModelOutput((; choice=Normal(0.5, 1.0)), (;))
end
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::NoisyWhenInattentive, context::ModelContext
)
    mean_choice = 0.5
    if context.parameters.attention < 0.5
        noise ~ Normal(0, 0.1)
        mean_choice += noise
    end
    return ModelOutput((; choice=Normal(mean_choice, 1.0)), (;))
end
function CognitiveModeling.attribute_names(model::NoisyWhenInattentive)
    return ModelAttributes(;
        parameters=:attention, states=(), inputs=:reward, outputs=:choice
    )
end

#Starts its expected reward from a parameter, so that the start is fitted with the rest
struct StartsFromParameter <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::StartsFromParameter, context::InitializationContext
)
    return (; expected_reward=context.parameters.initial_value)
end
function CognitiveModeling.timestep_model(model::StartsFromParameter, context::ModelContext)
    Vₜ =
        context.previous_state.expected_reward +
        context.parameters.learning_rate *
        (context.input.reward - context.previous_state.expected_reward)
    return ModelOutput(
        (; choice=BernoulliLogit(context.parameters.inverse_temperature * (Vₜ - 0.5))),
        (; expected_reward=Vₜ),
    )
end
function CognitiveModeling.attribute_names(model::StartsFromParameter)
    return ModelAttributes(;
        parameters=(:learning_rate, :inverse_temperature, :initial_value),
        states=:expected_reward,
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.default_parameters(model::StartsFromParameter)
    return (; inverse_temperature=2.0, initial_value=0.5)
end

#Samples where its expected reward starts in Turing, around a parameter
struct SamplesItsStart <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::SamplesItsStart, context::InitializationContext
)
    return (; expected_reward=context.parameters.initial_value)
end
Turing.@model function CognitiveModeling.turing_initialize_state(
    model::SamplesItsStart, context::InitializationContext
)
    start_noise ~ Normal(0, 0.1)
    return (; expected_reward=context.parameters.initial_value + start_noise)
end
function CognitiveModeling.timestep_model(model::SamplesItsStart, context::ModelContext)
    Vₜ =
        context.previous_state.expected_reward +
        context.parameters.learning_rate *
        (context.input.reward - context.previous_state.expected_reward)
    return ModelOutput((; choice=Normal(Vₜ, 1.0)), (; expected_reward=Vₜ))
end
function CognitiveModeling.attribute_names(model::SamplesItsStart)
    return ModelAttributes(;
        parameters=(:learning_rate, :initial_value),
        states=:expected_reward,
        inputs=:reward,
        outputs=:choice,
    )
end

#Gives the previous choice as the reward, scaled, so that filled in observations can be checked
struct RewardsPreviousChoice <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::RewardsPreviousChoice, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(
    environment::RewardsPreviousChoice, context::ModelContext
)
    reward = context.input.choice isa AbstractNoValue ? 0.5 : float(context.input.choice)
    return ModelOutput(
        (; reward=Deterministic(reward * context.parameters.scale)),
        (; n_timesteps=context.previous_state.n_timesteps + 1),
    )
end
function CognitiveModeling.attribute_names(environment::RewardsPreviousChoice)
    return ModelAttributes(;
        parameters=:scale, states=:n_timesteps, inputs=:choice, outputs=:reward
    )
end
CognitiveModeling.default_parameters(environment::RewardsPreviousChoice) = (; scale=1.0)

#Gives its level as the reward on every timestep, a level which starts drawn around 0.5, and which a fit samples as initial_level
struct RewardsFromADrawnLevel <: AbstractEnvironmentModel end
function CognitiveModeling.is_stochastic_at_initialization(
    environment::RewardsFromADrawnLevel
)
    return true
end
function CognitiveModeling.initialize_state(
    environment::RewardsFromADrawnLevel, context::InitializationContext
)
    return (; level=0.5 + 0.1 * randn(context.rng))
end
Turing.@model function CognitiveModeling.turing_initialize_state(
    environment::RewardsFromADrawnLevel, context::InitializationContext
)
    initial_level ~ Normal(0.5, 0.1)
    return (; level=initial_level)
end
function CognitiveModeling.timestep_model(
    environment::RewardsFromADrawnLevel, context::ModelContext
)
    return ModelOutput(
        (; reward=Deterministic(context.previous_state.level)), context.previous_state
    )
end
function CognitiveModeling.attribute_names(environment::RewardsFromADrawnLevel)
    return ModelAttributes(; parameters=(), states=:level, inputs=:choice, outputs=:reward)
end

#Gives a symbol as the reward, which can't be scored as a point mass
struct GivesSymbol <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::GivesSymbol, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(environment::GivesSymbol, context::ModelContext)
    return ModelOutput((; reward=Deterministic(:win)))
end
function CognitiveModeling.attribute_names(environment::GivesSymbol)
    return ModelAttributes(; parameters=(), states=(), inputs=:choice, outputs=:reward)
end

#Ends after a number of timesteps which is a parameter, counting them in its state, and always pays 1
struct EndsAfterPulls <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::EndsAfterPulls, context::InitializationContext
)
    return (; pulls=0)
end
function CognitiveModeling.timestep_model(
    environment::EndsAfterPulls, context::ModelContext
)
    return ModelOutput(
        (; reward=Deterministic(1.0)), (; pulls=context.previous_state.pulls + 1)
    )
end
function CognitiveModeling.attribute_names(environment::EndsAfterPulls)
    return ModelAttributes(;
        parameters=:last_pull, states=:pulls, inputs=:choice, outputs=:reward
    )
end
function CognitiveModeling.stopping_criterion(
    environment::EndsAfterPulls, state, parameters
)
    return state.pulls >= parameters.last_pull
end

#Like EndsAfterPulls, but throws when it is asked for a timestep after it has ended, as an environment that can't run
#another may
struct ThrowsAfterPulls <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::ThrowsAfterPulls, context::InitializationContext
)
    return (; pulls=0)
end
function CognitiveModeling.timestep_model(
    environment::ThrowsAfterPulls, context::ModelContext
)
    context.previous_state.pulls >= context.parameters.last_pull &&
        error("ThrowsAfterPulls has ended, so it can't run another timestep.")
    return ModelOutput(
        (; reward=Deterministic(1.0)), (; pulls=context.previous_state.pulls + 1)
    )
end
function CognitiveModeling.attribute_names(environment::ThrowsAfterPulls)
    return ModelAttributes(;
        parameters=:last_pull, states=:pulls, inputs=:choice, outputs=:reward
    )
end
function CognitiveModeling.stopping_criterion(
    environment::ThrowsAfterPulls, state, parameters
)
    return state.pulls >= parameters.last_pull
end

#A cognitive model which stops when its expected reward is high enough, otherwise like the baseline with a default
#inverse temperature
struct StopsWhenSure <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::StopsWhenSure, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(model::StopsWhenSure, context::ModelContext)
    return timestep_model(WithDefaultParameters(DistributionsJl()), context)
end
function CognitiveModeling.attribute_names(model::StopsWhenSure)
    return ModelAttributes(;
        parameters=(:learning_rate, :inverse_temperature, :sure),
        states=:expected_reward,
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.stopping_criterion(model::StopsWhenSure, state, parameters)
    return state.expected_reward >= parameters.sure
end

#Gives no observations at all
struct GivesNothing <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::GivesNothing, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(environment::GivesNothing, context::ModelContext)
    return ModelOutput((;))
end
function CognitiveModeling.attribute_names(environment::GivesNothing)
    return ModelAttributes(; parameters=(), states=(), inputs=(), outputs=())
end

#A bandit which pays a reward of 1 with a probability of 0.8 after a choice of true, and 0.2 after false, so that a reward says something about the choice before it
struct PaysForChoice <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::PaysForChoice, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(environment::PaysForChoice, context::ModelContext)
    choice = context.input.choice
    choice isa AbstractNoValue && return ModelOutput((; reward=NoValue()))
    return ModelOutput((; reward=Bernoulli(choice ? 0.8 : 0.2)))
end
function CognitiveModeling.attribute_names(environment::PaysForChoice)
    return ModelAttributes(; parameters=(), states=(), inputs=:choice, outputs=:reward)
end

#Gives a distribution to sample its reward from
struct NoisyRewards <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::NoisyRewards, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(environment::NoisyRewards, context::ModelContext)
    return ModelOutput((; reward=Normal(0.5, 1.0)))
end
function CognitiveModeling.attribute_names(environment::NoisyRewards)
    return ModelAttributes(; parameters=(), states=(), inputs=:choice, outputs=:reward)
end

#Gives the reward of NoisyRewards under another name, with a cue which isn't random, and takes the choice under another name, for maps of names
struct NoisyPayoffs <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::NoisyPayoffs, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(environment::NoisyPayoffs, context::ModelContext)
    return ModelOutput((; payoff=Normal(0.5, 1.0), cue=Deterministic(1.0)))
end
function CognitiveModeling.attribute_names(environment::NoisyPayoffs)
    return ModelAttributes(;
        parameters=(), states=(), inputs=:pull, outputs=(:payoff, :cue)
    )
end

#Samples a drift of its state within each timestep in Turing, and gives the state as a reward which isn't random
struct DriftingRewards <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::DriftingRewards, context::InitializationContext
)
    return (; level=0.5)
end
Turing.@model function CognitiveModeling.turing_timestep_model(
    environment::DriftingRewards, context::ModelContext
)
    drift ~ Normal(0, 1)
    level = context.previous_state.level + drift
    return ModelOutput((; reward=Deterministic(level)), (; level))
end
function CognitiveModeling.attribute_names(environment::DriftingRewards)
    return ModelAttributes(; parameters=(), states=:level, inputs=:choice, outputs=:reward)
end

#Gives no reward before the first choice, and the previous choice afterwards
struct RewardsAfterFirstChoice <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::RewardsAfterFirstChoice, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    environment::RewardsAfterFirstChoice, context::ModelContext
)
    context.input.choice isa AbstractNoValue && return ModelOutput((; reward=NoValue()))
    return ModelOutput((; reward=Deterministic(float(context.input.choice))))
end
function CognitiveModeling.attribute_names(environment::RewardsAfterFirstChoice)
    return ModelAttributes(; parameters=(), states=(), inputs=:choice, outputs=:reward)
end

#Gives as many ratings as its parameter n_ratings says in its type, around a parameter, and leaves some of them out on every second timestep, with a flag for each of those
struct ManyRatings{N} <: AbstractCognitiveModel end
rating_names(::ManyRatings{N}) where {N} = ntuple(index -> Symbol(:rating_, index), Val(N))
function CognitiveModeling.initialize_state(
    model::ManyRatings, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(
    model::ManyRatings{N}, context::ModelContext
) where {N}
    n_timesteps = context.previous_state.n_timesteps + 1
    names = rating_names(model)
    return ModelOutput(
        NamedTuple{names}(
            ntuple(index -> Normal(context.parameters.mean_rating + index, 1.0), Val(N))
        ),
        (; n_timesteps);
        no_output=NamedTuple{(first(names), last(names))}((
            iseven(n_timesteps), iseven(n_timesteps)
        )),
    )
end
function CognitiveModeling.attribute_names(model::ManyRatings)
    return ModelAttributes(;
        parameters=:mean_rating, states=:n_timesteps, inputs=(), outputs=rating_names(model)
    )
end

#The log density of the choices in the data of a Rescorla-Wagner session, and the saved states, by hand
function session_by_hand(rewards, choices, learning_rate, inverse_temperature, who_starts)
    V = 0.5
    log_density = 0.0
    states = Float64[]
    for t in eachindex(rewards)
        #When the agent starts, it acts on the observation of the timestep before, and on nothing on the first timestep
        if who_starts isa AgentStarts && t > 1
            V = V + learning_rate * (rewards[t - 1] - V)
        elseif who_starts isa EnvironmentStarts
            V = V + learning_rate * (rewards[t] - V)
        end
        choices[t] isa ImputedMissingValue || (
            log_density += logpdf(
                BernoulliLogit(inverse_temperature * (V - 0.5)), choices[t]
            )
        )
        push!(states, V)
    end
    return log_density, states
end

const SESSION_REWARDS = (; reward=[1.0, 0.0, 1.0, 1.0, 0.0])
const SESSION_CHOICES = (; choice=[true, false, true, true, false])
const SESSION_PARAMETERS = (; learning_rate=0.3, inverse_temperature=2.0)

#Shortens the calls below: prepares the session and makes the Turing model of it, with the environment parameters when there are any
function session_for_test(
    model=WithDefaultParameters(DistributionsJl()),
    parameters=SESSION_PARAMETERS,
    observations=SESSION_REWARDS,
    actions=SESSION_CHOICES;
    who_starts=EnvironmentStarts(),
    environment_parameters=nothing,
    keywords...,
)
    #The values that a test marks as missing are imputed on purpose, unless the test says otherwise
    session_info = SessionInfo(
        model,
        observations,
        actions;
        who_starts,
        impute_missing_observations=true,
        impute_missing_actions=true,
        keywords...,
    )
    if environment_parameters === nothing
        return turing_behavioral_session(session_info, parameters)
    else
        return turing_behavioral_session(session_info, parameters, environment_parameters)
    end
end

@testset "turing_behavioral_session" begin
    @testset "The session starts with NoInitialValue for the previous action, and for the observation when the agent starts" begin
        #RepeatsPreviousChoice chooses at random when there is no previous action, and repeats its choice with 0.9 otherwise
        @test logjoint(
            session_for_test(
                RepeatsPreviousChoice(), (;), (;), (; choice=[true, true, false])
            ),
            (;),
        ) ≈ log(0.5) + log(0.9) + log(0.1)
        #A previous action of its own replaces the marker
        @test logjoint(
            session_for_test(
                RepeatsPreviousChoice(),
                (;),
                (;),
                (; choice=[true, true, false]);
                previous_action=(; choice=true),
            ),
            (;),
        ) ≈ 2 * log(0.9) + log(0.1)
    end

    @testset "The log density is the sum over the actions in the data, with the agent or the environment starting" begin
        for who_starts in (EnvironmentStarts(), AgentStarts())
            model = session_for_test(;
                who_starts, save_cognitive_trajectories=SaveTrajectories(SaveEverything())
            )
            expected, states = session_by_hand(
                SESSION_REWARDS.reward, SESSION_CHOICES.choice, 0.3, 2.0, who_starts
            )
            @test logjoint(model, (;)) ≈ expected
            @test loglikelihood(model, (;)) ≈ expected
            #There are no latents, and what is returned is what happened, after timestep 0 with where the session started
            @test isempty(keys(rand(Xoshiro(1), model)))
            trajectories = returned(model, (;)).saved_trajectories
            @test [
                state.expected_reward for
                state in with_initial_timestep(trajectories).states
            ] ≈ [0.5; states]
            @test with_initial_timestep(trajectories).actions == [
                (; choice=NoInitialValue()),
                ((; choice) for choice in SESSION_CHOICES.choice)...,
            ]
            @test with_initial_timestep(trajectories).observations == [
                (; reward=NoInitialValue()),
                ((; reward) for reward in SESSION_REWARDS.reward)...,
            ]
        end
    end

    @testset "Default parameters are filled in, and the names and the data are checked" begin
        @test logjoint(
            session_for_test(
                WithDefaultParameters(DistributionsJl()), (; learning_rate=0.3)
            ),
            (;),
        ) ≈ logjoint(session_for_test(), (;))
        #The parameters are only known when the model is evaluated, so they are checked then
        @test_throws "The parameters are named (:inverse_temperature, :learning_rate, :noise), but the parameters in the attributes of a cognitive model of type WithDefaultParameters{DistributionsJl}" logjoint(
            session_for_test(
                WithDefaultParameters(DistributionsJl()), (; learning_rate=0.3, noise=1.0)
            ),
            (;),
        )
        #The data is checked when the session is prepared
        @test_throws "The observations in the data are named (:cue,), but the observations in the attributes of a cognitive model of type WithDefaultParameters{DistributionsJl}, its inputs, are (:reward,). The data must have every observation in the cognitive model's attributes." session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; cue=[1.0, 0.0]),
            (; choice=[true, false]),
        )
        @test_throws "The actions in the data are named (:bet,), but the actions in the attributes of a cognitive model of type WithDefaultParameters{DistributionsJl}, its outputs, are (:choice,)." session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            SESSION_REWARDS,
            (; bet=SESSION_CHOICES.choice),
        )
        @test_throws "Every observation and action in the data must have one value for each timestep, but their lengths are (reward = 2,) and (choice = 5,)." session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=[1.0, 0.0]),
            SESSION_CHOICES,
        )
        @test_throws "must each be a NamedTuple with one vector for each name" session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            [(; reward=1.0)],
            [(; choice=true)],
        )
        @test_throws "timestep_sizes must have one size for each timestep, but it has 2 sizes and the data has 5 timesteps." session_for_test(;
            timestep_sizes=[1.0, 2.0]
        )
        @test_throws "The previous output is (bet = true,), but it must be a NamedTuple with the outputs in the attributes of a cognitive model of type WithDefaultParameters{DistributionsJl}" logjoint(
            session_for_test(; previous_action=(; bet=true)), (;)
        )
        #The data can have more observations than those in the model's attributes
        @test logjoint(
            session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                (; reward=SESSION_REWARDS.reward, cue=1:5),
            ),
            (;),
        ) ≈ logjoint(session_for_test(), (;))
        #Environment parameters can only be given when there is an environment
        @test_throws "Environment parameters were given, (scale = 1.0,), but the session has no environment." logjoint(
            session_for_test(; environment_parameters=(; scale=1.0)), (;)
        )
    end

    @testset "The model is told who starts" begin
        #The data has no actions to condition on, since a Deterministic action can't be scored yet
        for who_starts in (EnvironmentStarts(), AgentStarts())
            model = session_for_test(
                RecordsWhoStarts(),
                (;),
                (; reward=[1.0, 0.0]),
                (; choice=[NoValue(), NoValue()]);
                who_starts,
                save_cognitive_trajectories=SaveTrajectories(; states=:who_starts),
            )
            @test returned(model, (;)).saved_trajectories.states[end] === (; who_starts)
        end
    end

    @testset "The states where the session starts come from initialize_state with the parameters, so a start which is a parameter is fitted" begin
        #StartsFromParameter has initial_value as a parameter with a default of 0.5, which WithDefaultParameters starts from
        @test logjoint(
            session_for_test(StartsFromParameter(), (; learning_rate=0.3)), (;)
        ) ≈ logjoint(session_for_test(), (;))
        model = session_for_test(
            StartsFromParameter(),
            (; learning_rate=0.3, initial_value=0.2);
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        _, states = session_by_hand(
            SESSION_REWARDS.reward, SESSION_CHOICES.choice, 0.3, 2.0, EnvironmentStarts()
        )
        @test with_initial_timestep(returned(model, (;)).saved_trajectories).states[1] ==
            (; expected_reward=0.2)
        @test with_initial_timestep(returned(model, (;)).saved_trajectories).states[2].expected_reward ≈
            0.2 + 0.3 * (1.0 - 0.2)
        #A model which samples its start in turing_initialize_state has the variable under initial_state
        model = session_for_test(
            SamplesItsStart(),
            (; learning_rate=0.3, initial_value=0.5),
            (; reward=[1.0, 0.0]),
            (; choice=[0.2, 0.4]);
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        @test collect(keys(rand(Xoshiro(1), model))) ==
            [@varname(initial_state.start_noise)]
        given = (; initial_state=(; start_noise=0.1))
        @test with_initial_timestep(returned(model, given).saved_trajectories).states[1] ==
            (; expected_reward=0.6)
        V₁ = 0.6 + 0.3 * (1.0 - 0.6)
        V₂ = V₁ + 0.3 * (0.0 - V₁)
        @test logjoint(model, given) ≈
            logpdf(Normal(0, 0.1), 0.1) +
              logpdf(Normal(V₁, 1.0), 0.2) +
              logpdf(Normal(V₂, 1.0), 0.4)
        #An environment which samples its start has the variable under initial_state.environment, beside those of the cognitive model, as its variables of each timestep are under environment
        model = session_for_test(
            SamplesItsStart(),
            (; learning_rate=0.3, initial_value=0.5),
            (; reward=fill(ImputedMissingValue(), 2)),
            (; choice=[0.2, 0.4]);
            environment=RewardsFromADrawnLevel(),
            environment_parameters=(;),
        )
        @test collect(keys(rand(Xoshiro(1), model))) == [
            @varname(initial_state.start_noise),
            @varname(initial_state.environment.initial_level),
        ]
        given = Dict(
            @varname(initial_state.start_noise) => 0.1,
            @varname(initial_state.environment.initial_level) => 0.7,
        )
        V₁ = 0.6 + 0.3 * (0.7 - 0.6)
        V₂ = V₁ + 0.3 * (0.7 - V₁)
        @test logjoint(model, given) ≈
            logpdf(Normal(0, 0.1), 0.1) +
              logpdf(Normal(0.5, 0.1), 0.7) +
              logpdf(Normal(V₁, 1.0), 0.2) +
              logpdf(Normal(V₂, 1.0), 0.4)
    end

    @testset "A missing in the data becomes ImputedMissingValue, or the marker for one that isn't imputed, and a column keeps one type" begin
        session_info = SessionInfo(
            WithDefaultParameters(DistributionsJl()),
            (; reward=[1.0, missing, 0.0]),
            (; choice=[true, missing, false]);
            who_starts=EnvironmentStarts(),
            impute_missing_observations=false,
        )
        @test session_info.observations.reward == [1.0, UnimputedMissingValue(), 0.0] &&
            session_info.observations.reward isa
              CognitiveModeling.DataColumn{Float64,UnimputedMissingValue}
        @test session_info.actions.choice == [true, ImputedMissingValue(), false] &&
            session_info.actions.choice isa
              CognitiveModeling.DataColumn{Bool,ImputedMissingValue}
        @test session_info.actions_to_condition_on == (; choice=[true, false])
        #The model doesn't learn from the observation that isn't there, and the missing choice is imputed
        model = turing_behavioral_session(session_info, SESSION_PARAMETERS)
        @test collect(keys(@test_logs match_mode = :any rand(Xoshiro(1), model))) ==
            [@varname(timesteps[2].choice.imputed)]
        #A column whose element type allows missing gets the marker in its type even without a missing, so that sessions of one table have one type
        @test SessionInfo(
            WithDefaultParameters(DistributionsJl()),
            SESSION_REWARDS,
            (; choice=Vector{Union{Missing,Bool}}(SESSION_CHOICES.choice));
            who_starts=EnvironmentStarts(),
        ).actions.choice isa CognitiveModeling.DataColumn{Bool,ImputedMissingValue}
        @test SessionInfo(
            WithDefaultParameters(DistributionsJl()),
            SESSION_REWARDS,
            (; choice=Vector{Union{Missing,Bool}}(SESSION_CHOICES.choice));
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        ).actions.choice isa CognitiveModeling.DataColumn{Bool,UnimputedMissingValue}
        #Without an environment, a missing observation can't be ImputedMissingValue, since nothing imputes it
        @test_throws "The observations have entries that are ImputedMissingValue() or SimulatedMissingValue(), but no environment was given to impute or simulate them. Give an environment model, or have the model receive the missing ones as UnimputedMissingValue(), with impute_missing_observations = false." SessionInfo(
            WithDefaultParameters(DistributionsJl()),
            (; reward=[1.0, missing]),
            (; choice=[true, false]);
            who_starts=EnvironmentStarts(),
        )
        #It can be passed on unimputed: the model receives the marker as its observation, which this one doesn't learn from, and nothing is sampled
        unimputed = SessionInfo(
            WithDefaultParameters(DistributionsJl()),
            (; reward=[1.0, missing]),
            (; choice=[true, false]);
            who_starts=EnvironmentStarts(),
            impute_missing_observations=false,
            save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
        )
        @test unimputed.observations.reward[2] === UnimputedMissingValue()
        unimputed_model = turing_behavioral_session(unimputed, SESSION_PARAMETERS)
        @test isempty(keys(rand(Xoshiro(1), unimputed_model)))
        saved = returned(unimputed_model, (;)).saved_trajectories
        @test with_initial_timestep(saved).observations[3] ==
            (; reward=UnimputedMissingValue())
        @test with_initial_timestep(saved).states[3] ==
            with_initial_timestep(saved).states[2]
    end

    @testset "save_cognitive_trajectories selects what is returned, in the model's own names, and nothing by default" begin
        #Timestep 0 and the five timesteps
        trajectories = returned(session_for_test(), (;)).saved_trajectories
        @test with_initial_timestep(trajectories).observations == fill((;), 6) &&
            with_initial_timestep(trajectories).actions == fill((;), 6) &&
            with_initial_timestep(trajectories).states == fill((;), 6)
        #The model's outputs are selected, which the session returns as its actions
        trajectories = returned(
            session_for_test(;
                save_cognitive_trajectories=SaveTrajectories(;
                    states=:expected_reward, outputs=:choice
                ),
            ),
            (;),
        ).saved_trajectories
        @test with_initial_timestep(trajectories).observations == fill((;), 6)
        @test with_initial_timestep(trajectories).actions == [
            (; choice=NoInitialValue()),
            ((; choice) for choice in SESSION_CHOICES.choice)...,
        ]
        @test with_initial_timestep(trajectories).states[1:2] ==
            [(; expected_reward=0.5), (; expected_reward=0.65)]
        #Without timestep 0, element t is timestep t
        trajectories = returned(
            session_for_test(;
                save_cognitive_trajectories=SaveTrajectories(;
                    states=:expected_reward,
                    outputs=:choice,
                    save_initial_timestep=false,
                ),
            ),
            (;),
        ).saved_trajectories
        @test trajectories.actions == [(; choice) for choice in SESSION_CHOICES.choice]
        @test trajectories.states[1] == (; expected_reward=0.65) &&
            length(trajectories.states) == 5
        #An input that isn't in the model's attributes can't be selected, which the session checks when it is prepared
        @test_throws "The SaveTrajectories selects the inputs (:cue,), but the inputs in the attributes of a cognitive model of type TwoContinuousActions are (:reward,)." returned(
            session_for_test(
                TwoContinuousActions(),
                (; learning_rate=0.3),
                SESSION_REWARDS,
                (; choice=ones(5), bet=ones(5));
                save_cognitive_trajectories=SaveTrajectories(; inputs=:cue),
            ),
            (;),
        )
    end

    @testset "The sizes of the timesteps are returned when anything is saved, and are empty otherwise" begin
        #They start with NoInitialValue for timestep 0
        @test isequal(
            with_initial_timestep(
                returned(
                    session_for_test(;
                        save_cognitive_trajectories=SaveTrajectories(;
                            states=:expected_reward
                        ),
                    ),
                    (;),
                ).saved_trajectories,
            ).timestep_sizes,
            [NoInitialValue(); fill(1, 5)],
        )
        @test isequal(
            with_initial_timestep(
                returned(
                    session_for_test(;
                        timestep_sizes=0.5,
                        save_cognitive_trajectories=SaveTrajectories(;
                            outputs=SaveEverything()
                        ),
                    ),
                    (;),
                ).saved_trajectories,
            ).timestep_sizes,
            [NoInitialValue(); fill(0.5, 5)],
        )
        sizes = [0.5, 1.0, 1.5, 2.0, 2.5]
        @test isequal(
            with_initial_timestep(
                returned(
                    session_for_test(;
                        timestep_sizes=sizes,
                        save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
                    ),
                    (;),
                ).saved_trajectories,
            ).timestep_sizes,
            [NoInitialValue(); sizes],
        )
        @test returned(
            session_for_test(;
                timestep_sizes=sizes,
                save_cognitive_trajectories=SaveTrajectories(
                    SaveEverything(); save_initial_timestep=false
                ),
            ),
            (;),
        ).saved_trajectories.timestep_sizes == sizes
        #Nothing is saved by default
        @test returned(session_for_test(), (;)).saved_trajectories.timestep_sizes == Int[]
        @test returned(session_for_test(; timestep_sizes=sizes), (;)).saved_trajectories.timestep_sizes ==
            Float64[]
        #The trajectories are a SessionTrajectories, without an environment, with the number of timesteps that ran
        without_environment = returned(session_for_test(), (;)).saved_trajectories
        @test without_environment isa SessionTrajectories
        @test without_environment.environment === NoEnvironment() &&
            without_environment.n_timesteps == length(SESSION_REWARDS.reward) &&
            without_environment.last_timestep === nothing
        #The action distributions are saved when the model's output distributions are selected, with NoInitialValue in the initial timestep, which is in front here
        distributions = with_initial_timestep(
            returned(
                session_for_test(;
                    save_cognitive_trajectories=SaveTrajectories(;
                        output_distributions=:choice
                    ),
                ),
                (;),
            ).saved_trajectories,
        ).action_distributions
        @test distributions[1] === (; choice=NoInitialValue()) && length(distributions) == 6
        @test distributions[2].choice ≈ BernoulliLogit(2.0 * (0.65 - 0.5))
        @test with_initial_timestep(returned(session_for_test(), (;)).saved_trajectories).action_distributions ==
            fill((;), 6)
    end

    @testset "Missing actions are latents named after their timestep, with the model's distributions" begin
        actions = (;
            choice=[0.2, ImputedMissingValue(), 0.4, ImputedMissingValue()],
            bet=[1.0, 1.5, ImputedMissingValue(), 0.8],
        )
        model = session_for_test(
            TwoContinuousActions(),
            (; learning_rate=0.3),
            (; reward=[1.0, 0.0, 1.0, 1.0]),
            actions;
            save_cognitive_trajectories=SaveTrajectories(; outputs=SaveEverything()),
        )
        #One latent for each missing action
        values = @test_logs match_mode = :any rand(Xoshiro(1), model)
        @test Set(keys(values)) == Set([
            @varname(timesteps[2].choice.imputed),
            @varname(timesteps[3].bet.imputed),
            @varname(timesteps[4].choice.imputed),
        ])
        imputed = [0.1, -0.2, 0.3]
        given = Dict(
            @varname(timesteps[2].choice.imputed) => imputed[1],
            @varname(timesteps[3].bet.imputed) => imputed[2],
            @varname(timesteps[4].choice.imputed) => imputed[3],
        )
        V = 0.5
        expected_prior = 0.0
        expected_likelihood = 0.0
        filled = []
        for t in 1:4
            V = V + 0.3 * ([1.0, 0.0, 1.0, 1.0][t] - V)
            choice = if actions.choice[t] isa ImputedMissingValue
                (t == 2 ? imputed[1] : imputed[3])
            else
                actions.choice[t]
            end
            bet = actions.bet[t] isa ImputedMissingValue ? imputed[2] : actions.bet[t]
            #An imputed action is a latent, so its density is prior, and one in the data is likelihood
            if actions.choice[t] isa ImputedMissingValue
                expected_prior += logpdf(Normal(V, 1.0), choice)
            else
                expected_likelihood += logpdf(Normal(V, 1.0), choice)
            end
            if actions.bet[t] isa ImputedMissingValue
                expected_prior += logpdf(Normal(2V, 0.5), bet)
            else
                expected_likelihood += logpdf(Normal(2V, 0.5), bet)
            end
            push!(filled, (; choice, bet))
        end
        @test (@test_logs match_mode = :any logjoint(model, given)) ≈
            expected_prior + expected_likelihood
        @test (@test_logs match_mode = :any logprior(model, given)) ≈ expected_prior
        @test (@test_logs match_mode = :any loglikelihood(model, given)) ≈
            expected_likelihood
        #The returned actions have the imputed values, after timestep 0
        @test with_initial_timestep(
            (@test_logs match_mode = :any returned(model, given)).saved_trajectories
        ).actions == [(; choice=NoInitialValue(), bet=NoInitialValue()); filled]
        #A single missing action keeps the types of the rest known
        single = session_for_test(
            TwoContinuousActions(),
            (; learning_rate=0.3),
            (; reward=[1.0, 0.0]),
            (; choice=[0.2, ImputedMissingValue()], bet=[1.0, 1.5]),
        )
        @test collect(keys(@test_logs match_mode = :any rand(Xoshiro(1), single))) ==
            [@varname(timesteps[2].choice.imputed)]
    end

    @testset "A session with a missing value among three outputs calls nothing whose type the compiler doesn't know" begin
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)

        #A Turing.jl model which calls itself for the values after the first hides the types of what it returns from three values on, and the session then looks up what to call on every timestep while it runs. The methods with a statement for each value keep the types known
        data = (; choice=true, confidence=ImputedMissingValue(), report=1.0)
        distributions = (;
            choice=Bernoulli(0.5), confidence=Normal(0.5, 1.0), report=Normal(1.0, 0.5)
        )
        values_of_timestep = extension.turing_impute_missing_values(
            statuses_of_values(data), data, distributions, EveryOutputGiven()
        )
        result = JET.report_opt(
            rand,
            (Xoshiro, typeof(values_of_timestep));
            target_modules=(CognitiveModeling, extension),
        )
        @test isempty(JET.get_reports(result))

        #The model with a choice, a confidence and a report, whose confidence is missing on the second timestep
        session = session_for_test(
            ManyAttributes(DistributionsJl()),
            (; learning_rate=0.3, inverse_temperature=2.0, noise=0.5),
            (;
                reward=[true, false, true, true],
                cue=[0.2, 0.4, 0.6, 0.8],
                bonus=[0.0, 0.1, 0.0, 0.1],
            ),
            (;
                choice=[true, false, true, true],
                confidence=[0.6, ImputedMissingValue(), 0.7, 0.5],
                report=[1.0, 0.0, 1.0, 1.0],
            ),
        )
        @test collect(keys(@test_logs match_mode = :any rand(Xoshiro(1), session))) ==
            [@varname(timesteps[2].confidence.imputed)]
        result = JET.report_opt(
            rand, (Xoshiro, typeof(session)); target_modules=(CognitiveModeling, extension)
        )
        @test isempty(JET.get_reports(result))
    end

    @testset "A session where several outputs of one model can be missing calls nothing whose type the compiler doesn't know in its log density: its rows have one type when the values are imputed, and the types that occur when the model receives their markers" begin
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        DynamicPPL = Turing.DynamicPPL
        observations = (;
            reward=[true, false, true, true],
            cue=[0.2, 0.4, 0.6, 0.8],
            bonus=[0.0, 0.1, 0.0, 0.1],
        )
        parameters = (; learning_rate=0.3, inverse_temperature=2.0, noise=0.5)

        #The JET reports of the log density of a session, evaluated as a sampler evaluates it, on the values of its variables in the space where they are unconstrained
        function reports_of_log_density(session)
            varinfo = DynamicPPL.VarInfo(
                Xoshiro(2), session, DynamicPPL.InitFromPrior(), DynamicPPL.LinkAll()
            )
            log_density_function = DynamicPPL.LogDensityFunction(
                session, DynamicPPL.getlogjoint_internal, varinfo
            )
            x = rand(Xoshiro(2), log_density_function, DynamicPPL.InitFromPrior())
            return JET.get_reports(
                JET.report_opt(
                    DynamicPPL.LogDensityProblems.logdensity,
                    (typeof(log_density_function), typeof(x));
                    target_modules=(CognitiveModeling, extension),
                ),
            )
        end

        #A confidence and a report imputed, each alone and both on one timestep. The rows have one type, since a value that is imputed has the type of the values of its column, where a marker in its place gave them four types, which the compiler doesn't keep apart
        imputed = session_for_test(
            ManyAttributes(DistributionsJl()),
            parameters,
            observations,
            (;
                choice=[true, false, true, true],
                confidence=[0.6, ImputedMissingValue(), 0.7, ImputedMissingValue()],
                report=[1.0, 0.0, ImputedMissingValue(), ImputedMissingValue()],
            ),
        )
        @test CognitiveModeling.type_of_rows(
            imputed.args.session_info.row_type_of_actions
        ) == @NamedTuple{choice::Bool, confidence::Float64, report::Float64}
        @test collect(keys(@test_logs match_mode = :any rand(Xoshiro(1), imputed))) == [
            @varname(timesteps[2].confidence.imputed),
            @varname(timesteps[3].report.imputed),
            @varname(timesteps[4].confidence.imputed),
            @varname(timesteps[4].report.imputed),
        ]
        @test isempty(reports_of_log_density(imputed))

        #Every action missing together on one timestep and not imputed, so that a row has one of two types
        not_imputed = session_for_test(
            ManyAttributes(DistributionsJl()),
            parameters,
            observations,
            (;
                choice=[true, missing, true, true],
                confidence=[0.6, missing, 0.7, 0.5],
                report=[1.0, missing, 0.0, 1.0],
            );
            impute_missing_actions=false,
        )
        @test length(
            Base.uniontypes(
                CognitiveModeling.type_of_rows(
                    not_imputed.args.session_info.row_type_of_actions
                ),
            ),
        ) == 2
        @test isempty(reports_of_log_density(not_imputed))
    end

    @testset "The values of a timestep are filled in by their statuses, with a filler in the data where a value is sampled" begin
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        RowValueStatus = CognitiveModeling.RowValueStatus
        LatentValueMarker = CognitiveModeling.LatentValueMarker

        #The statuses of values whose column can hold a value to impute and one to simulate, and of one whose column can hold neither
        in_data = RowValueStatus{LatentValueMarker}(CognitiveModeling.VALUE_IN_DATA)
        to_impute = RowValueStatus{LatentValueMarker}(CognitiveModeling.VALUE_TO_IMPUTE)
        to_simulate = RowValueStatus{LatentValueMarker}(CognitiveModeling.VALUE_TO_SIMULATE)
        never_sampled = RowValueStatus{Union{}}(CognitiveModeling.VALUE_IN_DATA)
        distributions = (;
            choice=Bernoulli(0.5), confidence=Normal(0.5, 1.0), report=Normal(1.0, 0.5)
        )
        data = (; choice=true, confidence=0.1, report=1.0)

        #Nothing is sampled when every value is in the data, which is returned with its values
        all_in_data = extension.turing_impute_missing_values(
            (in_data, in_data, in_data), data, distributions, EveryOutputGiven()
        )
        @test isempty(keys(rand(Xoshiro(1), all_in_data)))
        @test all_in_data() === data

        #A value to impute and a value to simulate are latent variables under their names, whatever the data has in their place
        model = extension.turing_impute_missing_values(
            (in_data, to_impute, to_simulate), data, distributions, EveryOutputGiven()
        )
        @test collect(keys(rand(Xoshiro(1), model))) ==
            [@varname(confidence.imputed), @varname(report.simulated)]
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            @varname(confidence.imputed) => 0.7, @varname(report.simulated) => 0.2
        )
        @test logjoint(model, given) ≈
            logpdf(Normal(0.5, 1.0), 0.7) + logpdf(Normal(1.0, 0.5), 0.2)
        @test returned(model, given) === (; choice=true, confidence=0.7, report=0.2)
        other_fillers = extension.turing_impute_missing_values(
            (in_data, to_impute, to_simulate),
            (; choice=true, confidence=-9.0, report=77.0),
            distributions,
            EveryOutputGiven(),
        )
        @test logjoint(other_fillers, given) == logjoint(model, given)
        @test returned(other_fillers, given) === returned(model, given)

        #With the statuses of a column that can only hold values to impute, between two that can hold no value to sample, the model has one variable or none, and a value of one type either way, so the compiler knows what is called in a draw from it
        one_imputed = extension.turing_impute_missing_values(
            (
                never_sampled,
                RowValueStatus{ImputedMissingValue}(CognitiveModeling.VALUE_TO_IMPUTE),
                never_sampled,
            ),
            data,
            distributions,
            EveryOutputGiven(),
        )
        @test collect(keys(rand(Xoshiro(1), one_imputed))) == [@varname(confidence.imputed)]
        result = JET.report_opt(
            rand,
            (Xoshiro, typeof(one_imputed));
            target_modules=(CognitiveModeling, extension),
        )
        @test isempty(JET.get_reports(result))

        #A value that the model gives without randomness is that value, one where the model gives nothing is its marker, and a marker that the models receive is kept, with nothing sampled
        without_randomness = extension.turing_impute_missing_values(
            (
                to_impute,
                to_simulate,
                RowValueStatus{Union{}}(CognitiveModeling.VALUE_NOT_IMPUTED),
            ),
            (; choice=true, confidence=0.1, report=UnimputedMissingValue()),
            (; choice=Deterministic(false), confidence=NoValue(), report=Normal(1.0, 0.5)),
            EveryOutputGiven(),
        )
        @test isempty(keys(rand(Xoshiro(1), without_randomness)))
        @test without_randomness() ===
            (; choice=false, confidence=NoValue(), report=UnimputedMissingValue())

        #With a value in the data, what the model gives without randomness or doesn't give leaves the value as it is
        kept = extension.turing_impute_missing_values(
            (in_data, in_data),
            (; choice=true, confidence=0.1),
            (; choice=Deterministic(false), confidence=NoValue()),
            EveryOutputGiven(),
        )
        @test kept() === (; choice=true, confidence=0.1)
    end

    @testset "The log density of a session and its gradient don't depend on the fillers of the values that are imputed" begin
        DynamicPPL = Turing.DynamicPPL
        observations = (;
            reward=[true, false, true, true],
            cue=[0.2, 0.4, 0.6, 0.8],
            bonus=[0.0, 0.1, 0.0, 0.1],
        )
        parameters = (; learning_rate=0.3, inverse_temperature=2.0, noise=0.5)
        statuses = [
            CognitiveModeling.VALUE_IN_DATA,
            CognitiveModeling.VALUE_TO_IMPUTE,
            CognitiveModeling.VALUE_IN_DATA,
            CognitiveModeling.VALUE_TO_IMPUTE,
        ]

        #The same session with another filler in place of the two confidences that are imputed
        session_with_filler(filler) = session_for_test(
            ManyAttributes(DistributionsJl()),
            parameters,
            observations,
            (;
                choice=[true, false, true, true],
                confidence=CognitiveModeling.DataColumn{Float64,ImputedMissingValue}(
                    [0.6, filler, 0.7, filler], statuses
                ),
                report=[1.0, 0.0, 1.0, 1.0],
            );
            save_cognitive_trajectories=SaveTrajectories(; outputs=:confidence),
        )
        session = session_with_filler(0.6)
        with_other_filler = session_with_filler(-123.0)
        @test session.args.session_info.actions.confidence.values !=
            with_other_filler.args.session_info.actions.confidence.values
        @test session.args.session_info.actions.confidence ==
            [0.6, ImputedMissingValue(), 0.7, ImputedMissingValue()] ==
            with_other_filler.args.session_info.actions.confidence

        #The log density at the same imputed values, and the actions that the session returns, which have those values and no filler
        given = Dict{DynamicPPL.VarName,Any}(
            @varname(timesteps[2].confidence.imputed) => 0.3,
            @varname(timesteps[4].confidence.imputed) => 0.8,
        )
        @test (@test_logs match_mode = :any logjoint(session, given)) ==
            (@test_logs match_mode = :any logjoint(with_other_filler, given))
        for model in (session, with_other_filler)
            actions =
                (@test_logs match_mode = :any returned(model, given)).saved_trajectories.actions
            @test [action.confidence for action in actions] == [0.6, 0.3, 0.7, 0.8]
        end

        #The log density and its gradient as a sampler evaluates them
        function log_density_and_gradient_of(model)
            varinfo = DynamicPPL.VarInfo(
                Xoshiro(2), model, DynamicPPL.InitFromPrior(), DynamicPPL.LinkAll()
            )
            log_density_function = DynamicPPL.LogDensityFunction(
                model, DynamicPPL.getlogjoint_internal, varinfo; adtype=AutoForwardDiff()
            )
            return DynamicPPL.LogDensityProblems.logdensity_and_gradient(
                log_density_function, [0.3, 0.8]
            )
        end
        log_density, gradient = @test_logs match_mode = :any log_density_and_gradient_of(
            session
        )
        @test (log_density, gradient) ==
            @test_logs match_mode = :any log_density_and_gradient_of(with_other_filler)
        @test all(!iszero, gradient)
    end

    @testset "More values than have a method with a statement for each are filled in too, one after another" begin
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)

        #One value more than that, with a normal distribution each, of which the second and the last are missing
        n_values = extension.MOST_VALUES_WRITTEN_OUT + 1
        names = ntuple(index -> Symbol(:value_, index), n_values)
        data = NamedTuple{names}(
            ntuple(
                index -> index in (2, n_values) ? ImputedMissingValue() : float(index),
                n_values,
            ),
        )
        distributions = NamedTuple{names}(ntuple(index -> Normal(index, 1.0), n_values))
        model = extension.turing_impute_missing_values(
            statuses_of_values(data), data, distributions, EveryOutputGiven()
        )

        #A latent variable for each of the two, named after its value
        variables = collect(keys(rand(Xoshiro(1), model)))
        variable_named(name) = only(filter(variable -> string(variable) == name, variables))
        @test Set(string.(variables)) == Set(["value_2.imputed", "value_$n_values.imputed"])
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named("value_2.imputed") => 2.5,
            variable_named("value_$n_values.imputed") => n_values - 1.0,
        )
        @test logjoint(model, given) ≈
            logpdf(Normal(2, 1.0), 2.5) + logpdf(Normal(n_values, 1.0), n_values - 1.0)

        #The values in the data and the two that are filled in, in the order of the names
        expected_values = float.(1:n_values)
        expected_values[2] = 2.5
        expected_values[n_values] = n_values - 1.0
        @test returned(model, given) == NamedTuple{names}(Tuple(expected_values))
    end

    @testset "Missing actions that aren't imputed are passed on as UnimputedMissingValue, with nothing sampled" begin
        rewards = (; reward=[1.0, 0.0, 1.0, 1.0])
        actions = (;
            choice=[0.2, ImputedMissingValue(), 0.4, ImputedMissingValue()],
            bet=[1.0, 1.5, ImputedMissingValue(), 0.8],
        )
        model = session_for_test(
            TwoContinuousActions(),
            (; learning_rate=0.3),
            rewards,
            actions;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; outputs=SaveEverything()),
        )
        @test isempty(keys(rand(Xoshiro(1), model)))
        #Only the actions in the data are scored
        V = 0.5
        expected = 0.0
        for t in 1:4
            V = V + 0.3 * (rewards.reward[t] - V)
            actions.choice[t] isa ImputedMissingValue ||
                (expected += logpdf(Normal(V, 1.0), actions.choice[t]))
            actions.bet[t] isa ImputedMissingValue ||
                (expected += logpdf(Normal(2V, 0.5), actions.bet[t]))
        end
        @test logjoint(model, (;)) ≈ expected
        @test logprior(model, (;)) == 0
        #The log density is that of data which has NoValue there, since neither is scored
        with_no_action = (;
            choice=[0.2, NoValue(), 0.4, NoValue()], bet=[1.0, 1.5, NoValue(), 0.8]
        )
        @test logjoint(model, (;)) ≈ logjoint(
            session_for_test(
                TwoContinuousActions(), (; learning_rate=0.3), rewards, with_no_action
            ),
            (;),
        )
        #The returned actions have the marker for them
        @test with_initial_timestep(returned(model, (;)).saved_trajectories).actions[2:end] ==
            [
            (; choice=0.2, bet=1.0),
            (; choice=UnimputedMissingValue(), bet=1.5),
            (; choice=0.4, bet=UnimputedMissingValue()),
            (; choice=UnimputedMissingValue(), bet=0.8),
        ]

        #The model receives the marker as its previous action after a missing one, so here it chooses at random again
        choices = (; choice=[true, ImputedMissingValue(), true])
        @test logjoint(
            session_for_test(
                RepeatsPreviousChoice(), (;), (;), choices; impute_missing_actions=false
            ),
            (;),
        ) ≈ 2 * log(0.5)
        #When it is imputed, the model receives the imputed action
        imputed = Dict(@varname(timesteps[2].choice.imputed) => true)
        @test (@test_logs match_mode = :any logjoint(
            session_for_test(RepeatsPreviousChoice(), (;), (;), choices), imputed
        )) ≈ log(0.5) + 2 * log(0.9)

        #The environment receives the marker too: RewardsPreviousChoice gives 0.5 for it, and the previous choice otherwise
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=fill(ImputedMissingValue(), 3)),
            choices;
            impute_missing_actions=false,
            environment=RewardsPreviousChoice(),
            save_cognitive_trajectories=SaveTrajectories(; inputs=SaveEverything()),
        )
        @test with_initial_timestep(returned(model, (;)).saved_trajectories).observations[2:end] ==
            [(; reward=0.5), (; reward=1.0), (; reward=0.5)]
    end

    @testset "A missing observation is filled in by the environment, which runs on every timestep" begin
        #RewardsPreviousChoice gives 0.5 before the first choice and then the previous choice
        full = (; reward=[0.5, 1.0, 0.0, 1.0, 1.0])
        with_missing = (;
            reward=[0.5, ImputedMissingValue(), 0.0, ImputedMissingValue(), 1.0]
        )
        reference = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            full,
            SESSION_CHOICES,
        )
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            with_missing,
            SESSION_CHOICES;
            environment=RewardsPreviousChoice(),
            save_cognitive_trajectories=SaveTrajectories(; inputs=SaveEverything()),
        )
        @test logjoint(model, (;)) ≈ logjoint(reference, (;))
        @test with_initial_timestep(returned(model, (;)).saved_trajectories).observations[2:end] ==
            [(; reward) for reward in full.reward]
        #The environment's defaults are filled in and its names checked when the model is evaluated
        @test_throws "the parameters in the attributes of an environment model of type RewardsPreviousChoice" logjoint(
            session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                with_missing,
                SESSION_CHOICES;
                environment=RewardsPreviousChoice(),
                environment_parameters=(; size=1.0),
            ),
            (;),
        )
        #Its parameters scale what it gives
        scaled = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            with_missing,
            SESSION_CHOICES;
            environment=RewardsPreviousChoice(),
            environment_parameters=(; scale=2.0),
            save_cognitive_trajectories=SaveTrajectories(; inputs=SaveEverything()),
        )
        @test with_initial_timestep(returned(scaled, (;)).saved_trajectories).observations[2:end] ==
            [
            (; reward=0.5), (; reward=2.0), (; reward=0.0), (; reward=2.0), (; reward=1.0)
        ]
        @test_throws "The attributes of a cognitive model of type WithDefaultParameters{DistributionsJl} have the observations (:reward,) as inputs, but an environment model of type GivesNothing gives (). Without a map, the two must have the same observations in their attributes." session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            SESSION_REWARDS,
            SESSION_CHOICES;
            environment=GivesNothing(),
        )
        #When the agent starts, the environment responds to the action of the same timestep
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=fill(ImputedMissingValue(), 5)),
            SESSION_CHOICES;
            who_starts=AgentStarts(),
            environment=RewardsPreviousChoice(),
            save_cognitive_trajectories=SaveTrajectories(; inputs=SaveEverything()),
        )
        @test with_initial_timestep(returned(model, (;)).saved_trajectories).observations[2:end] ==
            [(; reward=float(choice)) for choice in SESSION_CHOICES.choice]
        #Without an environment, the data can't have missing observations
        @test_throws "The observations have entries that are ImputedMissingValue() or SimulatedMissingValue(), but no environment was given to impute or simulate them. Give an environment model, or have the model receive the missing ones as UnimputedMissingValue(), with impute_missing_observations = false." session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            with_missing,
            SESSION_CHOICES,
        )
        #An observation that the environment doesn't give stays NoValue
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=fill(ImputedMissingValue(), 3)),
            (; choice=[true, false, true]);
            environment=RewardsAfterFirstChoice(),
            save_cognitive_trajectories=SaveTrajectories(; inputs=SaveEverything()),
        )
        @test with_initial_timestep(returned(model, (;)).saved_trajectories).observations[2:end] ==
            [(; reward=NoValue()), (; reward=1.0), (; reward=0.0)]
    end

    @testset "With maps of names, a session is the same, with the environment's variables and trajectories in its own names" begin
        choices = (; choice=[true, false, true])
        rewards = (; reward=[ImputedMissingValue(), 1.0, ImputedMissingValue()])
        saves_everything = (;
            save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
            save_environment_trajectories=SaveTrajectories(SaveEverything()),
        )
        for who_starts in (EnvironmentStarts(), AgentStarts())
            without_maps = session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                rewards,
                choices;
                who_starts,
                environment=NoisyRewards(),
                saves_everything...,
            )
            with_maps = session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                rewards,
                choices;
                who_starts,
                environment=NoisyPayoffs(),
                observation_map=NameMap(:payoff => :reward),
                action_map=NameMap(:choice => :pull),
                saves_everything...,
            )
            #The missing rewards are latents named after the environment's output, and the cue, which isn't random, adds none
            @test Set(keys(@test_logs match_mode = :any rand(Xoshiro(1), with_maps))) ==
                Set([
                @varname(timesteps[1].environment.payoff.imputed),
                @varname(timesteps[3].environment.payoff.imputed),
            ])
            #The log density is the same as without maps
            mapped_values = Dict(
                @varname(timesteps[1].environment.payoff.imputed) => 0.7,
                @varname(timesteps[3].environment.payoff.imputed) => -0.4,
            )
            unmapped_values = Dict(
                @varname(timesteps[1].environment.reward.imputed) => 0.7,
                @varname(timesteps[3].environment.reward.imputed) => -0.4,
            )
            @test logjoint(with_maps, mapped_values) ≈
                logjoint(without_maps, unmapped_values)
            #Each model's trajectories are in its own names
            saved = @test_logs match_mode = :any returned(with_maps, mapped_values).saved_trajectories
            @test with_initial_timestep(saved).observations[2:end] ==
                [(; reward=0.7), (; reward=1.0), (; reward=-0.4)]
            @test with_initial_timestep(saved).environment.observations[2:end] == [
                (; payoff=0.7, cue=1.0), (; payoff=1.0, cue=1.0), (; payoff=-0.4, cue=1.0)
            ]
            @test with_initial_timestep(saved).environment.actions[2:end] ==
                [(; pull=true), (; pull=false), (; pull=true)]
        end
    end

    @testset "A missing observation is a latent when the environment gives a distribution for it" begin
        #Each one is named after its timestep and the observation, under the environment, and there is none where the data has the observation
        choices = (; choice=[true, false, true])
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=[ImputedMissingValue(), 1.0, ImputedMissingValue()]),
            choices;
            environment=NoisyRewards(),
            save_cognitive_trajectories=SaveTrajectories(; inputs=SaveEverything()),
        )
        values = @test_logs match_mode = :any rand(Xoshiro(1), model)
        @test Set(keys(values)) == Set([
            @varname(timesteps[1].environment.reward.imputed),
            @varname(timesteps[3].environment.reward.imputed),
        ])
        #The model observes their values
        rewards = Dict(
            @varname(timesteps[1].environment.reward.imputed) => 0.7,
            @varname(timesteps[3].environment.reward.imputed) => -0.4,
        )
        @test with_initial_timestep(
            (@test_logs match_mode = :any returned(model, rewards)).saved_trajectories
        ).observations[2:end] == [(; reward=0.7), (; reward=1.0), (; reward=-0.4)]
        #They count in the log density with the environment's distribution, beside the choices given those rewards, and so does the reward in the data
        nothing_imputed = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=[0.7, 1.0, -0.4]),
            choices,
        )
        @test (@test_logs match_mode = :any logjoint(model, rewards)) ≈
            logjoint(nothing_imputed, (;)) +
              logpdf(Normal(0.5, 1.0), 0.7) +
              logpdf(Normal(0.5, 1.0), 1.0) +
              logpdf(Normal(0.5, 1.0), -0.4)
        #The reward in the data is part of the likelihood, and the imputed ones of the prior
        @test (@test_logs match_mode = :any loglikelihood(model, rewards)) ≈
            loglikelihood(nothing_imputed, (;)) + logpdf(Normal(0.5, 1.0), 1.0)
        #With the data complete, the environment doesn't run, with no warning, so the session is the same as one without it
        model = @test_logs session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=[0.7, 1.0, -0.4]),
            choices;
            environment=NoisyRewards(),
        )
        @test isempty(keys(rand(Xoshiro(1), model)))
        @test logjoint(model, (;)) ≈ logjoint(nothing_imputed, (;))
    end

    @testset "A missing observation is imputed from the prior of a FixedObservationsEnvironment" begin
        #The environment has the rewards of the data, so those that were recorded are given as they are
        rewards = (; reward=[1.0, ImputedMissingValue(), 0.0])
        choices = (; choice=[true, false, true])
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            rewards,
            choices;
            environment=FixedObservationsEnvironment(
                rewards; observation_priors=(; reward=Normal(0.5, 1.0))
            ),
            action_map=NameMap(),
        )
        imputed = @varname(timesteps[2].environment.reward.imputed)
        @test Set(keys(@test_logs match_mode = :any rand(Xoshiro(1), model))) ==
            Set([imputed])

        #Only the missing reward counts in the log density with its prior, beside the choices given it
        nothing_imputed = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=[1.0, 0.3, 0.0]),
            choices,
        )
        @test (@test_logs match_mode = :any logjoint(model, Dict(imputed => 0.3))) ≈
            logjoint(nothing_imputed, (;)) + logpdf(Normal(0.5, 1.0), 0.3)
    end

    @testset "A missing action that the environment doesn't receive is imputed without the environment, which gives the same log density" begin
        rewards = (; reward=[1.0, 0.3, 0.0])
        choices = (; choice=[true, ImputedMissingValue(), true])
        session_with(; keywords...) = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            rewards,
            choices;
            keywords...,
        )
        fixed_rewards = (;
            environment=FixedObservationsEnvironment(rewards), action_map=NameMap()
        )
        imputed = @varname(timesteps[2].choice.imputed)
        left_out = session_with(; fixed_rewards...)
        included = session_with(; fixed_rewards..., include_environment=true)
        for imputed_choice in (true, false)
            values = Dict(imputed => imputed_choice)
            expected = @test_logs match_mode = :any logjoint(session_with(), values)
            @test (@test_logs match_mode = :any logjoint(left_out, values)) == expected
            @test (@test_logs match_mode = :any logjoint(included, values)) ≈ expected
        end
        @test Set(keys(@test_logs match_mode = :any rand(Xoshiro(1), left_out))) ==
            Set(keys(@test_logs match_mode = :any rand(Xoshiro(1), included))) ==
            Set([imputed])

        #An environment whose rewards are random scores them the same for each choice, so the scores that are left out don't change how likely a choice is
        random_rewards = (;
            environment=FixedObservationsEnvironment(
                (; reward=fill(ImputedMissingValue(), 3));
                observation_priors=(; reward=Normal(0.5, 1.0)),
            ),
            action_map=NameMap(),
        )
        of_rewards = sum(reward -> logpdf(Normal(0.5, 1.0), reward), rewards.reward)
        for imputed_choice in (true, false)
            values = Dict(imputed => imputed_choice)
            @test (@test_logs match_mode = :any logjoint(
                session_with(; random_rewards..., include_environment=true), values
            )) ≈
                (@test_logs match_mode = :any logjoint(
                session_with(; random_rewards...), values
            )) + of_rewards
        end
    end

    @testset "An observation is imputed also when the data starts with a marker that it has no value yet" begin
        #The first reward isn't given yet, which the two markers say, and the last one is missing
        session_starting_with(marker) = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=[marker, 1.0, ImputedMissingValue()]),
            (; choice=[true, false, true]);
            environment=NoisyRewards(),
            save_cognitive_trajectories=SaveTrajectories(; inputs=SaveEverything()),
        )
        imputed = @varname(timesteps[3].environment.reward.imputed)
        for marker in (NoValue(), NoInitialValue())
            model = session_starting_with(marker)
            @test Set(keys(@test_logs match_mode = :any rand(Xoshiro(1), model))) ==
                Set([imputed])
            @test with_initial_timestep(
                (@test_logs match_mode = :any returned(model, Dict(imputed => -0.4))).saved_trajectories,
            ).observations[2:end] == [(; reward=marker), (; reward=1.0), (; reward=-0.4)]
        end

        #Neither marker is scored, so the log density is the same
        @test (@test_logs match_mode = :any logjoint(
            session_starting_with(NoInitialValue()), Dict(imputed => -0.4)
        )) ≈ (@test_logs match_mode = :any logjoint(
            session_starting_with(NoValue()), Dict(imputed => -0.4)
        ))
    end

    @testset "The observations in the data are scored against the environment, so a reward informs the missing choice before it" begin
        #The agent starts, so each reward follows the choice of its timestep
        rewards = (; reward=[1.0, 0.0, 1.0])
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            rewards,
            (; choice=[true, ImputedMissingValue(), true]);
            who_starts=AgentStarts(),
            environment=PaysForChoice(),
        )
        for imputed_choice in (true, false)
            nothing_imputed = session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                rewards,
                (; choice=[true, imputed_choice, true]);
                who_starts=AgentStarts(),
            )
            reward_scores =
                logpdf(Bernoulli(0.8), 1.0) +
                logpdf(Bernoulli(imputed_choice ? 0.8 : 0.2), 0.0) +
                logpdf(Bernoulli(0.8), 1.0)
            @test (@test_logs match_mode = :any logjoint(
                model, Dict(@varname(timesteps[2].choice.imputed) => imputed_choice)
            )) ≈ logjoint(nothing_imputed, (;)) + reward_scores
        end
    end

    @testset "A Deterministic observation in the data is scored as a point mass, so it must match, and can't be a symbol" begin
        #RewardsPreviousChoice gives the previous choice as the reward, and 0.5 before the first, so these rewards match
        matching = (; reward=[0.5, 1.0, 0.0])
        choices = (; choice=[true, false, ImputedMissingValue()])
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            matching,
            choices;
            environment=RewardsPreviousChoice(),
        )
        remake_session_without_environment = session_for_test(
            WithDefaultParameters(DistributionsJl()), SESSION_PARAMETERS, matching, choices
        )
        imputed = Dict(@varname(timesteps[3].choice.imputed) => true)
        @test (@test_logs match_mode = :any loglikelihood(model, imputed)) ≈
            loglikelihood(remake_session_without_environment, imputed)
        #A reward the environment couldn't have given makes the log density -Inf
        mismatching = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=[0.5, 0.0, 0.0]),
            choices;
            environment=RewardsPreviousChoice(),
        )
        @test (@test_logs match_mode = :any loglikelihood(mismatching, imputed)) == -Inf
        #A Deterministic with a symbol can't be scored, and a value in the data where the environment gives nothing is an error too
        @test_throws "A value in the data is scored against what the model gave for it, which is Deterministic(:win), of type Symbol. Only a number, a Bool, an array of them, or a NamedTuple of those can be scored as a point mass." logjoint(
            session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                (; reward=[1.0, ImputedMissingValue()]),
                (; choice=[true, false]);
                environment=GivesSymbol(),
            ),
            (;),
        )
        @test_throws "An environment model of type RewardsAfterFirstChoice gave no output reward on a timestep where the data has 1.0 for it." logjoint(
            session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                (; reward=[1.0, ImputedMissingValue()]),
                (; choice=[true, false]);
                environment=RewardsAfterFirstChoice(),
            ),
            (;),
        )
    end

    @testset "A Deterministic observation that is a vector or a NamedTuple is scored as a point mass too" begin
        #The session of a model with observations that the environment gives as it has them, which are those of the data unless others are given
        function session_with_fixed_observations(
            model, parameters, observations, actions; given=observations, keywords...
        )
            return session_for_test(
                model,
                parameters,
                observations,
                actions;
                environment=FixedObservationsEnvironment(given; keywords...),
                action_map=NameMap(),
                include_environment=true,
            )
        end

        #Two vectors that match add nothing to the log density, also when the data has integers for the same numbers, and one that differs in an element makes it -Inf
        vector_model = VectorAttributes(DistributionsJl())
        vector_parameters = (; learning_rates=[0.2, 0.3, 0.4], noise=0.2)
        rewards = (; rewards=[[1.0, 0.0, 0.5], [0.0, 1.0, 1.0]])
        ratings = (; choice=[1, 3], ratings=[[0.6, 0.4, 0.5], [0.5, 0.6, 0.7]])
        of_the_actions = logjoint(
            session_for_test(vector_model, vector_parameters, rewards, ratings), (;)
        )
        @test logjoint(
            session_with_fixed_observations(
                vector_model, vector_parameters, rewards, ratings
            ),
            (;),
        ) ≈ of_the_actions
        @test logjoint(
            session_with_fixed_observations(
                vector_model,
                vector_parameters,
                (; rewards=[[1, 0, 1], [0, 1, 1]]),
                ratings;
                given=(; rewards=[[1.0, 0.0, 1.0], [0.0, 1.0, 1.0]]),
            ),
            (;),
        ) ≈ logjoint(
            session_for_test(
                vector_model,
                vector_parameters,
                (; rewards=[[1.0, 0.0, 1.0], [0.0, 1.0, 1.0]]),
                ratings,
            ),
            (;),
        )
        @test logjoint(
            session_with_fixed_observations(
                vector_model,
                vector_parameters,
                rewards,
                ratings;
                given=(; rewards=[[1.0, 0.0, 0.5], [0.0, 1.0, 0.9]]),
            ),
            (;),
        ) == -Inf

        #A vector that is missing is imputed from its prior, beside one that is scored as a point mass
        with_missing_rewards = (; rewards=[[1.0, 0.0, 0.5], ImputedMissingValue()])
        prior = MvNormal([0.5, 0.5, 0.5], 0.25 * I)
        imputed = @varname(timesteps[2].environment.rewards.imputed)
        model = session_with_fixed_observations(
            vector_model,
            vector_parameters,
            with_missing_rewards,
            ratings;
            observation_priors=(; rewards=prior),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([imputed])
        @test logjoint(model, Dict(imputed => [0.0, 1.0, 1.0])) ≈
            of_the_actions + logpdf(prior, [0.0, 1.0, 1.0])

        #A reward and a cue together, in a NamedTuple
        feedback_model = NamedTupleAttributes(DistributionsJl())
        feedback_parameters = (; learning_rate=0.3, inverse_temperature=2.0, rate=2.0)
        feedback = (; feedback=[(; reward=true, cue=0.4), (; reward=false, cue=0.6)])
        responses = (; response=[(; choice=1, time=0.4), (; choice=2, time=0.7)])
        @test logjoint(
            session_with_fixed_observations(
                feedback_model, feedback_parameters, feedback, responses
            ),
            (;),
        ) ≈ logjoint(
            session_for_test(feedback_model, feedback_parameters, feedback, responses), (;)
        )
        @test logjoint(
            session_with_fixed_observations(
                feedback_model,
                feedback_parameters,
                feedback,
                responses;
                given=(; feedback=[(; reward=true, cue=0.4), (; reward=true, cue=0.6)]),
            ),
            (;),
        ) == -Inf
    end

    @testset "save_environment_trajectories saves the environment's record under environment, and makes it run" begin
        #With nothing missing, the environment runs only because its trajectories are saved, and its scores of the rewards are added
        rewards = (; reward=[0.5, 1.0, 0.0])
        choices = (; choice=[true, false, true])
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            rewards,
            choices;
            environment=RewardsPreviousChoice(),
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
            save_environment_trajectories=SaveTrajectories(;
                states=:n_timesteps, outputs=:reward, output_distributions=:reward
            ),
        )
        saved = returned(model, (;)).saved_trajectories
        @test saved isa SessionTrajectories
        @test keys(saved.environment) ==
            (:states, :observations, :actions, :observation_distributions)
        @test with_initial_timestep(saved).environment.states ==
            [(; n_timesteps=t) for t in 0:3]
        @test with_initial_timestep(saved).environment.observations ==
            [(; reward=NoInitialValue()); [(; reward) for reward in rewards.reward]]
        @test with_initial_timestep(saved).environment.actions == fill((;), 4)
        @test with_initial_timestep(saved).environment.observation_distributions == [
            (; reward=NoInitialValue())
            [(; reward=Deterministic(reward)) for reward in rewards.reward]
        ]
        #The rewards all match, so the log density is that of the session without the environment
        @test logjoint(model, (;)) ≈ logjoint(
            session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                rewards,
                choices,
            ),
            (;),
        )
        #A session whose environment doesn't run has an empty record of it, and one without an environment has none
        not_running = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            rewards,
            choices;
            environment=RewardsPreviousChoice(),
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        @test with_initial_timestep(returned(not_running, (;)).saved_trajectories).environment ==
            (;
            states=fill((;), 4),
            observations=fill((;), 4),
            actions=fill((;), 4),
            observation_distributions=fill((;), 4),
        )
        @test returned(
            session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                rewards,
                choices,
            ),
            (;),
        ).saved_trajectories.environment === NoEnvironment()
        #With timestep 0 left out, the environment's record has one element per timestep too
        from_first = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            rewards,
            choices;
            environment=RewardsPreviousChoice(),
            save_cognitive_trajectories=SaveTrajectories(;
                states=:expected_reward, save_initial_timestep=false
            ),
            save_environment_trajectories=SaveTrajectories(; states=:n_timesteps),
        )
        @test returned(from_first, (;)).saved_trajectories.environment.states ==
            [(; n_timesteps=t) for t in 1:3]
    end

    @testset "The stopping criterion ends a session where it is met, and while the data continues the parameters can't give that" begin
        rewards = (; reward=fill(ImputedMissingValue(), 5))
        choices = (; choice=fill(ImputedMissingValue(), 5))
        #A predictive session, where nothing is data, ends when the environment has ended, with what it saved until then
        predictive = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            rewards,
            choices;
            environment=EndsAfterPulls(),
            environment_parameters=(; last_pull=3),
            save_cognitive_trajectories=SaveTrajectories(;
                states=:expected_reward, outputs=:choice
            ),
            save_environment_trajectories=SaveTrajectories(; states=:pulls),
        )
        values = @test_logs match_mode = :any rand(Xoshiro(1), predictive)
        @test Set(keys(values)) == Set([@varname(timesteps[t].choice.imputed) for t in 1:3])
        saved = @test_logs match_mode = :any returned(predictive, values).saved_trajectories
        @test length(saved.states) == 3 && length(saved.actions) == 3
        @test with_initial_timestep(saved).environment.states == [(; pulls=t) for t in 0:3]
        @test saved.timestep_sizes == [1, 1, 1]
        #A cognitive model's criterion ends it too: with every reward 1, it is sure after two timesteps, so a third never runs
        sure = session_for_test(
            StopsWhenSure(),
            (; learning_rate=0.5, inverse_temperature=2.0, sure=0.8),
            rewards,
            choices;
            environment=EndsAfterPulls(),
            environment_parameters=(; last_pull=10),
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        saved_sure = @test_logs match_mode = :any returned(sure, rand(Xoshiro(1), sure)).saved_trajectories
        @test [
            state.expected_reward for state in with_initial_timestep(saved_sure).states
        ] == [0.5, 0.75, 0.875]
        #With every value in the data, the environment isn't included, so its criterion isn't checked, and every timestep runs
        fitted = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=fill(1.0, 5)),
            (; choice=fill(true, 5));
            environment=EndsAfterPulls(),
            environment_parameters=(; last_pull=3),
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        @test length(
            with_initial_timestep(returned(fitted, (;)).saved_trajectories).states
        ) == 6
        #With the environment included, a criterion met while the data continues counts as parameters that turned invalid:
        #the log density is -Inf, the session ends there, and its flag is false, also for a model that can't set it
        ends_early = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=fill(1.0, 5)),
            (; choice=fill(true, 5));
            environment=EndsAfterPulls(),
            environment_parameters=(; last_pull=3),
            include_environment=true,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        @test logjoint(ends_early, (;)) == -Inf
        ended = returned(ends_early, (;)).saved_trajectories
        @test ended.parameters_valid === false && ended.n_timesteps == 3
        @test length(ended.states) == 3
        #A criterion that is met already before the first timestep is an error, with data and without
        ends_before_first = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=fill(1.0, 2)),
            (; choice=fill(true, 2));
            environment=EndsAfterPulls(),
            environment_parameters=(; last_pull=0),
            include_environment=true,
        )
        @test_throws "The stopping criterion of an environment model of type EndsAfterPulls is already met before the first timestep, so no timestep can run" logjoint(
            ends_before_first, (;)
        )
        without_data = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=fill(SimulatedMissingValue(), 2)),
            (; choice=fill(SimulatedMissingValue(), 2));
            environment=EndsAfterPulls(),
            environment_parameters=(; last_pull=0),
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        @test_throws ArgumentError rand(Xoshiro(1), without_data)
        #Also for the cognitive model's criterion: sure at 0.4, it is sure already with its initial expected reward of 0.5
        sure_already = session_for_test(
            StopsWhenSure(),
            (; learning_rate=0.5, inverse_temperature=2.0, sure=0.4),
            rewards,
            choices;
            environment=EndsAfterPulls(),
            environment_parameters=(; last_pull=10),
        )
        @test_throws "The stopping criterion of a cognitive model of type StopsWhenSure is already met" rand(
            Xoshiro(1), sure_already
        )
        #No timestep runs, so a model that can't run another timestep isn't asked to: the error is the session's, not the
        #environment's
        throws_after = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=fill(1.0, 2)),
            (; choice=fill(true, 2));
            environment=ThrowsAfterPulls(),
            environment_parameters=(; last_pull=0),
            include_environment=true,
        )
        @test_throws ArgumentError logjoint(throws_after, (;))
        #The flag is a Bool, also for a model that can't set it, since a criterion can make the parameters invalid
        @test returned(fitted, (;)).saved_trajectories.parameters_valid === true
        #Met after the data, the session runs as the data says
        @test length(
            with_initial_timestep(
                returned(
                    session_for_test(
                        WithDefaultParameters(DistributionsJl()),
                        SESSION_PARAMETERS,
                        (; reward=fill(1.0, 3)),
                        (; choice=fill(true, 3));
                        environment=EndsAfterPulls(),
                        environment_parameters=(; last_pull=3),
                        include_environment=true,
                        save_cognitive_trajectories=SaveTrajectories(;
                            states=:expected_reward
                        ),
                    ),
                    (;),
                ).saved_trajectories,
            ).states,
        ) == 4
    end

    @testset "An environment which samples within a timestep has its variables under the timestep" begin
        model = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=fill(ImputedMissingValue(), 2)),
            (; choice=[true, false]);
            environment=DriftingRewards(),
            save_cognitive_trajectories=SaveTrajectories(; inputs=SaveEverything()),
        )
        values = @test_logs match_mode = :any rand(Xoshiro(1), model)
        @test Set(keys(values)) == Set([
            @varname(timesteps[1].environment.drift),
            @varname(timesteps[2].environment.drift),
        ])
        #What it gives from them is what the model observes
        drifts = Dict(
            @varname(timesteps[1].environment.drift) => 0.25,
            @varname(timesteps[2].environment.drift) => -0.5,
        )
        @test with_initial_timestep(
            (@test_logs match_mode = :any returned(model, drifts)).saved_trajectories
        ).observations[2:end] == [(; reward=0.75), (; reward=0.25)]
        #With every reward in the data, it doesn't run, so there are no drifts, and the session is the same as one without it
        complete = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=[1.0, 0.0]),
            (; choice=[true, false]);
            environment=DriftingRewards(),
        )
        @test isempty(keys(rand(Xoshiro(1), complete)))
        @test logjoint(complete, (;)) ≈ logjoint(
            session_for_test(
                WithDefaultParameters(DistributionsJl()),
                SESSION_PARAMETERS,
                (; reward=[1.0, 0.0]),
                (; choice=[true, false]),
            ),
            (;),
        )
    end

    @testset "A model which samples within a timestep has a variable for each timestep" begin
        model = session_for_test(
            NoisySessionModel(),
            (; noise_scale=1.0),
            (; reward=[1.0, 0.0, 1.0]),
            (; choice=[0.2, 0.4, 0.6]);
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        values = @test_logs match_mode = :any rand(Xoshiro(1), model)
        @test Set(keys(values)) == Set([
            @varname(timesteps[1].noise),
            @varname(timesteps[2].noise),
            @varname(timesteps[3].noise),
        ])
        noises = Dict(@varname(timesteps[t].noise) => 0.1 * t for t in 1:3)
        V = 0.5
        expected = 0.0
        for t in 1:3
            V = V + 0.5 * ([1.0, 0.0, 1.0][t] - V) + 0.1 * t
            expected +=
                logpdf(Normal(0, 1), 0.1 * t) + logpdf(Normal(V, 1.0), [0.2, 0.4, 0.6][t])
        end
        @test (@test_logs match_mode = :any logjoint(model, noises)) ≈ expected
        @test (@test_logs match_mode = :any returned(model, noises)).saved_trajectories.states[end].expected_reward ≈
            V
    end

    @testset "NoValue in the data or from the model isn't scored, and both get the timestep sizes" begin
        #The model acts on even timesteps, and the data has NoValue on the odd ones
        actions = (; choice=[NoValue(), true, NoValue(), false])
        model = session_for_test(
            ActsEverySecondTimestep(),
            (; probability=0.7),
            (;),
            actions;
            timestep_sizes=[0.5, 1.0, 1.5, 2.0],
            save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
        )
        @test logjoint(model, (;)) ≈
            logpdf(Bernoulli(0.7), true) + logpdf(Bernoulli(0.7), false)
        trajectories = returned(model, (;)).saved_trajectories
        @test with_initial_timestep(trajectories).actions[2:end] == [
            (; choice=NoValue()), (; choice=true), (; choice=NoValue()), (; choice=false)
        ]
        @test [
            state.timestep_size for
            state in with_initial_timestep(trajectories).states[2:end]
        ] == [0.5, 1.0, 1.5, 2.0]
        @test with_initial_timestep(trajectories).observations == fill((;), 5)
        #The data can also have NoValue where the model acts, which isn't scored either
        @test logjoint(
            session_for_test(
                ActsEverySecondTimestep(),
                (; probability=0.7),
                (;),
                (; choice=[NoValue(), NoValue(), NoValue(), false]),
            ),
            (;),
        ) ≈ logpdf(Bernoulli(0.7), false)
        #An action that is never in the data of a session scores nothing, also when the model never took it
        @test logjoint(
            session_for_test(
                ActsEverySecondTimestep(),
                (; probability=0.7),
                (;),
                (; choice=[NoValue(), NoValue(), NoValue(), NoValue()]),
            ),
            (;),
        ) == 0
        @test logjoint(
            session_for_test(
                ActsEverySecondTimestep(), (; probability=0.7), (;), (; choice=[NoValue()])
            ),
            (;),
        ) == 0
        #An action in the data where the model took none is an error
        @test_throws "A cognitive model of type ActsEverySecondTimestep gave no output choice on a timestep where the data has true for it." logjoint(
            session_for_test(
                ActsEverySecondTimestep(),
                (; probability=0.7),
                (;),
                (; choice=[true, true, false, false]),
            ),
            (;),
        )
        #The sizes of the timesteps are returned with what is saved
        @test isequal(
            with_initial_timestep(trajectories).timestep_sizes,
            [NoInitialValue(), 0.5, 1.0, 1.5, 2.0],
        )
        #With a single size, every timestep gets it
        @test [
            state.timestep_size for state in with_initial_timestep(
                returned(
                    session_for_test(
                        ActsEverySecondTimestep(),
                        (; probability=0.7),
                        (;),
                        actions;
                        timestep_sizes=0.25,
                        save_cognitive_trajectories=SaveTrajectories(;
                            states=:timestep_size
                        ),
                    ),
                    (;),
                ).saved_trajectories,
            ).states[2:end]
        ] == fill(0.25, 4)
    end

    @testset "A session whose models leave outputs out with no_output is the same as one whose models give NoValue for them: its log density and gradient, its variables and what it saves" begin
        DynamicPPL = Turing.DynamicPPL
        cognitive_parameters = (; learning_rate=0.3, inverse_temperature=2.0, noise=0.5)
        environment_parameters = (; reward_probability=0.8, noise=0.2, bonus_size=0.5)

        #The log density and its gradient at given values of the variables, as a sampler evaluates them
        function log_density_and_gradient_of(model, x)
            log_density_function = DynamicPPL.LogDensityFunction(
                model, DynamicPPL.getlogjoint_internal; adtype=AutoForwardDiff()
            )
            return DynamicPPL.LogDensityProblems.logdensity_and_gradient(
                log_density_function, x
            )
        end

        for (cognitive_left_out, environment_left_out) in (
            (2, 3),
            ((; choice=2, confidence=3), (; bonus=3)),
            ((; choice=2, confidence=3, report=2), (; reward=2, cue=3, bonus=2)),
        )
            model = LeavesOutputsOut(ManyAttributes(DistributionsJl()), cognitive_left_out)
            environment = LeavesOutputsOutEnvironment(
                ManyAttributesEnvironment(DistributionsJl()), environment_left_out
            )

            #Six timesteps, with NoValue in the data where an output is left out
            simulation = simulate_session(
                model,
                environment;
                n_steps=6,
                cognitive_parameters,
                environment_parameters,
                who_starts=EnvironmentStarts(),
                rng=Xoshiro(3),
                save_cognitive_trajectories=SaveTrajectories(;
                    inputs=SaveEverything(), outputs=SaveEverything()
                ),
            )
            columns(rows, names) =
                NamedTuple{names}(map(name -> Any[row[name] for row in rows], names))
            observations = columns(simulation.observations, (:reward, :cue, :bonus))
            actions = columns(simulation.actions, (:choice, :confidence, :report))

            #A confidence that is missing where it is given, and all that can be imputed missing on the timesteps where it is left out
            for with_missing in ((;), (; confidence=(1, 3, 6), report=(4, 5, 6)))
                for (name, timesteps) in pairs(with_missing), t in timesteps
                    actions[name][t] = missing
                end

                #The session with each way of leaving an output out
                sessions = map((
                    (model, environment),
                    (
                        GivesNoValueInstead(model),
                        GivesNoValueInsteadEnvironment(environment),
                    ),
                )) do (cognitive_model, environment_model)
                    session_for_test(
                        cognitive_model,
                        cognitive_parameters,
                        observations,
                        actions;
                        environment=environment_model,
                        include_environment=true,
                        environment_parameters,
                        save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
                        save_environment_trajectories=SaveTrajectories(SaveEverything()),
                    )
                end
                values = map(session -> rand(Xoshiro(1), session), sessions)
                @test keys(first(values)) == keys(last(values))
                @test isequal(first(values), last(values))
                @test isempty(keys(first(values))) == isempty(with_missing)

                #The log density and its gradient
                x = collect(range(0.1, 0.9; length=length(keys(first(values)))))
                @test isfinite(logjoint(first(sessions), first(values)))
                @test logjoint(first(sessions), first(values)) ==
                    logjoint(last(sessions), first(values))
                if !isempty(x)
                    @test log_density_and_gradient_of(first(sessions), x) ==
                        log_density_and_gradient_of(last(sessions), x)
                end

                #What is saved, with NoValue for the outputs that are left out, and for their distributions
                saved, saved_of_other = map(
                    session -> returned(session, first(values)).saved_trajectories, sessions
                )
                for trajectory in (:states, :observations, :actions, :action_distributions)
                    @test isequal(
                        collect(getproperty(saved, trajectory)),
                        collect(getproperty(saved_of_other, trajectory)),
                    )
                end
                for trajectory in
                    (:states, :observations, :actions, :observation_distributions)
                    @test isequal(
                        collect(getproperty(saved.environment, trajectory)),
                        collect(getproperty(saved_of_other.environment, trajectory)),
                    )
                end
                @test saved.actions[6].confidence === NoValue()
                @test saved.action_distributions[6].confidence === NoValue()
            end
        end
    end

    @testset "A missing value of an output that is left out with no_output has no variable, also with more outputs than have a method with a statement for each" begin
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        for n_ratings in (2, extension.MOST_VALUES_WRITTEN_OUT + 1)
            model = ManyRatings{n_ratings}()
            names = rating_names(model)

            #Every rating is missing on both timesteps, and the model leaves out the first and the last on the second
            actions = NamedTuple{names}(ntuple(_ -> [missing, missing], n_ratings))
            for (impute_missing_actions, marker) in
                ((true, NoValue()), (false, UnimputedMissingValue()))
                session = session_for_test(
                    model,
                    (; mean_rating=0.5),
                    (;),
                    actions;
                    impute_missing_actions,
                    save_cognitive_trajectories=SaveTrajectories(;
                        outputs=SaveEverything()
                    ),
                )
                values = rand(Xoshiro(1), session)
                expected_variables = if impute_missing_actions
                    vcat(
                        ["timesteps[1].$name.imputed" for name in names],
                        ["timesteps[2].$name.imputed" for name in names[2:(end - 1)]],
                    )
                else
                    String[]
                end
                @test Set(string.(keys(values))) == Set(expected_variables)
                last_actions = returned(session, values).saved_trajectories.actions[2]
                @test first(last_actions) === last(last_actions) === marker
                @test n_ratings == 2 ||
                    (last_actions[2] isa Float64) == impute_missing_actions
            end
        end
    end

    @testset "A value in the data for an output that is left out with no_output is an error" begin
        rewards = (; reward=[true, false, true, true])
        for left_out in (2, (; choice=2))
            model = LeavesOutputsOut(Baseline(DistributionsJl()), left_out)
            session(choice) =
                session_for_test(model, SESSION_PARAMETERS, rewards, (; choice))
            @test isfinite(logjoint(session([true, NoValue(), false, NoValue()]), (;)))
            @test_throws "gave no output choice on a timestep where the data has true for it." logjoint(
                session([true, true, false, NoValue()]), (;)
            )
        end
        environment = LeavesOutputsOutEnvironment(BaselineEnvironment(DistributionsJl()), 2)
        @test_throws "gave no output reward on a timestep where the data has false for it." logjoint(
            session_for_test(
                Baseline(DistributionsJl()),
                SESSION_PARAMETERS,
                rewards,
                (; choice=[true, true, false, true]);
                environment,
                include_environment=true,
                environment_parameters=(; reward_probability=0.8),
            ),
            (;),
        )
    end

    @testset "A session whose model leaves out every output together, with one flag, calls nothing whose type the compiler doesn't know in its log density" begin
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        DynamicPPL = Turing.DynamicPPL

        #Three outputs, left out on every second timestep, which is missing or NoValue in the data, with the environment in the session, and a confidence that is imputed
        function session_with(n_timesteps, value_left_out)
            column(value) = Any[isodd(t) ? value : value_left_out for t in 1:n_timesteps]
            confidence = column(0.6)
            confidence[3] = missing
            return session_for_test(
                LeavesOutputsOut(ManyAttributes(DistributionsJl()), 2),
                (; learning_rate=0.3, inverse_temperature=2.0, noise=0.5),
                (;
                    reward=fill(true, n_timesteps),
                    cue=fill(0.2, n_timesteps),
                    bonus=fill(0.1, n_timesteps),
                ),
                (; choice=column(true), confidence, report=column(1.0));
                environment=ManyAttributesEnvironment(DistributionsJl()),
                include_environment=true,
                environment_parameters=(;
                    reward_probability=0.8, noise=0.2, bonus_size=0.5
                ),
            )
        end
        for value_left_out in (NoValue(), missing)
            session = session_with(4, value_left_out)
            log_density_function = DynamicPPL.LogDensityFunction(
                session, DynamicPPL.getlogjoint_internal
            )
            result = JET.report_opt(
                DynamicPPL.LogDensityProblems.logdensity,
                (typeof(log_density_function), Vector{Float64});
                target_modules=(CognitiveModeling, extension),
            )
            @test isempty(JET.get_reports(result))
        end
    end

    @testset "A session whose parameters turn invalid gives a log density of -Inf, ends before that timestep, and scores nothing" begin
        actions = (; choice=[0.2, 0.4, 0.6, 0.8, 1.0])
        saving_states = SaveTrajectories(; states=:expected_reward)
        rejecting(learning_rate; keywords...) = session_for_test(
            RejectsHighExpectedReward(),
            (; learning_rate),
            SESSION_REWARDS,
            actions;
            save_cognitive_trajectories=saving_states,
            keywords...,
        )
        #With a learning rate of 0.95 and the rewards 1, 0, 1, 1, the expected reward is above 0.99 on the fourth timestep
        turning_invalid = rejecting(0.95)
        @test logjoint(turning_invalid, (;)) == -Inf
        saved = returned(turning_invalid, (;)).saved_trajectories
        @test saved.parameters_valid === false && saved.n_timesteps == 3
        @test [state.expected_reward for state in with_initial_timestep(saved).states] ≈ [0.5, 0.975, 0.04875, 0.9524375]
        #With a learning rate of 1.5, on the first timestep, which leaves only timestep 0
        first_invalid = rejecting(1.5)
        @test logjoint(first_invalid, (;)) == -Inf
        @test with_initial_timestep(returned(first_invalid, (;)).saved_trajectories).states ==
            [(; expected_reward=0.5)]
        @test returned(first_invalid, (;)).saved_trajectories.n_timesteps == 0
        #Valid parameters score every action
        valid = rejecting(0.3)
        @test returned(valid, (;)).saved_trajectories.parameters_valid === true
        @test returned(valid, (;)).saved_trajectories.n_timesteps == 5
        expected_rewards = accumulate(
            (V, reward) -> V + 0.3 * (reward - V), SESSION_REWARDS.reward; init=0.5
        )
        @test logjoint(valid, (;)) ≈
            sum(logpdf.(Normal.(expected_rewards, 1.0), actions.choice))
        #A model that never sets it gives true, as a Bool, since a stopping criterion can make the parameters invalid
        @test returned(session_for_test(), (;)).saved_trajectories.parameters_valid === true
        #An action imputed before the timestep that turned invalid is a variable, and one after it isn't
        imputing = session_for_test(
            RejectsHighExpectedReward(),
            (; learning_rate=0.95),
            SESSION_REWARDS,
            (; choice=[0.2, ImputedMissingValue(), 0.6, 0.8, ImputedMissingValue()]),
        )
        @test keys(rand(Xoshiro(1), imputing)) == [@varname(timesteps[2].choice.imputed)]
        #Other errors get through
        @test_throws "gave no output" logjoint(
            session_for_test(
                ActsEverySecondTimestep(), (; probability=0.7), (;), (; choice=[true, true])
            ),
            (;),
        )
    end

    @testset "Evaluating a session only allocates the distributions it keeps, so each timestep is compiled with its types known" begin
        session_with(n_timesteps) = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=repeat([1.0, 0.0], n_timesteps ÷ 2)),
            (; choice=repeat([true, false], n_timesteps ÷ 2)),
        )
        short_session = session_with(10_000)
        long_session = session_with(20_000)
        logjoint(short_session, (;))
        logjoint(long_session, (;))
        #Doubling the timesteps only adds the vector of the distributions of the actions to condition on, about 23 bytes per timestep.
        #When the names of the actions to condition on reached the timesteps as a plain tuple, it was about 1500 bytes, and each timestep was a hundred times slower
        extra_bytes =
            @allocated(logjoint(long_session, (;))) -
            @allocated(logjoint(short_session, (;)))
        @test extra_bytes <= 40 * 10_000
        #The same holds for a column which can hold an ImputedMissingValue, since the rows and the imputed values have the type of their column
        union_session_with(n_timesteps) = session_for_test(
            WithDefaultParameters(DistributionsJl()),
            SESSION_PARAMETERS,
            (; reward=repeat([1.0, 0.0], n_timesteps ÷ 2)),
            (; choice=Vector{Union{Missing,Bool}}(repeat([true, false], n_timesteps ÷ 2))),
        )
        short_union = union_session_with(10_000)
        long_union = union_session_with(20_000)
        logjoint(short_union, (;))
        logjoint(long_union, (;))
        @test @allocated(logjoint(long_union, (;))) -
              @allocated(logjoint(short_union, (;))) <= 40 * 10_000
    end

    @testset "It can be sampled as a submodel, and returned gives the states for each sample, also an initial state which is fitted" begin
        session_info = SessionInfo(
            StartsFromParameter(),
            SESSION_REWARDS,
            SESSION_CHOICES;
            who_starts=EnvironmentStarts(),
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        Turing.@model function fit_one_session(session_info)
            learning_rate ~ Beta(2, 2)
            inverse_temperature ~ LogNormal(0, 0.5)
            initial_value ~ Beta(2, 2)
            session ~ to_submodel(
                prefix(
                    turing_behavioral_session(
                        session_info, (; learning_rate, inverse_temperature, initial_value)
                    ),
                    @varname(session),
                ),
                false,
            )
            return session
        end
        model = fit_one_session(session_info)
        chain = sample(Xoshiro(1), model, NUTS(), 100; progress=false)
        @test size(chain, 1) == 100
        @test Set(Turing.FlexiChains.parameters(chain)) == Set([
            @varname(learning_rate), @varname(inverse_temperature), @varname(initial_value)
        ])
        trajectories = returned(model, chain)
        @test length(trajectories) == 100
        #Timestep 0 has the initial state of each sample
        @test length(with_initial_timestep(trajectories[1].saved_trajectories).states) == 6
        initial_value = chain[@varname(initial_value)][1]
        @test with_initial_timestep(trajectories[1].saved_trajectories).states[1] ==
            (; expected_reward=initial_value)
        @test with_initial_timestep(trajectories[1].saved_trajectories).states[2].expected_reward ≈
            initial_value + chain[@varname(learning_rate)][1] * (1.0 - initial_value)
    end
end

@testset "A variable that a model samples within a timestep on some timesteps only, chosen by its state, gives the samples different variables, so that a sampler can't start" begin
    session_info = SessionInfo(
        NoisyWhenExpectingHighReward(),
        (; reward=fill(1.0, 4)),
        (; choice=[0.6, 0.7, 0.8, 0.9]);
        who_starts=EnvironmentStarts(),
    )
    #A low learning rate never takes the expected reward above 0.6, and a higher one does so on every timestep
    @test isempty(
        keys(
            rand(
                Xoshiro(1), turing_behavioral_session(session_info, (; learning_rate=0.05))
            ),
        ),
    )
    @test length(
        keys(
            rand(Xoshiro(1), turing_behavioral_session(session_info, (; learning_rate=0.5)))
        ),
    ) == 4
    #A prior which keeps the learning rate low gives a first draw without the noise, which Turing.jl takes the variables
    #from, so sampling from a higher learning rate fails
    @model function fit(session_info)
        learning_rate ~ truncated(Normal(0.01, 0.001), 0, 1)
        session ~
        to_submodel(turing_behavioral_session(session_info, (; learning_rate)), false)
        return session
    end
    @test_throws KeyError sample(
        Xoshiro(1),
        fit(session_info),
        NUTS(),
        10;
        progress=false,
        initial_params=InitFromParams((; learning_rate=0.9)),
    )
end

@testset "A variable that a model samples within a timestep only when its parameters say so has no density in the samples that don't sample it, so that a sampler which starts gives a wrong posterior without an error" begin
    session_info = SessionInfo(
        NoisyWhenInattentive(),
        (; reward=fill(1.0, 4)),
        (; choice=[0.4, 0.6, 0.5, 0.5]);
        who_starts=EnvironmentStarts(),
    )
    @model function fit(session_info)
        attention ~ Uniform(0, 1)
        session ~ to_submodel(turing_behavioral_session(session_info, (; attention)), false)
        return session
    end
    model = fit(session_info)
    #The noise of every timestep, under its names, from a session with low attention
    noise_names = collect(
        keys(rand(Xoshiro(1), turing_behavioral_session(session_info, (; attention=0.2))))
    )
    @test length(noise_names) == 4
    with_noise(attention, noise) =
        Dict(@varname(attention) => attention, (name => noise for name in noise_names)...)
    #With low attention the noise is scored, and with high attention it isn't sampled, so nothing holds its values
    @test logjoint(model, with_noise(0.2, 0.0)) != logjoint(model, with_noise(0.2, 3.0))
    @test logjoint(model, with_noise(0.8, 0.0)) == logjoint(model, with_noise(0.8, 3.0))
    #Sampling starts when the first draw, which Turing.jl takes the variables from, has the noise. The sampler then moves
    #the noise freely in the samples with high attention, after which samples with low attention are unlikely, so it stays
    #among those with high attention: the attention is almost never below 0.5, where about half of the samples belong
    chain = nothing
    for seed in 1:20
        Random.seed!(seed)
        chain = try
            sample(
                Xoshiro(seed),
                model,
                NUTS(),
                400;
                progress=false,
                initial_params=InitFromParams(with_noise(0.2, 0.0)),
            )
        catch error
            error isa KeyError || rethrow()
            nothing
        end
        chain === nothing || break
    end
    @test chain !== nothing
    @test count(<(0.5), vec(chain[@varname(attention)])) < 40
end
