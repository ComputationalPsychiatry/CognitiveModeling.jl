#Uses the model and the data of types.jl, and the models of CommonTestFunctionality: Baseline, with its environment and
#with the environment whose names are its own
@testset "The types of the rows of the data of a session" begin
    @testset "The types of the rows are those that occur, and a row is read as one of them" begin
        columns = (;
            choice=[true, false, true],
            confidence=Union{ImputedMissingValue,Float64}[0.5, ImputedMissingValue(), 0.7],
        )
        row_types = CognitiveModeling.row_types_that_occur(columns, 3)
        @test row_types == Union{
            @NamedTuple{choice::Bool,confidence::Float64},
            @NamedTuple{choice::Bool,confidence::ImputedMissingValue},
        }
        row_type = CognitiveModeling.RowType{row_types}()
        function row_read(columns, t, row_type)
            return CognitiveModeling.select_row_values(
                columns, CognitiveModeling.statuses_of_row(columns, t), t, row_type
            )
        end
        for t in 1:3
            @test row_read(columns, t, row_type) ===
                CognitiveModeling.select_row(columns, t)
        end
        @test Base.return_types(row_read, (typeof(columns), Int, typeof(row_type))) ==
            [row_types]

        #A column that can hold a marker without holding one gives rows of one type
        without_marker = (;
            choice=[true, false], confidence=Union{ImputedMissingValue,Float64}[0.5, 0.6]
        )
        @test CognitiveModeling.row_types_that_occur(without_marker, 2) ==
            @NamedTuple{choice::Bool, confidence::Float64}

        #A row of another type than those of the session is an error, and data without names has empty rows
        @test_throws "The row of timestep 2 has a type that isn't among the types of the rows of the session's data" row_read(
            columns,
            2,
            CognitiveModeling.RowType{@NamedTuple{choice::Bool,confidence::Float64}}(),
        )
        @test CognitiveModeling.row_types_that_occur((;), 2) == @NamedTuple{}
        @test row_read((;), 1, CognitiveModeling.RowType{@NamedTuple{}}()) == (;)

        #A column whose missing values are sampled has rows of one type, with a filler where a value is sampled
        with_filler = (;
            choice=[true, false, true],
            confidence=CognitiveModeling.as_data_column(columns.confidence),
        )
        one_type = CognitiveModeling.row_types_that_occur(with_filler, 3)
        @test one_type == @NamedTuple{choice::Bool, confidence::Float64}
        @test row_read(with_filler, 2, CognitiveModeling.RowType{one_type}()) ===
            (; choice=false, confidence=0.5)
    end

    @testset "A session keeps the types of the rows of its observations, its actions and its environment's observations" begin
        session_info = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=[true, missing, true]);
            impute_missing_actions=true,
            who_starts=EnvironmentStarts(),
        )
        @test session_info.row_type_of_observations ===
            CognitiveModeling.RowType{@NamedTuple{reward::Float64}}()

        #A value that is imputed has the type of the values of its column in the row, so it adds no type
        @test session_info.row_type_of_actions ===
            CognitiveModeling.RowType{@NamedTuple{choice::Bool}}()

        #A marker that the model receives is a type of its own
        not_imputed = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=[true, missing, true]);
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        )
        @test not_imputed.row_type_of_actions === CognitiveModeling.RowType{
            Union{@NamedTuple{choice::Bool},@NamedTuple{choice::UnimputedMissingValue}}
        }()

        #Without an environment the environment's observations are the observations
        @test session_info.row_type_of_environment_observations ===
            session_info.row_type_of_observations

        #An environment's observations are in its own names, with those the map doesn't pass on imputed on every timestep, whose column has no values, so that the row has the marker itself
        with_other_names = SessionInfo(
            Baseline(Means()),
            (; reward=[1.0, missing]),
            (; choice=[true, false]);
            impute_missing_observations=true,
            who_starts=EnvironmentStarts(),
            environment=OtherNamesEnvironment(Means()),
            observation_map=NameMap(:payoff => :reward),
            action_map=NameMap(:choice => :lever),
        )
        @test with_other_names.row_type_of_environment_observations ===
            CognitiveModeling.RowType{
            @NamedTuple{payoff::Float64,timestep_number::ImputedMissingValue}
        }()

        #A session without its environment reads the observations as the environment's
        without = CognitiveModeling.remake_session_without_environment(with_other_names)
        @test without.row_type_of_environment_observations ===
            without.row_type_of_observations
        @test without.row_type_of_actions === with_other_names.row_type_of_actions

        #A session prepared again with other data has the types of the rows of that data
        deconditioned = decondition_sessions(session_info)
        @test deconditioned.row_type_of_actions ===
            CognitiveModeling.RowType{@NamedTuple{choice::SimulatedMissingValue}}()
    end

    @testset "The sessions of a table share the types of the rows that occur in all of them" begin
        table = (;
            id=["S1", "S1", "S2", "S2"],
            reward=[1.0, 0.0, 1.0, 1.0],
            choice=[true, missing, false, true],
        )
        sessions_info = MultipleSessionsInfo(
            SessionCounter(),
            table;
            observation_columns=:reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        )
        @test isconcretetype(eltype(sessions_info.sessions))

        #The second session has no missing choice, and reads its rows as the types of the first's too
        both_types = CognitiveModeling.RowType{
            Union{@NamedTuple{choice::Bool},@NamedTuple{choice::UnimputedMissingValue}}
        }()
        @test sessions_info.sessions[2].row_type_of_actions === both_types
        @test sessions_info.sessions[1].row_type_of_actions === both_types

        #With the missing choice imputed, the rows of every session have one type
        imputed = MultipleSessionsInfo(
            SessionCounter(),
            table;
            impute_missing_actions=true,
            observation_columns=:reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        @test all(
            session ->
                session.row_type_of_actions ===
                CognitiveModeling.RowType{@NamedTuple{choice::Bool}}(),
            imputed.sessions,
        )
    end

    @testset "Sessions made one by one get the types of the rows of all of them together" begin
        #The columns of both can hold a missing value, which only the first has, and which isn't imputed, so that the model receives its marker
        with_missing_choice = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=Union{Missing,Bool}[true, missing, true]);
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        )
        without_missing_choice = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=Union{Missing,Bool}[true, false, true]);
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        )
        @test typeof(with_missing_choice) != typeof(without_missing_choice)
        sessions_info = MultipleSessionsInfo(
            [with_missing_choice, without_missing_choice], ["S1", "S2"]
        )
        @test isconcretetype(eltype(sessions_info.sessions))
        @test sessions_info.sessions[1] === with_missing_choice
        @test sessions_info.sessions[2].row_type_of_actions ===
            with_missing_choice.row_type_of_actions
        @test sessions_info.sessions[2].actions === without_missing_choice.actions

        #Sessions whose columns have other types still have other types
        with_choices_only = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            COUNTER_CHOICES;
            who_starts=EnvironmentStarts(),
        )
        @test_throws "The sessions must all have the same type" MultipleSessionsInfo(
            [with_missing_choice, with_choices_only], ["S1", "S2"]
        )

        #Sessions whose missing values are imputed have one type as they are, whichever of them has a missing value
        with_imputed_choice = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=Union{Missing,Bool}[true, missing, true]);
            impute_missing_actions=true,
            who_starts=EnvironmentStarts(),
        )
        without_imputed_choice = SessionInfo(
            SessionCounter(),
            COUNTER_REWARDS,
            (; choice=Union{Missing,Bool}[true, false, true]);
            who_starts=EnvironmentStarts(),
        )
        @test typeof(with_imputed_choice) == typeof(without_imputed_choice)
    end
end
