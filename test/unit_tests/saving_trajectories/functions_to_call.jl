@testset "Functions that users call on the trajectories of a session" begin
    #The trajectories of a session of two timesteps with an environment, with its initial timestep, and the sizes of its timesteps as given
    function trajectories_with_initial_timestep(timestep_sizes)
        return SessionTrajectories(
            [(; expected_reward=0.75), (; expected_reward=0.6)],
            [(; reward=1.0), (; reward=0.0)],
            [(; choice=true), (; choice=false)],
            fill((;), 2),
            (;
                states=[(; n_timesteps=1), (; n_timesteps=2)],
                observations=[(; reward=1.0), (; reward=0.0)],
                actions=fill((;), 2),
                observation_distributions=fill((;), 2),
            ),
            timestep_sizes,
            (;
                states=(; expected_reward=0.5),
                observations=(; reward=BeforeFirstTimestep()),
                actions=(; choice=BeforeFirstTimestep()),
                action_distributions=(;),
                environment=(;
                    states=(; n_timesteps=0),
                    observations=(; reward=BeforeFirstTimestep()),
                    actions=(;),
                    observation_distributions=(;),
                ),
            ),
            true,
            2,
            nothing,
        )
    end

    @testset "with_initial_timestep puts the initial timestep in front of each vector, also the environment's" begin
        trajectories = trajectories_with_initial_timestep([0.5, 2.0])
        in_front = with_initial_timestep(trajectories)
        #A value of the type of the others keeps the type of the vector
        @test in_front.states ==
            [(; expected_reward=0.5), (; expected_reward=0.75), (; expected_reward=0.6)]
        @test in_front.states isa Vector{@NamedTuple{expected_reward::Float64}}
        #A value of another type, as a marker, gives a vector of both types
        @test isequal(
            in_front.observations,
            [(; reward=BeforeFirstTimestep()), (; reward=1.0), (; reward=0.0)],
        )
        @test in_front.observations isa Vector{
            Union{@NamedTuple{reward::BeforeFirstTimestep},@NamedTuple{reward::Float64}}
        }
        @test in_front.actions[1] === (; choice=BeforeFirstTimestep()) &&
            in_front.actions[3] === (; choice=false)
        @test in_front.action_distributions == fill((;), 3)
        @test in_front.environment.states ==
            [(; n_timesteps=0), (; n_timesteps=1), (; n_timesteps=2)]
        @test in_front.environment.observations[1] === (; reward=BeforeFirstTimestep())
        @test keys(in_front.environment) ==
            (:states, :observations, :actions, :observation_distributions)
        @test all(vector -> length(vector) == 3, values(in_front.environment))
        #The trajectories themselves are as they were
        @test length(trajectories.states) == 2 &&
            trajectories == trajectories_with_initial_timestep([0.5, 2.0])
    end

    @testset "A vector of timestep sizes starts with BeforeFirstTimestep, and a single size stays as it is" begin
        in_front = with_initial_timestep(trajectories_with_initial_timestep([0.5, 2.0]))
        @test isequal(in_front.timestep_sizes, [BeforeFirstTimestep(), 0.5, 2.0])
        @test in_front.timestep_sizes isa Vector{Union{BeforeFirstTimestep,Float64}}
        @test with_initial_timestep(trajectories_with_initial_timestep(1)).timestep_sizes ===
            1
    end

    @testset "The other fields are as they were, in a NamedTuple without the initial timestep" begin
        trajectories = trajectories_with_initial_timestep(1)
        in_front = with_initial_timestep(trajectories)
        @test in_front isa NamedTuple
        @test keys(in_front) == (
            :states,
            :observations,
            :actions,
            :action_distributions,
            :environment,
            :timestep_sizes,
            :parameters_valid,
            :n_timesteps,
            :last_timestep,
            :submodel_states,
        )
        @test in_front.parameters_valid === true &&
            in_front.n_timesteps == 2 &&
            in_front.last_timestep === nothing &&
            in_front.submodel_states === trajectories.submodel_states
    end

    @testset "Trajectories without an environment keep NoEnvironment, and those without an initial timestep are an error" begin
        without_environment = SessionTrajectories(
            [(; expected_reward=0.75)],
            [(;)],
            [(;)],
            [(;)],
            NoEnvironment(),
            [1],
            (;
                states=(; expected_reward=0.5),
                observations=(;),
                actions=(;),
                action_distributions=(;),
            ),
            ValidByDefault(),
            1,
            nothing,
        )
        in_front = with_initial_timestep(without_environment)
        @test in_front.environment === NoEnvironment()
        @test in_front.states == [(; expected_reward=0.5), (; expected_reward=0.75)]
        without_initial_timestep = SessionTrajectories(
            [(; expected_reward=0.75)],
            [(;)],
            [(;)],
            [(;)],
            NoEnvironment(),
            [1],
            nothing,
            ValidByDefault(),
            1,
            nothing,
        )
        @test_throws "The trajectories have no initial timestep, so there is nothing to put in front of their vectors. A SaveTrajectories saves it unless it is given save_initial_timestep = false" with_initial_timestep(
            without_initial_timestep
        )
        @test_throws ArgumentError with_initial_timestep(without_initial_timestep)
    end
end
