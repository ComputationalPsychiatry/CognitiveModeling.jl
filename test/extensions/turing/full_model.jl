## Models for the tests ##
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

#A parameter model of its own which takes the sessions of another table than it was made with: it samples the inverse temperature of each session with the function that names the values after the numbers of the sessions, and says that it does
struct NumbersItsSessions <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::NumbersItsSessions, sessions_info::MultipleSessionsInfo
)
    n_sessions = CognitiveModeling.n_sessions(sessions_info)
    inverse_temperature ~ to_submodel(
        CognitiveModeling.turing_session_values(
            fill(LogNormal(0, 0.5), n_sessions), sessions_info
        ),
        false,
    )
    return ParametersModelOutput((;
        learning_rate=fill(0.3, n_sessions), inverse_temperature
    ))
end
CognitiveModeling.takes_other_sessions(::NumbersItsSessions) = true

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

#A parameter model of its own which reads a column of the sessions' table while the full model runs, where it has none
struct ReadsColumnWhileRunning <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::ReadsColumnWhileRunning, sessions_info::MultipleSessionsInfo
)
    rewards = CognitiveModeling.session_column_values(sessions_info, :reward)
    learning_rate ~ Beta(2, 2)
    return ParametersModelOutput((;
        learning_rate=fill(learning_rate, length(rewards)),
        inverse_temperature=fill(1.0, length(rewards)),
    ))
end

#A downstream model of its own: a measurement around the mean that the parameter model computed beside the parameters
struct MeasuredMean{T} <: AbstractDownstreamModel
    measurement::T
end
Turing.@model function CognitiveModeling.turing_downstream_model(
    downstream_model::MeasuredMean,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    mean_inverse_temperature =
        parameters_model_output.additional_output.mean_inverse_temperature
    downstream_model.measurement ~ Normal(mean_inverse_temperature, 1.0)
    return mean_inverse_temperature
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

#A toy downstream model: a noisy measurement of the expected reward of each session after every timestep, whose noise
#it infers. The states that a session saves start with the first timestep, so there is one for each measurement
struct NoisyExpectedRewards{T} <: AbstractDownstreamModel
    measurements::T
end
Turing.@model function CognitiveModeling.turing_downstream_model(
    downstream_model::NoisyExpectedRewards,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    noise ~ truncated(Normal(0, 0.5); lower=0)
    for (session, saved) in enumerate(saved_trajectories)
        expected_rewards = [state.expected_reward for state in saved.states]
        downstream_model.measurements[session] ~ MvNormal(expected_rewards, noise^2 * I)
    end
    return noise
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

#An environment which gives a reward with a probability which it calls the learning rate, like the cognitive model does
struct RewardsWithLearningRate <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::RewardsWithLearningRate, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    environment::RewardsWithLearningRate, context::ModelContext
)
    return ModelOutput((; reward=Bernoulli(context.parameters.learning_rate)))
end
function CognitiveModeling.attribute_names(environment::RewardsWithLearningRate)
    return ModelAttributes(;
        parameters=:learning_rate, states=(), inputs=:choice, outputs=:reward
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
            choice === missing ? ImputedMissingValue() : choice for
            choice in table.choice[rows]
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

@testset "turing_multiple_behavioral_sessions" begin
    @testset "Each session runs with its own parameters under sessions[i], and the log density is the sum over the sessions" begin
        sessions_info = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        learning_rates = [0.2, 0.3, 0.4]
        inverse_temperatures = [1.0, 2.0, 3.0]
        model = turing_multiple_behavioral_sessions(
            sessions_info,
            (; learning_rate=learning_rates, inverse_temperature=inverse_temperatures),
        )
        @test logjoint(model, (;)) ≈
            sessions_by_hand(FULL_TABLE, learning_rates, inverse_temperatures)
        @test isempty(keys(rand(Xoshiro(1), model)))
        #It returns the parameters it was given, and what each session saved, in order
        returned_value = returned(model, (;))
        @test returned_value.cognitive_parameters ==
              (; learning_rate=learning_rates, inverse_temperature=inverse_temperatures) &&
            returned_value.environment_parameters == (;)
        saved = returned_value.saved_trajectories
        @test saved isa Vector && length(saved) == 3
        @test [length(session.states) for session in saved] == [3, 2, 4]
        @test saved[2].states[1].expected_reward ≈ 0.5 + 0.3 * (0.0 - 0.5)
    end

    @testset "A missing action in one session is a latent under that session, and leaves the others as they are" begin
        model = turing_multiple_behavioral_sessions(
            sessions_for_test(),
            (; learning_rate=[0.3, 0.3, 0.3], inverse_temperature=[2.0, 2.0, 2.0]),
        )
        values = @test_logs match_mode = :any rand(Xoshiro(1), model)
        @test collect(keys(values)) == [@varname(sessions[3].timesteps[3].choice.imputed)]
        imputed = Dict(@varname(sessions[3].timesteps[3].choice.imputed) => false)
        with_false = (;
            FULL_TABLE..., choice=[true, false, true, false, true, true, true, false, true]
        )
        @test (@test_logs match_mode = :any logjoint(model, imputed)) ≈
            sessions_by_hand(with_false, fill(0.3, 3), fill(2.0, 3))
    end

    @testset "An environment runs only in the sessions where an observation is missing, so only they have its variables" begin
        #S1 misses a reward, and S2 and S3 have all of theirs
        table = (; FULL_TABLE..., reward=[1.0, missing, 1.0, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0])
        sessions_info = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            table;
            environment=DriftingRewards(),
            impute_missing_actions=false,
        )
        model = turing_multiple_behavioral_sessions(
            sessions_info, (; learning_rate=fill(0.3, 3), inverse_temperature=fill(2.0, 3))
        )
        values = @test_logs match_mode = :any rand(Xoshiro(1), model)
        @test Set(keys(values)) ==
            Set([@varname(sessions[1].timesteps[t].environment.drift) for t in 1:3])
    end

    @testset "Sessions whose saved trajectories have different types are returned in one vector which holds them all" begin
        #S3's missing choice isn't imputed, so S3 saves UnimputedMissingValue() there, which the other sessions don't
        sessions_info = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; outputs=:choice),
        )
        model = turing_multiple_behavioral_sessions(
            sessions_info,
            (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0]),
        )
        #With the initial timestep in front of the vectors of each session
        saved = map(with_initial_timestep, returned(model, (;)).saved_trajectories)
        @test saved[1].actions == [
            (; choice=NoInitialValue()), (; choice=true), (; choice=false), (; choice=true)
        ]
        @test saved[3].actions == [
            (; choice=NoInitialValue()),
            (; choice=true),
            (; choice=true),
            (; choice=UnimputedMissingValue()),
            (; choice=true),
        ]
        @test logjoint(model, (;)) ≈
            sessions_by_hand(FULL_TABLE, [0.2, 0.3, 0.4], [1.0, 2.0, 3.0])
    end

    @testset "The parameters must have one value for each session" begin
        model = turing_multiple_behavioral_sessions(
            sessions_for_test(; impute_missing_actions=false),
            (; learning_rate=[0.3, 0.3], inverse_temperature=[2.0, 2.0]),
        )
        @test_throws BoundsError logjoint(model, (;))
    end

    @testset "Environment parameters are given as one vector for each parameter, like the cognitive parameters, and only when the sessions have an environment" begin
        table = (;
            FULL_TABLE..., reward=[1.0, missing, 1.0, 0.0, 1.0, 1.0, missing, 0.0, 1.0]
        )
        sessions_info = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            table;
            environment=RewardsPreviousChoice(),
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; inputs=SaveEverything()),
        )
        parameters = (; learning_rate=fill(0.3, 3), inverse_temperature=fill(2.0, 3))
        returned_value = returned(
            turing_multiple_behavioral_sessions(
                sessions_info, parameters, (; scale=[2.0, 1.0, 3.0])
            ),
            (;),
        )
        #RewardsPreviousChoice gives the previous choice scaled, so the second reward of S1 is 2.0 after a choice of true, and S3's is 3.0
        saved = returned_value.saved_trajectories
        @test saved[1].observations[2] == (; reward=2.0) &&
            saved[3].observations[2] == (; reward=3.0)
        #The environment parameters are returned as they were given
        @test returned_value.environment_parameters == (; scale=[2.0, 1.0, 3.0])
        #Without environment parameters, its defaults are used, and none are returned
        returned_value = returned(
            turing_multiple_behavioral_sessions(sessions_info, parameters), (;)
        )
        @test returned_value.saved_trajectories[1].observations[3] == (; reward=1.0) &&
            returned_value.environment_parameters == (;)
        @test_throws "Environment parameters were given, (scale = [2.0, 2.0, 2.0],), but the session has no environment." logjoint(
            turing_multiple_behavioral_sessions(
                sessions_for_test(; impute_missing_actions=false),
                parameters,
                (; scale=fill(2.0, 3)),
            ),
            (;),
        )
    end
end

@testset "full_model" begin
    @testset "IndependentParameters samples each parameter for every session from its prior, named after the parameter" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        model = full_model(
            TuringBackend(), sessions_info, IndependentParameters(FULL_PRIORS)
        )
        values = rand(Xoshiro(1), model)
        @test Set(keys(values)) == Set([
            @varname(parameters_model.learning_rate.sessions),
            @varname(parameters_model.inverse_temperature.sessions),
        ])
        @test length(values[@varname(parameters_model.learning_rate.sessions)]) == 3
        #The log density is the priors and the sessions with those parameters
        learning_rates = [0.2, 0.3, 0.4]
        inverse_temperatures = [1.0, 2.0, 3.0]
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => learning_rates,
            @varname(parameters_model.inverse_temperature.sessions) => inverse_temperatures,
        )
        expected_prior =
            sum(logpdf.(Beta(2, 2), learning_rates)) +
            sum(logpdf.(LogNormal(0, 0.5), inverse_temperatures))
        @test logprior(model, given) ≈ expected_prior
        @test loglikelihood(model, given) ≈
            sessions_by_hand(FULL_TABLE, learning_rates, inverse_temperatures)
        @test logjoint(model, given) ≈
            expected_prior +
              sessions_by_hand(FULL_TABLE, learning_rates, inverse_temperatures)
    end

    @testset "A single session is fitted as a set of one session, whose entries in the chains of a fit are named after session_id" begin
        #The first session of the table on its own
        rewards = [1.0, 0.0, 1.0]
        choices = [true, false, true]
        session_info = SessionInfo(
            WithDefaultParameters(DistributionsJl()),
            (; reward=rewards),
            (; choice=choices);
            who_starts=EnvironmentStarts(),
        )
        model = full_model(
            TuringBackend(), session_info, IndependentParameters(FULL_PRIORS)
        )
        #Its variables are those that the parameter model gives one session, and its log density is that of the session
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(parameters_model.learning_rate.sessions),
            @varname(parameters_model.inverse_temperature.sessions),
        ])
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.3],
            @varname(parameters_model.inverse_temperature.sessions) => [2.0],
        )
        @test loglikelihood(model, given) ≈
            session_by_hand(rewards, choices, 0.3, 2.0, EnvironmentStarts())[1]
        one_session = MultipleSessionsInfo([session_info], [:session])
        @test logjoint(model, given) ≈ logjoint(
            full_model(TuringBackend(), one_session, IndependentParameters(FULL_PRIORS)),
            given,
        )
        entry_names(chain) = Set(string.(Turing.FlexiChains.get_name.(keys(chain))))
        chain = sample(Xoshiro(1), model, Prior(), 5; progress=false)
        @test entry_names(sampled_session_parameters(model, chain)) ==
            Set(["session.learning_rate", "session.inverse_temperature"])
        #With IdenticalParameters, which fits one session in the same way, and another identifier
        identical = full_model(
            TuringBackend(), session_info, IdenticalParameters(FULL_PRIORS); session_id="P7"
        )
        @test Set(keys(rand(Xoshiro(1), identical))) == Set([
            @varname(parameters_model.learning_rate.shared),
            @varname(parameters_model.inverse_temperature.shared),
        ])
        chain = sample(Xoshiro(1), identical, Prior(), 5; progress=false)
        @test entry_names(sampled_session_parameters(identical, chain)) ==
            Set(["P7.learning_rate", "P7.inverse_temperature"])
        #The parameter model comes after the session, and before it the error says so
        @test_throws "give a MultipleSessionsInfo or a SessionInfo, and then a parameter model" full_model(
            TuringBackend(), IndependentParameters(FULL_PRIORS), session_info
        )
        #The keywords of several sessions are passed on
        fixed = full_model(
            TuringBackend(),
            session_info,
            IndependentParameters((; learning_rate=Beta(2, 2)));
            fixed_parameters=(; inverse_temperature=3.0),
        )
        @test collect(keys(rand(Xoshiro(1), fixed))) ==
            [@varname(parameters_model.learning_rate.sessions)]
        @test loglikelihood(
            fixed, Dict(@varname(parameters_model.learning_rate.sessions) => [0.3])
        ) ≈ session_by_hand(rewards, choices, 0.3, 3.0, EnvironmentStarts())[1]
    end

    @testset "Fixed parameters are given to every session, next to those of the parameter model" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        learning_rate_priors = IndependentParameters((; learning_rate=Beta(2, 2)))
        model = full_model(
            TuringBackend(),
            sessions_info,
            learning_rate_priors;
            fixed_parameters=(; inverse_temperature=3.0),
        )
        learning_rates = [0.2, 0.3, 0.4]
        given = Dict(@varname(parameters_model.learning_rate.sessions) => learning_rates)
        @test collect(keys(rand(Xoshiro(1), model))) ==
            [@varname(parameters_model.learning_rate.sessions)]
        @test logjoint(model, given) ≈
            sum(logpdf.(Beta(2, 2), learning_rates)) +
              sessions_by_hand(FULL_TABLE, learning_rates, fill(3.0, 3))
        #The fixed values are returned with the parameters of every session
        @test returned(model, given).parameters_model_output.cognitive_parameters.inverse_temperature ==
            fill(3.0, 3)
        #It is the composite of the parameter model and the fixed values
        by_hand = full_model(
            TuringBackend(),
            sessions_info,
            CompositeParameters(
                learning_rate_priors, FixedParameters((; inverse_temperature=3.0))
            ),
        )
        @test logjoint(model, given) ≈ logjoint(by_hand, given)
        #A part of a composite given with a name has its variables under that name, also next to the fixed values
        named_model = full_model(
            TuringBackend(),
            sessions_info,
            CompositeParameters(; learning=learning_rate_priors);
            fixed_parameters=(; inverse_temperature=3.0),
        )
        @test collect(keys(rand(Xoshiro(1), named_model))) ==
            [@varname(parameters_model.learning.learning_rate.sessions)]
        @test logjoint(
            named_model,
            Dict(
                @varname(parameters_model.learning.learning_rate.sessions) => learning_rates
            ),
        ) ≈ logjoint(model, given)
        #A parameter model of one's own takes them too, and a parameter can't be both fixed and given
        with_own_model = full_model(
            TuringBackend(),
            sessions_for_test(StartsFromParameter(); impute_missing_actions=false),
            SharedLearningRate();
            fixed_parameters=(; initial_value=0.3),
        )
        @test returned(with_own_model, rand(Xoshiro(2), with_own_model)).parameters_model_output.cognitive_parameters.initial_value ==
            fill(0.3, 3)
        @test_throws "fixed_parameters fixes the parameters (:learning_rate,), which the parameter model, a IndependentParameters, gives too. A parameter is either fixed or given by the parameter model." full_model(
            TuringBackend(),
            sessions_info,
            learning_rate_priors;
            fixed_parameters=(; learning_rate=0.3),
        )
    end

    @testset "It returns the parameters of every session, what each session saved, and what the downstream model returned" begin
        sessions_info = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        model = saving_full_model(sessions_info, IndependentParameters(FULL_PRIORS))
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4],
            @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0, 3.0],
        )
        returned_value = returned(model, given)
        @test keys(returned_value) ==
            (:parameters_model_output, :saved_trajectories, :downstream_values)
        @test returned_value.parameters_model_output isa ParametersModelOutput
        #The parameter models that come with the package compute nothing beside the parameters
        @test returned_value.parameters_model_output.additional_output === (;)
        @test returned_value.parameters_model_output.environment_parameters === (;)
        @test returned_value.parameters_model_output.cognitive_parameters ==
            (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0])
        @test length(returned_value.saved_trajectories) == 3
        @test returned_value.saved_trajectories[2].states[1].expected_reward ≈
            0.5 + 0.3 * (0.0 - 0.5)
        @test returned_value.downstream_values === nothing
    end

    @testset "The parameter models and the downstream model have their variables under their names" begin
        sessions_info = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        model = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters(FULL_PRIORS);
            downstream_model=MeasurementRegression([0.4, 0.6, 0.5]),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(parameters_model.learning_rate.sessions),
            @varname(parameters_model.inverse_temperature.sessions),
            @varname(downstream_model.slope),
        ])
        #The log joint is that of the parameter model, the sessions and the downstream model, whose measurements are regressed on the last expected reward of each session
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4],
            @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0, 3.0],
            @varname(downstream_model.slope) => 0.8,
        )
        last_expected_rewards = [
            saved.states[end].expected_reward for
            saved in returned(model, given).saved_trajectories
        ]
        @test logjoint(model, given) ≈
            sum(logpdf.(Beta(2, 2), [0.2, 0.3, 0.4])) +
              sum(logpdf.(LogNormal(0, 0.5), [1.0, 2.0, 3.0])) +
              sessions_by_hand(FULL_TABLE, [0.2, 0.3, 0.4], [1.0, 2.0, 3.0]) +
              logpdf(Normal(0, 1), 0.8) +
              logpdf(MvNormal(0.8 .* last_expected_rewards, 1.0), [0.4, 0.6, 0.5])
    end

    @testset "It can be conditioned on its parameters and on the variables of its downstream model by their names, and then samples the others" begin
        sessions_info = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        model = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters(FULL_PRIORS);
            downstream_model=MeasurementRegression([0.4, 0.6, 0.5]),
        )
        learning_rates =
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4]
        inverse_temperatures =
            @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0, 3.0]
        slope = @varname(downstream_model.slope) => 0.8
        log_density = logjoint(model, Dict(learning_rates, inverse_temperatures, slope))
        #Conditioned on the learning rates, every sample has them, and the chain has the other variables
        given_learning_rates = condition(model, learning_rates)
        @test logjoint(given_learning_rates, Dict(inverse_temperatures, slope)) ≈
            log_density
        chain = sample(Xoshiro(1), given_learning_rates, NUTS(), 20; progress=false)
        @test Set(Turing.FlexiChains.parameters(chain)) ==
            Set([first(inverse_temperatures), first(slope)])
        parameters = sampled_session_parameters(given_learning_rates, chain)
        @test all(==(0.2), parameters[@varname(S1.learning_rate)])
        @test all(==(0.4), parameters[@varname(S3.learning_rate)])
        #Conditioned on the slope of the downstream model, with | as Turing.jl writes it too
        given_slope = model | (slope,)
        @test logjoint(given_slope, Dict(learning_rates, inverse_temperatures)) ≈
            log_density
        chain = sample(Xoshiro(1), given_slope, NUTS(), 20; progress=false)
        @test Set(Turing.FlexiChains.parameters(chain)) ==
            Set([first(learning_rates), first(inverse_temperatures)])
        @test all(
            returned_value -> returned_value.downstream_values == 0.8,
            returned(given_slope, chain),
        )
        #Conditioned on both, where the mode of the inverse temperatures can be found too
        given_both = model | (learning_rates, slope)
        @test logjoint(given_both, Dict(inverse_temperatures)) ≈ log_density
        mode = maximum_a_posteriori(Xoshiro(1), given_both)
        @test collect(keys(mode.params)) == [first(inverse_temperatures)]
        #A value for a part of a variable is left out, and the whole variable is sampled, as the docstring of full_model says
        given_one_session = @test_logs match_mode = :any condition(
            model, @varname(parameters_model.learning_rate.sessions[2]) => 0.3
        )
        @test first(learning_rates) in keys(rand(Xoshiro(1), given_one_session))
        @test logjoint(
            given_one_session, Dict(learning_rates, inverse_temperatures, slope)
        ) ≈ log_density
    end

    @testset "A parameter model of one's own gives the parameters in the same form" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        model = full_model(TuringBackend(), sessions_info, SharedLearningRate())
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(parameters_model.learning_rate),
            @varname(parameters_model.inverse_temperature),
        ])
        given = Dict(
            @varname(parameters_model.learning_rate) => 0.3,
            @varname(parameters_model.inverse_temperature) => [1.0, 2.0, 3.0],
        )
        @test loglikelihood(model, given) ≈
            sessions_by_hand(FULL_TABLE, fill(0.3, 3), [1.0, 2.0, 3.0])
        @test returned(model, given).parameters_model_output.cognitive_parameters.learning_rate ==
            fill(0.3, 3)
    end

    @testset "A downstream model of its own gets what the sessions saved" begin
        sessions_info = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        measurements = [0.4, 0.6, 0.5]
        model = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters(FULL_PRIORS);
            downstream_model=MeasurementRegression(measurements),
        )
        @test @varname(downstream_model.slope) in keys(rand(Xoshiro(1), model))
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4],
            @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0, 3.0],
            @varname(downstream_model.slope) => 0.8,
        )
        returned_value = returned(model, given)
        @test returned_value.downstream_values == 0.8
        last_expected_rewards = [
            session.states[end].expected_reward for
            session in returned_value.saved_trajectories
        ]
        @test loglikelihood(model, given) ≈
            sessions_by_hand(FULL_TABLE, [0.2, 0.3, 0.4], [1.0, 2.0, 3.0]) +
              logpdf(MvNormal(0.8 .* last_expected_rewards, 1.0), measurements)
    end

    @testset "What a parameter model computes beside the parameters is returned, and given to the downstream model" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        model = full_model(
            TuringBackend(),
            sessions_info,
            SharedLearningRateWithMean();
            downstream_model=MeasuredMean(2.5),
        )
        given = Dict(
            @varname(parameters_model.learning_rate) => 0.3,
            @varname(parameters_model.inverse_temperature) => [1.0, 2.0, 3.0],
        )
        returned_value = returned(model, given)
        @test returned_value.parameters_model_output.additional_output ==
            (; mean_inverse_temperature=2.0, doubled_inverse_temperature=[2.0, 4.0, 6.0])
        @test returned_value.parameters_model_output.cognitive_parameters ==
            (; learning_rate=fill(0.3, 3), inverse_temperature=[1.0, 2.0, 3.0])
        #The downstream model received it: it returns the mean, and scores its measurement around it
        @test returned_value.downstream_values == 2.0
        @test loglikelihood(model, given) ≈
            sessions_by_hand(FULL_TABLE, fill(0.3, 3), [1.0, 2.0, 3.0]) +
              logpdf(Normal(2.0, 1.0), 2.5)
        #Without a downstream model it is returned all the same
        without_downstream = full_model(
            TuringBackend(), sessions_info, SharedLearningRateWithMean()
        )
        @test returned(without_downstream, given).parameters_model_output.additional_output ==
            returned_value.parameters_model_output.additional_output
        @test returned(without_downstream, given).downstream_values === nothing
    end

    @testset "The downstream model receives the sessions' information, the whole output of the parameter model and the saved trajectories" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        model = full_model(
            TuringBackend(),
            sessions_info,
            SharedLearningRateWithMean();
            downstream_model=ReturnsWhatItReceives(),
        )
        given = Dict(
            @varname(parameters_model.learning_rate) => 0.3,
            @varname(parameters_model.inverse_temperature) => [1.0, 2.0, 3.0],
        )
        returned_value = returned(model, given)
        received = returned_value.downstream_values
        @test received.sessions_info === model.args.prepared_full_model.sessions_info
        @test received.parameters_model_output isa ParametersModelOutput
        @test received.parameters_model_output.cognitive_parameters ==
            (; learning_rate=fill(0.3, 3), inverse_temperature=[1.0, 2.0, 3.0])
        @test received.parameters_model_output.environment_parameters === (;)
        @test received.parameters_model_output.additional_output ==
            (; mean_inverse_temperature=2.0, doubled_inverse_temperature=[2.0, 4.0, 6.0])
        @test received.saved_trajectories === returned_value.saved_trajectories
        #The full model returns the output that the downstream model received
        @test returned_value.parameters_model_output === received.parameters_model_output
        #A parameter model that computes nothing else gives the downstream model an empty additional output
        without_more = full_model(
            TuringBackend(),
            sessions_info,
            SharedLearningRate();
            downstream_model=ReturnsWhatItReceives(),
        )
        @test returned(without_more, given).downstream_values.parameters_model_output.additional_output ===
            (;)
    end

    @testset "The full model takes its prepared parts as one argument, and runs its sessions without their table" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        model = full_model(
            TuringBackend(), sessions_info, IndependentParameters(FULL_PRIORS)
        )
        @test keys(model.args) == (:prepared_full_model,)
        @test keys(model.defaults) == (:parallelization,)
        prepared_full_model = model.args.prepared_full_model
        @test prepared_full_model isa CognitiveModeling.PreparedFullModel
        @test prepared_full_model.sessions_info.table === CognitiveModeling.LeftOutTable()
        @test prepared_full_model.unprepared_parameters_model ==
            IndependentParameters(FULL_PRIORS)
        #The sessions that were given keep their table
        @test sessions_info.table === FULL_TABLE
        #turing_full_model takes what prepare_full_model returns, and gives the same model
        by_hand = turing_full_model(
            CognitiveModeling.prepare_full_model(
                sessions_info, IndependentParameters(FULL_PRIORS)
            ),
        )
        draw = rand(Xoshiro(1), model)
        @test logjoint(by_hand, draw) == logjoint(model, draw)
        #A parameter model that reads a column while the full model runs is told where to read it
        reading = full_model(TuringBackend(), sessions_info, ReadsColumnWhileRunning())
        @test_throws "The sessions of a full model come without their table while the model runs, so they have no column reward. A parameter model or a downstream model reads the columns it needs once, when the full model is prepared, in a method of CognitiveModeling.prepare_parameters_model or CognitiveModeling.prepare_downstream_model, and keeps their values." rand(
            Xoshiro(1), reading
        )
    end

    @testset "A parameter model returns a ParametersModelOutput, with a value of each parameter for every session" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        alone = full_model(TuringBackend(), sessions_info, ReturnsParametersAlone())
        @test_throws "The model of a parameter model returns a ParametersModelOutput, as in ParametersModelOutput(parameters) with the parameters of every session in a NamedTuple, but that of the ReturnsParametersAlone returned a @NamedTuple{learning_rate::Vector{Float64}, inverse_temperature::Vector{Float64}}." alone()
        for_two = full_model(TuringBackend(), sessions_info, GivesValuesForTwoSessions())
        @test_throws "The parameter model gave 2 values of learning_rate and 2 values of inverse_temperature, but there are 3 sessions. Each parameter has one value for every session, in the order of the sessions." for_two()
    end

    @testset "A downstream model reads the state after each timestep from what the sessions saved, and a fit recovers its noise with the learning rates" begin
        #Three sessions of the baseline, with a measurement of its expected reward after each timestep, with a noise of 0.1
        rng = Xoshiro(1)
        true_learning_rates = [0.2, 0.4, 0.6]
        n_timesteps = 60
        simulations = [
            simulate_session(
                Baseline(DistributionsJl()),
                BaselineEnvironment(DistributionsJl());
                who_starts=EnvironmentStarts(),
                n_steps=n_timesteps,
                cognitive_parameters=(; learning_rate, inverse_temperature=2.0),
                environment_parameters=(; reward_probability=0.7),
                rng,
                save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
            ) for learning_rate in true_learning_rates
        ]
        table = (;
            id=repeat(1:3; inner=n_timesteps),
            reward=[
                observation.reward for simulation in simulations for
                observation in simulation.observations
            ],
            choice=[
                action.choice for simulation in simulations for action in simulation.actions
            ],
        )
        measurements = [
            [state.expected_reward + 0.1 * randn(rng) for state in simulation.states] for
            simulation in simulations
        ]
        sessions_info = MultipleSessionsInfo(
            Baseline(DistributionsJl()),
            table;
            observation_columns=:reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        model = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters((;
                learning_rate=Beta(2, 2), inverse_temperature=LogNormal(0, 1)
            ));
            downstream_model=NoisyExpectedRewards(measurements),
        )
        #The states that the downstream model gets start with the first timestep, one for each measurement, and the
        #initial timestep is apart from them
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => true_learning_rates,
            @varname(parameters_model.inverse_temperature.sessions) => fill(2.0, 3),
            @varname(downstream_model.noise) => 0.1,
        )
        returned_value = returned(model, given)
        @test returned_value.downstream_values == 0.1
        @test all(
            saved -> length(saved.states) == n_timesteps, returned_value.saved_trajectories
        )
        @test all(
            saved -> saved.initial_timestep.states == (; expected_reward=0.5),
            returned_value.saved_trajectories,
        )
        #With the parameters that simulated them, the saved states are those of the simulations
        @test all(
            ((saved, simulation),) ->
                [state.expected_reward for state in saved.states] ≈ [state.expected_reward for state in simulation.states],
            zip(returned_value.saved_trajectories, simulations),
        )
        chain = sample(Xoshiro(2), model, NUTS(), 500; progress=false)
        @test 0.07 < mean(chain[@varname(downstream_model.noise)]) < 0.13
        @test mean(chain[@varname(parameters_model.learning_rate.sessions)]) ≈
            true_learning_rates atol = 0.1
    end

    @testset "A tuple of parameter models gives the model of a composite of them, and a NamedTuple names their variables under its names" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        learning = IndependentParameters((; learning_rate=FULL_PRIORS.learning_rate))
        temperature = IdenticalParameters((;
            inverse_temperature=FULL_PRIORS.inverse_temperature
        ))
        from_tuple = full_model(TuringBackend(), sessions_info, (learning, temperature))
        composite = full_model(
            TuringBackend(), sessions_info, CompositeParameters(learning, temperature)
        )
        values = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.5, 0.8],
            @varname(parameters_model.inverse_temperature.shared) => 2.0,
        )
        @test Set(keys(rand(Xoshiro(1), from_tuple))) == Set(keys(values))
        @test logjoint(from_tuple, values) ≈ logjoint(composite, values)
        from_named_tuple = full_model(
            TuringBackend(), sessions_info, (; learning, temperature)
        )
        named_values = Dict(
            @varname(parameters_model.learning.learning_rate.sessions) => [0.2, 0.5, 0.8],
            @varname(parameters_model.temperature.inverse_temperature.shared) => 2.0,
        )
        @test Set(keys(rand(Xoshiro(1), from_named_tuple))) == Set(keys(named_values))
        @test logjoint(from_named_tuple, named_values) ≈ logjoint(composite, values)
    end

    @testset "The environment parameters and the kinds of the parts are checked" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        #The parts are checked when the model is made
        @test_throws "The parameter model, a CompositeParameters, gives the parameters (:environment__scale,), whose names start with environment__, which marks the parameters of the environment model, but the sessions have no environment model." full_model(
            TuringBackend(),
            sessions_info,
            (
                IndependentParameters(FULL_PRIORS),
                FixedParameters((; environment__scale=2.0)),
            ),
        )
        @test_throws "A parameter model must be a subtype of AbstractParametersModel" full_model(
            TuringBackend(), sessions_info, FULL_PRIORS
        )
        @test_throws "The downstream model must be a subtype of AbstractDownstreamModel" full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters(FULL_PRIORS);
            downstream_model=:none,
        )
    end

    @testset "With IdenticalParameters for the environment, each of its parameters is sampled once, and every session then scores its observations" begin
        sessions_info = sessions_for_test(;
            environment=RewardsAroundMean(), impute_missing_actions=false
        )
        shared = IdenticalParameters((; environment__mean_reward=Normal(0, 1)))
        model = full_model(
            TuringBackend(), sessions_info, (IndependentParameters(FULL_PRIORS), shared)
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(parameters_model.learning_rate.sessions),
            @varname(parameters_model.inverse_temperature.sessions),
            @varname(parameters_model.environment__mean_reward.shared),
        ])
        learning_rates = [0.2, 0.3, 0.4]
        inverse_temperatures = [1.0, 2.0, 3.0]
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => learning_rates,
            @varname(parameters_model.inverse_temperature.sessions) => inverse_temperatures,
            @varname(parameters_model.environment__mean_reward.shared) => 0.6,
        )
        #Every reward in the data counts with the environment's distribution, though no session misses one
        @test loglikelihood(model, given) ≈
            sessions_by_hand(FULL_TABLE, learning_rates, inverse_temperatures) +
              sum(logpdf.(Normal(0.6, 1.0), FULL_TABLE.reward))
        @test logprior(model, given) ≈
            sum(logpdf.(Beta(2, 2), learning_rates)) +
              sum(logpdf.(LogNormal(0, 0.5), inverse_temperatures)) +
              logpdf(Normal(0, 1), 0.6)
        #With the parameters given, sessions with nothing missing run without the environment
        fixed = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters(FULL_PRIORS);
            fixed_parameters=(; environment__mean_reward=0.6),
        )
        @test loglikelihood(
            fixed,
            Dict(
                @varname(parameters_model.learning_rate.sessions) => learning_rates,
                @varname(parameters_model.inverse_temperature.sessions) =>
                    inverse_temperatures,
            ),
        ) ≈ sessions_by_hand(FULL_TABLE, learning_rates, inverse_temperatures)
        #It can be sampled with NUTS
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test @varname(parameters_model.environment__mean_reward.shared) in
            Turing.FlexiChains.parameters(chain)
    end

    @testset "The cognitive parameters can be fixed, for every session or by session, with nothing sampled" begin
        sessions_info = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        same = saving_full_model(
            sessions_info, FixedParameters((; learning_rate=0.3, inverse_temperature=2.0))
        )
        @test isempty(keys(rand(Xoshiro(1), same)))
        @test logjoint(same, (;)) ≈ sessions_by_hand(FULL_TABLE, fill(0.3, 3), fill(2.0, 3))
        @test returned(same, (;)).parameters_model_output.cognitive_parameters ==
            (; learning_rate=fill(0.3, 3), inverse_temperature=fill(2.0, 3))
        #By session, the values are found by the session's data identifier, in any order
        by_session = saving_full_model(
            sessions_info,
            SessionwiseFixedParameters((;
                S2=(; learning_rate=0.3, inverse_temperature=2.0),
                S3=(; learning_rate=0.4, inverse_temperature=3.0),
                S1=(; learning_rate=0.2, inverse_temperature=1.0),
            )),
        )
        @test isempty(keys(rand(Xoshiro(1), by_session)))
        @test logjoint(by_session, (;)) ≈
            sessions_by_hand(FULL_TABLE, [0.2, 0.3, 0.4], [1.0, 2.0, 3.0])
        @test returned(by_session, (;)).parameters_model_output.cognitive_parameters ==
            (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0])
        #A session without values is an error when the model is made, since the values are looked up then
        @test_logs SAVING_WARNING @test_throws "SessionwiseFixedParameters has no parameters for the session S3." full_model(
            TuringBackend(),
            sessions_info,
            SessionwiseFixedParameters((;
                S1=(; learning_rate=0.2, inverse_temperature=1.0),
                S2=(; learning_rate=0.3, inverse_temperature=2.0),
            )),
        )
    end

    @testset "Sessions which save without a downstream model give a warning when the model is made, since the fit is slower for nothing" begin
        saving = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        @test_logs SAVING_WARNING full_model(
            TuringBackend(), saving, IndependentParameters(FULL_PRIORS)
        )
        #The environment's trajectories count too, and with a downstream model or without saving there is no warning
        @test_logs SAVING_WARNING full_model(
            TuringBackend(),
            sessions_for_test(;
                impute_missing_actions=false,
                environment=RewardsAroundMean(),
                save_environment_trajectories=SaveTrajectories(; outputs=:reward),
            ),
            IndependentParameters(FULL_PRIORS);
            fixed_parameters=(; environment__mean_reward=0.5),
        )
        @test_logs full_model(
            TuringBackend(),
            saving,
            IndependentParameters(FULL_PRIORS);
            downstream_model=MeasurementRegression([0.4, 0.6, 0.5]),
        )
        @test_logs full_model(
            TuringBackend(),
            sessions_for_test(; impute_missing_actions=false),
            IndependentParameters(FULL_PRIORS),
        )
    end

    @testset "It returns the environment parameters of every session too, as the parameter model gave them" begin
        sessions_info = sessions_for_test(;
            environment=RewardsAroundMean(), impute_missing_actions=false
        )
        shared = full_model(
            TuringBackend(),
            sessions_info,
            (
                IndependentParameters(FULL_PRIORS),
                IdenticalParameters((; environment__mean_reward=Normal(0, 1))),
            ),
        )
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4],
            @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0, 3.0],
            @varname(parameters_model.environment__mean_reward.shared) => 0.6,
        )
        @test returned(shared, given).parameters_model_output.environment_parameters ==
            (; mean_reward=fill(0.6, 3))
        #The downstream model gets them in the output of the parameter model, apart from those of the cognitive model and without the prefix
        with_downstream = full_model(
            TuringBackend(),
            sessions_info,
            (
                IndependentParameters(FULL_PRIORS),
                IdenticalParameters((; environment__mean_reward=Normal(0, 1))),
            );
            downstream_model=ReturnsWhatItReceives(),
        )
        received = returned(with_downstream, given).downstream_values
        @test received.parameters_model_output.environment_parameters ==
            (; mean_reward=fill(0.6, 3))
        @test received.parameters_model_output.cognitive_parameters ==
            (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0])
        by_session = full_model(
            TuringBackend(),
            sessions_info,
            (
                IndependentParameters(FULL_PRIORS),
                SessionwiseFixedParameters((;
                    S1=(; environment__mean_reward=0.1),
                    S2=(; environment__mean_reward=0.2),
                    S3=(; environment__mean_reward=0.3),
                )),
            ),
        )
        @test returned(by_session, given).parameters_model_output.environment_parameters ==
            (; mean_reward=[0.1, 0.2, 0.3])
        #Without environment parameters there are none
        @test returned(
            full_model(TuringBackend(), sessions_info, IndependentParameters(FULL_PRIORS)),
            given,
        ).parameters_model_output.environment_parameters === (;)
    end

    @testset "IdenticalParameters gives every session the same sampled cognitive parameters, as name.shared" begin
        sessions_info = sessions_for_test(; impute_missing_actions=false)
        model = full_model(TuringBackend(), sessions_info, IdenticalParameters(FULL_PRIORS))
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(parameters_model.learning_rate.shared),
            @varname(parameters_model.inverse_temperature.shared),
        ])
        given = Dict(
            @varname(parameters_model.learning_rate.shared) => 0.3,
            @varname(parameters_model.inverse_temperature.shared) => 2.0,
        )
        @test loglikelihood(model, given) ≈
            sessions_by_hand(FULL_TABLE, fill(0.3, 3), fill(2.0, 3))
        @test logprior(model, given) ≈
            logpdf(Beta(2, 2), 0.3) + logpdf(LogNormal(0, 0.5), 2.0)
        @test returned(model, given).parameters_model_output.cognitive_parameters ==
            (; learning_rate=fill(0.3, 3), inverse_temperature=fill(2.0, 3))
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test Set(Turing.FlexiChains.parameters(chain)) == Set([
            @varname(parameters_model.learning_rate.shared),
            @varname(parameters_model.inverse_temperature.shared),
        ])
    end

    @testset "The environment can take different given parameters in each session, and only the sessions with something missing run it" begin
        #S1 misses a reward, which its environment gives around its own mean
        table = (; FULL_TABLE..., reward=[1.0, missing, 1.0, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0])
        sessions_info = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            table;
            environment=RewardsAroundMean(),
            impute_missing_actions=false,
        )
        model = full_model(
            TuringBackend(),
            sessions_info,
            (
                IndependentParameters(FULL_PRIORS),
                SessionwiseFixedParameters((;
                    S1=(; environment__mean_reward=0.6),
                    S2=(; environment__mean_reward=0.0),
                    S3=(; environment__mean_reward=1.0),
                )),
            ),
        )
        values = rand(Xoshiro(1), model)
        @test Set(keys(values)) == Set([
            @varname(parameters_model.learning_rate.sessions),
            @varname(parameters_model.inverse_temperature.sessions),
            @varname(sessions[1].timesteps[2].environment.reward.imputed),
        ])
        #S1's rewards, the imputed one and the two in the data, are scored against its own mean, since its environment runs, and the rewards of the other sessions aren't
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4],
            @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0, 3.0],
            @varname(sessions[1].timesteps[2].environment.reward.imputed) => 0.8,
        )
        with_imputed = (; table..., reward=[1.0, 0.8, 1.0, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0])
        @test logjoint(model, given) ≈
            sum(logpdf.(Beta(2, 2), [0.2, 0.3, 0.4])) +
              sum(logpdf.(LogNormal(0, 0.5), [1.0, 2.0, 3.0])) +
              sum(logpdf.(Normal(0.6, 1.0), [1.0, 0.8, 1.0])) +
              sessions_by_hand(with_imputed, [0.2, 0.3, 0.4], [1.0, 2.0, 3.0])
    end

    @testset "Sessions that run their environment and a session that doesn't save their trajectories in one vector, also in parallel" begin
        #S1 and S3 run their environment, whose mean is fixed, to impute a reward each, and S2 doesn't run it
        sessions_info = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            TWO_MISSING_REWARDS_TABLE;
            environment=RewardsAroundMean(),
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        @test [session.includes_environment for session in sessions_info.sessions] == [true, false, true]
        in_sequence = saving_full_model(
            sessions_info,
            IndependentParameters(FULL_PRIORS);
            fixed_parameters=(; environment__mean_reward=0.6),
        )
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4],
            @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0, 3.0],
            @varname(sessions[1].timesteps[2].environment.reward.imputed) => 0.8,
            @varname(sessions[3].timesteps[2].environment.reward.imputed) => 0.1,
        )

        #The rewards of S1 and S3, imputed and recorded, are scored against the environment, and those of S2 aren't
        with_imputed = (;
            TWO_MISSING_REWARDS_TABLE...,
            reward=[1.0, 0.8, 1.0, 0.0, 1.0, 1.0, 0.1, 0.0, 1.0],
        )
        @test logjoint(in_sequence, given) ≈
            sum(logpdf.(Beta(2, 2), [0.2, 0.3, 0.4])) +
              sum(logpdf.(LogNormal(0, 0.5), [1.0, 2.0, 3.0])) +
              sum(logpdf.(Normal(0.6, 1.0), [1.0, 0.8, 1.0, 1.0, 0.1, 0.0, 1.0])) +
              sessions_by_hand(with_imputed, [0.2, 0.3, 0.4], [1.0, 2.0, 3.0])

        #One vector of one type holds what each session saved: the states from the imputed rewards, and a record of the environment, which saves nothing, for every saved timestep, empty for S2 too
        saved = returned(in_sequence, given).saved_trajectories
        @test isconcretetype(eltype(saved))
        @test saved[1].states[2].expected_reward ≈ 0.6 + 0.2 * (0.8 - 0.6)
        @test saved[3].states[2].expected_reward ≈ 0.7 + 0.4 * (0.1 - 0.7)
        @test saved[1].environment.states == fill((;), 3)
        @test saved[2].environment.states == fill((;), 2)
        @test saved[2].environment.observations == fill((;), 2)

        #In parallel, the log density and what the sessions saved are the same
        in_parallel = Turing.DynamicPPL.setthreadsafe(
            saving_full_model(
                sessions_info,
                IndependentParameters(FULL_PRIORS);
                fixed_parameters=(; environment__mean_reward=0.6),
                parallelization=ParallelSessions(),
            ),
            true,
        )
        @test logjoint(in_parallel, given) ≈ logjoint(in_sequence, given)
        @test returned(in_parallel, given).saved_trajectories == saved
    end

    @testset "The cognitive model and the environment model can have a parameter of the same name, which the parameter model gives under two names" begin
        sessions_info = sessions_for_test(;
            environment=RewardsWithLearningRate(), impute_missing_actions=false
        )
        shared = IdenticalParameters((;
            learning_rate=Beta(2, 2), environment__learning_rate=Beta(2, 2)
        ))
        model = @test_logs full_model(TuringBackend(), sessions_info, shared)
        #Each has a variable of its own, with its own prior
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(parameters_model.learning_rate.shared),
            @varname(parameters_model.environment__learning_rate.shared),
        ])
        @test logprior(
            model,
            Dict(
                @varname(parameters_model.learning_rate.shared) => 0.3,
                @varname(parameters_model.environment__learning_rate.shared) => 0.6,
            ),
        ) ≈ logpdf(Beta(2, 2), 0.3) + logpdf(Beta(2, 2), 0.6)
        #sample checks the model before it samples, and accepts the two variables
        chain = sample(Xoshiro(1), model, Prior(), 5; progress=false)
        @test Set(Turing.FlexiChains.parameters(chain)) == Set([
            @varname(parameters_model.learning_rate.shared),
            @varname(parameters_model.environment__learning_rate.shared),
        ])
    end

    @testset "It can be sampled, and returned gives the parameters and the states of every session for each sample" begin
        sessions_info = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        model = saving_full_model(sessions_info, IndependentParameters(FULL_PRIORS))
        chain = sample(Xoshiro(1), model, NUTS(), 50; progress=false)
        @test size(chain, 1) == 50
        @test Set(Turing.FlexiChains.parameters(chain)) == Set([
            @varname(parameters_model.learning_rate.sessions),
            @varname(parameters_model.inverse_temperature.sessions),
        ])
        returned_values = returned(model, chain)
        @test length(returned_values) == 50
        @test length(
            returned_values[1].parameters_model_output.cognitive_parameters.learning_rate
        ) == 3
        @test [
            length(session.states) for session in returned_values[1].saved_trajectories
        ] == [3, 2, 4]
        #With the missing choice imputed, its latent is sampled too, by a sampler for discrete variables
        with_imputed = full_model(
            TuringBackend(), sessions_for_test(), IndependentParameters(FULL_PRIORS)
        )
        chain = @test_logs match_mode = :any sample(
            Xoshiro(1),
            with_imputed,
            Gibbs(
                (
                    @varname(parameters_model.learning_rate),
                    @varname(parameters_model.inverse_temperature),
                ) => NUTS(),
                @varname(sessions) => PG(5),
            ),
            20;
            progress=false,
        )
        @test @varname(sessions[3].timesteps[3].choice.imputed) in
            Turing.FlexiChains.parameters(chain)
    end

    @testset "A session whose parameters turn invalid gives the sample a log density of -Inf, and the downstream model doesn't run" begin
        table = (; FULL_TABLE..., choice=[0.2, 0.4, 0.6, 0.8, 1.0, 0.2, 0.4, 0.6, 0.8])
        saving_states = SaveTrajectories(; states=:expected_reward)
        sessions_info = sessions_for_test(
            RejectsHighExpectedReward(), table; save_cognitive_trajectories=saving_states
        )
        #A learning rate of 1.5 takes the expected reward of S2, rewarded 0 and then 1, above 0.99 on its second timestep
        sessions = turing_multiple_behavioral_sessions(
            sessions_info, (; learning_rate=[0.3, 1.5, 0.3])
        )
        @test logjoint(sessions, (;)) == -Inf
        #The other sessions run to their end, and S2 ends before that timestep
        saved = returned(sessions, (;)).saved_trajectories
        @test [session.parameters_valid for session in saved] == [true, false, true]
        @test map(session -> length(session.states), saved) == [3, 1, 4]
        @test isfinite(
            logjoint(
                turing_multiple_behavioral_sessions(
                    sessions_info, (; learning_rate=fill(0.3, 3))
                ),
                (;),
            ),
        )
        #The full model doesn't run its downstream model for such a sample, and returns the rest
        model = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters((; learning_rate=Uniform(0, 2)));
            downstream_model=MeasurementRegression([0.4, 0.6, 0.5]),
        )
        rejected = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.3, 1.5, 0.3],
            @varname(downstream_model.slope) => 0.8,
        )
        @test logjoint(model, rejected) == -Inf
        rejected_value = returned(model, rejected)
        @test rejected_value.downstream_values === nothing &&
            rejected_value.saved_trajectories[2].parameters_valid === false
        #What the parameter model computed beside the parameters is among the rest, empty for this one
        @test rejected_value.parameters_model_output.additional_output === (;)
        accepted = Dict(
            @varname(parameters_model.learning_rate.sessions) => fill(0.3, 3),
            @varname(downstream_model.slope) => 0.8,
        )
        @test isfinite(logjoint(model, accepted)) &&
            returned(model, accepted).downstream_values == 0.8
        #A sampler starts when most first draws are rejected
        without_downstream = saving_full_model(
            sessions_info, IndependentParameters((; learning_rate=Uniform(0, 2)))
        )
        for seed in 1:3
            chain = sample(Xoshiro(seed), without_downstream, NUTS(), 10; progress=false)
            @test size(chain, 1) == 10 && all(
                returned_value -> returned_value isa NamedTuple,
                returned(without_downstream, chain),
            )
        end
        #The chain of the trajectories says for every sample whether the parameters of each session stayed valid, and
        #the trajectories of a session end where they turned invalid
        prior_chain = sample(Xoshiro(4), without_downstream, Prior(), 40; progress=false)
        trajectories = sampled_session_trajectories(
            without_downstream, prior_chain; save_cognitive_trajectories=saving_states
        )
        valid_in_S2 = vec(trajectories[@varname(S2.parameters_valid)])
        @test any(valid_in_S2) && !all(valid_in_S2)
        lengths_in_S2 = map(length, vec(trajectories[@varname(S2.expected_reward)]))
        @test all(lengths_in_S2[valid_in_S2] .== 3) &&
            all(lengths_in_S2[.!valid_in_S2] .< 3)
        #A model that never sets parameters_valid has such an entry too, since a stopping criterion can make the parameters
        #invalid, and it is true for every sample
        plain = saving_full_model(
            sessions_for_test(; save_cognitive_trajectories=saving_states),
            IndependentParameters(FULL_PRIORS),
        )
        plain_chain = sample(Xoshiro(5), plain, Prior(), 5; progress=false)
        plain_names = Turing.FlexiChains.get_name.(
            keys(
                sampled_session_trajectories(
                    plain, plain_chain; save_cognitive_trajectories=saving_states
                ),
            ),
        )
        @test @varname(S2.parameters_valid) in plain_names
        @test all(
            vec(
                sampled_session_trajectories(
                    plain, plain_chain; save_cognitive_trajectories=saving_states
                )[@varname(S2.parameters_valid)],
            ),
        )
    end

    @testset "Sampling and finding a mode start when the first draw ends no session early, and can't start when it ends one early and a variable comes after" begin
        #With a learning rate above about 0.5, S2 turns invalid on its second timestep, so the downstream model doesn't run
        table = (; FULL_TABLE..., choice=[0.2, 0.4, 0.6, 0.8, 1.0, 0.2, 0.4, 0.6, 0.8])
        sessions_info = sessions_for_test(
            RejectsHighExpectedReward(),
            table;
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        with_downstream(prior) = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters((; learning_rate=prior));
            downstream_model=MeasurementRegression([0.4, 0.6, 0.5]),
        )
        #Priors under which no session turns invalid: NUTS, MAP and MLE start, also with the downstream model's variable
        never = with_downstream(Uniform(0, 0.4))
        @test size(sample(Xoshiro(1), never, NUTS(), 10; progress=false), 1) == 10
        @test isfinite(maximum_a_posteriori(never).lp) &&
            isfinite(maximum_likelihood(never).lp)
        #Priors under which the first draw, which Turing.jl takes the variables from, turns S2 invalid: the downstream
        #model's variable doesn't exist for it, so none of them starts, also from parameters that are valid
        concentrated = with_downstream(truncated(Normal(1.5, 0.01), 0, 2))
        start = InitFromParams((;
            parameters_model=(; learning_rate=(; sessions=fill(0.3, 3))),
            downstream_model=(; slope=0.0),
        ))
        @test_throws "downstream_model.slope" sample(
            Xoshiro(1), concentrated, NUTS(), 10; progress=false, initial_params=start
        )
        @test_throws "downstream_model.slope" maximum_a_posteriori(
            concentrated; initial_params=start
        )
        @test_throws "downstream_model.slope" maximum_likelihood(
            concentrated; initial_params=start
        )
        #Without anything after the timestep that turns invalid, a mode is found from valid parameters, which turn no
        #session invalid
        plain = full_model(
            TuringBackend(),
            sessions_for_test(RejectsHighExpectedReward(), table),
            IndependentParameters((; learning_rate=Uniform(0, 2))),
        )
        start_without_downstream = InitFromParams((;
            parameters_model=(; learning_rate=(; sessions=fill(0.3, 3)))
        ))
        @test isfinite(
            maximum_a_posteriori(plain; initial_params=start_without_downstream).lp
        )
        @test isfinite(
            maximum_likelihood(plain; initial_params=start_without_downstream).lp
        )
    end

    @testset "ParallelSessions runs the sessions over the threads, and needs the model to be marked thread-safe" begin
        sessions_info = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        parameters = (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0])
        in_sequence = turing_multiple_behavioral_sessions(sessions_info, parameters)
        in_parallel = turing_multiple_behavioral_sessions(
            sessions_info, parameters, (;), ParallelSessions()
        )
        @test_throws "The sessions run in parallel, so the model that is evaluated must be marked thread-safe with setthreadsafe(model, true) from DynamicPPL." logjoint(
            in_parallel, (;)
        )
        threadsafe = Turing.DynamicPPL.setthreadsafe(in_parallel, true)
        @test logjoint(threadsafe, (;)) ≈ logjoint(in_sequence, (;))
        @test returned(threadsafe, (;)).saved_trajectories[2].states ==
            returned(in_sequence, (;)).saved_trajectories[2].states
        #Sessions whose saved trajectories have different types give what they give in sequence, since S3 saves UnimputedMissingValue() for its missing choice
        saving_actions = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; outputs=:choice),
        )
        in_parallel_saving_actions = Turing.DynamicPPL.setthreadsafe(
            turing_multiple_behavioral_sessions(
                saving_actions, parameters, (;), ParallelSessions()
            ),
            true,
        )
        @test returned(in_parallel_saving_actions, (;)) ==
            returned(turing_multiple_behavioral_sessions(saving_actions, parameters), (;))
        #The full model passes it on
        full = Turing.DynamicPPL.setthreadsafe(
            saving_full_model(
                sessions_info,
                IndependentParameters(FULL_PRIORS);
                parallelization=ParallelSessions(),
            ),
            true,
        )
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4],
            @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0, 3.0],
        )
        @test loglikelihood(full, given) ≈
            sessions_by_hand(FULL_TABLE, [0.2, 0.3, 0.4], [1.0, 2.0, 3.0])
    end

    @testset "A chain from a model that saves nothing gives the states through returned with a copy that saves" begin
        unsaved_sessions = sessions_for_test(; impute_missing_actions=false)
        saving_sessions = MultipleSessionsInfo(
            unsaved_sessions;
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        unsaved = full_model(
            TuringBackend(), unsaved_sessions, IndependentParameters(FULL_PRIORS)
        )
        saving = saving_full_model(saving_sessions, IndependentParameters(FULL_PRIORS))
        chain = sample(Xoshiro(2), unsaved, NUTS(), 20; progress=false)
        returned_values = returned(saving, chain)
        @test length(returned_values) == 20
        @test [
            length(session.states) for session in returned_values[1].saved_trajectories
        ] == [3, 2, 4]
        @test returned(unsaved, chain)[1].saved_trajectories[1].states == fill((;), 3)
        #The first state of each session follows from the initial one, and the parameters are the chain's
        learning_rates =
            returned_values[1].parameters_model_output.cognitive_parameters.learning_rate
        @test returned_values[1].saved_trajectories[1].initial_timestep.states ==
            (; expected_reward=0.5)
        @test returned_values[1].saved_trajectories[1].states[1].expected_reward ≈
            0.5 + learning_rates[1] * (1.0 - 0.5)
    end

    @testset "Evaluating the sessions only allocates the distributions they keep, also with a column that can hold an ImputedMissingValue" begin
        function table_with(n_timesteps)
            return (;
                id=repeat([1, 2], inner=n_timesteps),
                reward=repeat([1.0, 0.0], n_timesteps),
                choice=Vector{Union{Missing,Bool}}(repeat([true, false], n_timesteps)),
            )
        end
        model_with(n_timesteps) = full_model(
            TuringBackend(),
            sessions_for_test(
                WithDefaultParameters(DistributionsJl()), table_with(n_timesteps)
            ),
            IndependentParameters(FULL_PRIORS),
        )
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3],
            @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0],
        )
        short_model = model_with(5_000)
        long_model = model_with(10_000)
        logjoint(short_model, given)
        logjoint(long_model, given)
        #Doubling the timesteps only adds the vectors of the distributions of the actions to condition on, about 23 bytes per timestep
        @test @allocated(logjoint(long_model, given)) -
              @allocated(logjoint(short_model, given)) <= 40 * 10_000
    end
end

## Parameter domains in fits ##

#The environment with rewards around a mean, with a domain for the mean
struct BoundedRewardsAroundMean <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    ::BoundedRewardsAroundMean, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(::BoundedRewardsAroundMean, context::ModelContext)
    return timestep_model(RewardsAroundMean(), context)
end
function CognitiveModeling.attribute_names(::BoundedRewardsAroundMean)
    return CognitiveModeling.attribute_names(RewardsAroundMean())
end
function CognitiveModeling.parameter_domains(::BoundedRewardsAroundMean)
    return (; mean_reward=Domain(; lower=0, upper=1),)
end

@testset "Parameter domains in fits" begin
    sessions_info = sessions_for_test(
        WithDomains(DistributionsJl()); impute_missing_actions=false
    )
    unchecked_sessions = sessions_for_test(
        WithDomains(DistributionsJl());
        impute_missing_actions=false,
        check_parameter_domains=false,
    )
    within_domains = IndependentParameters((;
        learning_rate=Beta(2, 2), inverse_temperature=LogNormal(0, 0.5)
    ))
    outside_domains = FixedParameters((; learning_rate=1.5, inverse_temperature=2.0))

    @testset "A value outside its domain stops the evaluation" begin
        model = @test_logs full_model(TuringBackend(), sessions_info, within_domains)
        @test isfinite(
            logjoint(
                model,
                Dict(
                    @varname(parameters_model.learning_rate.sessions) => fill(0.3, 3),
                    @varname(parameters_model.inverse_temperature.sessions) => fill(2.0, 3),
                ),
            ),
        )
        #A value that a sampler proposes is checked when the sessions run
        proposed_outside = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.3, 0.3, 1.5],
            @varname(parameters_model.inverse_temperature.sessions) => fill(2.0, 3),
        )
        @test_throws ParameterDomainError(
            "The parameter learning_rate of a cognitive model of type WithDomains{DistributionsJl} is 1.5, which is outside its domain, from 0 to 1.",
        ) logjoint(model, proposed_outside)
    end

    @testset "A number of ForwardDiff.jl that equals a bound of its domain is within it" begin
        Dual = Turing.ForwardDiff.Dual
        check(learning_rate) = CognitiveModeling.check_parameters_in_domains(
            WithDomains(DistributionsJl()), (; learning_rate, inverse_temperature=2.0)
        )
        #A learning rate of exactly 1 or 0, as when a transformation reaches the bound while a sampler explores, with a derivative that points beyond it
        @test check(Dual(1.0, 1.0e-30)) === nothing
        @test check(Dual(0.0, -1.0)) === nothing
        @test check(Dual(Dual(1.0, 1.0e-30), Dual(1.0e-30, 0.0))) === nothing
        @test_throws ParameterDomainError check(Dual(1.5, 0.0))
        @test_throws ParameterDomainError check(Dual(nextfloat(1.0), 1.0))
        @test_throws ParameterDomainError check(Dual(NaN, 1.0))
    end

    @testset "A fixed value outside its domain is an error when the sessions run" begin
        @test_throws ParameterDomainError(
            "The parameter learning_rate of a cognitive model of type WithDomains{DistributionsJl} is 1.5, which is outside its domain, from 0 to 1.",
        ) logjoint(full_model(TuringBackend(), sessions_info, outside_domains), (;))
        @test_throws ParameterDomainError logjoint(
            full_model(
                TuringBackend(),
                sessions_info,
                IndependentParameters((; inverse_temperature=LogNormal(0, 0.5)));
                fixed_parameters=(; learning_rate=1.5),
            ),
            Dict(@varname(parameters_model.inverse_temperature.sessions) => fill(2.0, 3)),
        )
    end

    @testset "Sessions that don't check the domains run with any value" begin
        unchecked = logjoint(
            full_model(TuringBackend(), unchecked_sessions, outside_domains), (;)
        )
        @test isfinite(unchecked)
        #The log density is that of the same model without domains
        @test unchecked == logjoint(
            full_model(
                TuringBackend(),
                sessions_for_test(; impute_missing_actions=false),
                outside_domains,
            ),
            (;),
        )
    end

    @testset "The parameters of an environment that runs are checked too" begin
        with_environment = sessions_for_test(
            WithDomains(DistributionsJl());
            environment=BoundedRewardsAroundMean(),
            include_environment=true,
            impute_missing_actions=false,
        )
        cognitive_parameters = FixedParameters((;
            learning_rate=0.3, inverse_temperature=2.0
        ))
        @test isfinite(
            logjoint(
                full_model(
                    TuringBackend(),
                    with_environment,
                    cognitive_parameters;
                    fixed_parameters=(; environment__mean_reward=0.5),
                ),
                (;),
            ),
        )
        #A fixed value outside its domain is an error when the sessions run
        @test_throws ParameterDomainError(
            "The parameter mean_reward of an environment model of type BoundedRewardsAroundMean is 2.0, which is outside its domain, from 0 to 1.",
        ) logjoint(
            full_model(
                TuringBackend(),
                with_environment,
                cognitive_parameters;
                fixed_parameters=(; environment__mean_reward=2.0),
            ),
            (;),
        )
        #A value that a sampler proposes is checked when the sessions run, for both models
        sampled = full_model(
            TuringBackend(),
            with_environment,
            (within_domains, IdenticalParameters((; environment__mean_reward=Beta(2, 2)))),
        )
        @test_throws ParameterDomainError(
            "The parameter mean_reward of an environment model of type BoundedRewardsAroundMean is 2.0, which is outside its domain, from 0 to 1.",
        ) logjoint(
            sampled,
            Dict(
                @varname(parameters_model.learning_rate.sessions) => fill(0.3, 3),
                @varname(parameters_model.inverse_temperature.sessions) => fill(2.0, 3),
                @varname(parameters_model.environment__mean_reward.shared) => 2.0,
            ),
        )
        @test_throws ParameterDomainError(
            "The parameter learning_rate of a cognitive model of type WithDomains{DistributionsJl} is 1.5, which is outside its domain, from 0 to 1.",
        ) logjoint(
            sampled,
            Dict(
                @varname(parameters_model.learning_rate.sessions) => [0.3, 0.3, 1.5],
                @varname(parameters_model.inverse_temperature.sessions) => fill(2.0, 3),
                @varname(parameters_model.environment__mean_reward.shared) => 0.5,
            ),
        )
    end

    @testset "A single session checks its parameters" begin
        session_info = first(sessions_info.sessions)
        parameters = (; learning_rate=1.5, inverse_temperature=2.0)
        @test_throws ParameterDomainError(
            "The parameter learning_rate of a cognitive model of type WithDomains{DistributionsJl} is 1.5, which is outside its domain, from 0 to 1.",
        ) logjoint(turing_behavioral_session(session_info, parameters), (;))
        @test isfinite(
            logjoint(
                turing_behavioral_session(first(unchecked_sessions.sessions), parameters),
                (;),
            ),
        )
    end

    @testset "A prior that reaches outside a domain is left to the check when the sessions run" begin
        outside_priors = IndependentParameters((;
            learning_rate=Normal(0, 1), inverse_temperature=LogNormal(0, 0.5)
        ))
        #The model is made without an error or a warning
        model = @test_logs full_model(TuringBackend(), sessions_info, outside_priors)
        #A value within the domain is evaluated, and a value outside it stops the evaluation
        @test isfinite(
            logjoint(
                model,
                Dict(
                    @varname(parameters_model.learning_rate.sessions) => fill(0.3, 3),
                    @varname(parameters_model.inverse_temperature.sessions) => fill(2.0, 3),
                ),
            ),
        )
        @test_throws ParameterDomainError(
            "The parameter learning_rate of a cognitive model of type WithDomains{DistributionsJl} is -0.5, which is outside its domain, from 0 to 1.",
        ) logjoint(
            model,
            Dict(
                @varname(parameters_model.learning_rate.sessions) => [0.3, 0.3, -0.5],
                @varname(parameters_model.inverse_temperature.sessions) => fill(2.0, 3),
            ),
        )
    end
end

@testset "A copy of a full model with other sessions keeps the environment running when its parameters are estimated" begin
    extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
    sessions_info = sessions_for_test(;
        environment=RewardsAroundMean(), impute_missing_actions=false
    )
    @test !any(session -> session.includes_environment, sessions_info.sessions)
    model = full_model(
        TuringBackend(),
        sessions_info,
        (
            IndependentParameters(FULL_PRIORS),
            IdenticalParameters((; environment__mean_reward=Normal())),
        ),
    )
    @test all(
        session -> session.includes_environment,
        model.args.prepared_full_model.sessions_info.sessions,
    )
    saving = extension.with_session_info(
        model,
        info -> MultipleSessionsInfo(
            info;
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        ),
        "sampled_session_trajectories",
    )
    @test all(
        session -> session.includes_environment,
        saving.args.prepared_full_model.sessions_info.sessions,
    )
end

@testset "session_model and multiple_sessions_model make the Turing.jl models with TuringBackend()" begin
    sessions_info = sessions_for_test(; impute_missing_actions=false)
    parameters = (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0])
    session_parameters = (; learning_rate=0.2, inverse_temperature=1.0)
    session_info = sessions_info.sessions[1]

    #The model of one session, without and with environment parameters
    @test session_model(TuringBackend(), session_info, session_parameters) ===
        turing_behavioral_session(session_info, session_parameters)
    with_environment = sessions_for_test(
        WithDefaultParameters(DistributionsJl()),
        TWO_MISSING_REWARDS_TABLE;
        environment=RewardsAroundMean(),
        impute_missing_actions=false,
    )
    @test session_model(
        TuringBackend(),
        with_environment.sessions[1],
        session_parameters,
        (; mean_reward=0.5),
    ) === turing_behavioral_session(
        with_environment.sessions[1], session_parameters, (; mean_reward=0.5)
    )

    #The model of several sessions, with the parallelization as a keyword
    @test multiple_sessions_model(TuringBackend(), sessions_info, parameters) ===
        turing_multiple_behavioral_sessions(
        sessions_info, parameters, (;), SerialSessions()
    )
    @test multiple_sessions_model(
        TuringBackend(), sessions_info, parameters; parallelization=ParallelSessions()
    ) === turing_multiple_behavioral_sessions(
        sessions_info, parameters, (;), ParallelSessions()
    )
end
