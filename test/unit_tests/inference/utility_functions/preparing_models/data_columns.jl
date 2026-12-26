@testset "Columns of data with a status for each timestep" begin
    DataColumn = CognitiveModeling.DataColumn
    as_data_column = CognitiveModeling.as_data_column

    @testset "A column whose element type can hold a marker keeps its values apart from the markers" begin
        entries = Union{
            ImputedMissingValue,SimulatedMissingValue,UnimputedMissingValue,NoValue,Float64
        }[
            ImputedMissingValue(),
            0.2,
            SimulatedMissingValue(),
            0.4,
            UnimputedMissingValue(),
            NoValue(),
        ]
        column = as_data_column(entries)
        @test column isa DataColumn{
            Float64,
            Union{ImputedMissingValue,SimulatedMissingValue,UnimputedMissingValue,NoValue},
        }

        #It reads as the vector it was made from
        @test column == entries
        @test eltype(column) == eltype(entries)
        @test length(column) == 6 && size(column) == (6,)
        @test column[1] === ImputedMissingValue() &&
            column[2] === 0.2 &&
            column[3] === SimulatedMissingValue() &&
            column[5] === UnimputedMissingValue() &&
            column[6] === NoValue()
        @test collect(column) == entries && collect(column) isa Vector{eltype(entries)}
        @test [entry for entry in column] == entries
        @test findlast(entry -> entry isa Float64, column) == 4
        @test filter(entry -> entry isa Float64, column) == [0.2, 0.4]
        @test_throws BoundsError column[7]

        #An entry is known to have the column's element type, no other marker
        @test Base.return_types(getindex, (typeof(column), Int)) == [eltype(entries)]
        of_one_marker = as_data_column(
            Union{ImputedMissingValue,Float64}[0.5, ImputedMissingValue()]
        )
        @test Base.return_types(getindex, (typeof(of_one_marker), Int)) ==
            [Union{ImputedMissingValue,Float64}]

        #The values have one type, with the first value in the data as the filler on the timesteps with a marker
        @test column.values isa Vector{Float64}
        @test column.values == [0.2, 0.2, 0.2, 0.4, 0.2, 0.2]
        @test column.statuses == [
            CognitiveModeling.VALUE_TO_IMPUTE,
            CognitiveModeling.VALUE_IN_DATA,
            CognitiveModeling.VALUE_TO_SIMULATE,
            CognitiveModeling.VALUE_IN_DATA,
            CognitiveModeling.VALUE_NOT_IMPUTED,
            CognitiveModeling.VALUE_NOT_GIVEN,
        ]

        #A column is a column already, and the data it was made from isn't changed
        @test as_data_column(column) === column
        @test entries[1] === ImputedMissingValue()

        #It can't be changed in place
        @test_throws CanonicalIndexError column[2] = 0.3
    end

    @testset "The type of a column follows its element type, whether it holds a marker or not" begin
        without_marker = as_data_column(Union{ImputedMissingValue,Bool}[true, false])
        @test without_marker isa DataColumn{Bool,ImputedMissingValue}
        @test without_marker == [true, false]
        @test without_marker.values == [true, false]
        @test all(==(CognitiveModeling.VALUE_IN_DATA), without_marker.statuses)

        #A column that can't hold a marker stays the vector it is
        plain = [0.1, 0.2]
        @test as_data_column(plain) === plain
        with_missing = [0.1, missing]
        @test as_data_column(with_missing) === with_missing
        of_any_type = Any[0.1, ImputedMissingValue()]
        @test as_data_column(of_any_type) === of_any_type
        empty = Float64[]
        @test as_data_column(empty) === empty

        #Values of several types are kept as they are, and so are values that aren't numbers
        mixed = as_data_column(
            Union{ImputedMissingValue,Bool,Int}[true, 2, ImputedMissingValue()]
        )
        @test mixed isa DataColumn{Union{Bool,Int},ImputedMissingValue}
        @test mixed.values isa Vector{Union{Bool,Int}} && mixed[3] === ImputedMissingValue()
        vectors = as_data_column(
            Union{UnimputedMissingValue,Vector{Float64}}[
                UnimputedMissingValue(), [0.1, 0.2]
            ],
        )
        @test vectors isa DataColumn{Vector{Float64},UnimputedMissingValue}
        @test vectors.values == [[0.1, 0.2], [0.1, 0.2]] && vectors[2] == [0.1, 0.2]

        #A marker whose type the element type only holds through a supertype stays among the values
        through_supertype = as_data_column(
            Union{ImputedMissingValue,AbstractNoValue,Float64}[
                0.5, NoValue(), ImputedMissingValue()
            ],
        )
        @test through_supertype isa
            DataColumn{Union{AbstractNoValue,Float64},ImputedMissingValue}
        @test through_supertype.statuses == [
            CognitiveModeling.VALUE_IN_DATA,
            CognitiveModeling.VALUE_IN_DATA,
            CognitiveModeling.VALUE_TO_IMPUTE,
        ]
        @test through_supertype[2] === NoValue() &&
            through_supertype.values[2] === NoValue()
    end

    @testset "A column without any value in the data has no values" begin
        #Every entry a marker, by the element type, as the actions of a session whose data is simulated
        simulated = as_data_column(fill(SimulatedMissingValue(), 3))
        @test simulated isa DataColumn{Union{},SimulatedMissingValue}
        @test isempty(simulated.values) && length(simulated) == 3
        @test simulated == fill(SimulatedMissingValue(), 3)
        @test eltype(simulated) == SimulatedMissingValue

        #Every entry a marker in a column that could hold values keeps the type of the values, so that it has the type of a column which holds some
        typed = as_data_column(
            Union{ImputedMissingValue,Float64}[ImputedMissingValue(), ImputedMissingValue()]
        )
        @test typed isa DataColumn{Float64,ImputedMissingValue}
        @test typed.values isa Vector{Float64} && isempty(typed.values)
        @test typed == [ImputedMissingValue(), ImputedMissingValue()]
        @test typed[1:1] isa DataColumn{Float64,ImputedMissingValue} &&
            isempty(typed[1:1].values) &&
            length(typed[1:1]) == 1

        #Values for only some of the timesteps are an error, and so are a value in the data that the column has none of, and a marker that it can't hold
        @test_throws DimensionMismatch DataColumn{Float64,ImputedMissingValue}(
            [0.1], [CognitiveModeling.VALUE_IN_DATA, CognitiveModeling.VALUE_TO_IMPUTE]
        )
        @test_throws "Timestep 2 of the column has the status VALUE_IN_DATA, but the column has no values" DataColumn{
            Float64,ImputedMissingValue
        }(
            Float64[], [CognitiveModeling.VALUE_TO_IMPUTE, CognitiveModeling.VALUE_IN_DATA]
        )
        @test_throws "Timestep 1 of the column has the status VALUE_NOT_GIVEN" DataColumn{
            Float64,ImputedMissingValue
        }(
            [0.1], [CognitiveModeling.VALUE_NOT_GIVEN]
        )
    end

    @testset "Several timesteps of a column are a column of the same type, with the fillers they had" begin
        column = as_data_column(
            Union{ImputedMissingValue,Float64}[
                ImputedMissingValue(),
                ImputedMissingValue(),
                0.3,
                0.4,
                ImputedMissingValue(),
            ],
        )

        #The rows of a session without a value of its own have the filler of the whole column
        without_value = column[[1, 2]]
        @test without_value isa DataColumn{Float64,ImputedMissingValue}
        @test without_value == [ImputedMissingValue(), ImputedMissingValue()]
        @test without_value.values == [0.3, 0.3]
        @test column[3:5] isa DataColumn{Float64,ImputedMissingValue} &&
            column[3:5] == [0.3, 0.4, ImputedMissingValue()]
        @test column[[false, false, true, true, false]] == [0.3, 0.4] &&
            column[[false, false, true, true, false]] isa
              DataColumn{Float64,ImputedMissingValue}
        @test column[Int[]] isa DataColumn{Float64,ImputedMissingValue} &&
            isempty(column[Int[]])
        @test_throws BoundsError column[[1, 6]]

        #The column itself isn't changed
        @test length(column) == 5 && column.values == [0.3, 0.3, 0.3, 0.4, 0.3]
    end

    @testset "The statuses and the markers they stand for" begin
        @test CognitiveModeling.status_of_value(0.5) === CognitiveModeling.VALUE_IN_DATA
        @test CognitiveModeling.status_of_value(missing) === CognitiveModeling.VALUE_IN_DATA
        @test CognitiveModeling.status_of_value(NoInitialValue()) ===
            CognitiveModeling.VALUE_IN_DATA
        for marker in (
            ImputedMissingValue(),
            SimulatedMissingValue(),
            UnimputedMissingValue(),
            NoValue(),
        )
            status = CognitiveModeling.status_of_value(marker)
            @test status !== CognitiveModeling.VALUE_IN_DATA
            @test CognitiveModeling.marker_of_status(status) === marker
        end
        @test_throws "stands for no marker" CognitiveModeling.marker_of_status(
            CognitiveModeling.VALUE_IN_DATA
        )
        @test CognitiveModeling.marker_types_in(Union{ImputedMissingValue,NoValue,Bool}) ==
            Union{ImputedMissingValue,NoValue}
        @test CognitiveModeling.marker_types_in(Float64) == Union{}
        @test CognitiveModeling.marker_types_in(Any) == Union{}
        @test CognitiveModeling.value_types_in(Union{ImputedMissingValue,NoValue,Bool}) ==
            Bool
        @test CognitiveModeling.value_types_in(SimulatedMissingValue) == Union{}
    end

    @testset "The sessions keep their data as such columns, which read as before" begin
        session_info = SessionInfo(
            Baseline(ByHand()),
            (; reward=[true, missing, false, true]),
            (; choice=[true, false, missing, true]);
            impute_missing_actions=true,
            impute_missing_observations=true,
            who_starts=EnvironmentStarts(),
            environment=BaselineEnvironment(ByHand()),
        )
        @test session_info.observations.reward isa DataColumn{Bool,ImputedMissingValue}
        @test session_info.actions.choice isa DataColumn{Bool,ImputedMissingValue}
        @test session_info.actions.choice == [true, false, ImputedMissingValue(), true]
        @test session_info.actions.choice.values == [true, false, true, true]

        #The environment's data has the same columns, and nothing is copied when the session is made again
        @test session_info.environment_observations.reward ===
            session_info.observations.reward
        again = SessionInfo(
            session_info;
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        @test again.actions.choice === session_info.actions.choice

        #A session whose data is simulated has columns without values, and without imputation the markers change with the values kept
        deconditioned = decondition_sessions(session_info)
        @test deconditioned.actions.choice isa DataColumn{Union{},SimulatedMissingValue}
        @test isempty(deconditioned.actions.choice.values)
        not_imputed = SessionInfo(
            Baseline(ByHand()),
            (; reward=[true, false, false, true]),
            session_info.actions;
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        )
        @test not_imputed.actions.choice isa DataColumn{Bool,UnimputedMissingValue}
        @test not_imputed.actions.choice == [true, false, UnimputedMissingValue(), true]

        #The sessions of a table get the filler of the whole column, also a session without a value of its own
        table = (;
            id=[1, 1, 2, 2],
            reward=[true, false, true, true],
            choice=[missing, missing, true, false],
        )
        sessions_info = MultipleSessionsInfo(
            Baseline(ByHand()),
            table;
            impute_missing_actions=true,
            impute_missing_observations=true,
            observation_columns=:reward,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            environment=BaselineEnvironment(ByHand()),
        )
        first_session, second_session = sessions_info.sessions
        @test first_session.actions.choice == [ImputedMissingValue(), ImputedMissingValue()]
        @test first_session.actions.choice.values == [true, true]
        @test second_session.actions.choice == [true, false]
        @test typeof(first_session) == typeof(second_session)
    end
end
