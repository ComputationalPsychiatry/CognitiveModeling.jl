@testset "Outputs and inputs before the first timestep" begin
    @testset "Every output and every input in a model's attributes is NoInitialValue" begin
        @test CognitiveModeling.output_before_first_timestep(ModelWithAttributes()) ===
            (; choice=NoInitialValue())
        @test CognitiveModeling.input_before_first_timestep(ModelWithAttributes()) ===
            (; reward=NoInitialValue())
        #The outputs of an environment model are the observations it gives, and its inputs the actions it receives
        @test CognitiveModeling.output_before_first_timestep(
            EnvironmentWithAttributes()
        ) === (; reward=NoInitialValue())
        @test CognitiveModeling.input_before_first_timestep(EnvironmentWithAttributes()) ===
            (; choice=NoInitialValue())
    end

    @testset "The same from a ModelAttributes, with several names or none" begin
        attributes = ModelAttributes(;
            parameters=(), states=(), inputs=(:reward, :cue), outputs=()
        )
        @test CognitiveModeling.input_before_first_timestep(attributes) ===
            (; reward=NoInitialValue(), cue=NoInitialValue())
        @test CognitiveModeling.output_before_first_timestep(attributes) === (;)
    end
end
