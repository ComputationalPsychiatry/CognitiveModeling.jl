@testset "Putting the initial timestep in front of the vectors of trajectories" begin
    @testset "A value goes in front of a vector, whose type holds both" begin
        same_type = CognitiveModeling.with_value_in_front(0.5, [1.0, 2.0])
        @test same_type == [0.5, 1.0, 2.0] && same_type isa Vector{Float64}
        other_type = CognitiveModeling.with_value_in_front(NoInitialValue(), [1.0])
        @test isequal(other_type, [NoInitialValue(), 1.0])
        @test other_type isa Vector{Union{NoInitialValue,Float64}}
        #A vector without timesteps, as that of a simulation which ended on its first, gets the value alone
        @test CognitiveModeling.with_value_in_front(0.5, Float64[]) == [0.5]
        #The vector that is given is left as it is
        vector = [1.0, 2.0]
        CognitiveModeling.with_value_in_front(0.5, vector)
        @test vector == [1.0, 2.0]
    end

    @testset "The vectors of an environment get its initial values, and NoEnvironment stays as it is" begin
        initial_timestep = (;
            states=(;),
            environment=(;
                states=(; level=0.0),
                observations=(; reward=NoInitialValue()),
                actions=(;),
                observation_distributions=(; reward=NoInitialValue()),
            ),
        )
        environment = (;
            states=[(; level=0.3)],
            observations=[(; reward=1.0)],
            actions=[(;)],
            observation_distributions=[(; reward=Deterministic(1.0))],
        )
        in_front = CognitiveModeling.environment_with_initial_timestep(
            initial_timestep, environment
        )
        @test in_front.states == [(; level=0.0), (; level=0.3)]
        @test in_front.observations[1] === (; reward=NoInitialValue()) &&
            in_front.observations[2] === (; reward=1.0)
        @test in_front.actions == [(;), (;)]
        @test in_front.observation_distributions[2] === (; reward=Deterministic(1.0))
        @test CognitiveModeling.environment_with_initial_timestep(
            (; states=(;)), NoEnvironment()
        ) === NoEnvironment()
    end

    @testset "Trajectories without an initial timestep get an informative error" begin
        @test_throws "The trajectories have no initial timestep" CognitiveModeling.throw_no_initial_timestep()
    end
end
