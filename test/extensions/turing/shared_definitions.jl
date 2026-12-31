#Models, tables and functions that more than one test file of the Turing.jl extension uses, so that each file runs on its own
#after this one. They are in the order of the files that they came from

### FROM turing_behavioral_session.jl ###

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

#Gives rewards around a level, its state, which rises by its parameter with every choice of true that it receives
struct RewardsAroundRisingLevel <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::RewardsAroundRisingLevel, context::InitializationContext
)
    return (; level=zero(context.parameters.rise))
end
function CognitiveModeling.timestep_model(
    environment::RewardsAroundRisingLevel, context::ModelContext
)
    choice = context.input.choice
    rise = context.parameters.rise
    level =
        context.previous_state.level +
        (choice isa AbstractNoValue ? zero(rise) : rise * choice)
    return ModelOutput((; reward=Normal(level, 1.0)), (; level))
end
function CognitiveModeling.attribute_names(environment::RewardsAroundRisingLevel)
    return ModelAttributes(;
        parameters=:rise, states=:level, inputs=:choice, outputs=:reward
    )
end

#The level of a RewardsAroundRisingLevel after each timestep of a session, by hand: when it starts, it receives the choice of the timestep before, and nothing on the first timestep, and when the agent starts, the choice of the timestep
function levels_by_hand(choices, rise, who_starts)
    level = 0.0
    levels = Float64[]
    for t in eachindex(choices)
        if who_starts isa AgentStarts
            level += rise * choices[t]
        elseif t > 1
            level += rise * choices[t - 1]
        end
        push!(levels, level)
    end
    return levels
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
        choices[t] isa ImputedValue || (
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

### FROM full_model.jl ###

### MODELS FOR THE TESTS ###
#A parameter model of its own: one learning rate for every session, and an inverse temperature for each
struct SharedLearningRate <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::SharedLearningRate, sessions_info::MultipleSessionsInfo
)
    learning_rate ~ Beta(2, 2)
    inverse_temperature ~
    filldist(LogNormal(0, 0.5), CognitiveModeling.n_sessions(sessions_info))
    return ParametersModelOutput((;
        learning_rate=fill(learning_rate, CognitiveModeling.n_sessions(sessions_info)),
        inverse_temperature,
    ))
end

#A parameter model of its own which takes the sessions of a new table: it samples the inverse temperature of each session with the function that names the values after the numbers of the sessions, and says that it does
struct NumbersItsSessions <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::NumbersItsSessions, sessions_info::MultipleSessionsInfo
)
    n_sessions = CognitiveModeling.n_sessions(sessions_info)
    inverse_temperature ~ to_submodel(
        CognitiveModeling.turing_variable_per_session(
            fill(LogNormal(0, 0.5), n_sessions), sessions_info
        ),
        false,
    )
    return ParametersModelOutput((;
        learning_rate=fill(0.3, n_sessions), inverse_temperature
    ))
end
CognitiveModeling.supports_new_tables(::NumbersItsSessions) = true

#A parameter model of its own which also computes something beside the parameters: the mean of the inverse temperatures
#of the sessions, and each of them doubled
struct SharedLearningRateWithMean <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::SharedLearningRateWithMean, sessions_info::MultipleSessionsInfo
)
    learning_rate ~ Beta(2, 2)
    inverse_temperature ~
    filldist(LogNormal(0, 0.5), CognitiveModeling.n_sessions(sessions_info))
    return ParametersModelOutput(
        (;
            learning_rate=fill(learning_rate, CognitiveModeling.n_sessions(sessions_info)),
            inverse_temperature,
        );
        additional_output=(;
            mean_inverse_temperature=sum(inverse_temperature) / length(inverse_temperature),
            doubled_inverse_temperature=2 .* inverse_temperature,
        ),
    )
end

#A downstream model of its own which samples nothing and returns what it was given, so that the tests see what a full model passes on
struct ReturnsWhatItReceives <: AbstractDownstreamModel end
Turing.@model function CognitiveModeling.turing_downstream_model(
    ::ReturnsWhatItReceives,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    return (; sessions_info, parameters_model_output, saved_trajectories)
end

#Parameter models of their own which don't return what a parameter model must: the parameters in a NamedTuple alone, and
#a value of each parameter for two sessions, whatever the number of sessions
struct ReturnsParametersAlone <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::ReturnsParametersAlone, sessions_info::MultipleSessionsInfo
)
    n_sessions = CognitiveModeling.n_sessions(sessions_info)
    return (;
        learning_rate=fill(0.3, n_sessions), inverse_temperature=fill(2.0, n_sessions)
    )
end
struct GivesValuesForTwoSessions <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::GivesValuesForTwoSessions, sessions_info::MultipleSessionsInfo
)
    return ParametersModelOutput((;
        learning_rate=[0.3, 0.3], inverse_temperature=[2.0, 2.0]
    ))
end

#A downstream model of its own: a measurement for each session regressed on its last expected reward
struct MeasurementRegression{T} <: AbstractDownstreamModel
    measurements::T
end
Turing.@model function CognitiveModeling.turing_downstream_model(
    downstream_model::MeasurementRegression,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    slope ~ Normal(0, 1)
    last_expected_rewards = [
        saved.states[end].expected_reward for saved in saved_trajectories
    ]
    downstream_model.measurements ~ MvNormal(slope .* last_expected_rewards, 1.0)
    return slope
end

#A downstream model which counts how often it runs, and scores a measurement around the mean of what it reads from the trajectories of each session, such as a state that the sessions save
struct CountsItsRuns{F} <: AbstractDownstreamModel
    runs::Base.RefValue{Int}
    read_value::F
end
Turing.@model function CognitiveModeling.turing_downstream_model(
    downstream_model::CountsItsRuns,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    downstream_model.runs[] += 1
    values_of_sessions = map(downstream_model.read_value, saved_trajectories)
    noise ~ Exponential(1)
    0.5 ~ Normal(sum(values_of_sessions) / length(values_of_sessions), noise)
    return values_of_sessions
end

#An environment which gives a reward around a mean which is a parameter, so that the rewards in the data inform the mean
struct RewardsAroundMean <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::RewardsAroundMean, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    environment::RewardsAroundMean, context::ModelContext
)
    return ModelOutput((; reward=Normal(context.parameters.mean_reward, 1.0)))
end
function CognitiveModeling.attribute_names(environment::RewardsAroundMean)
    return ModelAttributes(;
        parameters=:mean_reward, states=(), inputs=:choice, outputs=:reward
    )
end

#The data of three sessions, as a table, where one choice wasn't recorded
const FULL_TABLE = (;
    id=["S1", "S1", "S1", "S2", "S2", "S3", "S3", "S3", "S3"],
    reward=[1.0, 0.0, 1.0, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0],
    choice=[true, false, true, false, true, true, true, missing, true],
)
const FULL_PRIORS = (; learning_rate=Beta(2, 2), inverse_temperature=LogNormal(0, 0.5))

#The same, where S1 and S3 each miss a reward, so that with an environment only they run it
const TWO_MISSING_REWARDS_TABLE = (;
    FULL_TABLE..., reward=[1.0, missing, 1.0, 0.0, 1.0, 1.0, missing, 0.0, 1.0]
)

#The three sessions of FULL_TABLE with a column that groups them: S1 and S3 in one group, and S2 in another
const GROUPED_FULL_TABLE = merge(
    FULL_TABLE, (; group=["a", "a", "a", "b", "b", "a", "a", "a", "a"])
)
const GROUP_PRIORS = (; mean=Normal(0, 1), sd=Exponential(1))

#The sessions of the table, prepared once for the tests
function sessions_for_test(
    model=WithDefaultParameters(DistributionsJl()), table=FULL_TABLE; keywords...
)
    return MultipleSessionsInfo(
        model,
        table;
        observation_columns=:reward,
        action_columns=:choice,
        session_columns=:id,
        who_starts=EnvironmentStarts(),
        #The choice that wasn't recorded is imputed on purpose, unless a test says otherwise
        impute_missing_actions=true,
        keywords...,
    )
end

#A full model of sessions which save trajectories, without a downstream model, which warns when it is made
const SAVING_WARNING = (
    :warn,
    "The sessions save trajectories, which adds a cost to each gradient, but there is no downstream model to use them. A fit is fastest with sessions that save nothing, and sampled_session_trajectories(model, chain; save_cognitive_trajectories, save_environment_trajectories) then gives the trajectories of every sample afterwards.",
)
function saving_full_model(arguments...; keywords...)
    return @test_logs SAVING_WARNING full_model(TuringBackend(), arguments...; keywords...)
end

#The log density of the sessions of the table by hand, with the parameters of each session
function sessions_by_hand(table, learning_rates, inverse_temperatures)
    log_density = 0.0
    for (i, id) in enumerate(unique(table.id))
        rows = findall(==(id), table.id)
        choices = [
            choice === missing ? ImputedValue() : choice for choice in table.choice[rows]
        ]
        log_density += session_by_hand(
            table.reward[rows],
            choices,
            learning_rates[i],
            inverse_temperatures[i],
            EnvironmentStarts(),
        )[1]
    end
    return log_density
end

### FROM parameter_models.jl ###

#Parameter models of their own for the parts of a composite, each giving one parameter and something beside it: the
#learning rate of every session with its logit, and the inverse temperatures with their sum
struct LearningRateWithItsLogit <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::LearningRateWithItsLogit, sessions_info::MultipleSessionsInfo
)
    learning_rate ~ Beta(2, 2)
    return ParametersModelOutput(
        (; learning_rate=fill(learning_rate, CognitiveModeling.n_sessions(sessions_info)));
        additional_output=(; logit_learning_rate=log(learning_rate / (1 - learning_rate))),
    )
end
struct InverseTemperaturesWithTheirSum <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::InverseTemperaturesWithTheirSum, sessions_info::MultipleSessionsInfo
)
    inverse_temperature ~
    filldist(LogNormal(0, 0.5), CognitiveModeling.n_sessions(sessions_info))
    return ParametersModelOutput(
        (; inverse_temperature);
        additional_output=(; sum_of_inverse_temperatures=sum(inverse_temperature)),
    )
end

#The three sessions of GROUPED_FULL_TABLE with the age and the participant of each: S1 and S3 are of P1, in group a, and S2 is of P2, in group b
const REGRESSION_FULL_TABLE = merge(
    GROUPED_FULL_TABLE,
    (;
        age=[20, 20, 20, 30, 30, 40, 40, 40, 40],
        participant=["P1", "P1", "P1", "P2", "P2", "P1", "P1", "P1", "P1"],
    ),
)

#A Rescorla-Wagner model which only learns from its rewards when uses_rewards is true, a discrete parameter, with an inverse temperature of 5
struct LearnsOrNot <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::LearnsOrNot, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(model::LearnsOrNot, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = if context.parameters.uses_rewards
        V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    else
        V₋₁
    end
    return ModelOutput((; choice=BernoulliLogit(5 * (Vₜ - 0.5))), (; expected_reward=Vₜ))
end
function CognitiveModeling.attribute_names(model::LearnsOrNot)
    return ModelAttributes(;
        parameters=(:learning_rate, :uses_rewards),
        states=:expected_reward,
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.parameter_domains(model::LearnsOrNot)
    return (; learning_rate=Domain(; lower=0, upper=1), uses_rewards=Domain(; type=Bool))
end

#The regressions of the learning rate, with a varying intercept and a varying slope of the age of the participants, and
#of the inverse temperature, with a varying intercept of the participants, grouped by group or not, with the keywords of
#the parameter model
function regressions_of_participants(; group_by=nothing, keywords...)
    return HierarchicalRegressionParameters(
        (;
            learning_rate=Regression(
                Intercept(Normal(0, 1)),
                VaryingEffects(
                    :participant,
                    Intercept(Exponential(1)),
                    ContinuousPredictor(:age, Exponential(0.02));
                    group_by,
                );
                transformation=to_unit_interval,
            ),
            inverse_temperature=Regression(
                Intercept(Normal(0, 1)),
                VaryingEffects(:participant, Intercept(Exponential(0.5)); group_by);
                transformation=exp,
            ),
        );
        keywords...,
    )
end

#A correlation matrix of three coefficients and its Cholesky factor, as LKJCholesky gives it
const CORRELATION_OF_THREE = [1.0 0.5 0.3; 0.5 1.0 -0.2; 0.3 -0.2 1.0]
cholesky_factor(correlation) = Cholesky(cholesky(correlation).L)

#The probabilities of options, from the outcomes of a regression for each but the first, whose outcome is zero
function probabilities_with_reference(outcomes)
    weights = exp.([0.0; outcomes])
    return weights ./ sum(weights)
end

### FROM sampled_variables.jl ###

#The expected rewards of a session by hand, from timestep 0, when the environment starts
function expected_rewards_by_hand(rewards, learning_rate)
    expected_rewards = [0.5]
    for reward in rewards
        push!(
            expected_rewards,
            expected_rewards[end] + learning_rate * (reward - expected_rewards[end]),
        )
    end
    return expected_rewards
end

#Three sessions of one, two and five timesteps, where the choices on the last timestep of S2 and of S3 are missing and imputed, so that the variables of a session sit at timesteps which the sessions before it don't have
const DIFFERENT_LENGTHS_TABLE = (;
    id=["S1", "S2", "S2", "S3", "S3", "S3", "S3", "S3"],
    reward=[1.0, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0, 0.0],
    choice=Union{Missing,Bool}[true, false, missing, true, true, false, true, missing],
)

#A full model of the sessions of TWO_MISSING_REWARDS_TABLE, where S1 and S3 run their environment, whose mean is fixed, to impute a reward each, and S2 doesn't run it
function some_sessions_running_environment()
    return full_model(
        TuringBackend(),
        sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            TWO_MISSING_REWARDS_TABLE;
            environment=RewardsAroundMean(),
            impute_missing_actions=false,
        ),
        IndependentParameters(FULL_PRIORS);
        fixed_parameters=(; environment__mean_reward=0.6),
    )
end

### FROM decondition_sessions.jl ###

#Gives the reward of NoisyRewards under another name, with a cue which is random and which the map doesn't pass on,
#so that the cue is a latent variable on every timestep
struct NoisyPayoffsAndCues <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::NoisyPayoffsAndCues, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    environment::NoisyPayoffsAndCues, context::ModelContext
)
    return ModelOutput((; payoff=Normal(0.5, 1.0), cue=Normal(0.0, 1.0)))
end
function CognitiveModeling.attribute_names(environment::NoisyPayoffsAndCues)
    return ModelAttributes(;
        parameters=(), states=(), inputs=:pull, outputs=(:payoff, :cue)
    )
end
