@testset "Checks of what a parameter model returns" begin
    @testset "Each parameter of a ParametersModelOutput is a vector" begin
        @test CognitiveModeling.check_parameters_are_vectors((;
            learning_rate=[0.1, 0.2]
        )) === nothing
        @test CognitiveModeling.check_parameters_are_vectors((;)) === nothing
        #The value of each session can be a vector itself, and the values can be in any vector
        @test CognitiveModeling.check_parameters_are_vectors((;
            probabilities=[[0.5, 0.5], [0.2, 0.8]], planning_steps=1:2
        )) === nothing
        @test @inferred(
            CognitiveModeling.check_parameters_are_vectors((; learning_rate=[0.1]))
        ) === nothing
        @test_throws "Each parameter of a ParametersModelOutput is a vector with one value for every session, but learning_rate is a Float64." CognitiveModeling.check_parameters_are_vectors((;
            learning_rate=0.1, noise=[0.1]
        ))
        @test_throws "but learning_rate is a Float64 and noise is a Tuple{Float64, Float64}." CognitiveModeling.check_parameters_are_vectors((;
            learning_rate=0.1, noise=(0.1, 0.2)
        ))
    end

    @testset "The model of a parameter model returns a ParametersModelOutput" begin
        @test CognitiveModeling.check_is_parameters_model_output(
            ParametersModelOutput((;)), NoParameters()
        ) === nothing
        @test CognitiveModeling.check_is_parameters_model_output(
            ParametersModelOutput((; learning_rate=[0.1]); additional_output=(; mean=1.0)),
            NoParameters(),
        ) === nothing
        @test_throws "The model of a parameter model returns a ParametersModelOutput, as in ParametersModelOutput(parameters) with the parameters of every session in a NamedTuple, but that of the NoParameters returned a @NamedTuple{learning_rate::Vector{Float64}}." CognitiveModeling.check_is_parameters_model_output(
            (; learning_rate=[0.1]), NoParameters()
        )
        @test_throws "but that of the NoParameters returned a Nothing." CognitiveModeling.check_is_parameters_model_output(
            nothing, NoParameters()
        )
    end

    @testset "The additional output has a name for each value" begin
        @test CognitiveModeling.check_additional_output_has_names((;)) === nothing
        @test CognitiveModeling.check_additional_output_has_names((; mean=1.0)) === nothing
        @test_throws "The additional output of a ParametersModelOutput is a NamedTuple with a name for each value, as in additional_output = (; predictions = predictions), but it was given a Float64." CognitiveModeling.check_additional_output_has_names(
            1.0
        )
    end

    @testset "Each parameter has a value for every session" begin
        @test CognitiveModeling.check_values_for_every_session(
            (; learning_rate=[0.1, 0.2], planning_steps=1:2), 2
        ) === nothing
        @test CognitiveModeling.check_values_for_every_session((;), 3) === nothing
        @test_throws "The parameter model gave 2 values of learning_rate, but there are 3 sessions. Each parameter has one value for every session, in the order of the sessions." CognitiveModeling.check_values_for_every_session(
            (; learning_rate=[0.1, 0.2], noise=[1.0, 2.0, 3.0]), 3
        )
        @test_throws "The parameter model gave 2 values of learning_rate and 4 values of noise, but there are 3 sessions." CognitiveModeling.check_values_for_every_session(
            (; learning_rate=[0.1, 0.2], noise=[1.0, 2.0, 3.0, 4.0]), 3
        )
        @test_throws ArgumentError CognitiveModeling.throw_values_not_for_every_session(
            (; learning_rate=[0.1]), 2
        )
        #The parameters of both models of what a parameter model returned are checked
        @test CognitiveModeling.check_values_for_every_session(
            ParametersModelOutput((;
                learning_rate=[0.1, 0.2], environment__reward_probability=[0.7, 0.8]
            )),
            2,
        ) === nothing
        @test_throws "The parameter model gave 2 values of learning_rate, but there are 3 sessions." CognitiveModeling.check_values_for_every_session(
            ParametersModelOutput((;
                learning_rate=[0.1, 0.2], environment__reward_probability=[0.7, 0.8, 0.9]
            )),
            3,
        )
        @test_throws "The parameter model gave 2 values of reward_probability, but there are 3 sessions." CognitiveModeling.check_values_for_every_session(
            ParametersModelOutput((;
                learning_rate=[0.1, 0.2, 0.3], environment__reward_probability=[0.7, 0.8]
            )),
            3,
        )
    end
end
