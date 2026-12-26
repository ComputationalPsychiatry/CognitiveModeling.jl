### MODELS FOR THE TESTS ###
#Lists its attributes, which is all that preparing a session needs from a model
struct SessionCounter <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::SessionCounter)
    return ModelAttributes(;
        parameters=:probability, states=:n_timesteps, inputs=:reward, outputs=:choice
    )
end

#Lists two observations, so that a single vector or a single column name can't say which is which
struct ObservesRewardAndCue <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::ObservesRewardAndCue)
    return ModelAttributes(;
        parameters=:probability,
        states=:n_timesteps,
        inputs=(:reward, :cue),
        outputs=:choice,
    )
end

#An environment which gives the reward, and one which gives nothing. The choice it receives is its input
struct GivesReward <: AbstractEnvironmentModel end
function CognitiveModeling.attribute_names(::GivesReward)
    return ModelAttributes(; parameters=:scale, states=(), inputs=:choice, outputs=:reward)
end
struct GivesNoReward <: AbstractEnvironmentModel end
function CognitiveModeling.attribute_names(::GivesNoReward)
    return ModelAttributes(; parameters=(), states=(), inputs=(), outputs=())
end

#An environment which names the choice and the reward otherwise, and gives a cue which the counter doesn't observe
struct GivesPayoffAndCue <: AbstractEnvironmentModel end
function CognitiveModeling.attribute_names(::GivesPayoffAndCue)
    return ModelAttributes(;
        parameters=:scale, states=(), inputs=:pull, outputs=(:payoff, :cue)
    )
end

#A parameter model of one's own, without any of the optional methods
struct ParametersModelOfOwn <: AbstractParametersModel end

#A model whose reward, its input, is between 0 and 1, and whose choice, its output, is 1 or 2
struct ChoosesWithinDomains <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::ChoosesWithinDomains)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end
function CognitiveModeling.input_domains(::ChoosesWithinDomains)
    return (; reward=Domain(; lower=0, upper=1))
end
function CognitiveModeling.output_domains(::ChoosesWithinDomains)
    return (; choice=Domain(; possible_values=(1, 2)))
end

#Models whose domains of inputs or outputs aren't right: for an input it doesn't have, and not Domains
struct DomainForAnotherInput <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::DomainForAnotherInput)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end
CognitiveModeling.input_domains(::DomainForAnotherInput) = (; cue=Domain(; lower=0))
struct DomainForAnotherState <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::DomainForAnotherState)
    return ModelAttributes(;
        parameters=(), states=:expected_reward, inputs=:reward, outputs=:choice
    )
end
CognitiveModeling.state_domains(::DomainForAnotherState) = (; value=Domain(; lower=0))

#A submodel and an environment model with a domain for a state that they don't have, and a model with that submodel
struct SubmodelWithDomainForAnotherState <: AbstractSubmodel end
function CognitiveModeling.attribute_names(::SubmodelWithDomainForAnotherState)
    return ModelAttributes(; parameters=(), states=:expected_reward, inputs=(), outputs=())
end
function CognitiveModeling.state_domains(::SubmodelWithDomainForAnotherState)
    return (; value=Domain(; lower=0))
end
struct HasSubmodelWithDomainForAnotherState <: AbstractCognitiveModel
    perception::SubmodelWithDomainForAnotherState
end
function CognitiveModeling.submodel_fields(::HasSubmodelWithDomainForAnotherState)
    return (:perception,)
end
function CognitiveModeling.attribute_names(::HasSubmodelWithDomainForAnotherState)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end
struct EnvironmentWithDomainForAnotherState <: AbstractEnvironmentModel end
function CognitiveModeling.attribute_names(::EnvironmentWithDomainForAnotherState)
    return ModelAttributes(;
        parameters=:scale, states=:n_rewards, inputs=:choice, outputs=:reward
    )
end
function CognitiveModeling.state_domains(::EnvironmentWithDomainForAnotherState)
    return (; value=Domain(; lower=0))
end
struct StateDomainsNotDomains <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::StateDomainsNotDomains)
    return ModelAttributes(;
        parameters=(), states=:expected_reward, inputs=:reward, outputs=:choice
    )
end
CognitiveModeling.state_domains(::StateDomainsNotDomains) = (; expected_reward=(0, 1))
#Models with a domain of a parameter and a default value under names that they don't have
struct DomainForAnotherParameter <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::DomainForAnotherParameter)
    return ModelAttributes(;
        parameters=:learning_rate, states=(), inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.parameter_domains(::DomainForAnotherParameter)
    return (; learning_rte=Domain(; lower=0, upper=1))
end
struct DefaultForAnotherParameter <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::DefaultForAnotherParameter)
    return ModelAttributes(;
        parameters=:learning_rate, states=(), inputs=:reward, outputs=:choice
    )
end
CognitiveModeling.default_parameters(::DefaultForAnotherParameter) = (; learning_rte=0.1)
struct OutputDomainsNotDomains <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::OutputDomainsNotDomains)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end
CognitiveModeling.output_domains(::OutputDomainsNotDomains) = (; choice=(1, 2))

@testset "Types for data" begin
    @testset "The marker for a missing value is its own type, apart from the one for nothing happening" begin
        @test ImputedMissingValue() === ImputedMissingValue()
        @test ImputedMissingValue() !== NoValue()
        @test !(ImputedMissingValue() isa AbstractNoValue)
        @test isbitstype(ImputedMissingValue)
    end

    @testset "The marker for a missing value that isn't imputed is passed on like those for nothing happening" begin
        @test UnimputedMissingValue() === UnimputedMissingValue()
        @test UnimputedMissingValue() isa AbstractNoValue
        @test UnimputedMissingValue() !== ImputedMissingValue()
        @test isbitstype(UnimputedMissingValue)
        @test_throws MethodError UnimputedMissingValue() + 1
    end

    @testset "The marker for a value to simulate is its own type, apart from the one for a missing value" begin
        @test SimulatedMissingValue() === SimulatedMissingValue()
        @test SimulatedMissingValue() !== ImputedMissingValue()
        @test !(SimulatedMissingValue() isa AbstractNoValue)
        @test isbitstype(SimulatedMissingValue)
        @test_throws MethodError SimulatedMissingValue() + 1
    end

    @testset "It can stand in for one entry of the actions and observations" begin
        action = (; choice=ImputedMissingValue(), bet=1.0)
        @test action.choice isa ImputedMissingValue && action.bet == 1.0
        #Unlike missing, it doesn't pass through arithmetic without an error
        @test_throws MethodError ImputedMissingValue() + 1
        @test_throws MethodError ImputedMissingValue() * 2.0
    end
end

const COUNTER_REWARDS = (; reward=[1.0, 0.0, 1.0])
const COUNTER_CHOICES = (; choice=[true, false, true])

@testset "SessionInfo" begin
    @testset "It keeps the data, the models and the settings, with their defaults" begin
        session_info = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        )
        @test session_info.cognitive_model === SessionCounter()
        @test session_info.environment === NoEnvironment()
        @test session_info.observations === COUNTER_REWARDS &&
            session_info.actions === COUNTER_CHOICES
        @test session_info.actions_to_condition_on == (; choice=[true, false, true])
        @test session_info.observations_to_condition_on == (; reward=[1.0, 0.0, 1.0])
        @test session_info.n_timesteps == 3
        @test session_info.who_starts === EnvironmentStarts()
        @test session_info.timestep_sizes == 1
        @test session_info.saved_timestep_sizes == Int[]
        @test session_info.save_cognitive_trajectories === SaveTrajectories()
        @test session_info.save_environment_trajectories === SaveTrajectories()
        @test session_info.last_timestep_with_action == 3 &&
            session_info.last_timestep_with_observation == 3
        @test session_info.check_parameter_domains === true
        @test session_info.previous_observation === (; reward=NoInitialValue())
        @test session_info.previous_action === (; choice=NoInitialValue())
        @test !CognitiveModeling.has_environment(session_info)
        @test CognitiveModeling.action_names_to_condition_on(session_info) ===
            Val((:choice,))
        #Without an environment, no observation is scored, so none is named for scoring
        @test CognitiveModeling.observation_names_to_condition_on(session_info) === Val(())
    end

    @testset "A SaveTrajectories can only select names that the models list" begin
        @test_throws "The SaveTrajectories selects the states (:surprise,), but the states in the attributes of a cognitive model of type SessionCounter" SessionInfo(
            SessionCounter(),
            (; reward=[1.0, 0.0, 1.0]),
            COUNTER_CHOICES;
            who_starts=AgentStarts(),
            save_cognitive_trajectories=SaveTrajectories(; states=:surprise),
        )
        @test_throws "The SaveTrajectories selects the outputs (:cue,), but the outputs in the attributes of an environment model of type GivesReward" SessionInfo(
            SessionCounter(),
            (; reward=[1.0, ImputedMissingValue(), 1.0]),
            COUNTER_CHOICES;
            impute_missing_observations=true,
            who_starts=AgentStarts(),
            environment=GivesReward(),
            save_environment_trajectories=SaveTrajectories(; outputs=:cue),
        )
    end

    @testset "With maps of names, the environment's data and start are in its own names" begin
        session_info = SessionInfo(
            SessionCounter(),
            (; reward=[1.0, ImputedMissingValue(), 0.0]),
            COUNTER_CHOICES;
            impute_missing_observations=true,
            who_starts=AgentStarts(),
            environment=GivesPayoffAndCue(),
            observation_map=NameMap(:payoff => :reward),
            action_map=NameMap(:choice => :pull),
        )
        @test session_info.observation_map === NameMap(:payoff => :reward)
        @test session_info.action_map === NameMap(:choice => :pull)
        #The data stays in the cognitive model's names
        @test keys(session_info.observations) == (:reward,)
        #The environment's data has its own names, and the cue, which isn't passed on, is imputed on every timestep
        @test isequal(
            session_info.environment_observations.payoff, [1.0, ImputedMissingValue(), 0.0]
        )
        @test session_info.environment_observations.cue == fill(ImputedMissingValue(), 3)
        @test session_info.previous_environment_observation ===
            (; payoff=NoInitialValue(), cue=NoInitialValue())
        #The observations to condition on are in the environment's names
        @test keys(session_info.observations_to_condition_on) == (:payoff,)
        @test session_info.observations_to_condition_on.payoff == [1.0, 0.0]
        #A copy prepared again keeps the maps
        @test SessionInfo(
            session_info;
            save_cognitive_trajectories=SaveTrajectories(; states=:n_timesteps),
        ).observation_map === NameMap(:payoff => :reward)
        @test decondition_sessions(session_info).action_map === NameMap(:choice => :pull)
        #In the deconditioned copy, the cue is simulated like the observations, also in a copy of the copy, which is
        #prepared again
        deconditioned = decondition_sessions(session_info)
        @test deconditioned.environment_observations.cue == fill(SimulatedMissingValue(), 3)
        @test SessionInfo(
            deconditioned;
            save_cognitive_trajectories=SaveTrajectories(; states=:n_timesteps),
        ).environment_observations.cue == fill(SimulatedMissingValue(), 3)
    end

    @testset "Maps of names must fit the models, and need an environment" begin
        @test_throws "The observation_map gives the observations (:feedback,), but the attributes of a cognitive model of type SessionCounter have (:reward,) as inputs." SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=AgentStarts(),
            environment=GivesPayoffAndCue(),
            observation_map=NameMap(:payoff => :feedback),
            action_map=NameMap(:choice => :pull),
        )
        @test_throws "The attributes of a cognitive model of type SessionCounter have the observations (:reward,) as inputs, but an environment model of type GivesPayoffAndCue gives (:payoff, :cue)." SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=AgentStarts(),
            environment=GivesPayoffAndCue(),
        )
        @test_throws "A session without an environment takes no observation_map or action_map" SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=AgentStarts(),
            observation_map=NameMap(:reward),
        )
    end

    @testset "The settings are kept as given" begin
        session_info = SessionInfo(
            SessionCounter(),
            (; reward=[1.0, ImputedMissingValue(), 1.0]),
            COUNTER_CHOICES;
            impute_missing_observations=true,
            who_starts=AgentStarts(),
            environment=GivesReward(),
            timestep_sizes=[0.5, 1.0, 1.5],
            save_cognitive_trajectories=SaveTrajectories(; states=:n_timesteps),
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
            check_parameter_domains=false,
            previous_action=(; choice=false),
        )
        @test session_info.environment === GivesReward() &&
            CognitiveModeling.has_environment(session_info)
        @test session_info.who_starts === AgentStarts()
        @test session_info.timestep_sizes == [0.5, 1.0, 1.5]
        @test session_info.saved_timestep_sizes == [0.5, 1.0, 1.5]
        @test session_info.save_cognitive_trajectories ===
            SaveTrajectories(; states=:n_timesteps)
        @test session_info.save_environment_trajectories ===
            SaveTrajectories(; outputs=:reward)
        @test session_info.last_timestep_with_action == 3 &&
            session_info.last_timestep_with_observation == 3
        @test session_info.check_parameter_domains === false
        @test session_info.previous_action === (; choice=false)
        #The observations to condition on leave out the missing one, and are named for scoring with an environment
        @test session_info.observations_to_condition_on == (; reward=[1.0, 1.0])
        @test CognitiveModeling.observation_names_to_condition_on(session_info) ===
            Val((:reward,))
        @test_throws UndefKeywordError SessionInfo(
            SessionCounter(), COUNTER_REWARDS, COUNTER_CHOICES
        )
        @test_throws MethodError SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            parallelization=SerialSessions(),
        )
    end

    @testset "A copy with other SaveTrajectories has the sizes it returns made again, and everything else the same" begin
        session_info = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            timestep_sizes=0.5,
            check_parameter_domains=false,
        )
        copy = SessionInfo(
            session_info;
            save_cognitive_trajectories=SaveTrajectories(; states=:n_timesteps),
        )
        @test copy.save_cognitive_trajectories === SaveTrajectories(; states=:n_timesteps)
        @test copy.save_environment_trajectories === SaveTrajectories()
        @test copy.saved_timestep_sizes == [0.5, 0.5, 0.5] &&
            session_info.saved_timestep_sizes == Float64[]
        @test copy.observations === session_info.observations &&
            copy.actions === session_info.actions &&
            copy.actions_to_condition_on == session_info.actions_to_condition_on
        @test copy.who_starts === EnvironmentStarts() && copy.timestep_sizes == 0.5
        @test copy.last_timestep_with_action == 3 &&
            copy.last_timestep_with_observation == 3
        @test copy.check_parameter_domains === false
        #Saving the environment's trajectories makes a session with one run its environment
        with_environment = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
        )
        @test !with_environment.includes_environment
        saving = SessionInfo(
            with_environment;
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )
        @test saving.includes_environment &&
            saving.save_environment_trajectories === SaveTrajectories(; outputs=:reward) &&
            saving.save_cognitive_trajectories === SaveTrajectories()
    end

    @testset "The last timesteps with an action and with an observation say where the data continues, after which a stopping criterion ends a session without making the parameters invalid" begin
        counter_session(observations, actions; keywords...) = SessionInfo(
            SessionCounter(),
            observations,
            actions;
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
            impute_missing_observations=true,
            impute_missing_actions=true,
            keywords...,
        )
        last_timesteps(session_info) = (
            session_info.last_timestep_with_observation,
            session_info.last_timestep_with_action,
        )
        #With data on every timestep, both are the last timestep, and with none they are 0
        @test last_timesteps(counter_session(COUNTER_REWARDS, COUNTER_CHOICES)) == (3, 3)
        @test last_timesteps(
            counter_session(
                (; reward=fill(ImputedMissingValue(), 3)),
                (; choice=fill(ImputedMissingValue(), 3)),
            ),
        ) == (0, 0)
        #Each kind has its own, a marker for nothing happening is data, and a value to simulate isn't
        @test last_timesteps(
            counter_session(
                (; reward=[1.0, ImputedMissingValue(), ImputedMissingValue()]),
                (; choice=[true, false, ImputedMissingValue()]),
            ),
        ) == (1, 2)
        @test last_timesteps(
            counter_session(
                (; reward=[1.0, SimulatedMissingValue(), SimulatedMissingValue()]),
                (; choice=[true, false, SimulatedMissingValue()]),
            ),
        ) == (1, 2)
        #The data continues after a timestep with an action after it, and with an observation after it only when the session includes its environment, which scores the observations
        included = counter_session(
            (; reward=[1.0, ImputedMissingValue(), NoValue()]),
            (; choice=[true, ImputedMissingValue(), ImputedMissingValue()]),
        )
        @test last_timesteps(included) == (3, 1) && included.includes_environment
        @test CognitiveModeling.data_continues_after(included, 2) &&
            !CognitiveModeling.data_continues_after(included, 3)
        left_out = CognitiveModeling.remake_session_without_environment(included)
        @test CognitiveModeling.data_continues_after(left_out, 0) &&
            !CognitiveModeling.data_continues_after(left_out, 1)
        @test CognitiveModeling.last_timestep_with_data((;)) == 0
    end

    @testset "A value to simulate is sampled as a missing one is: it isn't conditioned on, and the environment runs for it" begin
        session_info = SessionInfo(
            SessionCounter(),
            (; reward=[1.0, SimulatedMissingValue(), 1.0]),
            (; choice=[true, SimulatedMissingValue(), true]);
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
        )
        @test session_info.includes_environment
        @test session_info.actions_to_condition_on.choice == [true, true]
        @test session_info.observations_to_condition_on.reward == [1.0, 1.0]
        #Without an environment, a value to simulate among the observations is an error, as a missing one is
        @test_throws "The observations have entries that are ImputedMissingValue() or SimulatedMissingValue(), but no environment was given to impute or simulate them." SessionInfo(
            SessionCounter(),
            (; reward=[1.0, SimulatedMissingValue(), 1.0]),
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        )
    end

    @testset "A missing in the data becomes ImputedMissingValue by default" begin
        session_info = @test_logs (:warn, r"^1 observation is missing in the session") (
            :warn, r"^1 action is missing in the session"
        ) SessionInfo(
            SessionCounter(),
            (; reward=[1.0, missing, 1.0]),
            (; choice=[true, missing, true]);
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
        )
        @test session_info.observations.reward == [1.0, ImputedMissingValue(), 1.0] &&
            session_info.observations.reward isa
              CognitiveModeling.DataColumn{Float64,ImputedMissingValue}
        @test session_info.actions.choice == [true, ImputedMissingValue(), true] &&
            session_info.actions.choice isa
              CognitiveModeling.DataColumn{Bool,ImputedMissingValue}
        @test session_info.actions_to_condition_on == (; choice=[true, true])
        #The markers can also be in the data already, and the original columns aren't changed
        rewards = (; reward=[1.0, missing, 1.0])
        SessionInfo(
            SessionCounter(),
            rewards,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            impute_missing_observations=false,
        )
        @test rewards.reward[2] === missing
    end

    @testset "A session that imputes by default warns with how many values it imputes, and the flags leave the warning out" begin
        make(actions; keywords...) = SessionInfo(
            SessionCounter(),
            [1.0, 0.0, 1.0],
            actions;
            who_starts=EnvironmentStarts(),
            keywords...,
        )
        #The action that wasn't recorded is imputed, with a warning
        one_action = (
            :warn,
            "1 action is missing in the session and is imputed: it is sampled as a latent variable, a discrete one for a choice. Set impute_missing_actions = true to impute it without this warning, or false to leave it unscored.",
        )
        warned = @test_logs one_action make([true, missing, false])
        @test isequal(warned.actions.choice, [true, ImputedMissingValue(), false])
        #With true it is imputed without the warning, and with false it isn't imputed
        silent = @test_logs make([true, missing, false]; impute_missing_actions=true)
        @test isequal(silent.actions.choice, warned.actions.choice)
        unimputed = @test_logs make([true, missing, false]; impute_missing_actions=false)
        @test isequal(unimputed.actions.choice, [true, UnimputedMissingValue(), false])
        #A value that is given as the marker is imputed like one that was replaced by it, so it is counted, and the flags are for it too
        @test_logs one_action make([true, ImputedMissingValue(), false])
        @test_logs make([true, ImputedMissingValue(), false]; impute_missing_actions=true)
        given_as_marker = @test_logs make(
            [true, ImputedMissingValue(), false]; impute_missing_actions=false
        )
        @test isequal(
            given_as_marker.actions.choice, [true, UnimputedMissingValue(), false]
        )
        #Nothing warns for data without a missing value
        @test_logs make([true, false, false])
        #The same session with other SaveTrajectories is prepared again from data that has its markers, without the warning
        saving = @test_logs SessionInfo(
            silent; save_cognitive_trajectories=SaveTrajectories(; outputs=:choice)
        )
        @test isequal(saving.actions.choice, silent.actions.choice)
        @test_logs MultipleSessionsInfo(
            MultipleSessionsInfo([silent], ["S1"]);
            save_cognitive_trajectories=SaveTrajectories(; outputs=:choice),
        )
        three_actions = (
            :warn,
            "3 actions are missing in the session and are imputed: each is sampled as a latent variable, a discrete one for a choice. Set impute_missing_actions = true to impute them without this warning, or false to leave them unscored.",
        )
        @test_logs three_actions make(
            [missing, ImputedMissingValue(), -1]; missing_action_values=(missing, -1)
        )

        #A missing observation is imputed by the environment, with a warning of its own
        with_environment(; keywords...) = SessionInfo(
            SessionCounter(),
            [1.0, missing, 1.0],
            [true, false, false];
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
            keywords...,
        )
        one_observation = (
            :warn,
            "1 observation is missing in the session and is imputed: it is sampled as a latent variable by the environment model. Set impute_missing_observations = true to impute it without this warning, or false to give the models UnimputedMissingValue() in its place.",
        )
        @test_logs one_observation with_environment()
        @test_logs with_environment(; impute_missing_observations=true)
        @test_logs with_environment(; impute_missing_observations=false)
    end

    @testset "Missing values that aren't imputed are passed on, and need no environment" begin
        session_info = SessionInfo(
            SessionCounter(),
            (; reward=[1.0, missing, 1.0]),
            (; choice=[true, ImputedMissingValue(), true]);
            who_starts=EnvironmentStarts(),
            impute_missing_observations=false,
            impute_missing_actions=false,
        )
        @test session_info.observations.reward == [1.0, UnimputedMissingValue(), 1.0] &&
            session_info.observations.reward isa
              CognitiveModeling.DataColumn{Float64,UnimputedMissingValue}
        @test session_info.actions.choice == [true, UnimputedMissingValue(), true] &&
            session_info.actions.choice isa
              CognitiveModeling.DataColumn{Bool,UnimputedMissingValue}
        @test session_info.actions_to_condition_on == (; choice=[true, true])
        #Such a timestep has data
        @test session_info.last_timestep_with_action == 3 &&
            session_info.last_timestep_with_observation == 3
        #A copy with other SaveTrajectories, and one for prediction, replace nothing more in the data, also when missing was kept as a value
        kept = SessionInfo(
            SessionCounter(),
            (; reward=[1.0, missing, 1.0]),
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            missing_observation_values=(),
        )
        @test isequal(kept.observations.reward, [1.0, missing, 1.0])
        @test isequal(
            SessionInfo(
                kept; save_cognitive_trajectories=SaveTrajectories(; states=:n_timesteps)
            ).observations.reward,
            [1.0, missing, 1.0],
        )
        @test isequal(decondition_sessions(kept).observations.reward, [1.0, missing, 1.0])
    end

    @testset "A column written with a marker in it has the element type Any, and is narrowed to the types it holds" begin
        @test [true, ImputedMissingValue(), true] isa Vector{Any}
        session_info = SessionInfo(
            SessionCounter(),
            (; reward=Any[1.0, 0.0, 1.0]),
            (; choice=[true, ImputedMissingValue(), true]);
            impute_missing_actions=true,
            who_starts=EnvironmentStarts(),
        )
        @test session_info.actions.choice isa
            CognitiveModeling.DataColumn{Bool,ImputedMissingValue}
        @test session_info.observations.reward isa Vector{Float64}
        @test SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=Real[1, 0.5, 1]);
            who_starts=EnvironmentStarts(),
        ).actions.choice isa Vector{Union{Float64,Int}}
    end

    @testset "The environment runs only when an observation or an action is missing, and is kept either way" begin
        with_missing_reward = SessionInfo(
            SessionCounter(),
            (; reward=[1.0, ImputedMissingValue(), 1.0]),
            COUNTER_CHOICES;
            impute_missing_observations=true,
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
        )
        @test with_missing_reward.includes_environment
        #A missing action makes it run too, since the observations it scores inform the action
        @test SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=[true, ImputedMissingValue(), true]);
            impute_missing_actions=true,
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
        ).includes_environment
        #But not an environment that doesn't receive the action, such as one with fixed observations, about whose choice they say nothing
        with_fixed_rewards(rewards; keywords...) = SessionInfo(
            SessionCounter(),
            rewards,
            (; choice=[true, ImputedMissingValue(), true]);
            impute_missing_actions=true,
            impute_missing_observations=true,
            who_starts=EnvironmentStarts(),
            environment=FixedObservationsEnvironment(
                rewards; observation_priors=(; reward=normal(ByHand(), 0.5, 1.0))
            ),
            action_map=NameMap(),
            keywords...,
        )
        @test !with_fixed_rewards(COUNTER_REWARDS).includes_environment
        @test with_fixed_rewards(COUNTER_REWARDS; include_environment=true).includes_environment
        @test with_fixed_rewards((; reward=[1.0, ImputedMissingValue(), 1.0])).includes_environment
        #A missing action that isn't imputed leaves nothing for the observations to inform, and neither does a missing observation that isn't
        @test !SessionInfo(
            SessionCounter(),
            (; reward=[1.0, UnimputedMissingValue(), 1.0]),
            (; choice=[true, ImputedMissingValue(), true]);
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
            impute_missing_actions=false,
        ).includes_environment
        #With nothing missing, it doesn't run, and there is no warning
        nothing_missing = @test_logs SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
        )
        @test !nothing_missing.includes_environment
        @test nothing_missing.environment === GivesReward()
        @test CognitiveModeling.has_environment(nothing_missing)
        #Without an environment, nothing runs
        @test !SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        ).includes_environment
        #The copy without the environment is the same session otherwise
        without = CognitiveModeling.remake_session_without_environment(with_missing_reward)
        @test without.environment === NoEnvironment() && !without.includes_environment
        @test without.observations === with_missing_reward.observations &&
            without.previous_observation === with_missing_reward.previous_observation
    end

    @testset "Whether the environment is included can be told, and what needs it is then an error without it" begin
        #By default the setting is nothing, and the data decides
        nothing_missing = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
        )
        @test nothing_missing.include_environment === nothing &&
            !nothing_missing.includes_environment
        #It can be included when nothing needs it
        included = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
            include_environment=true,
        )
        @test included.include_environment === true && included.includes_environment
        #And left out when an action is missing, which is then imputed without the observations informing it
        left_out = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=[true, ImputedMissingValue(), true]);
            impute_missing_actions=true,
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
            include_environment=false,
        )
        @test left_out.include_environment === false && !left_out.includes_environment
        #The setting is kept in a copy with other SaveTrajectories, and a copy for prediction then keeps its observations
        @test SessionInfo(
            included; save_cognitive_trajectories=SaveTrajectories(SaveEverything())
        ).includes_environment
        predictive = decondition_sessions(left_out)
        @test predictive.observations === left_out.observations &&
            !predictive.includes_environment
        #What needs the environment is an error without it
        @test_throws "include_environment = false leaves the environment out of the session, but the data has observations that are ImputedMissingValue() or SimulatedMissingValue(), which only the environment can impute or simulate." SessionInfo(
            SessionCounter(),
            (; reward=[1.0, ImputedMissingValue(), 1.0]),
            COUNTER_CHOICES;
            impute_missing_observations=true,
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
            include_environment=false,
        )
        @test_throws "include_environment = false leaves the environment out of the session, but save_environment_trajectories saves its trajectories." SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
            include_environment=false,
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )
        @test_throws "include_environment = true needs an environment model, but the session has none." SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            include_environment=true,
        )
        #A full model which estimates the environment's parameters includes it in every session, which a session that leaves it out can't be
        @test CognitiveModeling.remake_session_including_environment(nothing_missing).includes_environment
        @test_throws "The environment's parameters are estimated, which every session must include its environment for, but a session was prepared with include_environment = false." CognitiveModeling.remake_session_including_environment(
            left_out
        )
    end

    @testset "A single vector is the data of the model's only observation or action, whatever its name" begin
        session_info = SessionInfo(
            SessionCounter(),
            [1.0, 0.0, 1.0],
            [true, false, true];
            who_starts=EnvironmentStarts(),
        )
        @test session_info.observations == COUNTER_REWARDS &&
            session_info.actions == COUNTER_CHOICES
        #A missing in it becomes the marker, as in a NamedTuple
        @test isequal(
            SessionInfo(
                SessionCounter(),
                COUNTER_REWARDS,
                [true, missing, true];
                impute_missing_actions=true,
                who_starts=EnvironmentStarts(),
            ).actions.choice,
            [true, ImputedMissingValue(), true],
        )
        #NamedTuples with the model's names are the data written as a row for each timestep, which is still an error
        @test_throws "must each be a NamedTuple with one vector for each name" SessionInfo(
            SessionCounter(),
            [(; reward=1.0)],
            [(; choice=true)];
            who_starts=EnvironmentStarts(),
        )
        #A model with several observations needs them by name
        @test_throws "The observations are a single vector, which can only be their data when the model has only one kind of them in its attributes, but a cognitive model of type ObservesRewardAndCue has the observations (:reward, :cue)." SessionInfo(
            ObservesRewardAndCue(),
            [1.0, 0.0, 1.0],
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        )
    end

    @testset "The observations and the actions are checked against the domains of the model's inputs and outputs, apart from markers" begin
        @test SessionInfo(
            ChoosesWithinDomains(), [0.5, 1.0], [1, 2]; who_starts=EnvironmentStarts()
        ).actions == (; choice=[1, 2])
        @test_throws ArgumentError(
            "The action choice at timestep 2 is 3, which isn't one of its possible values, (1, 2).",
        ) SessionInfo(
            ChoosesWithinDomains(), [0.5, 1.0], [1, 3]; who_starts=EnvironmentStarts()
        )
        @test_throws ArgumentError(
            "The observation reward at timestep 1 is 1.5, which is outside its domain, from 0 to 1.",
        ) SessionInfo(
            ChoosesWithinDomains(), [1.5, 1.0], [1, 2]; who_starts=EnvironmentStarts()
        )
        #A missing value, and a marker for nothing happening, aren't checked
        @test SessionInfo(
            ChoosesWithinDomains(),
            [0.5, missing],
            [NoValue(), ImputedMissingValue()];
            impute_missing_actions=true,
            impute_missing_observations=true,
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
        ) isa SessionInfo
        #The domains must be Domains under the names of the model's inputs and outputs
        @test_throws ArgumentError(
            "input_domains of a cognitive model of type DomainForAnotherInput has domains for (:cue,), but the inputs in its attributes are (:reward,).",
        ) SessionInfo(
            DomainForAnotherInput(), [0.5, 1.0], [1, 2]; who_starts=EnvironmentStarts()
        )
        @test_throws "output_domains of a cognitive model of type OutputDomainsNotDomains returns (choice = (1, 2),), but it must return a NamedTuple with a Domain under the name of each of its outputs that has a domain" SessionInfo(
            OutputDomainsNotDomains(), [0.5, 1.0], [1, 2]; who_starts=EnvironmentStarts()
        )
        #So must the domains of its states, under the names of its states
        @test_throws ArgumentError(
            "state_domains of a cognitive model of type DomainForAnotherState has domains for (:value,), but the states in its attributes are (:expected_reward,).",
        ) SessionInfo(
            DomainForAnotherState(), [0.5, 1.0], [1, 2]; who_starts=EnvironmentStarts()
        )
        #Those of a submodel must be under the names of the submodel's own states, and those of the environment model under the names of its states
        @test_throws ArgumentError(
            "state_domains of a submodel of type SubmodelWithDomainForAnotherState has domains for (:value,), but the states in its attributes are (:expected_reward,).",
        ) SessionInfo(
            HasSubmodelWithDomainForAnotherState(SubmodelWithDomainForAnotherState()),
            [0.5, 1.0],
            [1, 2];
            who_starts=EnvironmentStarts(),
        )
        @test_throws ArgumentError(
            "state_domains of an environment model of type EnvironmentWithDomainForAnotherState has domains for (:value,), but the states in its attributes are (:n_rewards,).",
        ) SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            environment=EnvironmentWithDomainForAnotherState(),
        )
        #Domains that aren't Domains are refused in the same way
        @test_throws "state_domains of a cognitive model of type StateDomainsNotDomains returns (expected_reward = (0, 1),), but it must return a NamedTuple with a Domain under the name of each of its states that has a domain" SessionInfo(
            StateDomainsNotDomains(), [0.5, 1.0], [1, 2]; who_starts=EnvironmentStarts()
        )
    end

    @testset "The domains of the parameters and the default values are checked against the names of the model when the session is made, with or without the check of the parameters' domains" begin
        for check_parameter_domains in (true, false)
            @test_throws ArgumentError(
                "parameter_domains of a cognitive model of type DomainForAnotherParameter has domains for (:learning_rte,), but the parameters in its attributes are (:learning_rate,).",
            ) SessionInfo(
                DomainForAnotherParameter(),
                [0.5, 1.0],
                [1, 2];
                who_starts=EnvironmentStarts(),
                check_parameter_domains,
            )
            @test_throws ArgumentError(
                "default_parameters of a cognitive model of type DefaultForAnotherParameter has values for (:learning_rte,), but the parameters in its attributes are (:learning_rate,).",
            ) SessionInfo(
                DefaultForAnotherParameter(),
                [0.5, 1.0],
                [1, 2];
                who_starts=EnvironmentStarts(),
                check_parameter_domains,
            )
        end
        #The model is checked before its data is read, so data that doesn't fit it isn't what the error is about
        @test_throws "parameter_domains of a cognitive model of type DomainForAnotherParameter" SessionInfo(
            DomainForAnotherParameter(),
            (; cue=[0.5, 1.0]),
            [1, 2];
            who_starts=EnvironmentStarts(),
        )
    end

    @testset "The data, the names and the environment are checked" begin
        @test_throws "The observations in the data are named (:cue,), but the observations in the attributes of a cognitive model of type SessionCounter, its inputs, are (:reward,). The data must have every observation in the cognitive model's attributes." SessionInfo(
            SessionCounter(),
            (; cue=[1, 2, 3]),
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        )
        @test_throws "The actions in the data are named (:bet,), but the actions in the attributes of a cognitive model of type SessionCounter, its outputs, are (:choice,)." SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; bet=[1, 2, 3]);
            who_starts=EnvironmentStarts(),
        )
        @test_throws "Every observation and action in the data must have one value for each timestep, but their lengths are (reward = 3,) and (choice = 2,)." SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=[true, false]);
            who_starts=EnvironmentStarts(),
        )
        @test_throws "must each be a NamedTuple with one vector for each name" SessionInfo(
            SessionCounter(),
            Dict(:reward => [1.0, 0.0, 1.0]),
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        )
        @test_throws "timestep_sizes must have one size for each timestep, but it has 2 sizes and the data has 3 timesteps." SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            timestep_sizes=[1.0, 2.0],
        )
        #Without an environment, no observation can be missing
        @test_throws "The observations have entries that are ImputedMissingValue() or SimulatedMissingValue(), but no environment was given to impute or simulate them. Give an environment model, or have the model receive the missing ones as UnimputedMissingValue(), with impute_missing_observations = false." SessionInfo(
            SessionCounter(),
            (; reward=[1.0, ImputedMissingValue(), 1.0]),
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        )
        #The environment must have the same names in its attributes as the model
        @test_throws "The attributes of a cognitive model of type SessionCounter have the observations (:reward,) as inputs, but an environment model of type GivesNoReward gives (). Without a map, the two must have the same observations in their attributes." SessionInfo(
            SessionCounter(),
            (; reward=[1.0, ImputedMissingValue(), 1.0]),
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
            environment=GivesNoReward(),
        )
        #The data can have more observations than those in the model's attributes
        @test SessionInfo(
            SessionCounter(),
            (; reward=[1.0, 0.0, 1.0], cue=[1, 2, 3]),
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        ).observations.cue == [1, 2, 3]
    end
end

const COUNTER_TABLE = (;
    id=["S1", "S1", "S2", "S2", "S2"],
    block=[1, 1, 1, 1, 2],
    outcome=[1.0, 0.0, 1.0, 1.0, 0.0],
    choice=[true, false, true, missing, false],
    dt=[1.0, 0.5, 1.0, 2.0, 1.0],
)

@testset "MultipleSessionsInfo" begin
    @testset "It splits a table into sessions by the session columns, in the order of first appearance" begin
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        @test sessions_info.session_ids == ["S1", "S2"]
        @test CognitiveModeling.n_sessions(sessions_info) == 2
        @test sessions_info.sessions[1].observations == (; reward=[1.0, 0.0]) &&
            sessions_info.sessions[1].actions == (; choice=[true, false])
        @test sessions_info.sessions[2].observations == (; reward=[1.0, 1.0, 0.0])
        @test isequal(
            sessions_info.sessions[2].actions.choice, [true, ImputedMissingValue(), false]
        )
        #Every session has the same type, since a column which can hold missing gets the marker in its type in every session
        @test sessions_info.sessions[1].actions.choice isa
            CognitiveModeling.DataColumn{Bool,ImputedMissingValue}
        @test isconcretetype(eltype(sessions_info.sessions))
        @test !CognitiveModeling.has_environment(first(sessions_info.sessions))
        #Several session columns give a NamedTuple as the data identifier
        by_block = MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=(:id, :block),
            who_starts=EnvironmentStarts(),
        )
        @test by_block.session_ids ==
            [(; id="S1", block=1), (; id="S2", block=1), (; id="S2", block=2)]
        @test by_block.sessions[3].observations == (; reward=[0.0])
    end

    @testset "A single column name is the column of the model's only observation or action, whatever its name" begin
        table = (;
            id=["S1", "S1", "S2"], outcome=[1.0, 0.0, 1.0], response=[true, false, true]
        )
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            table;
            observation_columns=:outcome,
            action_columns=:response,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        @test sessions_info.sessions[1].observations == (; reward=[1.0, 0.0]) &&
            sessions_info.sessions[2].actions == (; choice=[true])
        #A name of the other kind in the model's attributes may mean that the two keyword arguments are swapped
        swapped_table = (; id=["S1", "S1"], reward=[1.0, 0.0], choice=[true, false])
        #The cognitive model is checked before the table is read, so a table that doesn't fit it isn't what the error is about
        @test_throws ArgumentError(
            "default_parameters of a cognitive model of type DefaultForAnotherParameter has values for (:learning_rte,), but the parameters in its attributes are (:learning_rate,).",
        ) MultipleSessionsInfo(
            DefaultForAnotherParameter(),
            COUNTER_TABLE;
            observation_columns=:no_such_column,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        @test_throws "observation_columns is :choice, which is among the actions in the attributes of a cognitive model of type SessionCounter, not its observations. Check that observation_columns and action_columns aren't swapped." MultipleSessionsInfo(
            SessionCounter(),
            swapped_table;
            observation_columns=:choice,
            action_columns=:reward,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        #A model with several observations needs the column of each
        @test_throws "The attributes of a cognitive model of type ObservesRewardAndCue have the observations (:reward, :cue), so observation_columns must give the column of each, such as (:reward, :cue) when the columns have those names, or with a pair for a column of another name, as in :outcome => :reward, and not the single name :outcome." MultipleSessionsInfo(
            ObservesRewardAndCue(),
            table;
            observation_columns=:outcome,
            action_columns=:response,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
    end

    @testset "An attribute can be built from several columns" begin
        table = (;
            id=["S1", "S1", "S2"],
            outcome=[1.0, 0.0, 1.0],
            choicecol=[true, false, missing],
            rtcol=[0.5, 0.7, 0.9],
        )
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            table;
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=(; choice=:choicecol, rt=:rtcol) => :choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        @test sessions_info.sessions[1].actions.choice ==
            [(; choice=true, rt=0.5), (; choice=false, rt=0.7)]
        @test sessions_info.sessions[2].actions.choice == [ImputedMissingValue()] &&
            sessions_info.sessions[2].actions.choice isa CognitiveModeling.DataColumn{
            @NamedTuple{choice::Bool,rt::Float64},ImputedMissingValue
        }
        @test sessions_info.sessions[1].actions_to_condition_on ==
            (; choice=[(; choice=true, rt=0.5), (; choice=false, rt=0.7)])
        #A session without a value to condition on has an empty vector of the same type, so that the sessions share a type
        @test sessions_info.sessions[2].actions_to_condition_on.choice == [] &&
            sessions_info.sessions[2].actions_to_condition_on.choice isa
              Vector{@NamedTuple{choice::Bool,rt::Float64}}
        @test MultipleSessionsInfo(
            SessionCounter(),
            table;
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=(:choicecol, :rtcol) => ((c, rt) -> (c ? 1 : -1) * rt) => :choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        ).sessions[1].actions.choice == [0.5, -0.7]
        @test_throws "The table has no column named rt." MultipleSessionsInfo(
            SessionCounter(),
            table;
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=(; choice=:choicecol, rt=:rt),
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
    end

    @testset "Missing values are marked in the whole table, also in the columns an attribute is built from" begin
        table = (;
            id=["S1", "S1", "S2", "S2"],
            outcome=[1.0, missing, 1.0, 0.0],
            choicecol=[1, 0, -1, 1],
            rtcol=[0.5, 0.7, 0.9, missing],
        )
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            table;
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=(; choice=:choicecol, rt=:rtcol) => :choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            impute_missing_observations=false,
            missing_action_values=(missing, -1),
        )
        #A missing observation that isn't imputed needs no environment, and every session has the marker in its type
        @test sessions_info.sessions[1].observations.reward ==
            [1.0, UnimputedMissingValue()]
        @test sessions_info.sessions[2].observations.reward isa
            CognitiveModeling.DataColumn{Float64,UnimputedMissingValue}
        #A missing value in any column that an attribute is built from makes the whole value missing
        @test sessions_info.sessions[1].actions.choice ==
            [(; choice=1, rt=0.5), (; choice=0, rt=0.7)]
        @test sessions_info.sessions[2].actions.choice ==
            [ImputedMissingValue(), ImputedMissingValue()]
        @test isconcretetype(eltype(sessions_info.sessions))
        #A value which is equal to one of them without having its type is marked too, and every session then has the marker in its type
        with_code = MultipleSessionsInfo(
            SessionCounter(),
            (; id=["S1", "S2"], outcome=[1.0, -1.0], choice=[true, false]);
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            missing_observation_values=(-1,),
            impute_missing_observations=false,
        )
        @test with_code.sessions[2].observations.reward == [UnimputedMissingValue()] &&
            with_code.sessions[1].observations.reward isa
              CognitiveModeling.DataColumn{Float64,UnimputedMissingValue}
        #Without values that stand for a missing one, missing stays in the data as a value
        kept = MultipleSessionsInfo(
            SessionCounter(),
            table;
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=:choicecol,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            missing_observation_values=(),
        )
        @test isequal(kept.sessions[1].observations.reward, [1.0, missing])
    end

    @testset "A table that imputes by default warns once, with how many values of how many sessions it imputes" begin
        table = (;
            id=["S1", "S1", "S2", "S2", "S3"],
            outcome=[1.0, 0.0, 1.0, 1.0, 0.0],
            choice=[true, missing, missing, missing, true],
        )
        make(table; keywords...) = MultipleSessionsInfo(
            SessionCounter(),
            table;
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            keywords...,
        )
        three_actions = (
            :warn,
            "3 actions are missing in 2 sessions and are imputed: each is sampled as a latent variable, a discrete one for a choice. Set impute_missing_actions = true to impute them without this warning, or false to leave them unscored.",
        )
        warned = @test_logs three_actions make(table)
        @test isequal(warned.sessions[2].actions.choice, fill(ImputedMissingValue(), 2))
        #The settings keep what was done, so that another table is read in the same way, without the warning
        @test warned.column_settings.impute_missing_actions === true
        @test warned.column_settings.impute_missing_observations === true
        other = merge(table, (; choice=[missing, missing, true, false, missing]))
        conditioned = @test_logs condition_sessions(warned, other)
        @test isequal(
            conditioned.sessions[1].actions.choice, fill(ImputedMissingValue(), 2)
        )

        #With true they are imputed without the warning, and with false they aren't imputed
        silent = @test_logs make(table; impute_missing_actions=true)
        @test silent.column_settings.impute_missing_actions === true
        unimputed = @test_logs make(table; impute_missing_actions=false)
        @test unimputed.column_settings.impute_missing_actions === false
        @test isequal(
            unimputed.sessions[2].actions.choice, fill(UnimputedMissingValue(), 2)
        )

        #A value given as the marker is counted with the missing ones, here one of each in two sessions, and one value alone is said as one
        two_actions = (
            :warn,
            "2 actions are missing in 2 sessions and are imputed: each is sampled as a latent variable, a discrete one for a choice. Set impute_missing_actions = true to impute them without this warning, or false to leave them unscored.",
        )
        @test_logs two_actions make(
            merge(table, (; choice=[true, missing, ImputedMissingValue(), false, true]))
        )
        one_action = (
            :warn,
            "1 action is missing in 1 session and is imputed: it is sampled as a latent variable, a discrete one for a choice. Set impute_missing_actions = true to impute it without this warning, or false to leave it unscored.",
        )
        @test_logs one_action make(
            merge(table, (; choice=[true, false, ImputedMissingValue(), false, true]))
        )

        #An action built from two columns is missing when one of them is, and is counted once
        two_columns = (;
            id=["S1", "S1", "S2"],
            outcome=[1.0, 0.0, 1.0],
            choicecol=[true, missing, missing],
            rtcol=[0.5, 0.7, missing],
        )
        two_actions = (
            :warn,
            "2 actions are missing in 2 sessions and are imputed: each is sampled as a latent variable, a discrete one for a choice. Set impute_missing_actions = true to impute them without this warning, or false to leave them unscored.",
        )
        @test_logs two_actions MultipleSessionsInfo(
            SessionCounter(),
            two_columns;
            observation_columns=:outcome,
            action_columns=(:choicecol, :rtcol) =>
                ((c, rt) -> (c ? 1 : -1) * rt) => :choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
    end

    @testset "The settings go to every session, and the sizes of the timesteps can come from a column" begin
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=AgentStarts(),
            timestep_sizes=:dt,
            save_cognitive_trajectories=SaveTrajectories(; states=:n_timesteps),
            impute_missing_actions=false,
            check_parameter_domains=false,
        )
        @test all(
            session ->
                session.who_starts === AgentStarts() &&
                session.save_cognitive_trajectories ===
                SaveTrajectories(; states=:n_timesteps) &&
                session.check_parameter_domains === false,
            sessions_info.sessions,
        )
        #A copy of the sessions with other SaveTrajectories keeps the setting
        @test all(
            session -> session.check_parameter_domains === false,
            MultipleSessionsInfo(
                sessions_info; save_cognitive_trajectories=SaveTrajectories()
            ).sessions,
        )
        @test sessions_info.sessions[1].timestep_sizes == [1.0, 0.5] &&
            sessions_info.sessions[2].timestep_sizes == [1.0, 2.0, 1.0]
        @test sessions_info.sessions[2].actions.choice ==
            [true, UnimputedMissingValue(), false]
        @test MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=AgentStarts(),
            timestep_sizes=0.5,
        ).sessions[1].timestep_sizes == 0.5
    end

    @testset "An environment runs only in the sessions where an observation or an action is missing" begin
        #S2 misses a choice in COUNTER_TABLE, and S1 nothing
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            impute_missing_actions=true,
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
        )
        @test CognitiveModeling.has_environment(first(sessions_info.sessions))
        @test !sessions_info.sessions[1].includes_environment &&
            sessions_info.sessions[2].includes_environment
        #The sessions still have one type, and with nothing missing in any, none runs it, with no warning
        @test isconcretetype(eltype(sessions_info.sessions))
        nothing_missing = @test_logs MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            environment=GivesReward(),
            impute_missing_actions=false,
        )
        @test !any(session -> session.includes_environment, nothing_missing.sessions)
        #A copy with another SaveTrajectories for every session
        copy = MultipleSessionsInfo(
            sessions_info;
            save_cognitive_trajectories=SaveTrajectories(; states=:n_timesteps),
        )
        @test all(
            session ->
                session.save_cognitive_trajectories ===
                SaveTrajectories(; states=:n_timesteps),
            copy.sessions,
        ) && copy.session_ids == sessions_info.session_ids
    end

    @testset "The values in a table are checked against the domains of the model's inputs and outputs, and an error names the row" begin
        table = (;
            id=["A", "A", "B", "B"], reward=[0.5, 0.2, 0.9, 0.1], choice=[1, 2, 2, 5]
        )
        @test_throws ArgumentError(
            "The action choice in row 4 of the table is 5, which isn't one of its possible values, (1, 2).",
        ) MultipleSessionsInfo(
            ChoosesWithinDomains(),
            table;
            observation_columns=:reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        within_domains = merge(table, (; choice=[1, 2, 2, 1]))
        @test MultipleSessionsInfo(
            ChoosesWithinDomains(),
            within_domains;
            observation_columns=:reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        ).sessions[2].actions == (; choice=[2, 1])
    end

    @testset "The table and its columns are checked" begin
        @test_throws "The table has no column named reward. Its columns are (:id, :block, :outcome, :choice, :dt)." MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            observation_columns=:reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        @test_throws "The table has no column named time." MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            timestep_sizes=:time,
        )
        @test_throws "Every column of the table must have the same length" MultipleSessionsInfo(
            SessionCounter(),
            (; id=["S1", "S1"], outcome=[1.0, 0.0, 1.0], choice=[true, false]);
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        @test_throws "Every column of the table must be a vector" MultipleSessionsInfo(
            SessionCounter(),
            (; id="S1", outcome=1.0, choice=true);
            observation_columns=:outcome => :reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
    end

    @testset "The table is kept, with the rows of each session, also in copies, and prepared sessions have none unless it is given" begin
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            impute_missing_actions=true,
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        @test sessions_info.table === COUNTER_TABLE
        @test sessions_info.session_rows == [[1, 2], [3, 4, 5]]
        #The field of the table has the type of the table itself, which Reactant.jl needs to compile a function with the sessions in it
        @test fieldtype(typeof(sessions_info), :table) === typeof(COUNTER_TABLE)
        #The copies with other SaveTrajectories and for prediction keep both
        for copy in (
            MultipleSessionsInfo(
                sessions_info;
                save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
            ),
            decondition_sessions(sessions_info),
        )
            @test copy.table === COUNTER_TABLE
            @test copy.session_rows == [[1, 2], [3, 4, 5]]
        end
        #The values of a column are read for each session
        @test CognitiveModeling.session_column_values(sessions_info, :block) ==
            [[1, 1], [1, 1, 2]]
        @test_throws "The table that the sessions were split from has no column age. Its columns are (:id, :block, :outcome, :choice, :dt)." CognitiveModeling.session_column_values(
            sessions_info, :age
        )
        #Sessions that are given already prepared have no table, unless it is given with the rows of each
        prepared = MultipleSessionsInfo(sessions_info.sessions, sessions_info.session_ids)
        @test prepared.table === nothing && prepared.session_rows === nothing
        @test fieldtype(typeof(prepared), :table) === Nothing
        @test_throws "The sessions were given already prepared, without the table they came from, so they have no column block." CognitiveModeling.session_column_values(
            prepared, :block
        )
        with_table = MultipleSessionsInfo(
            sessions_info.sessions,
            sessions_info.session_ids;
            table=COUNTER_TABLE,
            session_rows=[1:2, 3:5],
        )
        @test CognitiveModeling.session_column_values(with_table, :block) ==
            [[1, 1], [1, 1, 2]]
        @test_throws "A table must come with the rows of each session in it, as session_rows, and the rows with the table." MultipleSessionsInfo(
            sessions_info.sessions, sessions_info.session_ids; table=COUNTER_TABLE
        )
        @test_throws "There are 2 sessions and rows for 1, but there must be rows for each session." MultipleSessionsInfo(
            sessions_info.sessions,
            sessions_info.session_ids;
            table=COUNTER_TABLE,
            session_rows=[1:5],
        )
    end

    @testset "The table can be left out of sessions that were split from one, which keep the settings that read it" begin
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            impute_missing_actions=true,
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        left_out = CognitiveModeling.without_table(sessions_info)
        @test left_out.table === CognitiveModeling.LeftOutTable()
        @test fieldtype(typeof(left_out), :table) === CognitiveModeling.LeftOutTable
        @test left_out.session_rows === nothing
        @test left_out.column_settings === sessions_info.column_settings
        @test left_out.session_ids == sessions_info.session_ids
        @test map(session -> session.actions, left_out.sessions) ==
            map(session -> session.actions, sessions_info.sessions)
        #The sessions that were given keep their table
        @test sessions_info.table === COUNTER_TABLE
        #Leaving it out again changes nothing, and neither does it for sessions that were given without a table
        @test CognitiveModeling.without_table(left_out) === left_out
        prepared = MultipleSessionsInfo(sessions_info.sessions, sessions_info.session_ids)
        @test CognitiveModeling.without_table(prepared) === prepared
        #Reading a column is an error which says where a model reads its columns
        @test_throws "The sessions of a full model come without their table while the model runs, so they have no column block. A parameter model or a downstream model reads the columns it needs once, when the full model is prepared, in a method of CognitiveModeling.prepare_parameters_model or CognitiveModeling.prepare_downstream_model, and keeps their values." CognitiveModeling.session_column_values(
            left_out, :block
        )
        #The copies with other SaveTrajectories and for prediction stay without it, and another table is read as the first was
        for copy in (
            MultipleSessionsInfo(
                left_out; save_cognitive_trajectories=SaveTrajectories(SaveEverything())
            ),
            decondition_sessions(left_out),
        )
            @test copy.table === CognitiveModeling.LeftOutTable()
            @test copy.session_rows === nothing
        end
        @test condition_sessions(left_out, COUNTER_TABLE).table === COUNTER_TABLE
        #A table that was left out has no rows of the sessions
        @test_throws "A table must come with the rows of each session in it, as session_rows, and the rows with the table." MultipleSessionsInfo(
            sessions_info.sessions,
            sessions_info.session_ids;
            table=CognitiveModeling.LeftOutTable(),
            session_rows=[1:2, 3:5],
        )
    end

    @testset "Prepared sessions can be given directly, and must have one type" begin
        session = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        )
        sessions_info = MultipleSessionsInfo([session, session], ["A", "B"])
        @test sessions_info.sessions == [session, session] &&
            sessions_info.session_ids == ["A", "B"]
        other_type = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=[true, ImputedMissingValue(), true]);
            impute_missing_actions=true,
            who_starts=EnvironmentStarts(),
        )
        @test_throws "The sessions must all have the same type" MultipleSessionsInfo(
            [session, other_type], ["A", "B"]
        )
        @test_throws "There are 2 sessions and 1 data identifiers" MultipleSessionsInfo(
            [session, session], ["A"]
        )
        @test_throws "There must be at least one session." MultipleSessionsInfo(
            typeof(session)[], String[]
        )
        #Every session needs a name of its own, which its data identifier gives
        @test_throws "The data identifier \"A\" is given for more than one session." MultipleSessionsInfo(
            [session, session], ["A", "A"]
        )
        @test_throws "The data identifiers 1 and \"1\" both give the symbol name 1," MultipleSessionsInfo(
            [session, session], Any[1, "1"]
        )
    end
end

@testset "The parts of a full model, and how the models run" begin
    @test NoDownstreamModel() isa AbstractDownstreamModel
    @test isbitstype(NoDownstreamModel) && isbitstype(NoEnvironment)
    @test isbitstype(SerialSessions) && isbitstype(ParallelSessions)

    @testset "A PreparedFullModel keeps the sessions without their table, and the two models prepared and as they were before" begin
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            COUNTER_TABLE;
            impute_missing_actions=true,
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        prepared_parameters = FixedParameters((; probability=0.5))
        unprepared_parameters = IdenticalParameters((; probability=1))
        prepared = CognitiveModeling.PreparedFullModel(
            sessions_info,
            prepared_parameters,
            NoDownstreamModel(),
            unprepared_parameters,
            NoDownstreamModel(),
        )
        @test fieldnames(CognitiveModeling.PreparedFullModel) == (
            :sessions_info,
            :parameters_model,
            :downstream_model,
            :unprepared_parameters_model,
            :unprepared_downstream_model,
        )
        @test prepared.sessions_info.table === CognitiveModeling.LeftOutTable()
        @test prepared.sessions_info.session_ids == sessions_info.session_ids
        @test prepared.parameters_model === prepared_parameters
        @test prepared.unprepared_parameters_model === unprepared_parameters
        @test prepared.downstream_model === NoDownstreamModel()
        @test prepared.unprepared_downstream_model === NoDownstreamModel()
        #Every field has the type of what it holds
        @test isconcretetype(typeof(prepared))
        @test all(isconcretetype, fieldtypes(typeof(prepared)))
    end
end

@testset "ParametersModelOutput" begin
    @testset "It holds the parameters of every session, and anything else that the parameter model computes" begin
        parameters = (; learning_rate=[0.1, 0.2])
        output = ParametersModelOutput(parameters)
        @test output.cognitive_parameters === parameters
        @test output.environment_parameters === (;)
        @test output.additional_output === (;)
        with_more = ParametersModelOutput(
            parameters; additional_output=(; mean_learning_rate=0.15)
        )
        @test with_more.cognitive_parameters === parameters
        @test with_more.additional_output === (; mean_learning_rate=0.15)
        @test with_more isa ParametersModelOutput{
            typeof(parameters),@NamedTuple{},@NamedTuple{mean_learning_rate::Float64}
        }
        @test fieldnames(ParametersModelOutput) ==
            (:cognitive_parameters, :environment_parameters, :additional_output)
        #An entry of the additional output can be anything, and a model that gives no parameters gives an empty NamedTuple
        @test ParametersModelOutput(
            (;); additional_output=(; counts=[1, 2], nested=(; a=1))
        ).additional_output == (; counts=[1, 2], nested=(; a=1))
        @test ParametersModelOutput((;)) === ParametersModelOutput((;))
        @test ParametersModelOutput((;)).cognitive_parameters === (;)
        #A parameter whose value is a vector has a vector of them
        @test ParametersModelOutput((; probabilities=[[0.5, 0.5], [0.2, 0.8]])).cognitive_parameters.probabilities[2] ==
            [0.2, 0.8]
        @test @inferred(
            ParametersModelOutput(parameters; additional_output=(; mean=1.0))
        ) isa ParametersModelOutput
    end

    @testset "It splits the parameters into those of the cognitive model and those of the environment, whose names start with environment__" begin
        output = ParametersModelOutput((;
            learning_rate=[0.1, 0.2],
            environment__reward_probability=[0.7, 0.8],
            inverse_temperature=[1.0, 2.0],
            environment__volatility=[0.3, 0.4],
        ))
        @test output.cognitive_parameters ==
            (; learning_rate=[0.1, 0.2], inverse_temperature=[1.0, 2.0])
        @test output.environment_parameters ==
            (; reward_probability=[0.7, 0.8], volatility=[0.3, 0.4])
        #The split is decided when the code is compiled, and keeps the vectors as they are
        learning_rates = [0.1, 0.2]
        split = @inferred ParametersModelOutput((;
            learning_rate=learning_rates, environment__reward_probability=[0.7, 0.8]
        ))
        @test split.cognitive_parameters.learning_rate === learning_rates
        #The parameters as they are kept, already split, with the additional output, as what several parameter models gave together is made
        already_split = @inferred ParametersModelOutput(
            (; learning_rate=[0.1]), (; reward_probability=[0.7]), (; mean=0.1)
        )
        @test already_split.cognitive_parameters == (; learning_rate=[0.1])
        @test already_split.environment_parameters == (; reward_probability=[0.7])
        @test already_split.additional_output === (; mean=0.1)
    end

    @testset "The parameters are named, each with a vector, and the additional output is named" begin
        @test_throws MethodError ParametersModelOutput([0.1, 0.2])
        @test_throws "Each parameter of a ParametersModelOutput is a vector with one value for every session, but learning_rate is a Float64." ParametersModelOutput((;
            learning_rate=0.1
        ))
        @test_throws "The additional output of a ParametersModelOutput is a NamedTuple with a name for each value, as in additional_output = (; predictions = predictions), but it was given a Vector{Int64}." ParametersModelOutput(
            (; learning_rate=[0.1]); additional_output=[1, 2]
        )
        @test_throws "but it was given a Nothing." ParametersModelOutput(
            (;); additional_output=nothing
        )
    end
end
