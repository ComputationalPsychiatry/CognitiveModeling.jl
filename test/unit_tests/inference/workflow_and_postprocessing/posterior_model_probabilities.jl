#Uses the models of CommonTestFunctionality, Baseline and WithoutStates, and the model and the data of types.jl
@testset "posterior_model_probabilities" begin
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
        probabilities = posterior_model_probabilities(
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
        probabilities = posterior_model_probabilities(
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
        probabilities = posterior_model_probabilities(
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
        @test posterior_model_probabilities(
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
        @test_throws "posterior_model_probabilities takes sessions whose cognitive model is a ModelSelection, but it is" posterior_model_probabilities(
            returned_values, counter_sessions
        )
        @test_throws "There are no returned values to read the selected models from." posterior_model_probabilities(
            Matrix{Any}(undef, 0, 1), sessions_of(learner_and_reactive)
        )
        @test_throws "with the parameter selected_model among the parameters of the cognitive model, but they are of type" posterior_model_probabilities(
            reshape([(; cognitive_parameters=(; learning_rate=[0.1, 0.2, 0.3]))], 1, 1),
            sessions_of(learner_and_reactive),
        )
        @test_throws "A model of the ModelSelection is named session_id" posterior_model_probabilities(
            returned_values,
            sessions_of((; session_id=Baseline(Means()), reactive=WithoutStates(Means()))),
        )
        #A value that selects no model is the error of the selection itself
        @test_throws "The parameter selected_model of a ModelSelection is 3" posterior_model_probabilities(
            reshape([returned_value([1, 3, 2])], 1, 1), sessions_of(learner_and_reactive)
        )
    end

    @testset "Arguments that no method takes are an error, which names their types" begin
        @test_throws "There is no posterior_model_probabilities method for arguments of the types (Float64, Symbol)." posterior_model_probabilities(
            1.0, :chain
        )
    end
end
