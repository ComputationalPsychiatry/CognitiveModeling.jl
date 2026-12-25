@testset "What condition_sessions is made of" begin
    @testset "with_data prepares a session again with other data and its own settings" begin
        session_info = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=fill(SimulatedMissingValue(), 3));
            who_starts=AgentStarts(),
            timestep_sizes=[1.0, 2.0, 1.0],
            check_parameter_domains=false,
        )
        with_choices = CognitiveModeling.with_data(
            session_info, session_info.observations, (; choice=[true, false, true])
        )
        @test with_choices.actions.choice == [true, false, true]
        @test with_choices.actions_to_condition_on.choice == [true, false, true]
        @test with_choices.timestep_sizes == [1.0, 2.0, 1.0]
        @test with_choices.who_starts === AgentStarts()
        @test with_choices.check_parameter_domains === false
        #The last timestep with data is that of the data the copy has
        @test with_choices.last_timestep_with_action == 3
        #Data with other timesteps is given their sizes
        with_two_timesteps = CognitiveModeling.with_data(
            session_info,
            map(column -> column[1:2], session_info.observations),
            (; choice=[true, false]);
            timestep_sizes=[1.0, 2.0],
        )
        @test with_two_timesteps.n_timesteps == 2 &&
            with_two_timesteps.timestep_sizes == [1.0, 2.0]
    end

    @testset "cut_after_last_timestep_with_data leaves out the timesteps after the last one with data" begin
        observations = (;
            reward=Any[1.0, 0.0, SimulatedMissingValue(), SimulatedMissingValue()]
        )
        actions = (;
            choice=Any[
                true,
                SimulatedMissingValue(),
                SimulatedMissingValue(),
                SimulatedMissingValue(),
            ],
        )
        #The second timestep is the last with a value, the reward, so the action without a value on it stays
        data = CognitiveModeling.cut_after_last_timestep_with_data(
            observations, actions, [0.5, 1.0, 2.0, 4.0]
        )
        @test data.observations == (; reward=Any[1.0, 0.0])
        @test data.actions == (; choice=Any[true, SimulatedMissingValue()])
        @test data.timestep_sizes == [0.5, 1.0]
        #One size for every timestep is kept as it is
        @test CognitiveModeling.cut_after_last_timestep_with_data(
            observations, actions, 0.5
        ).timestep_sizes === 0.5
        #A value that is imputed isn't data either, and any other marker is, since it says that the timestep happened
        with_markers = (;
            choice=Any[true, NoValue(), ImputedMissingValue(), SimulatedMissingValue()]
        )
        @test CognitiveModeling.cut_after_last_timestep_with_data(
            (; reward=fill(SimulatedMissingValue(), 4)), with_markers, 1
        ).actions == (; choice=Any[true, NoValue()])
        #Data with a value on its last timestep, and data without any value, keep every timestep
        full = (; choice=Any[true, false, true, false])
        @test CognitiveModeling.cut_after_last_timestep_with_data(
            observations, full, [0.5, 1.0, 2.0, 4.0]
        ) == (; observations, actions=full, timestep_sizes=[0.5, 1.0, 2.0, 4.0])
        nothing_given = (; choice=fill(SimulatedMissingValue(), 4))
        uncut = CognitiveModeling.cut_after_last_timestep_with_data(
            (; reward=fill(SimulatedMissingValue(), 4)), nothing_given, [0.5, 1.0, 2.0, 4.0]
        )
        @test uncut.actions === nothing_given && length(uncut.timestep_sizes) == 4
    end

    @testset "with_common_element_types gives the columns of a name the types of their entries in every session" begin
        columns_of_sessions = [
            (; choice=Any[true, SimulatedMissingValue()], bet=Any[1.0, 2.0]),
            (; choice=Any[false, true], bet=Any[3, 4.0]),
        ]
        typed = CognitiveModeling.with_common_element_types(columns_of_sessions)
        @test all(
            columns -> columns.choice isa Vector{Union{SimulatedMissingValue,Bool}}, typed
        )
        @test all(columns -> columns.bet isa Vector{Union{Int,Float64}}, typed)
        @test typed[1].choice == [true, SimulatedMissingValue()] && typed[2].bet == [3, 4.0]
        #Columns whose entries have one type in every session get that type
        @test only(
            CognitiveModeling.with_common_element_types([(; choice=Any[true, false])])
        ).choice isa Vector{Bool}
    end
end

@testset "condition_sessions on sessions" begin
    #The sessions of COUNTER_TABLE, read with their column settings, in which a missing choice is imputed
    sessions_info = MultipleSessionsInfo(
        SessionCounter(),
        COUNTER_TABLE;
        impute_missing_actions=true,
        observation_columns=:outcome => :reward,
        action_columns=:choice,
        session_columns=:id,
        timestep_sizes=:dt,
        who_starts=EnvironmentStarts(),
        save_cognitive_trajectories=SaveTrajectories(; states=:n_timesteps),
    )

    @testset "MultipleSessionsInfo keeps the settings that read its table, and copies of it keep them too" begin
        settings = sessions_info.column_settings
        @test settings.observation_columns === (:outcome => :reward) &&
            settings.action_columns === :choice &&
            settings.session_columns === :id &&
            settings.timestep_sizes === :dt
        @test isequal(settings.missing_observation_values, (missing,)) &&
            settings.impute_missing_actions === true
        @test decondition_sessions(sessions_info).column_settings === settings
        @test MultipleSessionsInfo(
            sessions_info; save_cognitive_trajectories=SaveTrajectories()
        ).column_settings === settings
        #Sessions that are given already prepared have none
        given = MultipleSessionsInfo(sessions_info.sessions, sessions_info.session_ids)
        @test given.column_settings === nothing
    end

    @testset "A table with the same sessions is read with those settings, and the sessions keep their other settings" begin
        other_data = (;
            id=["S1", "S2", "S2", "S2"],
            outcome=[0.0, 1.0, 0.0, 1.0],
            choice=[false, true, missing, false],
            dt=[2.0, 1.0, 1.0, 0.5],
        )
        conditioned = condition_sessions(sessions_info, other_data)
        @test conditioned.session_ids == ["S1", "S2"]
        @test map(session -> session.n_timesteps, conditioned.sessions) == [1, 3]
        @test conditioned.sessions[1].observations.reward == [0.0]
        @test conditioned.sessions[2].observations.reward == [1.0, 0.0, 1.0]
        #A missing value is imputed, as when the sessions were made, and the sizes of the timesteps are read from the column
        @test isequal(
            conditioned.sessions[2].actions.choice, [true, ImputedMissingValue(), false]
        )
        @test conditioned.sessions[2].timestep_sizes == [1.0, 1.0, 0.5]
        @test conditioned.sessions[1].who_starts === EnvironmentStarts() &&
            conditioned.sessions[1].save_cognitive_trajectories ===
              SaveTrajectories(; states=:n_timesteps)
        @test conditioned.column_settings === sessions_info.column_settings &&
            conditioned.table === other_data
        #The sessions of the table are those it was read for, in their order, so they are numbered as they come
        @test conditioned.session_numbers === CognitiveModeling.OwnSessionNumbers()
        @test CognitiveModeling.session_number(conditioned, 2) == 2
    end

    @testset "The sessions of a table are found by their data identifiers, and keep the numbers that they have among the sessions it is read for" begin
        #The sessions in another order
        other_order = (;
            id=["S2", "S1"], outcome=[1.0, 0.0], choice=[true, false], dt=[1.0, 1.0]
        )
        reordered = condition_sessions(sessions_info, other_order)
        @test reordered.session_ids == ["S2", "S1"]
        @test reordered.session_numbers isa CognitiveModeling.PreviousModelSessionNumbers
        @test reordered.session_numbers.numbers == [2, 1]
        @test reordered.session_numbers.session_ids_of_previous_model == ["S1", "S2"]
        @test CognitiveModeling.session_number(reordered, 1) == 2
        @test CognitiveModeling.session_ids_of_previous_model(reordered) == ["S1", "S2"]
        @test CognitiveModeling.session_ids_of_previous_model(sessions_info) == ["S1", "S2"]
        #One of the sessions only
        only_second = condition_sessions(
            sessions_info, (; id=["S2"], outcome=[1.0], choice=[true], dt=[1.0])
        )
        @test only_second.session_numbers.numbers == [2]

        #A session that they don't have gets a number above theirs, with an info message that names it
        info = (
            :info,
            "The table has 1 session that the model doesn't have: \"S9\". Nothing was estimated for a session that the model doesn't have, so what a chain of the model has no values for is sampled from the model for it, with the values of each sample for everything else, as for a new session.",
        )
        with_new = @test_logs info condition_sessions(
            sessions_info,
            (; id=["S9", "S1"], outcome=[1.0, 0.0], choice=[true, false], dt=[1.0, 1.0]),
        )
        @test with_new.session_numbers.numbers == [3, 1]
        #Several of them are named, and counted beyond the first five
        many_new = (;
            id=["A", "B", "C", "D", "E", "F", "G"],
            outcome=ones(7),
            choice=trues(7),
            dt=ones(7),
        )
        @test_logs (
            :info,
            r"The table has 7 sessions that the model doesn't have: \"A\", \"B\", \"C\", \"D\", \"E\" and 2 others\.",
        ) condition_sessions(sessions_info, many_new)

        #The sessions of another new table are found among those of the first sessions, whose numbers they keep
        once_more = condition_sessions(
            reordered, (; id=["S1"], outcome=[1.0], choice=[true], dt=[1.0])
        )
        @test once_more.session_numbers.numbers == [1]
        @test once_more.session_numbers.session_ids_of_previous_model == ["S1", "S2"]
        #With all of them in their order again, they are numbered as they come
        @test condition_sessions(reordered, COUNTER_TABLE).session_numbers ===
            CognitiveModeling.OwnSessionNumbers()

        #The copies of sessions keep their numbers, and those that are left of them keep theirs
        @test decondition_sessions(reordered).session_numbers === reordered.session_numbers
        @test MultipleSessionsInfo(
            reordered; save_cognitive_trajectories=SaveTrajectories()
        ).session_numbers === reordered.session_numbers
        @test CognitiveModeling.without_table(reordered).session_numbers ===
            reordered.session_numbers
        @test CognitiveModeling.without_sessions(reordered, [1]).session_numbers.numbers ==
            [1]
        @test CognitiveModeling.without_sessions(sessions_info, [1]).session_numbers ===
            CognitiveModeling.OwnSessionNumbers()
        #Numbers must differ, and there is one for each session
        @test_throws "The numbers of the sessions must be positive and differ, but they are [1, 1]." CognitiveModeling.PreviousModelSessionNumbers(
            [1, 1], ["S1", "S2"]
        )
        @test_throws "There are 2 sessions and numbers for 1, but there must be a number for each session." MultipleSessionsInfo(
            sessions_info.sessions,
            sessions_info.session_ids;
            session_numbers=CognitiveModeling.PreviousModelSessionNumbers(
                [1], ["S1", "S2"]
            ),
        )
    end

    @testset "Sessions without column settings, and a table without the actions, are errors" begin
        given = MultipleSessionsInfo(sessions_info.sessions, sessions_info.session_ids)
        @test_throws "The sessions were given already prepared, without the column settings that read them from a table" condition_sessions(
            given, COUNTER_TABLE
        )
        #A table without the column of the actions says how its actions can be predicted
        without_choices = (; id=["S1", "S2"], outcome=[1.0, 0.0], dt=[1.0, 1.0])
        @test_throws "The table has no column named choice, which the sessions read their actions from. To predict the actions of a table that has none, add the column with missing in every row. The columns of the table are (:id, :outcome, :dt)." condition_sessions(
            sessions_info, without_choices
        )
        with_missing_choices = merge(without_choices, (; choice=[missing, missing]))
        @test isequal(
            condition_sessions(sessions_info, with_missing_choices).sessions[1].actions.choice,
            [ImputedMissingValue()],
        )
        #Sessions made with another value for a missing action are told that value, since missing is a value like any other for them
        describe = CognitiveModeling.describe_missing_action_value
        @test describe((missing,)) == "missing in every row"
        @test describe((-1, missing)) == "missing in every row"
        @test describe(-1) ==
            "-1 in every row, which the sessions were made to read as a missing action, with missing_action_values = -1"
        @test describe((isnothing, "none")) ==
            "\"none\" in every row, which the sessions were made to read as a missing action, with missing_action_values = (isnothing, \"none\")"
        @test describe(()) ==
            "ImputedMissingValue() in every row, which marks a missing action, since the sessions were made without a value that stands for one"
        @test describe((isnothing,)) == describe(())
    end

    @testset "A single session takes observations and actions, in the forms SessionInfo takes them" begin
        session_info = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=AgentStarts(),
            check_parameter_domains=false,
        )
        conditioned = condition_sessions(
            session_info, (; reward=[0.0, 1.0]), [false, missing]
        )
        @test conditioned.n_timesteps == 2
        @test conditioned.observations.reward == [0.0, 1.0]
        @test conditioned.actions.choice[2] === ImputedMissingValue()
        @test conditioned.who_starts === AgentStarts() &&
            conditioned.check_parameter_domains === false
        #Other sizes of the timesteps can be given, as for data with other timesteps
        sized = SessionInfo(session_info; save_cognitive_trajectories=SaveTrajectories())
        @test condition_sessions(
            sized, [0.0, 1.0], [false, true]; timestep_sizes=[0.5, 2.0]
        ).timestep_sizes == [0.5, 2.0]
    end
end
