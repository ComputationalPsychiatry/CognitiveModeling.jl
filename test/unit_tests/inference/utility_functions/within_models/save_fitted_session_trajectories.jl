@testset "Saving what a fitted session returns" begin
    @testset "What a session saves of a timestep is selected by the SaveTrajectories, for the cognitive model alone or for both models" begin
        #The values of a timestep have the cognitive model's at the top, and without an environment only an empty state under environment
        timestep_values = (;
            state=(; expected_reward=0.5),
            observation=(; reward=1.0),
            action=(; choice=true),
            action_distribution=(; choice=BernoulliByHand(0.7)),
            no_action=EveryOutputGiven(),
            environment=(; state=nothing),
        )
        #The SaveTrajectories is in the cognitive model's own names, so the action distributions are its output distributions
        session_info = SessionInfo(
            ScoringModel(),
            (; reward=[1.0, 0.0]),
            (; choice=[true, false]);
            who_starts=EnvironmentStarts(),
            save_cognitive_trajectories=SaveTrajectories(;
                output_distributions=:choice, states=SaveEverything()
            ),
        )
        #What is saved is arranged as the session returns it, without an entry for an environment
        saved = CognitiveModeling.select_timestep_values_to_save(
            session_info, timestep_values
        )
        @test saved === (;
            states=(; expected_reward=0.5),
            observations=(;),
            actions=(;),
            action_distributions=(; choice=BernoulliByHand(0.7)),
        )
        #The initial timestep has NoInitialValue for every action distribution
        previous = (;
            state=(; expected_reward=0.5),
            observation=(; reward=NoInitialValue()),
            action=(; choice=NoInitialValue()),
            environment=(; state=nothing),
        )
        saving_everything = SessionInfo(
            session_info; save_cognitive_trajectories=SaveTrajectories(SaveEverything())
        )
        initial = CognitiveModeling.select_initial_timestep_values_to_save(
            Val(true), saving_everything, previous
        )
        @test initial.action_distributions === (; choice=NoInitialValue()) &&
            initial.actions === (; choice=NoInitialValue())
        @test CognitiveModeling.select_initial_timestep_values_to_save(
            Val(false), saving_everything, previous
        ) === nothing
        #What the session itself selects from before the first timestep
        initial_selected = CognitiveModeling.select_initial_timestep_values_to_save(
            Val(true), session_info, previous
        )
        @test initial_selected === (;
            states=(; expected_reward=0.5),
            observations=(;),
            actions=(;),
            action_distributions=(; choice=NoInitialValue()),
        )
        #The storage of a simulation takes the arrangement without an environment too: it has an element for each timestep, which go in by index
        storage = CognitiveModeling.initialize_all_storage(saved, 2)
        @test keys(storage) == (:states, :observations, :actions, :action_distributions)
        @test length(storage.action_distributions) == 2 &&
            storage.action_distributions[1] === (; choice=BernoulliByHand(0.7))
        storage = CognitiveModeling.store_timestep_values!(storage, saved, 2)
        @test storage.action_distributions[2] === (; choice=BernoulliByHand(0.7)) &&
            storage.states[2] === (; expected_reward=0.5)
        #What is returned has the vectors as they are stored, with the timestep sizes, what was saved from before the first timestep and how the session ended, and no environment
        returned_trajectories = CognitiveModeling.saved_trajectories(
            storage, [1, 1], initial_selected, ValidByDefault(), 2, nothing
        )
        @test returned_trajectories isa SessionTrajectories
        @test returned_trajectories.action_distributions === storage.action_distributions
        @test returned_trajectories.environment === NoEnvironment()
        @test returned_trajectories.initial_timestep === initial_selected
        @test returned_trajectories.timestep_sizes == [1, 1] &&
            returned_trajectories.parameters_valid === ValidByDefault() &&
            returned_trajectories.n_timesteps == 2 &&
            returned_trajectories.last_timestep === nothing
        #With an environment, its record is saved too, as its SaveTrajectories selects it, under environment
        with_environment = SessionInfo(
            ScoringModel(),
            (; reward=[1.0, 0.0]),
            (; choice=[true, false]);
            who_starts=EnvironmentStarts(),
            environment=ScoringEnvironment(),
            save_cognitive_trajectories=SaveTrajectories(; states=SaveEverything()),
            save_environment_trajectories=SaveTrajectories(;
                states=:level, outputs=:reward, output_distributions=SaveEverything()
            ),
        )
        #The environment's observation and action are in its own names, which are the same here
        values_with_environment = merge(
            timestep_values,
            (;
                environment=(;
                    state=(; level=0.3),
                    observation=timestep_values.observation,
                    action=timestep_values.action,
                    observation_distribution=(; reward=NormalByHand(0.0, 1.0)),
                    no_observation=EveryOutputGiven(),
                ),
            ),
        )
        saved_both = CognitiveModeling.select_timestep_values_to_save(
            with_environment, values_with_environment
        )
        @test saved_both === (;
            states=(; expected_reward=0.5),
            observations=(;),
            actions=(;),
            action_distributions=(;),
            environment=(;
                states=(; level=0.3),
                observations=(; reward=1.0),
                actions=(;),
                observation_distributions=(; reward=NormalByHand(0.0, 1.0)),
            ),
        )
        initial_both = CognitiveModeling.select_initial_timestep_values_to_save(
            Val(true),
            with_environment,
            merge(
                previous,
                (;
                    environment=(;
                        state=(; level=0.0),
                        observation=previous.observation,
                        action=previous.action,
                    ),
                ),
            ),
        )
        @test initial_both.environment.observation_distributions ===
              (; reward=NoInitialValue()) &&
            initial_both.environment.states === (; level=0.0)
        storage_both = CognitiveModeling.initialize_all_storage(saved_both, 2)
        storage_both = CognitiveModeling.store_timestep_values!(storage_both, saved_both, 2)
        returned_both = CognitiveModeling.saved_trajectories(
            storage_both, [1, 1], initial_both, false, 2, nothing
        )
        @test returned_both isa SessionTrajectories
        @test keys(returned_both.environment) ==
            (:states, :observations, :actions, :observation_distributions)
        @test returned_both.environment.states == [(; level=0.3), (; level=0.3)]
        @test returned_both.initial_timestep.environment.states === (; level=0.0)
        @test returned_both.parameters_valid === false
        #A session whose environment isn't included gets empty trajectories of it, with an empty NamedTuple for each saved timestep, and for each kind in its initial timestep
        with_empty = CognitiveModeling.with_empty_environment_trajectories(
            returned_trajectories
        )
        @test with_empty isa SessionTrajectories
        @test keys(with_empty.environment) == keys(returned_both.environment)
        @test with_empty.environment.states == fill((;), 2) &&
            with_empty.environment.observation_distributions == fill((;), 2)
        @test with_empty.initial_timestep.environment === (;
            states=(;), observations=(;), actions=(;), observation_distributions=(;)
        ) && with_empty.initial_timestep.states === initial_selected.states
        #Everything else stays as it was, as whether the parameters stayed valid
        @test with_empty.states === returned_trajectories.states &&
            with_empty.action_distributions ===
            returned_trajectories.action_distributions &&
            with_empty.timestep_sizes === returned_trajectories.timestep_sizes &&
            with_empty.parameters_valid === ValidByDefault() &&
            with_empty.n_timesteps == 2 &&
            with_empty.last_timestep === nothing
        #Trajectories without an initial timestep keep none
        with_flag = CognitiveModeling.saved_trajectories(
            storage, [1, 1], nothing, false, 2, nothing
        )
        without_initial = CognitiveModeling.with_empty_environment_trajectories(with_flag)
        @test without_initial.parameters_valid === false &&
            without_initial.initial_timestep === nothing
        #A session that ends early has its vectors shortened in place, with or without an environment, and its timestep sizes cut
        CognitiveModeling.map_saved(vector -> resize!(vector, 1), storage)
        @test length(storage.states) == 1 && length(storage.action_distributions) == 1
        CognitiveModeling.map_saved(vector -> resize!(vector, 1), storage_both)
        @test length(storage_both.states) == 1 &&
            length(storage_both.environment.states) == 1
        @test CognitiveModeling.timestep_sizes_until([1, 1], 1) == [1]
        @test CognitiveModeling.timestep_sizes_until(Int[], 2) == Int[]
    end
end
