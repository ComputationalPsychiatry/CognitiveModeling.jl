#Uses the models of CommonTestFunctionality, Baseline and WithoutStates, their environments, and the model and the data
#of types.jl
@testset "model_selection_posterior" begin
    learner_and_reactive = (; learner=Baseline(Means()), reactive=WithoutStates(Means()))
    session_of(selection) = SessionInfo(
        selection, COUNTER_REWARDS, COUNTER_CHOICES; who_starts=EnvironmentStarts()
    )
    function sessions_of(selection)
        return MultipleSessionsInfo(fill(session_of(selection), 3), ["S1", "S2", "S3"])
    end
    sampled = ModelSelection(learner_and_reactive, SampledFitting())
    summed_out = ModelSelection(learner_and_reactive)

    #The trajectories that a session saved in one sample, with the states of the cognitive model, and those of the environment when it has some, one for each timestep
    function trajectories(states; environment_states=nothing)
        environment = if environment_states === nothing
            NoEnvironment()
        else
            (; states=environment_states)
        end
        return SessionTrajectories(
            states, [], [], [], environment, 1, nothing, true, length(states), nothing
        )
    end

    #What the model of the sessions returns for a sample, with the trajectories each session saved, or the one saved
    returned_value(saved) = (; cognitive_parameters=(;), saved_trajectories=saved)

    #States of a session whose fit sampled the selected model, or summed it out with the posterior probability of each model after each timestep
    sampled_states(selected_model; n_timesteps=2) = fill((; selected_model), n_timesteps)
    function summed_out_states(posteriors...)
        return [
            (;
                log_model_selection_posterior=NamedTuple{(:learner, :reactive)}(
                    log.(posterior)
                ),
            ) for posterior in posteriors
        ]
    end

    @testset "With a sampled selected model, the probability of a model for a session is the share of the samples in which the session selects it" begin
        #Four iterations of two chains: the first session always selects the learner, the second in two of the eight samples, and the third never
        sample(selected) =
            returned_value([trajectories(sampled_states(model)) for model in selected])
        returned_values = [
            sample([1, 1, 2]) sample([1, 2, 2])
            sample([1, 2, 2]) sample([1, 2, 2])
            sample([1, 1, 2]) sample([1, 2, 2])
            sample([1, 2, 2]) sample([1, 2, 2])
        ]
        probabilities = model_selection_posterior(returned_values, sessions_of(sampled))
        @test probabilities == (;
            session_id=["S1", "S2", "S3"],
            learner=[1.0, 0.25, 0.0],
            reactive=[0.0, 0.75, 1.0],
        )
        @test keys(probabilities) == (:session_id, :learner, :reactive)
    end

    @testset "With the selected model summed out, the probability of a model for a session is the mean over the samples of its posterior after the last timestep" begin
        #The state before the last timestep doesn't count, and the logarithms of the probabilities are made to sum to 1
        sample(last_posteriors) = returned_value([
            trajectories(summed_out_states((0.5, 0.5), posterior)) for
            posterior in last_posteriors
        ])
        returned_values = reshape(
            [
                sample(((0.9, 0.1), (0.2, 0.8), (0.5, 0.5))),
                sample(((0.7, 0.3), (0.4, 0.6), (1.0, 3.0))),
            ],
            2,
            1,
        )
        probabilities = model_selection_posterior(returned_values, sessions_of(summed_out))
        @test probabilities.session_id == ["S1", "S2", "S3"]
        @test probabilities.learner ≈ [0.8, 0.3, 0.375]
        @test probabilities.reactive ≈ [0.2, 0.7, 0.625]
    end

    @testset "Each of more than two models has a column, in the order of the models" begin
        three_models = ModelSelection(
            merge(learner_and_reactive, (; second_learner=Baseline(Means()))),
            SampledFitting(),
        )
        sample(selected) =
            returned_value([trajectories(sampled_states(model)) for model in selected])
        returned_values = reshape(
            [sample([3, 1, 2]), sample([3, 1, 3]), sample([3, 2, 3]), sample([1, 2, 3])],
            4,
            1,
        )
        @test model_selection_posterior(returned_values, sessions_of(three_models)) == (;
            session_id=["S1", "S2", "S3"],
            learner=[0.25, 0.5, 0.0],
            reactive=[0.0, 0.5, 0.25],
            second_learner=[0.75, 0.0, 0.75],
        )
    end

    @testset "A single session has the probability of each model under its name" begin
        returned_values = reshape(
            [returned_value(trajectories(sampled_states(model))) for model in [1, 2, 1, 1]],
            2,
            2,
        )
        @test model_selection_posterior(returned_values, session_of(sampled)) ==
            (; learner=0.75, reactive=0.25)
        summed_out_values = reshape(
            [
                returned_value(trajectories(summed_out_states((0.6, 0.4)))),
                returned_value(trajectories(summed_out_states((0.2, 0.8)))),
            ],
            2,
            1,
        )
        posterior = model_selection_posterior(summed_out_values, session_of(summed_out))
        @test keys(posterior) == (:learner, :reactive)
        @test collect(posterior) ≈ [0.4, 0.6]
    end

    @testset "A selection per timestep has a row for each timestep of each session" begin
        per_timestep = ModelSelection(learner_and_reactive, SelectedPerTimestep())
        sample(posteriors_of_sessions) = returned_value([
            trajectories(summed_out_states(posteriors...)) for
            posteriors in posteriors_of_sessions
        ])
        returned_values = reshape(
            [
                sample((((0.9, 0.1), (0.2, 0.8)), ((0.5, 0.5),))),
                sample((((0.7, 0.3), (0.4, 0.6)), ((0.1, 0.9),))),
            ],
            2,
            1,
        )
        sessions = MultipleSessionsInfo(fill(session_of(per_timestep), 2), ["S1", "S2"])
        table = model_selection_posterior(returned_values, sessions)
        @test keys(table) == (:session_id, :timestep, :learner, :reactive)
        @test table.session_id == ["S1", "S1", "S2"]
        @test table.timestep == [1, 2, 1]
        @test table.learner ≈ [0.8, 0.3, 0.3]
        @test table.reactive ≈ [0.2, 0.7, 0.7]

        #With a sampled model of each timestep, the share of the samples on each timestep, and a single session has a table of its timesteps
        sampled_per_timestep = ModelSelection(
            learner_and_reactive, SelectedPerTimestep(), SampledFitting()
        )
        single_values = reshape(
            [
                returned_value(trajectories([(; selected_model=1), (; selected_model=2)])),
                returned_value(trajectories([(; selected_model=1), (; selected_model=1)])),
            ],
            2,
            1,
        )
        @test model_selection_posterior(single_values, session_of(sampled_per_timestep)) ==
            (; timestep=[1, 2], learner=[1.0, 0.5], reactive=[0.0, 0.5])
        @test_throws "A model of the ModelSelection is named timestep" model_selection_posterior(
            single_values,
            session_of(
                ModelSelection(
                    (; timestep=Baseline(Means()), reactive=WithoutStates(Means())),
                    SelectedPerTimestep(),
                    SampledFitting(),
                ),
            ),
        )
    end

    @testset "The state of the initial timestep isn't read, and a session that ran fewer timesteps in some samples is read from those it ran" begin
        per_timestep = ModelSelection(
            learner_and_reactive, SelectedPerTimestep(), SampledFitting()
        )
        with_initial_state = SessionTrajectories(
            [(; selected_model=2), (; selected_model=2)],
            [],
            [],
            [],
            NoEnvironment(),
            1,
            (;
                states=(; selected_model=BeforeFirstTimestep()),
                observations=(;),
                actions=(;),
                action_distributions=(;),
            ),
            true,
            2,
            nothing,
        )
        shorter = SessionTrajectories(
            [(; selected_model=1)],
            [],
            [],
            [],
            NoEnvironment(),
            1,
            nothing,
            true,
            1,
            nothing,
        )
        returned_values = reshape(
            [returned_value(with_initial_state), returned_value(shorter)], 2, 1
        )
        @test model_selection_posterior(returned_values, session_of(per_timestep)) ==
            (; timestep=[1, 2], learner=[0.5, 0.0], reactive=[0.5, 1.0])
    end

    @testset "Sessions of another model, returned values without the saved state and a model named as a column are errors" begin
        returned_values = reshape(
            [returned_value([trajectories(sampled_states(model)) for model in [1, 2, 2]])],
            1,
            1,
        )
        counter_sessions = MultipleSessionsInfo(
            fill(
                SessionInfo(
                    SessionCounter(),
                    COUNTER_REWARDS,
                    COUNTER_CHOICES;
                    who_starts=AgentStarts(),
                ),
                3,
            ),
            ["S1", "S2", "S3"],
        )
        @test_throws "model_selection_posterior takes sessions whose cognitive model or environment is a ModelSelection, but the cognitive model is" model_selection_posterior(
            returned_values, counter_sessions
        )
        @test_throws "and the sessions have no environment" model_selection_posterior(
            returned_values, counter_sessions
        )
        @test_throws "There are no returned values to read the selected models from." model_selection_posterior(
            Matrix{Any}(undef, 0, 1), sessions_of(sampled)
        )
        @test_throws "with the trajectories the sessions saved under saved_trajectories, but one is of type" model_selection_posterior(
            reshape([(; cognitive_parameters=(; learning_rate=[0.1, 0.2, 0.3]))], 1, 1),
            sessions_of(sampled),
        )
        #Sessions that didn't save the state, which the error says how to save
        @test_throws "model_selection_posterior reads the state log_model_selection_posterior of the ModelSelection, which the fitted sessions didn't save. Save it with save_cognitive_trajectories = SaveTrajectories(; states = :log_model_selection_posterior) in the session info" model_selection_posterior(
            returned_values, sessions_of(summed_out)
        )
        not_saved = reshape(
            [returned_value([trajectories(fill((;), 2)) for _ in 1:3])], 1, 1
        )
        @test_throws "reads the state selected_model of the ModelSelection, which the fitted sessions didn't save" model_selection_posterior(
            not_saved, sessions_of(sampled)
        )
        @test_throws "A model of the ModelSelection is named session_id" model_selection_posterior(
            returned_values,
            sessions_of(
                ModelSelection(
                    (; session_id=Baseline(Means()), reactive=WithoutStates(Means())),
                    SampledFitting(),
                ),
            ),
        )
        #A value that selects no model is the error of the selection itself
        @test_throws "The state selected_model of a ModelSelection is 3" model_selection_posterior(
            reshape(
                [
                    returned_value([
                        trajectories(sampled_states(model)) for model in [1, 3, 2]
                    ]),
                ],
                1,
                1,
            ),
            sessions_of(sampled),
        )
        #A session that ran no timestep in any sample has nothing to read
        no_timestep = SessionTrajectories(
            Any[], [], [], [], NoEnvironment(), 1, nothing, false, 0, nothing
        )
        @test_throws "A fitted session ran no timestep in any sample" model_selection_posterior(
            reshape([returned_value(no_timestep)], 1, 1), session_of(sampled)
        )
    end

    @testset "An environment which is a ModelSelection has its posterior too, and both have theirs under the names of the models when both are" begin
        environments = (;
            changing=BaselineEnvironment(Means()), fixed=WithoutStatesEnvironment(Means())
        )
        function sessions_with_environment(cognitive_model)
            session_info = SessionInfo(
                cognitive_model,
                COUNTER_REWARDS,
                COUNTER_CHOICES;
                who_starts=EnvironmentStarts(),
                environment=ModelSelection(environments, SampledFitting()),
            )
            return MultipleSessionsInfo(fill(session_info, 2), ["S1", "S2"])
        end
        both_states(cognitive, environment) = trajectories(
            sampled_states(cognitive); environment_states=sampled_states(environment)
        )
        returned_values = reshape(
            [
                returned_value([both_states(2, 1), both_states(2, 2)]),
                returned_value([both_states(1, 1), both_states(2, 1)]),
            ],
            2,
            1,
        )

        #Only the environment is a selection, so its table is given
        only_environment = sessions_with_environment(Baseline(Means()))
        @test first(only_environment.sessions).includes_environment
        expected_of_environment = (;
            session_id=["S1", "S2"], changing=[1.0, 0.5], fixed=[0.0, 0.5]
        )
        @test model_selection_posterior(returned_values, only_environment) ==
            expected_of_environment

        #A single session has the probability of each model of the environment
        single_session_values = reshape(
            [returned_value(both_states(1, 1)), returned_value(both_states(1, 2))], 2, 1
        )
        @test model_selection_posterior(
            single_session_values, first(only_environment.sessions)
        ) == (; changing=0.5, fixed=0.5)

        #Both are selections, so the table of each is given under the name of the model
        both = sessions_with_environment(sampled)
        @test model_selection_posterior(returned_values, both) == (;
            cognitive_model=(;
                session_id=["S1", "S2"], learner=[0.5, 0.0], reactive=[0.5, 1.0]
            ),
            environment=expected_of_environment,
        )
        @test model_selection_posterior(single_session_values, first(both.sessions)) == (;
            cognitive_model=(; learner=1.0, reactive=0.0),
            environment=(; changing=0.5, fixed=0.5),
        )

        #Sessions which saved no states of the environment are the error that says how to save them
        @test_throws "Save it with save_environment_trajectories = SaveTrajectories(; states = :selected_model)" model_selection_posterior(
            reshape([returned_value([trajectories(sampled_states(1)) for _ in 1:2])], 1, 1),
            only_environment,
        )
    end

    @testset "Arguments that no method takes are an error, which names their types" begin
        @test_throws "There is no model_selection_posterior method for arguments of the types (Float64, Symbol)." model_selection_posterior(
            1.0, :chain
        )
    end
end
