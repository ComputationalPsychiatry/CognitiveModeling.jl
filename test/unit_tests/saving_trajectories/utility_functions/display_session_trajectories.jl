@testset "Displaying the trajectories of a session" begin
    #The trajectories of a session of two timesteps which saved its expected rewards and its rewards, with its initial timestep, and with what the environment saved, the parameters' validity and the last timestep as given
    function trajectories_to_display(;
        environment=(;
            states=fill((;), 2),
            observations=[(; reward=1.0), (; reward=0.0)],
            actions=fill((;), 2),
            observation_distributions=fill((;), 2),
        ),
        parameters_valid=true,
        last_timestep=nothing,
    )
        return SessionTrajectories(
            [(; expected_reward=0.75), (; expected_reward=0.6)],
            [(; reward=1.0), (; reward=0.0)],
            fill((;), 2),
            fill((;), 2),
            environment,
            1,
            (;
                states=(; expected_reward=0.5),
                observations=(; reward=BeforeFirstTimestep()),
                actions=(;),
                action_distributions=(;),
                environment=(;
                    states=(;),
                    observations=(; reward=BeforeFirstTimestep()),
                    actions=(;),
                    observation_distributions=(;),
                ),
            ),
            parameters_valid,
            2,
            last_timestep,
        )
    end

    @testset "The REPL shows the timesteps, the names of what was saved of each kind, and whether the parameters stayed valid" begin
        @test repr("text/plain", trajectories_to_display()) == """
SessionTrajectories
Timesteps: 2, after the initial timestep
States: expected_reward
Observations: reward
Actions: none
Action distributions: none
Environment states: none
Environment observations: reward
Environment actions: none
Environment observation distributions: none
Parameters valid: true"""
    end

    @testset "The states of a submodel are shown with the name of the submodel and a dot before them, down through its submodels" begin
        #The perception's state has a state of its own, the state of its submodel learning, and beliefs, a NamedTuple which
        #isn't the state of a submodel
        state = (;
            surprise=0.1,
            perception=(; expected_reward=0.5, learning=(; mean=1.0), beliefs=(; cue=1)),
        )
        with_submodels = SessionTrajectories(
            fill(state, 2),
            fill((;), 2),
            fill((;), 2),
            fill((;), 2),
            NoEnvironment(),
            1,
            nothing,
            ValidByDefault(),
            2,
            nothing,
            (; cognitive_model=(; perception=(; learning=(;))), environment=(;)),
        )
        @test occursin(
            "\nStates: surprise, perception.expected_reward, perception.learning.mean, perception.beliefs\n",
            repr("text/plain", with_submodels),
        )
    end

    @testset "Trajectories without an initial timestep show the timesteps alone" begin
        without_initial_timestep = SessionTrajectories(
            [(; expected_reward=0.75), (; expected_reward=0.6)],
            fill((;), 2),
            fill((;), 2),
            fill((;), 2),
            NoEnvironment(),
            [1, 1],
            nothing,
            ValidByDefault(),
            2,
            nothing,
        )
        #A session without an environment says so, and the default of models that can't set parameters_valid shows as valid
        @test repr("text/plain", without_initial_timestep) == """
SessionTrajectories
Timesteps: 2
States: expected_reward
Observations: none
Actions: none
Action distributions: none
Environment: none
Parameters valid: true"""
    end

    @testset "Invalid parameters point to the last timestep, when it is there" begin
        last_timestep = (;
            timestep=3, parameters_valid=false, environment=(; parameters_valid=true)
        )
        @test endswith(
            repr(
                "text/plain",
                trajectories_to_display(; parameters_valid=false, last_timestep),
            ),
            "Parameters valid: false (see last_timestep)",
        )
        #A fitted session has no last timestep
        @test endswith(
            repr("text/plain", trajectories_to_display(; parameters_valid=false)),
            "Parameters valid: false",
        )
    end

    @testset "On one line, they show the number of timesteps" begin
        @test repr(trajectories_to_display()) == "SessionTrajectories (2 timesteps)"
        one_timestep = SessionTrajectories(
            [(;)], [(;)], [(;)], [(;)], NoEnvironment(), 1, nothing, true, 1, nothing
        )
        @test repr(one_timestep) == "SessionTrajectories (1 timestep)"
        #As inside a vector
        @test occursin(
            "SessionTrajectories (2 timesteps)", repr([trajectories_to_display()])
        )
    end

    @testset "Trajectories made by hand with other values are still shown" begin
        @test repr("text/plain", SessionTrajectories(1, 2, 3, 4, 5, 6, nothing, 7, 8, 9)) ==
            """
SessionTrajectories
Timesteps: 8
States: none
Observations: none
Actions: none
Action distributions: none
Environment: none
Parameters valid: 7"""
    end
end
