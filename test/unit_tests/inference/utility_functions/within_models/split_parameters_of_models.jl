#The allocations of the split, measured in a function of its own once it is compiled
function allocations_of_split(parameters)
    CognitiveModeling.split_parameters_of_models(parameters)
    return @allocated CognitiveModeling.split_parameters_of_models(parameters)
end

@testset "The parameters that a full model's parameter model gives, split into those of the cognitive model and those of the environment" begin
    @testset "A name that starts with environment__ is that of a parameter of the environment, which gets it without the prefix" begin
        @test CognitiveModeling.is_environment_parameter_name(:environment__mean_reward)
        @test !CognitiveModeling.is_environment_parameter_name(:learning_rate)
        @test !CognitiveModeling.is_environment_parameter_name(:environment)
        @test CognitiveModeling.environment_parameter_name(:mean_reward) ===
            :environment__mean_reward
        @test CognitiveModeling.name_without_environment_prefix(
            :environment__mean_reward
        ) === :mean_reward
        #A parameter of the environment can have a name that starts with the prefix too
        @test CognitiveModeling.name_without_environment_prefix(
            :environment__environment__mean_reward
        ) === :environment__mean_reward
    end

    @testset "Each parameter goes to its model, in its order, and the split is decided when the code is compiled" begin
        parameters = (;
            learning_rate=[0.1, 0.2],
            environment__mean_reward=[0.5, 0.6],
            inverse_temperature=[1.0, 2.0],
            environment__noise=[0.3, 0.4],
        )
        split = CognitiveModeling.split_parameters_of_models(parameters)
        @test split.cognitive_parameters === (;
            learning_rate=parameters.learning_rate,
            inverse_temperature=parameters.inverse_temperature,
        )
        @test split.environment_parameters === (;
            mean_reward=parameters.environment__mean_reward,
            noise=parameters.environment__noise,
        )
        @test @inferred(CognitiveModeling.split_parameters_of_models(parameters)) == split
        @test allocations_of_split(parameters) == 0
        #Without parameters of a model, it gets none
        @test CognitiveModeling.split_parameters_of_models((; learning_rate=[0.1])) ==
            (; cognitive_parameters=(; learning_rate=[0.1]), environment_parameters=(;))
        @test CognitiveModeling.split_parameters_of_models((;)) ===
            (; cognitive_parameters=(;), environment_parameters=(;))
    end
end
