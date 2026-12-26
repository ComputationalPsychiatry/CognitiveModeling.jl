@testset "Reading the data of one timestep" begin
    @testset "A row has the value of each column at one timestep, as one of two NamedTuples when a column holds two types" begin
        @test CognitiveModeling.select_row((; reward=[1.0, 0.0], cue=[1, 2]), 2) ===
            (; reward=0.0, cue=2)
        @test @inferred(CognitiveModeling.select_row((; reward=[1.0, 0.0]), 1)) ===
            (; reward=1.0)
        @test CognitiveModeling.select_row((;), 1) === (;)
        #A column that holds two types gives a NamedTuple with a concrete field, of one of two types, which a call is split over
        column = Vector{Union{ImputedMissingValue,Float64}}([1.0, ImputedMissingValue()])
        @test CognitiveModeling.select_row((; choice=column), 1) === (; choice=1.0)
        @test CognitiveModeling.select_row((; choice=column), 2) ===
            (; choice=ImputedMissingValue())
        row_of(t) = CognitiveModeling.select_row((; choice=column, cue=[1, 2]), t)
        @test Base.return_types(row_of, Tuple{Int})[1] === Union{
            NamedTuple{(:choice, :cue),Tuple{ImputedMissingValue,Int}},
            NamedTuple{(:choice, :cue),Tuple{Float64,Int}},
        }
        #Written out, such a NamedTuple has no definite type
        @test !isconcretetype(Base.return_types(t -> (; choice=column[t]), Tuple{Int})[1])
        #Three columns of one type each, also views such as DynamicPPL gives the parameters as, give a NamedTuple of a definite type
        three_columns = (; reward=[1.0, 0.0], cue=[1, 2], bet=view([0.5, 0.25, 0.75], 2:3))
        @test @inferred(CognitiveModeling.select_row(three_columns, 2)) ===
            (; reward=0.0, cue=2, bet=0.75)
        five_columns = (; a=[1.0], b=[2], c=[3.0], d=[true], e=view([0.0, 5.0], 2:2))
        @test @inferred(CognitiveModeling.select_row(five_columns, 1)) ===
            (; a=1.0, b=2, c=3.0, d=true, e=5.0)
        #A column that holds two types gives one of two NamedTuples also when it comes after two columns or more, and reading it allocates nothing
        four_columns = (; reward=[1.0, 0.0], cue=[1, 2], choice=column, bet=[0.5, 0.25])
        third_of_four(t) = CognitiveModeling.select_row(four_columns, t)
        @test Base.return_types(third_of_four, Tuple{Int})[1] === Union{
            NamedTuple{
                (:reward, :cue, :choice, :bet),
                Tuple{Float64,Int,ImputedMissingValue,Float64},
            },
            NamedTuple{(:reward, :cue, :choice, :bet),Tuple{Float64,Int,Float64,Float64}},
        }
        @test third_of_four(2) ===
            (; reward=0.0, cue=2, choice=ImputedMissingValue(), bet=0.25)
        @test (@allocated third_of_four(2)) == 0
        #Arguments of types that aren't known give a NamedTuple
        @test all(
            type -> type <: NamedTuple,
            Base.return_types(CognitiveModeling.select_row, Tuple{Any,Any}),
        )
    end

    @testset "The values of a row are read as a tuple, one value in front of the next" begin
        @test CognitiveModeling.read_row_entries(([1.0, 0.0], [1, 2]), 2) === (0.0, 2)
        @test CognitiveModeling.read_row_entries((), 1) === ()
        @test CognitiveModeling.prepend_value(1.0, (2, true)) === (1.0, 2, true)
        @test CognitiveModeling.prepend_value(ImputedMissingValue(), ()) ===
            (ImputedMissingValue(),)
    end

    @testset "An entry is one of two NamedTuples when its value can have two types" begin
        @test CognitiveModeling.build_named_entry(Val(:choice), 0.5) === (; choice=0.5)
        @test CognitiveModeling.build_named_entry(Val(:choice), NoValue()) ===
            (; choice=NoValue())
        value_of(t) = CognitiveModeling.build_named_entry(
            Val(:choice), Vector{Union{NoValue,Float64}}([0.5, NoValue()])[t]
        )
        @test Base.return_types(value_of, Tuple{Int})[1] === Union{
            NamedTuple{(:choice,),Tuple{NoValue}},NamedTuple{(:choice,),Tuple{Float64}}
        }

        #The same for several values of which one can have two types, where written out such a NamedTuple has no definite type
        @test CognitiveModeling.build_named_values(Val((:choice, :rating)), true, 0.5) ===
            (; choice=true, rating=0.5)
        choices = Union{Bool,Float64}[true, 1.0]
        values_of(t) =
            CognitiveModeling.build_named_values(Val((:choice, :rating)), choices[t], 0.5)
        @test values_of(2) === (; choice=1.0, rating=0.5)
        @test Base.return_types(values_of, Tuple{Int})[1] === Union{
            @NamedTuple{choice::Bool,rating::Float64},
            @NamedTuple{choice::Float64,rating::Float64},
        }
        @test !isconcretetype(
            Base.return_types(t -> (; choice=choices[t], rating=0.5), Tuple{Int})[1]
        )
    end

    @testset "A fitted session reads a value or a marker that a model receives from a column, and a filler for a value that it samples" begin
        #What a session reads from a column on a timestep, by the status of the timestep
        function value_read(column, t)
            return CognitiveModeling.row_value(
                column, CognitiveModeling.row_value_status(column, t), t
            )
        end
        column = CognitiveModeling.as_data_column(
            Union{
                ImputedMissingValue,
                SimulatedMissingValue,
                UnimputedMissingValue,
                NoValue,
                Float64,
            }[
                ImputedMissingValue(),
                0.2,
                SimulatedMissingValue(),
                UnimputedMissingValue(),
                NoValue(),
            ],
        )
        @test value_read(column, 2) === 0.2
        @test value_read(column, 1) === 0.2 && value_read(column, 3) === 0.2
        @test value_read(column, 4) === UnimputedMissingValue() &&
            value_read(column, 5) === NoValue()

        #A column whose missing values are all sampled gives values of one type, beside the marker that a column without values gives
        imputed = CognitiveModeling.as_data_column(
            Union{ImputedMissingValue,Float64}[0.5, ImputedMissingValue()]
        )
        @test value_read(imputed, 2) === 0.5
        @test Base.return_types(value_read, (typeof(imputed), Int)) ==
            [Union{ImputedMissingValue,Float64}]
        not_imputed = CognitiveModeling.as_data_column(
            Union{UnimputedMissingValue,Float64}[0.5, UnimputedMissingValue()]
        )
        @test Base.return_types(value_read, (typeof(not_imputed), Int)) ==
            [Union{UnimputedMissingValue,Float64}]

        #A column without values gives the marker itself for a value that is sampled, also when its type could hold values
        simulated = CognitiveModeling.as_data_column(fill(SimulatedMissingValue(), 2))
        @test value_read(simulated, 1) === SimulatedMissingValue()
        @test Base.return_types(value_read, (typeof(simulated), Int)) ==
            [SimulatedMissingValue]
        typed_without_values = CognitiveModeling.as_data_column(
            Union{ImputedMissingValue,Float64}[ImputedMissingValue()]
        )
        @test value_read(typed_without_values, 1) === ImputedMissingValue()

        #Any other vector gives its entry
        plain = Union{ImputedMissingValue,Float64}[0.5, ImputedMissingValue()]
        @test value_read(plain, 1) === 0.5 && value_read(plain, 2) === ImputedMissingValue()
        @test value_read([0.5, 0.25], 2) === 0.25
    end

    @testset "The status of what is read has in its type which values its column can hold that are sampled" begin
        RowValueStatus = CognitiveModeling.RowValueStatus
        column = CognitiveModeling.as_data_column(
            Union{
                ImputedMissingValue,
                SimulatedMissingValue,
                UnimputedMissingValue,
                NoValue,
                Float64,
            }[
                ImputedMissingValue(),
                0.2,
                SimulatedMissingValue(),
                UnimputedMissingValue(),
                NoValue(),
            ],
        )
        @test map(t -> CognitiveModeling.row_value_status(column, t), 1:5) == [
            RowValueStatus{CognitiveModeling.LatentValueMarker}(status) for status in (
                CognitiveModeling.VALUE_TO_IMPUTE,
                CognitiveModeling.VALUE_IN_DATA,
                CognitiveModeling.VALUE_TO_SIMULATE,
                CognitiveModeling.VALUE_NOT_IMPUTED,
                CognitiveModeling.VALUE_NOT_GIVEN,
            )
        ]

        #A column that can only hold values to impute, one that can only hold values to simulate, and one that can hold neither, each with a type that the compiler knows
        imputed = CognitiveModeling.as_data_column(
            Union{ImputedMissingValue,Float64}[0.5, ImputedMissingValue()]
        )
        simulated = CognitiveModeling.as_data_column(fill(SimulatedMissingValue(), 2))
        not_imputed = CognitiveModeling.as_data_column(
            Union{UnimputedMissingValue,Float64}[0.5, UnimputedMissingValue()]
        )
        @test CognitiveModeling.row_value_status(imputed, 2) ===
            RowValueStatus{ImputedMissingValue}(CognitiveModeling.VALUE_TO_IMPUTE)
        @test CognitiveModeling.row_value_status(simulated, 2) ===
            RowValueStatus{SimulatedMissingValue}(CognitiveModeling.VALUE_TO_SIMULATE)
        @test CognitiveModeling.row_value_status(not_imputed, 2) ===
            RowValueStatus{Union{}}(CognitiveModeling.VALUE_NOT_IMPUTED)
        @test CognitiveModeling.row_value_status([0.5, 0.25], 2) ===
            RowValueStatus{Union{}}(CognitiveModeling.VALUE_IN_DATA)
        for (column, markers) in (
            (imputed, ImputedMissingValue),
            (simulated, SimulatedMissingValue),
            (not_imputed, Union{}),
            ([0.5, 0.25], Union{}),
            (column, CognitiveModeling.LatentValueMarker),
        )
            @test Base.return_types(
                CognitiveModeling.row_value_status, (typeof(column), Int)
            ) == [RowValueStatus{markers}]
        end

        #Any other vector has the status of its entry
        plain = Union{ImputedMissingValue,Float64}[0.5, ImputedMissingValue()]
        @test CognitiveModeling.row_value_status(plain, 2) ===
            RowValueStatus{ImputedMissingValue}(CognitiveModeling.VALUE_TO_IMPUTE)
        @test CognitiveModeling.status_at(plain, 1) === CognitiveModeling.VALUE_IN_DATA &&
            CognitiveModeling.status_at(plain, 2) === CognitiveModeling.VALUE_TO_IMPUTE &&
            CognitiveModeling.status_at(imputed, 2) === CognitiveModeling.VALUE_TO_IMPUTE

        #The status of a column that can hold no marker, and of one whose entries are all the same marker, is known from its type, without reading it
        folds(f, types...) = all(
            statement ->
                statement isa Core.ReturnNode ||
                statement === nothing ||
                (statement isa Expr && statement.head === :code_coverage_effect),
            first(only(code_typed(f, types))).code,
        )
        @test folds(CognitiveModeling.row_value_status, Vector{Float64}, Int)
        @test folds(CognitiveModeling.row_value_status, typeof(simulated), Int)
        @test folds(CognitiveModeling.row_value_status, Vector{NoValue}, Int)
        @test !folds(CognitiveModeling.row_value_status, typeof(imputed), Int)
        @test CognitiveModeling.latent_markers_in(Any) ==
              CognitiveModeling.LatentValueMarker &&
            CognitiveModeling.latent_markers_in(
            Union{UnimputedMissingValue,NoValue,Float64}
        ) == Union{}

        #A value is sampled by its status, where its column can hold such a value, or by being the marker itself
        to_impute = RowValueStatus{ImputedMissingValue}(CognitiveModeling.VALUE_TO_IMPUTE)
        in_data = RowValueStatus{ImputedMissingValue}(CognitiveModeling.VALUE_IN_DATA)
        either_to_impute = RowValueStatus{CognitiveModeling.LatentValueMarker}(
            CognitiveModeling.VALUE_TO_IMPUTE
        )
        either_to_simulate = RowValueStatus{CognitiveModeling.LatentValueMarker}(
            CognitiveModeling.VALUE_TO_SIMULATE
        )
        never = RowValueStatus{Union{}}(CognitiveModeling.VALUE_IN_DATA)
        not_given = RowValueStatus{CognitiveModeling.LatentValueMarker}(
            CognitiveModeling.VALUE_NOT_GIVEN
        )
        is_value_to_sample = CognitiveModeling.is_value_to_sample
        @test is_value_to_sample(to_impute, 0.5) &&
            is_value_to_sample(either_to_impute, 0.5) &&
            is_value_to_sample(either_to_simulate, 0.5)
        @test is_value_to_sample(to_impute, ImputedMissingValue()) &&
            is_value_to_sample(either_to_simulate, SimulatedMissingValue())
        @test !is_value_to_sample(in_data, 0.5) &&
            !is_value_to_sample(never, 0.5) &&
            !is_value_to_sample(never, UnimputedMissingValue()) &&
            !is_value_to_sample(not_given, NoValue())

        #A NoInitialValue is among the values of its column, so it can be the filler of a value that is sampled
        @test is_value_to_sample(to_impute, NoInitialValue()) &&
            !is_value_to_sample(in_data, NoInitialValue())

        #Which of the two it is, by the markers its column can hold, and by its status when that is either
        @test !CognitiveModeling.is_value_to_simulate(to_impute) &&
            !CognitiveModeling.is_value_to_simulate(either_to_impute) &&
            CognitiveModeling.is_value_to_simulate(either_to_simulate) &&
            CognitiveModeling.is_value_to_simulate(
                RowValueStatus{SimulatedMissingValue}(CognitiveModeling.VALUE_TO_SIMULATE)
            )

        #The compiler knows the answer beforehand where the types say it: never for a column that can hold no value to sample, always for the marker itself, and which of the two for a column that can only hold one of them
        answer_known(f, types...) =
            only(Base.return_types((arguments...) -> f(arguments...) ? 1 : 1.0, types))
        @test answer_known(is_value_to_sample, RowValueStatus{Union{}}, Float64) == Float64
        @test answer_known(
            is_value_to_sample, RowValueStatus{ImputedMissingValue}, ImputedMissingValue
        ) == Int
        @test answer_known(
            is_value_to_sample, RowValueStatus{ImputedMissingValue}, Float64
        ) == Union{Float64,Int}
        @test answer_known(
            is_value_to_sample, RowValueStatus{ImputedMissingValue}, NoValue
        ) == Float64
        @test answer_known(
            CognitiveModeling.is_value_to_simulate, RowValueStatus{ImputedMissingValue}
        ) == Float64
        @test answer_known(
            CognitiveModeling.is_value_to_simulate, RowValueStatus{SimulatedMissingValue}
        ) == Int
    end

    @testset "The row of a timestep is read with the status of each of its values" begin
        RowValueStatus = CognitiveModeling.RowValueStatus
        columns = (;
            choice=[true, false],
            confidence=CognitiveModeling.as_data_column(
                Union{ImputedMissingValue,Float64}[0.5, ImputedMissingValue()]
            ),
            report=CognitiveModeling.as_data_column(
                Union{UnimputedMissingValue,Float64}[UnimputedMissingValue(), 1.0]
            ),
        )
        statuses_of(t) = CognitiveModeling.statuses_of_row(columns, t)
        row_of(t) = CognitiveModeling.select_row_values(columns, statuses_of(t), t)
        @test row_of(1) === (; choice=true, confidence=0.5, report=UnimputedMissingValue())
        @test row_of(2) === (; choice=false, confidence=0.5, report=1.0)
        @test statuses_of(1) === (
            RowValueStatus{Union{}}(CognitiveModeling.VALUE_IN_DATA),
            RowValueStatus{ImputedMissingValue}(CognitiveModeling.VALUE_IN_DATA),
            RowValueStatus{Union{}}(CognitiveModeling.VALUE_NOT_IMPUTED),
        )
        @test statuses_of(2) === (
            RowValueStatus{Union{}}(CognitiveModeling.VALUE_IN_DATA),
            RowValueStatus{ImputedMissingValue}(CognitiveModeling.VALUE_TO_IMPUTE),
            RowValueStatus{Union{}}(CognitiveModeling.VALUE_IN_DATA),
        )
        @test CognitiveModeling.select_row_values((;), (), 1) === (;) &&
            CognitiveModeling.statuses_of_row((;), 1) === ()
        @test CognitiveModeling.read_values_of_row(Tuple(columns), statuses_of(2), 2) ===
            (false, 0.5, 1.0)

        #The entries of the same timestep are the markers
        @test CognitiveModeling.select_row(columns, 2) ===
            (; choice=false, confidence=ImputedMissingValue(), report=1.0)

        #Something is to be sampled on a timestep by its statuses, or by a marker in the row
        @test CognitiveModeling.has_value_to_sample(statuses_of(2), row_of(2)) &&
            !CognitiveModeling.has_value_to_sample(statuses_of(1), row_of(1))
        @test CognitiveModeling.has_value_to_sample(
            (RowValueStatus{SimulatedMissingValue}(CognitiveModeling.VALUE_TO_SIMULATE),),
            (; choice=SimulatedMissingValue()),
        )
        @test !CognitiveModeling.has_value_to_sample((), (;))
    end

    @testset "has_value_to_sample is decided at compile time when no entry can be missing, and when one always is" begin
        RowValueStatus = CognitiveModeling.RowValueStatus
        answer_known(types...) = only(
            Base.return_types(
                (statuses, data) ->
                    CognitiveModeling.has_value_to_sample(statuses, data) ? 1 : 1.0,
                types,
            ),
        )

        #Nothing is to be sampled in a row of columns that can't hold a value to sample
        @test answer_known(
            Tuple{RowValueStatus{Union{}},RowValueStatus{Union{}}},
            typeof((; choice=true, report=UnimputedMissingValue())),
        ) == Float64

        #A row with the marker of a column without values always has something to sample
        @test answer_known(
            Tuple{RowValueStatus{Union{}},RowValueStatus{SimulatedMissingValue}},
            typeof((; choice=true, report=SimulatedMissingValue())),
        ) == Int

        #A row of a column that can hold a value to impute has something to sample on some timesteps
        @test answer_known(
            Tuple{RowValueStatus{Union{}},RowValueStatus{ImputedMissingValue}},
            typeof((; choice=true, report=1.0)),
        ) == Union{Float64,Int}
    end

    @testset "The values of a timestep are collected with the names of each model, and an action with two types gives them two types" begin
        session_info = SessionInfo(
            ScoringModel(),
            (; reward=[1.0, 0.0]),
            (; choice=[0.5, 1.0]);
            who_starts=EnvironmentStarts(),
        )

        #What the timestep of each model gave, where the cognitive model can leave its action out
        cognitive_with(no_output) = (;
            new_state=(; n_timesteps=1),
            output=(; choice=no_output ? NoValue() : 0.5),
            output_distribution=(; choice=:normal),
            no_output,
            outputs_to_condition_on=(; choice=true),
            parameters_valid=true,
        )
        environment = (;
            new_state=(; level=2),
            output=(; reward=0.0),
            output_distribution=(; reward=:fixed),
            no_output=EveryOutputGiven(),
            outputs_to_condition_on=(; reward=false),
            parameters_valid=false,
        )

        #The session passes the observation and the actions on under their own names
        collect_values = CognitiveModeling.collect_fitted_timestep_values
        @test collect_values(session_info, cognitive_with(true), environment) === (;
            state=(; n_timesteps=1),
            observation=(; reward=0.0),
            action=(; choice=NoValue()),
            action_distribution=(; choice=:normal),
            no_action=true,
            actions_to_condition_on_at_timestep=(; choice=true),
            parameters_valid=false,
            environment=(;
                state=(; level=2),
                observation=(; reward=0.0),
                action=(; choice=NoValue()),
                observation_distribution=(; reward=:fixed),
                no_observation=EveryOutputGiven(),
                observations_to_condition_on_at_timestep=(; reward=false),
            ),
        )

        #One of two types for a caller whose action can have one of two
        collect_with(cognitive) = collect_values(session_info, cognitive, environment)
        types_of_cognitive = Union{
            typeof(cognitive_with(true)),typeof(cognitive_with(false))
        }
        types = Base.uniontypes(
            only(Base.return_types(collect_with, (types_of_cognitive,)))
        )
        @test length(types) == 2 && all(isconcretetype, types)
    end
end
