#Uses the models of CommonTestFunctionality, Baseline and WithoutStates, their environments, and the model and the data
#of types.jl
@testset "model_selection_posterior" begin
    learner_and_reactive = (; learner=Baseline(Means()), reactive=WithoutStates(Means()))
    session_of(models) = SessionInfo(
        ModelSelection(models),
        COUNTER_REWARDS,
        COUNTER_CHOICES;
        who_starts=EnvironmentStarts(),
    )
    function sessions_of(models)
        return MultipleSessionsInfo(fill(session_of(models), 3), ["S1", "S2", "S3"])
    end

    #What the model of the sessions returns for a sample, with the selected model of each session, or of the one
    returned_value(selected_model) = (; cognitive_parameters=(; selected_model))

    @testset "The probability of a model for a session is the share of the samples in which the session selects it" begin
        #Four iterations of two chains: the first session always selects the learner, the second in two of the eight samples, and the third never
        returned_values = [
            returned_value([1, 1, 2]) returned_value([1, 2, 2])
            returned_value([1, 2, 2]) returned_value([1, 2, 2])
            returned_value([1, 1, 2]) returned_value([1, 2, 2])
            returned_value([1, 2, 2]) returned_value([1, 2, 2])
        ]
        probabilities = model_selection_posterior(
            returned_values, sessions_of(learner_and_reactive)
        )
        @test probabilities == (;
            session_id=["S1", "S2", "S3"],
            learner=[1.0, 0.25, 0.0],
            reactive=[0.0, 0.75, 1.0],
        )
        @test keys(probabilities) == (:session_id, :learner, :reactive)
    end

    @testset "false selects the first of two models, and true the second" begin
        returned_values = reshape(
            [returned_value([false, true, true]), returned_value([false, false, true])],
            2,
            1,
        )
        probabilities = model_selection_posterior(
            returned_values, sessions_of(learner_and_reactive)
        )
        @test probabilities.learner == [1.0, 0.5, 0.0]
        @test probabilities.reactive == [0.0, 0.5, 1.0]
    end

    @testset "Each of more than two models has a column, in the order of the models" begin
        three_models = merge(learner_and_reactive, (; second_learner=Baseline(Means())))
        returned_values = reshape(
            [
                returned_value([3, 1, 2]),
                returned_value([3, 1, 3]),
                returned_value([3, 2, 3]),
                returned_value([1, 2, 3]),
            ],
            4,
            1,
        )
        probabilities = model_selection_posterior(
            returned_values, sessions_of(three_models)
        )
        @test probabilities == (;
            session_id=["S1", "S2", "S3"],
            learner=[0.25, 0.5, 0.0],
            reactive=[0.0, 0.5, 0.25],
            second_learner=[0.75, 0.0, 0.75],
        )
    end

    @testset "A single session has the probability of each model under its name" begin
        returned_values = reshape(map(returned_value, [1, 2, 1, 1]), 2, 2)
        @test model_selection_posterior(
            returned_values, session_of(learner_and_reactive)
        ) == (; learner=0.75, reactive=0.25)
    end

    @testset "Sessions of another model, returned values without a selected model and a model named as the column of the sessions are errors" begin
        returned_values = reshape([returned_value([1, 2, 2])], 1, 1)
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
            Matrix{Any}(undef, 0, 1), sessions_of(learner_and_reactive)
        )
        @test_throws "with the parameter selected_model among the parameters of the cognitive model, but they are of type" model_selection_posterior(
            reshape([(; cognitive_parameters=(; learning_rate=[0.1, 0.2, 0.3]))], 1, 1),
            sessions_of(learner_and_reactive),
        )
        @test_throws "A model of the ModelSelection is named session_id" model_selection_posterior(
            returned_values,
            sessions_of((; session_id=Baseline(Means()), reactive=WithoutStates(Means()))),
        )
        #A value that selects no model is the error of the selection itself
        @test_throws "The parameter selected_model of a ModelSelection is 3" model_selection_posterior(
            reshape([returned_value([1, 3, 2])], 1, 1), sessions_of(learner_and_reactive)
        )
    end

    @testset "An environment which is a ModelSelection has its posterior too, and selection says which model it is when both are" begin
        environments = (;
            changing=BaselineEnvironment(Means()), fixed=WithoutStatesEnvironment(Means())
        )
        function sessions_with_environment(cognitive_model)
            session_info = SessionInfo(
                cognitive_model,
                COUNTER_REWARDS,
                COUNTER_CHOICES;
                who_starts=EnvironmentStarts(),
                environment=ModelSelection(environments),
            )
            return MultipleSessionsInfo(fill(session_info, 2), ["S1", "S2"])
        end
        returned_values = reshape(
            [
                (;
                    cognitive_parameters=(; selected_model=[2, 2]),
                    environment_parameters=(; selected_model=[1, 2]),
                ),
                (;
                    cognitive_parameters=(; selected_model=[1, 2]),
                    environment_parameters=(; selected_model=[1, 1]),
                ),
            ],
            2,
            1,
        )

        #Only the environment is a selection, so it is the one
        only_environment = sessions_with_environment(Baseline(Means()))
        expected_of_environment = (;
            session_id=["S1", "S2"], changing=[1.0, 0.5], fixed=[0.0, 0.5]
        )
        @test model_selection_posterior(returned_values, only_environment) ==
            expected_of_environment
        @test model_selection_posterior(
            returned_values, only_environment; selection=:environment
        ) == expected_of_environment
        @test_throws "selection = :cognitive_model, but the cognitive model of the sessions is" model_selection_posterior(
            returned_values, only_environment; selection=:cognitive_model
        )
        #A single session has the selected model of the environment as one value
        single_session_values = reshape(
            [
                (; cognitive_parameters=(;), environment_parameters=(; selected_model=1)),
                (; cognitive_parameters=(;), environment_parameters=(; selected_model=2)),
            ],
            2,
            1,
        )
        @test model_selection_posterior(
            single_session_values, first(only_environment.sessions)
        ) == (; changing=0.5, fixed=0.5)

        #Both are selections, which selection tells apart
        both = sessions_with_environment(ModelSelection(learner_and_reactive))
        @test_throws "Both the cognitive model and the environment of the sessions are ModelSelections" model_selection_posterior(
            returned_values, both
        )
        @test model_selection_posterior(returned_values, both; selection=:environment) ==
            expected_of_environment
        @test model_selection_posterior(
            returned_values, both; selection=:cognitive_model
        ) == (; session_id=["S1", "S2"], learner=[0.5, 0.0], reactive=[0.5, 1.0])

        #The returned values must have the selected model among the parameters of the environment
        @test_throws "with the parameter selected_model among the parameters of the environment" model_selection_posterior(
            reshape([(; cognitive_parameters=(;), environment_parameters=(;))], 1, 1),
            only_environment,
        )

        #A selection which is neither, and an environment named when it isn't a selection
        @test_throws "selection says which model of the sessions is the ModelSelection, :cognitive_model or :environment, or is nothing for the one that is, but it is :environment_model." model_selection_posterior(
            returned_values, both; selection=:environment_model
        )
        @test_throws "selection = :environment, but the sessions have no environment, which isn't a ModelSelection." model_selection_posterior(
            reshape([returned_value([1, 2, 2])], 1, 1),
            sessions_of(learner_and_reactive);
            selection=:environment,
        )
    end

    @testset "Arguments that no method takes are an error, which names their types" begin
        @test_throws "There is no model_selection_posterior method for arguments of the types (Float64, Symbol)." model_selection_posterior(
            1.0, :chain
        )
    end
end
