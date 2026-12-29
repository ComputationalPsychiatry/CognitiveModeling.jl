using FlexiChains: FlexiChains
using JET: JET

### A MODEL AND ITS SESSIONS ###
#A model which predicts the next outcome with its expected value, for the session info
struct PredictsNextOutcome <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::PredictsNextOutcome, context::InitializationContext
)
    return (; expected_value=0.0)
end
function CognitiveModeling.timestep_model(model::PredictsNextOutcome, context::ModelContext)
    r = context.input.outcome
    V₋₁ = context.previous_state.expected_value
    Vₜ = r isa AbstractNoValue ? V₋₁ : V₋₁ + context.parameters.learning_rate * (r - V₋₁)
    return ModelOutput((; prediction=Deterministic(Vₜ)), (; expected_value=Vₜ))
end
function CognitiveModeling.attribute_names(model::PredictsNextOutcome)
    return ModelAttributes(;
        parameters=:learning_rate,
        states=:expected_value,
        inputs=:outcome,
        outputs=:prediction,
    )
end

#Participant P1 has two blocks of one trial each, and P2 one block of one trial
const CHAIN_TABLE = (;
    participant=["P1", "P1", "P2"],
    block=[1, 2, 1],
    outcome=[1.0, 0.0, 1.0],
    prediction=[0.0, 0.3, 0.0],
)

#The sessions of the table, one for each participant, or one for each block of each participant
function chain_sessions(session_columns=:participant)
    return MultipleSessionsInfo(
        PredictsNextOutcome(),
        CHAIN_TABLE;
        observation_columns=:outcome,
        action_columns=:prediction,
        session_columns,
        who_starts=AgentStarts(),
    )
end

### RESULTS MADE BY HAND, SO THAT NO PPL IS NEEDED ###
#What a session saved, as turing_behavioral_session returns it under saved_trajectories, in a SessionTrajectories. Each
#kind is given as a vector over the timesteps from timestep 0, with an empty NamedTuple on every timestep when nothing
#of that kind is saved, and the environment's record in the same way when the session has one. The first element of
#each is kept apart, as the initial timestep, as a session keeps it, so that a chain which puts it in front of the
#vectors has them as they are given. Whether the parameters stayed valid is the default for models that can't set it
function saved_by_session(
    n_timesteps;
    observations=fill((;), n_timesteps + 1),
    actions=fill((;), n_timesteps + 1),
    action_distributions=fill((;), n_timesteps + 1),
    states=fill((;), n_timesteps + 1),
    environment=NoEnvironment(),
    parameters_valid=ValidByDefault(),
    submodel_states=(; cognitive_model=(;), environment=(;)),
)
    return SessionTrajectories(
        states[2:end],
        observations[2:end],
        actions[2:end],
        action_distributions[2:end],
        after_initial_timestep(environment),
        fill(1, n_timesteps),
        initial_timestep_of(
            (; states, observations, actions, action_distributions), environment
        ),
        parameters_valid,
        n_timesteps,
        nothing,
        submodel_states,
    )
end

#The record of an environment without its first element, and the first element of each vector of what a session saved,
#with those of its environment under environment when it has one
after_initial_timestep(environment::NoEnvironment) = environment
after_initial_timestep(environment::NamedTuple) = map(vector -> vector[2:end], environment)
initial_timestep_of(saved::NamedTuple, ::NoEnvironment) = map(first, saved)
function initial_timestep_of(saved::NamedTuple, environment::NamedTuple)
    return merge(map(first, saved), (; environment=map(first, environment)))
end

#What an environment's record looks like when it saves its level and the rewards it gave, from timestep 0
function environment_record(levels, rewards)
    n_saved = length(levels)
    return (;
        states=[(; level) for level in levels],
        observations=[(; reward=NoInitialValue()); [(; reward) for reward in rewards]],
        actions=fill((;), n_saved),
        observation_distributions=[
            (; reward=NoInitialValue());
            [(; reward=Deterministic(reward)) for reward in rewards]
        ],
    )
end

#What a session returns when it saves everything, with the outcomes it saw, the predictions it made and its expected values from timestep 0
function saves_everything(outcomes, predictions, expected_values)
    return saved_by_session(
        length(outcomes);
        observations=[
            (; outcome=NoInitialValue());
            [(; outcome) for outcome in outcomes]
        ],
        actions=[
            (; prediction=NoInitialValue());
            [(; prediction) for prediction in predictions]
        ],
        action_distributions=[
            (; prediction=NoInitialValue());
            [(; prediction=Deterministic(prediction)) for prediction in predictions]
        ],
        states=[(; expected_value) for expected_value in expected_values],
    )
end

#What a session returns when it saves its expected values only, from timestep 0
function saves_expected_values(expected_values)
    return saved_by_session(
        length(expected_values) - 1;
        states=[(; expected_value) for expected_value in expected_values],
    )
end

#What a full model returns, with the parameters of every session for both models in what the parameter model returned
function full_model_result(
    cognitive_parameters, saved_trajectories; environment_parameters=(;)
)
    return (;
        parameters_model_output=ParametersModelOutput(
            cognitive_parameters, environment_parameters, (;)
        ),
        saved_trajectories,
        downstream_values=nothing,
    )
end

#What turing_multiple_behavioral_sessions returns, with the parameters of every session and a vector of what each saved
function multiple_sessions_result(
    cognitive_parameters, saved_trajectories; environment_parameters=(;)
)
    return (; cognitive_parameters, environment_parameters, saved_trajectories)
end

#What turing_behavioral_session returns, with the parameters of the session and what it saved
function single_session_result(
    cognitive_parameters, saved_trajectories; environment_parameters=(;)
)
    return (; cognitive_parameters, environment_parameters, saved_trajectories)
end

#A downstream model, which the chains made by hand below have the variables of
struct RegressesMeasurements <: AbstractDownstreamModel end

#The returned values of two samples, as two iterations of one chain
two_samples(first_result, second_result) = reshape([first_result, second_result], 2, 1)

#Two samples of a full model of the sessions by participant, each with a learning rate for P1 and P2 and what they saved
const FULL_MODEL_RESULTS = two_samples(
    full_model_result(
        (; learning_rate=[0.5, 0.2]),
        [
            saves_everything([1.0, 0.0], [0.0, 0.3], [0.0, 0.0, 0.5]),
            saves_everything([1.0], [0.0], [0.0, 0.0]),
        ],
    ),
    full_model_result(
        (; learning_rate=[0.4, 0.1]),
        [
            saves_everything([1.0, 0.0], [0.0, 0.3], [0.0, 0.0, 0.4]),
            saves_everything([1.0], [0.0], [0.0, 0.0]),
        ],
    ),
)

### READING THE CHAIN ###
#The names of the entries of a chain as text, in their order, which reads the same with the VarName of FlexiChains 0.6 and 0.7
entry_names(chain) = [string(FlexiChains.get_name(key)) for key in keys(chain)]

#The values of the entry whose name is the given text, one for each sample
function entry(chain, name::String)
    return chain[only(
        filter(key -> string(FlexiChains.get_name(key)) == name, collect(keys(chain)))
    )]
end

@testset "FlexiChains extension" begin
    extension = Base.get_extension(CognitiveModeling, :CognitiveModelingFlexiChainsExt)
    @test extension isa Module

    #JET's test_package doesn't look inside extensions, so the extension is checked on its own
    @testset "JET" begin
        JET.test_package(extension; target_modules=(extension,))
    end

    @testset "The returned values of a full model give what each session saved, named after the session and the attribute, in the order of the sessions" begin
        chain = sampled_session_trajectories(FULL_MODEL_RESULTS, chain_sessions())
        @test chain isa FlexiChains.FlexiChain
        @test entry_names(chain) == [
            "P1.outcome",
            "P1.prediction",
            "P1.action_distributions.prediction",
            "P1.expected_value",
            "P2.outcome",
            "P2.prediction",
            "P2.action_distributions.prediction",
            "P2.expected_value",
        ]
        #What a session saved has a vector over its timesteps from timestep 0, for each sample
        @test size(entry(chain, "P1.expected_value")) == (2, 1)
        @test entry(chain, "P1.expected_value")[2] == [0.0, 0.0, 0.4]
        @test entry(chain, "P1.outcome")[1] == [NoInitialValue(), 1.0, 0.0]
        @test entry(chain, "P2.prediction")[1] == [NoInitialValue(), 0.0]
        @test entry(chain, "P1.action_distributions.prediction")[1] ==
            [NoInitialValue(), Deterministic(0.0), Deterministic(0.3)]
    end

    @testset "The vectors start with the initial timestep when it is asked for and was saved, and with the first timestep otherwise" begin
        #The default puts the initial timestep in front
        @test isequal(
            sampled_session_trajectories(
                FULL_MODEL_RESULTS, chain_sessions(); with_initial_timestep=true
            ),
            sampled_session_trajectories(FULL_MODEL_RESULTS, chain_sessions()),
        )
        #Without it, element t is timestep t, with the same entries
        chain = sampled_session_trajectories(
            FULL_MODEL_RESULTS, chain_sessions(); with_initial_timestep=false
        )
        @test entry_names(chain) == entry_names(
            sampled_session_trajectories(FULL_MODEL_RESULTS, chain_sessions())
        )
        @test entry(chain, "P1.expected_value")[2] == [0.0, 0.4]
        @test entry(chain, "P1.outcome")[1] == [1.0, 0.0]
        @test entry(chain, "P2.prediction")[1] == [0.0]
        @test entry(chain, "P1.action_distributions.prediction")[1] ==
            [Deterministic(0.0), Deterministic(0.3)]
        #A single session takes the keyword too
        single = two_samples(
            single_session_result(
                (; learning_rate=0.5), saves_expected_values([0.0, 0.0, 0.5])
            ),
            single_session_result(
                (; learning_rate=0.4), saves_expected_values([0.0, 0.0, 0.4])
            ),
        )
        @test entry(sampled_session_trajectories(single), "expected_value")[2] ==
            [0.0, 0.0, 0.4]
        @test entry(
            sampled_session_trajectories(single; with_initial_timestep=false),
            "expected_value",
        )[2] == [0.0, 0.4]
        #Sessions that didn't save the initial timestep have nothing to put in front, with either
        without_initial(expected_values) = SessionTrajectories(
            [(; expected_value) for expected_value in expected_values],
            fill((;), length(expected_values)),
            fill((;), length(expected_values)),
            fill((;), length(expected_values)),
            NoEnvironment(),
            fill(1, length(expected_values)),
            nothing,
            ValidByDefault(),
            length(expected_values),
            nothing,
        )
        not_saved = two_samples(
            single_session_result((; learning_rate=0.5), without_initial([0.0, 0.5])),
            single_session_result((; learning_rate=0.4), without_initial([0.0, 0.4])),
        )
        for with_initial_timestep in (true, false)
            @test entry(
                sampled_session_trajectories(not_saved; with_initial_timestep),
                "expected_value",
            )[2] == [0.0, 0.4]
        end
    end

    @testset "The parameters of the sessions are a chain of their own, with the environment's under environment" begin
        chain = sampled_session_parameters(FULL_MODEL_RESULTS, chain_sessions())
        @test entry_names(chain) == ["P1.learning_rate", "P2.learning_rate"]
        @test size(entry(chain, "P1.learning_rate")) == (2, 1)
        @test vec(entry(chain, "P1.learning_rate")) == [0.5, 0.4] &&
            vec(entry(chain, "P2.learning_rate")) == [0.2, 0.1]
        with_environment = two_samples(
            full_model_result(
                (; learning_rate=[0.5, 0.2]),
                [saves_expected_values([0.0, 0.0, 0.5]), saves_expected_values([0.0, 0.0])];
                environment_parameters=(; mean_reward=[0.6, 0.6]),
            ),
            full_model_result(
                (; learning_rate=[0.4, 0.1]),
                [saves_expected_values([0.0, 0.0, 0.4]), saves_expected_values([0.0, 0.0])];
                environment_parameters=(; mean_reward=[0.7, 0.7]),
            ),
        )
        chain = sampled_session_parameters(with_environment, chain_sessions())
        @test entry_names(chain) == [
            "P1.learning_rate",
            "P1.environment.mean_reward",
            "P2.learning_rate",
            "P2.environment.mean_reward",
        ]
        @test vec(entry(chain, "P2.environment.mean_reward")) == [0.6, 0.7]
        #It merges with the chain of the saved trajectories
        merged = merge(
            sampled_session_trajectories(with_environment, chain_sessions()), chain
        )
        @test entry_names(merged) == [
            "P1.expected_value",
            "P2.expected_value",
            "P1.learning_rate",
            "P1.environment.mean_reward",
            "P2.learning_rate",
            "P2.environment.mean_reward",
        ]
        #The returned values of several sessions give the same chain, and those of a single session the parameters without a session
        several = two_samples(
            multiple_sessions_result(
                (; learning_rate=[0.5, 0.2]),
                [saves_expected_values([0.0, 0.0, 0.5]), saves_expected_values([0.0, 0.0])];
                environment_parameters=(; mean_reward=[0.6, 0.6]),
            ),
            multiple_sessions_result(
                (; learning_rate=[0.4, 0.1]),
                [saves_expected_values([0.0, 0.0, 0.4]), saves_expected_values([0.0, 0.0])];
                environment_parameters=(; mean_reward=[0.7, 0.7]),
            ),
        )
        @test entry_names(sampled_session_parameters(several, chain_sessions())) ==
            entry_names(chain)
        @test vec(
            entry(sampled_session_parameters(several, chain_sessions()), "P2.learning_rate")
        ) == [0.2, 0.1]
        single = two_samples(
            single_session_result(
                (; learning_rate=0.5),
                saves_expected_values([0.0, 0.0, 0.5]);
                environment_parameters=(; mean_reward=0.6),
            ),
            single_session_result(
                (; learning_rate=0.4),
                saves_expected_values([0.0, 0.0, 0.4]);
                environment_parameters=(; mean_reward=0.7),
            ),
        )
        single_chain = sampled_session_parameters(single)
        @test entry_names(single_chain) == ["learning_rate", "environment.mean_reward"]
        @test vec(entry(single_chain, "learning_rate")) == [0.5, 0.4]
        @test entry_names(merge(sampled_session_trajectories(single), single_chain)) ==
            ["expected_value", "learning_rate", "environment.mean_reward"]
        #Results of another kind are errors
        @test_throws "With a MultipleSessionsInfo, the returned values must be what the model of full_model or of multiple_sessions_model returns for each sample" sampled_session_parameters(
            single, chain_sessions()
        )
        @test_throws "Without a session info, the returned values must be what the model of session_model returns for each sample" sampled_session_parameters(
            several
        )
    end

    @testset "What isn't saved has no entry" begin
        returned_values = two_samples(
            full_model_result(
                (; learning_rate=[0.5, 0.2]),
                [saves_expected_values([0.0, 0.0, 0.5]), saves_expected_values([0.0, 0.0])],
            ),
            full_model_result(
                (; learning_rate=[0.4, 0.1]),
                [saves_expected_values([0.0, 0.0, 0.4]), saves_expected_values([0.0, 0.0])],
            ),
        )
        @test entry_names(
            sampled_session_trajectories(returned_values, chain_sessions())
        ) == ["P1.expected_value", "P2.expected_value"]
    end

    @testset "The environment's record is under environment, named the same way" begin
        sessions = [
            saved_by_session(
                2;
                states=[(; expected_value) for expected_value in [0.0, 0.0, 0.5]],
                environment=environment_record([0.0, 0.1, 0.2], [1.0, 0.0]),
            ),
            saved_by_session(1; environment=environment_record([0.0, 0.1], [1.0])),
        ]
        chain = sampled_session_trajectories(
            reshape(
                [multiple_sessions_result((; learning_rate=[0.5, 0.2]), sessions)], 1, 1
            ),
            chain_sessions(),
        )
        @test entry_names(chain) == [
            "P1.expected_value",
            "P1.environment.reward",
            "P1.environment.observation_distributions.reward",
            "P1.environment.level",
            "P2.environment.reward",
            "P2.environment.observation_distributions.reward",
            "P2.environment.level",
        ]
        @test entry(chain, "P1.environment.level")[1] == [(0.0), 0.1, 0.2]
        @test entry(chain, "P2.environment.reward")[1] == [NoInitialValue(), 1.0]
        #An environment that saved nothing, as when it didn't run, has no entries
        empty_environment = saved_by_session(
            1;
            states=[(; expected_value=0.0), (; expected_value=0.5)],
            environment=(;
                states=fill((;), 2),
                observations=fill((;), 2),
                actions=fill((;), 2),
                observation_distributions=fill((;), 2),
            ),
        )
        @test entry_names(
            sampled_session_trajectories(
                reshape(
                    [single_session_result((; learning_rate=0.5), empty_environment)], 1, 1
                ),
            ),
        ) == ["expected_value"]
    end

    @testset "Whether the parameters stayed valid has an entry for sessions whose models can set it" begin
        #A Bool is what such models give, for each sample
        saved_of_samples = [
            saved_by_session(
                1; states=[(; expected_value=0.0), (; expected_value=0.5)], parameters_valid
            ) for parameters_valid in (true, false)
        ]
        chain = sampled_session_trajectories(
            two_samples(
                single_session_result((; learning_rate=0.5), saved_of_samples[1]),
                single_session_result((; learning_rate=0.9), saved_of_samples[2]),
            ),
        )
        @test entry_names(chain) == ["expected_value", "parameters_valid"]
        @test vec(entry(chain, "parameters_valid")) == [true, false]
        #Models that can't set it give the default, and have no entry
        @test entry_names(
            sampled_session_trajectories(
                reshape(
                    [
                        single_session_result(
                            (; learning_rate=0.5), saves_expected_values([0.0, 0.5])
                        ),
                    ],
                    1,
                    1,
                ),
            ),
        ) == ["expected_value"]
    end

    @testset "The returned values of several sessions have the same names, and those of a single session no symbol name of a session" begin
        sessions = [
            saves_everything([1.0, 0.0], [0.0, 0.3], [0.0, 0.0, 0.5]),
            saves_expected_values([0.0, 0.0]),
        ]
        chain = sampled_session_trajectories(
            reshape(
                [multiple_sessions_result((; learning_rate=[0.5, 0.2]), sessions)], 1, 1
            ),
            chain_sessions(),
        )
        @test entry_names(chain) == [
            "P1.outcome",
            "P1.prediction",
            "P1.action_distributions.prediction",
            "P1.expected_value",
            "P2.expected_value",
        ]
        chain = sampled_session_trajectories(
            reshape([single_session_result((; learning_rate=0.5), first(sessions))], 1, 1)
        )
        @test entry_names(chain) ==
            ["outcome", "prediction", "action_distributions.prediction", "expected_value"]
        @test entry(chain, "expected_value")[1] == [0.0, 0.0, 0.5]
    end

    @testset "The state of a submodel has an entry for each of its own states, from the trajectories alone, and another state that is a NamedTuple one entry" begin
        #The state keeps the perception's state under its name, whose own submodel inner has a state too, and beliefs of
        #the model's own, which are a NamedTuple
        states = [
            (; perception=(; expected_value, inner=(; count)), beliefs=(; cue=count)) for
            (count, expected_value) in enumerate([0.0, 0.5, 0.75])
        ]
        saved = saved_by_session(
            2;
            states,
            submodel_states=(;
                cognitive_model=(; perception=(; inner=(;))), environment=(;)
            ),
        )
        chain = sampled_session_trajectories(
            reshape([single_session_result((; learning_rate=0.5), saved)], 1, 1)
        )
        @test entry_names(chain) ==
            ["perception.expected_value", "perception.inner.count", "beliefs"]
        @test entry(chain, "perception.expected_value")[1] == [0.0, 0.5, 0.75]
        @test entry(chain, "beliefs")[1] == [(; cue=1), (; cue=2), (; cue=3)]
        #When only some of the states of a submodel were saved, those have entries
        saved_in_part = saved_by_session(
            2;
            states=map(state -> (; perception=(; state.perception.expected_value)), states),
            submodel_states=(;
                cognitive_model=(; perception=(; inner=(;))), environment=(;)
            ),
        )
        chain_in_part = sampled_session_trajectories(
            reshape([single_session_result((; learning_rate=0.5), saved_in_part)], 1, 1)
        )
        @test entry_names(chain_in_part) == ["perception.expected_value"]
        @test entry(chain_in_part, "perception.expected_value")[1] == [0.0, 0.5, 0.75]
    end

    @testset "Identifiers from several session columns are named by each column's name and value" begin
        sessions = [
            saves_expected_values([0.0, 0.5]),
            saves_expected_values([0.0, 0.0]),
            saves_expected_values([0.0, 0.2]),
        ]
        chain = sampled_session_trajectories(
            reshape(
                [multiple_sessions_result((; learning_rate=[0.5, 0.2, 0.1]), sessions)],
                1,
                1,
            ),
            chain_sessions((:participant, :block)),
        )
        @test entry_names(chain) == [
            "participant_P1__block_1.expected_value",
            "participant_P1__block_2.expected_value",
            "participant_P2__block_1.expected_value",
        ]
        @test entry(chain, "participant_P1__block_1.expected_value")[1] == [0.0, 0.5]
    end

    @testset "The samples are numbered as given" begin
        returned_values = fill(
            multiple_sessions_result(
                (; learning_rate=[0.5, 0.2]),
                [saves_expected_values([0.0, 0.0, 0.5]), saves_expected_values([0.0, 0.0])],
            ),
            3,
            2,
        )
        chain = sampled_session_trajectories(
            returned_values, chain_sessions(); iter_indices=11:13, chain_indices=[4, 7]
        )
        @test FlexiChains.iter_indices(chain) == 11:13 &&
            FlexiChains.chain_indices(chain) == [4, 7]
    end

    @testset "Results of the wrong kind, rejected samples and clashing names are errors" begin
        one_session = single_session_result(
            (; learning_rate=0.5), saves_expected_values([0.0, 0.0, 0.5])
        )
        one_of_several = multiple_sessions_result(
            (; learning_rate=[0.5]), [saves_expected_values([0.0, 0.0, 0.5])]
        )
        @test_throws "There are no returned values to make a chain of." sampled_session_trajectories(
            Matrix{Any}(undef, 0, 1)
        )
        @test_throws "With a MultipleSessionsInfo, the returned values must be what the model of full_model or of multiple_sessions_model returns" sampled_session_trajectories(
            reshape([one_session], 1, 1), chain_sessions()
        )
        @test_throws "Without a session info, the returned values must be what the model of session_model returns" sampled_session_trajectories(
            reshape([one_of_several], 1, 1)
        )
        #What a session saved alone isn't what a model returns
        @test_throws "Without a session info, the returned values must be what the model of session_model returns" sampled_session_trajectories(
            reshape([saves_expected_values([0.0, 0.0, 0.5])], 1, 1)
        )
        @test_throws "A sample has nothing as its returned value" sampled_session_trajectories(
            reshape([nothing, one_session], 2, 1)
        )
        @test_throws "The returned values have 1 sessions, but the session info has 2." sampled_session_trajectories(
            reshape([one_of_several], 1, 1), chain_sessions()
        )
        #A model can't name a state like an observation, but returned values made by hand can, which the chain refuses
        clashing = [
            saved_by_session(
                1;
                states=[(; outcome=0.1), (; outcome=0.2)],
                observations=[(; outcome=NoInitialValue()), (; outcome=1.0)],
            ),
            saves_expected_values([0.0, 0.0]),
        ]
        @test_throws "Two values would have the same name in the chain, P1.outcome" sampled_session_trajectories(
            reshape(
                [multiple_sessions_result((; learning_rate=[0.5, 0.2]), clashing)], 1, 1
            ),
            chain_sessions(),
        )
    end

    @testset "The variables of the parameter model are those under its name among the values of each sample, and those of the downstream model those under its name in the chain of a full model, without the names" begin
        name_of(names...) = extension.entry_name(names...)
        #Values that differ in each of three iterations of two chains
        values_from(start) =
            [start + iteration + 10 * chain for iteration in 1:3, chain in 1:2]
        #The values that the variables of a full model had in each sample, as a model that runs on every sample has them
        starts_of_names = [
            name_of(:parameters_model, :learning_rate, :sessions) => 100.0,
            name_of(:parameters_model, :environment__reward_probability, :shared) => 200.0,
            name_of(:sessions, :choice) => 300.0,
            name_of(:downstream_model, :slope) => 400.0,
        ]
        values_of_samples = [
            [name => start + iteration + 10 * chain for (name, start) in starts_of_names]
            for iteration in 1:3, chain in 1:2
        ]
        #The values of one name in every sample
        samples_of(name, value) =
            [[name_of(name...) => value] for iteration in 1:3, chain in 1:2]
        numbering = (; iter_indices=11:13, chain_indices=[4, 7])
        parameters_model_variables = CognitiveModeling.variables_of_parameters_model(
            values_of_samples,
            CompositeParameters(
                IndependentParameters((; learning_rate=1)),
                IdenticalParameters((; environment__reward_probability=1)),
            );
            numbering...,
        )
        #The samples are numbered as they are given, the parameters of the environment keep their prefix, and the variables keep the order of the values
        @test entry_names(parameters_model_variables) ==
            ["learning_rate.sessions", "environment__reward_probability.shared"]
        @test vec(entry(parameters_model_variables, "learning_rate.sessions")) ==
            vec(values_from(100.0))
        @test vec(
            entry(parameters_model_variables, "environment__reward_probability.shared")
        ) == vec(values_from(200.0))
        @test FlexiChains.iter_indices(parameters_model_variables) == 11:13 &&
            FlexiChains.chain_indices(parameters_model_variables) == [4, 7]
        @test isempty(FlexiChains.extras(parameters_model_variables))
        #The downstream model's are read from the chain of a full model, numbered as it is, without its log densities
        full_chain = FlexiChains.FlexiChain{FlexiChains.VarName}(
            3,
            2,
            Dict(
                FlexiChains.Parameter(
                    name_of(:parameters_model, :learning_rate, :sessions)
                ) => values_from(100.0),
                FlexiChains.Parameter(name_of(:sessions, :choice)) => values_from(300.0),
                FlexiChains.Parameter(name_of(:downstream_model, :slope)) =>
                    values_from(400.0),
                FlexiChains.Extra(:logjoint) => values_from(-500.0),
            );
            numbering...,
        )
        downstream_variables = CognitiveModeling.variables_of_downstream_model(
            full_chain, RegressesMeasurements()
        )
        @test entry_names(downstream_variables) == ["slope"]
        @test vec(entry(downstream_variables, "slope")) == vec(values_from(400.0))
        @test FlexiChains.iter_indices(downstream_variables) == 11:13 &&
            FlexiChains.chain_indices(downstream_variables) == [4, 7]
        @test isempty(FlexiChains.extras(downstream_variables))

        #Parts without variables are errors, which name their types
        only_sessions = samples_of((:sessions, :choice), 300.0)
        @test_throws "The parameter model of the full model, a FixedParameters, samples no variables, and nothing that it computed beside the parameters is read. sampled_session_parameters gives the parameters that it gave each session." CognitiveModeling.variables_of_parameters_model(
            only_sessions, FixedParameters((; learning_rate=0.3)); numbering...
        )
        @test_throws "The downstream model of the full model, a NoDownstreamModel, samples no variables." CognitiveModeling.variables_of_downstream_model(
            full_chain[[FlexiChains.Parameter(name_of(:sessions, :choice))]],
            NoDownstreamModel(),
        )

        #What the parameter model computed beside the parameters, given for every sample, has its entries under
        #additional_output, after the variables
        parameters_model = CompositeParameters(
            IndependentParameters((; learning_rate=1)),
            IdenticalParameters((; environment__reward_probability=1)),
        )
        outputs = [
            (; mean_learning_rate=0.1 * iteration + chain, predictions=[iteration, chain])
            for iteration in 1:3, chain in 1:2
        ]
        with_outputs = CognitiveModeling.variables_of_parameters_model(
            values_of_samples, parameters_model, outputs; numbering...
        )
        @test entry_names(with_outputs) == [
            "learning_rate.sessions",
            "environment__reward_probability.shared",
            "additional_output.mean_learning_rate",
            "additional_output.predictions",
        ]
        @test vec(entry(with_outputs, "additional_output.mean_learning_rate")) ==
            vec([0.1 * iteration + chain for iteration in 1:3, chain in 1:2])
        @test entry(with_outputs, "additional_output.predictions")[3, 2] == [3, 2]
        @test vec(entry(with_outputs, "learning_rate.sessions")) == vec(values_from(100.0))
        @test FlexiChains.iter_indices(with_outputs) == 11:13 &&
            FlexiChains.chain_indices(with_outputs) == [4, 7]
        #Nothing adds nothing, and is the default
        @test entry_names(
            CognitiveModeling.variables_of_parameters_model(
                values_of_samples, parameters_model, nothing; numbering...
            ),
        ) == ["learning_rate.sessions", "environment__reward_probability.shared"]
        #A parameter model that samples nothing has what it computed alone
        @test entry_names(
            CognitiveModeling.variables_of_parameters_model(
                only_sessions, FixedParameters((; learning_rate=0.3)), outputs; numbering...
            ),
        ) == ["additional_output.mean_learning_rate", "additional_output.predictions"]
        #A variable of the parameter model can't be under the name of the entries
        named_as_output = samples_of((:parameters_model, :additional_output, :shared), 0.0)
        @test_throws "The chain has what the parameter model computed beside the parameters under additional_output, but the parameter model has a variable under that name too. sampled_parameters_model(model, chain; with_additional_output = false) gives the variables alone." CognitiveModeling.variables_of_parameters_model(
            named_as_output,
            IdenticalParameters((; additional_output=1)),
            outputs;
            numbering...,
        )
        @test entry_names(
            CognitiveModeling.variables_of_parameters_model(
                named_as_output, IdenticalParameters((; additional_output=1)); numbering...
            ),
        ) == ["additional_output.shared"]

        #A variable of the parameter model can be named environment
        named_environment = samples_of((:parameters_model, :environment, :shared), 0.0)
        @test entry_names(
            CognitiveModeling.variables_of_parameters_model(
                named_environment, IdenticalParameters((; environment=1)); numbering...
            ),
        ) == ["environment.shared"]
    end

    @testset "A state or a parameter of the cognitive model can be named environment, unless the environment has entries in the chain too, which are under that name" begin
        #Without an environment, a state named environment is an entry of the cognitive model
        trajectories_with_state(environment) = sampled_session_trajectories(
            reshape(
                [
                    multiple_sessions_result(
                        (; learning_rate=[0.5, 0.2]),
                        [
                            saved_by_session(
                                1;
                                states=[(; environment=0.1), (; environment=0.2)],
                                environment,
                            ),
                            saves_expected_values([0.0, 0.0]),
                        ],
                    ),
                ],
                1,
                1,
            ),
            chain_sessions(),
        )
        @test "P1.environment" in entry_names(trajectories_with_state(NoEnvironment()))
        #An environment that saved nothing has no entries either
        saved_nothing = (;
            states=fill((;), 2),
            observations=fill((;), 2),
            actions=fill((;), 2),
            observation_distributions=fill((;), 2),
        )
        @test "P1.environment" in entry_names(trajectories_with_state(saved_nothing))
        #An environment that saved its level and its rewards has its entries under environment
        @test_throws "The chain has the entries of the environment model under environment, but the cognitive model has a state named environment too." trajectories_with_state(
            environment_record([0.5, 0.6], [1.0])
        )

        #A parameter named environment is an entry of the cognitive model, unless the sessions have parameters of the
        #environment model too
        saved = [saves_expected_values([0.0, 0.0, 0.5]), saves_expected_values([0.0, 0.0])]
        parameters_of_sessions(environment_parameters) = sampled_session_parameters(
            reshape(
                [
                    multiple_sessions_result(
                        (; environment=[0.5, 0.2]), saved; environment_parameters
                    ),
                ],
                1,
                1,
            ),
            chain_sessions(),
        )
        @test entry_names(parameters_of_sessions((;))) ==
            ["P1.environment", "P2.environment"]
        @test_throws "The chain has the parameters of the environment model under environment, but the cognitive model has a parameter named environment too." parameters_of_sessions((;
            mean_reward=[0.6, 0.6]
        ))
        #A single session in the same way
        parameters_of_session(environment_parameters) = sampled_session_parameters(
            reshape(
                [
                    single_session_result(
                        (; environment=0.5),
                        saves_expected_values([0.0, 0.0, 0.5]);
                        environment_parameters,
                    ),
                ],
                1,
                1,
            ),
        )
        @test entry_names(parameters_of_session((;))) == ["environment"]
        @test_throws "but the cognitive model has a parameter named environment too." parameters_of_session((;
            mean_reward=0.6
        ))
    end

    @testset "What a downstream model returned is one entry, apart from the measurements of a RegressionDownstreamModel, which have an entry for each session" begin
        #What a downstream model of one's own returned, in three iterations of two chains
        returned = [(; slope=iteration + 10 * chain) for iteration in 1:3, chain in 1:2]
        chain = sampled_downstream_values(
            returned,
            NoDownstreamModel(),
            chain_sessions();
            iter_indices=11:13,
            chain_indices=[4, 7],
        )
        @test entry_names(chain) == ["downstream_values"]
        @test entry(chain, "downstream_values") == returned
        @test FlexiChains.iter_indices(chain) == 11:13
        @test FlexiChains.chain_indices(chain) == [4, 7]
        #A session of a regression of measurements has the values of its rows: a vector over its timesteps, the value of the session for a regression with a row for each session, and nothing in a sample whose downstream model didn't run
        values_of_rows = extension.values_of_rows
        @test values_of_rows((; rating=[0.1, 0.2, 0.3]), :rating, [2, 3], [1, 1, 2]) ==
            [0.2, 0.3]
        @test values_of_rows((; symptoms=[5.0, 6.0]), :symptoms, [2], nothing) == 6.0
        @test values_of_rows(nothing, :rating, [2, 3], [1, 1, 2]) === nothing
    end

    @testset "What the parts of a CompositeDownstreamModel returned are the entries of each part, under the name of the part" begin
        #What two downstream models of one's own returned, in three iterations of two chains, with a sample whose parameters turned invalid in a session, for which no downstream model runs
        returned = Matrix{Any}([
            (; slopes=(; slope=iteration + 10 * chain), counts=iteration) for
            iteration in 1:3, chain in 1:2
        ])
        returned[2, 1] = nothing
        chain = sampled_downstream_values(
            returned,
            CompositeDownstreamModel(;
                slopes=NoDownstreamModel(), counts=NoDownstreamModel()
            ),
            chain_sessions();
            iter_indices=11:13,
            chain_indices=[4, 7],
        )
        @test entry_names(chain) == ["slopes.downstream_values", "counts.downstream_values"]
        @test entry(chain, "slopes.downstream_values")[3, 2] == (; slope=23)
        @test entry(chain, "slopes.downstream_values")[2, 1] === nothing
        @test entry(chain, "counts.downstream_values")[:, 2] == [1, 2, 3]
        @test entry(chain, "counts.downstream_values")[2, 1] === nothing
        @test FlexiChains.iter_indices(chain) == 11:13
        @test FlexiChains.chain_indices(chain) == [4, 7]
        #A part that is a composite itself has its entries under both names
        nested = sampled_downstream_values(
            [(; outer=(; inner=iteration)) for iteration in 1:3, chain in 1:2],
            CompositeDownstreamModel(;
                outer=CompositeDownstreamModel(; inner=NoDownstreamModel())
            ),
            chain_sessions(),
        )
        @test entry_names(nested) == ["outer.inner.downstream_values"]
        @test entry(nested, "outer.inner.downstream_values")[:, 1] == [1, 2, 3]
        #What a part returned for one sample, which is nothing when the downstream model didn't run
        @test extension.value_of_part((; counts=3), :counts) == 3
        @test extension.value_of_part(nothing, :counts) === nothing
    end
end
