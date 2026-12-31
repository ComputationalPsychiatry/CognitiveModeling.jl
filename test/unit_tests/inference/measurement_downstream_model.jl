@testset "MeasurementDownstreamModel" begin
    #The counter has the parameter probability, the state n_timesteps, the observation reward and the action choice. The four
    #sessions of GROUPS_TABLE have six timesteps, with a counted value on every one but the second, and a seen choice on each
    table = merge(
        GROUPS_TABLE,
        (;
            counted=[1.1, missing, 0.9, 2.2, 1.0, 0.8],
            seen_choice=[1.0, 0.0, 1.0, 1.0, 0.0, 1.0],
        ),
    )
    sessions_info = grouped_sessions(table)
    #Pair stands in for a distribution, with first for what was measured and second for its other parameter
    family = DistributionFamily(Pair, (; first=RegressionOutcome(), second=5))
    counted = Measurement(:n_timesteps, family; column=:counted)
    seen_choice = Measurement(:choice, family; column=:seen_choice)

    #The trajectories that a session saved, with the count and the choice of each timestep
    trajectories_of(counts, choices) = SessionTrajectories(
        [(; n_timesteps=count) for count in counts],
        [(;) for _ in counts],
        [(; choice) for choice in choices],
        (;),
        NoEnvironment(),
        NoInitialValue(),
        true,
        length(counts),
        nothing,
    )
    saved = [
        trajectories_of([1.0, 2.0], [true, false]),
        trajectories_of([1.5, 2.5], [true, true]),
        trajectories_of([3.0], [false]),
        trajectories_of([4.0], [true]),
    ]
    output = ParametersModelOutput((; probability=[0.1, 0.2, 0.3, 0.4]))

    @testset "A Measurement keeps what was measured, the family of the measured values and their column" begin
        @test counted.measured === :n_timesteps
        @test counted.family === family
        @test counted.column === :counted

        #The column is needed, and names the measured values alone
        @test_throws ArgumentError(
            "A Measurement needs the column of the table that has the measured values, as in Measurement(:n_timesteps, family; column = :filmed_n_timesteps), but it was given column = nothing.",
        ) Measurement(:n_timesteps, family)
        @test_throws ArgumentError(
            "The measured values of a Measurement are those of its column, counted, but its DistributionFamily has data of its own, the column rating. Give the family without data.",
        ) Measurement(
            :n_timesteps,
            DistributionFamily(Pair, (; first=RegressionOutcome(), second=5); data=:rating);
            column=:counted,
        )

        #A distribution that isn't in a family
        @test_throws ArgumentError(
            "A Measurement takes what was measured, as a Symbol, and the distribution of a measured value, as a DistributionFamily, such as Measurement(:landing, DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))); column = :filmed_landing), but it was given :n_timesteps and a UnionAll.",
        ) Measurement(:n_timesteps, Pair; column=:counted)
    end

    @testset "The model keeps each measurement under the name of its column" begin
        downstream_model = MeasurementDownstreamModel(counted, seen_choice)
        @test downstream_model isa AbstractDownstreamModel
        @test downstream_model isa CognitiveModeling.UnpreparedMeasurementDownstreamModel
        @test keys(downstream_model.measurements) === (:counted, :seen_choice)
        @test downstream_model.measurements.counted === counted
        @test downstream_model.impute_missing_data === nothing
        @test downstream_model.measured_from_sessions === nothing
        @test downstream_model.units === nothing
        @test MeasurementDownstreamModel(counted; impute_missing_data=true).impute_missing_data ===
            true
        @test CognitiveModeling.supports_new_tables(downstream_model)

        @test_throws ArgumentError(
            "A MeasurementDownstreamModel needs a measurement, such as Measurement(:landing, DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))); column = :filmed_landing).",
        ) MeasurementDownstreamModel()
        @test_throws ArgumentError(
            "MeasurementDownstreamModel was given more than one measurement in the column counted. Each column has one measurement.",
        ) MeasurementDownstreamModel(counted, Measurement(:choice, family; column=:counted))
        @test_throws ArgumentError(
            "A MeasurementDownstreamModel takes Measurements, such as Measurement(:landing, DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))); column = :filmed_landing), but it was given a DistributionFamily.",
        ) MeasurementDownstreamModel(counted, family)
    end

    @testset "The sessions save what was measured: a state, an observation or an action" begin
        to_save = CognitiveModeling.trajectories_to_save(
            MeasurementDownstreamModel(
                counted, seen_choice, Measurement(:reward, family; column=:seen_reward)
            ),
            sessions_info,
        )
        @test to_save.save_cognitive_trajectories === SaveTrajectories(;
            states=:n_timesteps,
            inputs=:reward,
            outputs=:choice,
            save_initial_timestep=false,
        )
        @test to_save.save_environment_trajectories === SaveTrajectories()

        #What two measurements measure is saved once
        @test CognitiveModeling.trajectories_to_save(
            MeasurementDownstreamModel(
                counted, Measurement(:n_timesteps, family; column=:counted_again)
            ),
            sessions_info,
        ).save_cognitive_trajectories ===
            SaveTrajectories(; states=:n_timesteps, save_initial_timestep=false)
    end

    @testset "It is prepared with a row for each timestep that has a measured value, whose values its family has as data" begin
        #By default a warning says how many timesteps have no measured value, and with impute_missing_data = false nothing is said
        warning = "MeasurementDownstreamModel has no value of the measurement counted, from the column counted, for 1 of the 6 timesteps, which are left out of the measurement. Set impute_missing_data = false to leave them out without this warning, or true to sample the measurement of each of them."
        prepared = @test_logs (:warn, warning) CognitiveModeling.prepare_downstream_model(
            MeasurementDownstreamModel(counted, seen_choice), sessions_info
        )
        @test_logs CognitiveModeling.prepare_downstream_model(
            MeasurementDownstreamModel(counted; impute_missing_data=false), sessions_info
        )
        @test prepared isa CognitiveModeling.PreparedMeasurementDownstreamModel
        @test keys(prepared.measurements) === (:counted, :seen_choice)

        #The second timestep of the first session has no counted value, so the measurement has the five others, and the seen choice has all six
        @test prepared.units.counted == (;
            session_of_each_unit=[1, 2, 2, 3, 4], timestep_of_each_unit=[1, 1, 2, 1, 1]
        )
        @test prepared.units.seen_choice == (;
            session_of_each_unit=[1, 1, 2, 2, 3, 4],
            timestep_of_each_unit=[1, 2, 1, 2, 1, 1],
        )
        @test prepared.measured_from_sessions.counted ===
            CognitiveModeling.ColumnFromSessions(
            CognitiveModeling.StateKind(), :n_timesteps
        )
        @test prepared.measured_from_sessions.seen_choice ===
            CognitiveModeling.ColumnFromSessions(CognitiveModeling.ActionKind(), :choice)
        prepared_family = prepared.measurements.counted.family
        @test prepared_family.data === :counted
        @test prepared_family.data_values == [1.1, 0.9, 2.2, 1.0, 0.8]
        @test prepared_family.data_values isa Vector{Float64}
        @test prepared.measurements.counted.measured === :n_timesteps
        @test prepared.measurements.counted.column === :counted

        #With impute_missing_data = true every timestep has a row, and the missing value is marked to be sampled
        imputing = @test_logs CognitiveModeling.prepare_downstream_model(
            MeasurementDownstreamModel(counted; impute_missing_data=true), sessions_info
        )
        @test imputing.units.counted == (;
            session_of_each_unit=[1, 1, 2, 2, 3, 4],
            timestep_of_each_unit=[1, 2, 1, 2, 1, 1],
        )
        @test imputing.measurements.counted.family.data_values[2] isa ImputedValue
        @test imputing.measurements.counted.family.sessions_without_data == [2]

        #The family's own values that stand for a missing one are read
        marked = CognitiveModeling.prepare_downstream_model(
            MeasurementDownstreamModel(
                Measurement(
                    :n_timesteps,
                    DistributionFamily(
                        Pair,
                        (; first=RegressionOutcome(), second=5);
                        missing_data_values=(missing, 2.2),
                    );
                    column=:counted,
                );
                impute_missing_data=false,
            ),
            sessions_info,
        )
        @test marked.measurements.counted.family.data_values == [1.1, 0.9, 1.0, 0.8]

        #A prepared model is prepared again from its measurements, as for the sessions of a new table
        again = @test_logs (:warn, warning) CognitiveModeling.prepare_downstream_model(
            prepared, sessions_info
        )
        @test again.units == prepared.units
        @test again.measurements.counted.family.data_values == prepared_family.data_values
        other_table = merge(table, (; counted=[missing, 1.9, 0.9, 2.2, missing, 0.8]))
        for_new_table = CognitiveModeling.prepare_downstream_model_again(
            MeasurementDownstreamModel(counted; impute_missing_data=false),
            prepared,
            grouped_sessions(other_table),
        )
        @test for_new_table.units.counted ==
            (; session_of_each_unit=[1, 2, 2, 4], timestep_of_each_unit=[2, 1, 2, 1])
        @test for_new_table.measurements.counted.family.data_values == [1.9, 0.9, 2.2, 0.8]
    end

    @testset "It reads what was measured on the timestep of each row from what the sessions saved" begin
        prepared = CognitiveModeling.prepare_downstream_model(
            MeasurementDownstreamModel(counted, seen_choice; impute_missing_data=false),
            sessions_info,
        )
        measured = CognitiveModeling.read_measured_values(prepared, output, saved)
        @test keys(measured) === (:counted, :seen_choice)
        @test measured.counted == [1.0, 1.5, 2.5, 3.0, 4.0]
        @test measured.seen_choice == [true, false, true, true, false, true]
        @test (@inferred CognitiveModeling.read_measured_values(prepared, output, saved)) ==
            measured

        #A timestep where the model gave no value has nothing to measure
        @test CognitiveModeling.check_measured_has_values([1.0, 2.0], counted) == [1.0, 2.0]
        @test_throws ArgumentError(
            "MeasurementDownstreamModel measures n_timesteps in the column counted, which has a measured value on 2 timesteps where the model gave no value, NoValue(). The column has a missing value on a timestep without anything to measure.",
        ) CognitiveModeling.check_measured_has_values([1.0, NoValue(), NoValue()], counted)
    end

    @testset "A full model prepares it, and its sessions save what it measures" begin
        prepared = @test_logs (
            :warn, r"^The downstream model, a MeasurementDownstreamModel"
        ) CognitiveModeling.prepare_full_model(
            sessions_info,
            IndependentParameters((; probability=1));
            downstream_model=MeasurementDownstreamModel(counted; impute_missing_data=false),
        )
        @test prepared.downstream_model isa
            CognitiveModeling.PreparedMeasurementDownstreamModel
        @test prepared.unprepared_downstream_model isa
            CognitiveModeling.UnpreparedMeasurementDownstreamModel
        @test all(
            session ->
                session.save_cognitive_trajectories ===
                SaveTrajectories(; states=:n_timesteps, save_initial_timestep=false),
            prepared.sessions_info.sessions,
        )

        #Beside another downstream model in a NamedTuple, each is prepared
        both = @test_logs (:warn, r"^The downstream model, a CompositeDownstreamModel") CognitiveModeling.prepare_full_model(
            sessions_info,
            IndependentParameters((; probability=1));
            downstream_model=(;
                camera=MeasurementDownstreamModel(counted; impute_missing_data=false),
                observer=MeasurementDownstreamModel(seen_choice),
            ),
        )
        @test both.downstream_model.parts.camera isa
            CognitiveModeling.PreparedMeasurementDownstreamModel
        @test both.downstream_model.parts.observer.units.seen_choice.session_of_each_unit ==
            [1, 1, 2, 2, 3, 4]
    end

    @testset "Its errors name it, what it measures and its column" begin
        prepare(measurement; sessions=sessions_info, keywords...) =
            CognitiveModeling.prepare_downstream_model(
                MeasurementDownstreamModel(measurement; keywords...), sessions
            )

        #What is measured is a state, an observation or an action of the cognitive model
        @test_throws ArgumentError(
            "MeasurementDownstreamModel measures landing in the column counted, but the cognitive model has nothing of that name: its states are (:n_timesteps,), its observations (:reward,) and its actions (:choice,).",
        ) prepare(Measurement(:landing, family; column=:counted))
        @test_throws ArgumentError(
            "MeasurementDownstreamModel measures probability in the column counted, which is a parameter of the cognitive model. A Measurement is of a state, an observation or an action, which has a value on every timestep.",
        ) prepare(Measurement(:probability, family; column=:counted))

        #The measured values are in a column of their own, which the table has
        @test_throws ArgumentError(
            "MeasurementDownstreamModel reads the measured values of choice from the column choice, which the sessions read the action choice from. The sessions take the values of that column for what the models received and gave, so the measured values are in a column of their own, and the column of the action choice has a missing value where it isn't known.",
        ) prepare(Measurement(:choice, family; column=:choice))
        @test_throws "MeasurementDownstreamModel reads the measurement filmed from the column filmed, which the table that the sessions were split from doesn't have: its columns are (:id, :diagnosis, :site, :wave, :outcome, :choice, :counted, :seen_choice)." prepare(
            Measurement(:n_timesteps, family; column=:filmed)
        )

        #A column without any measured value
        nothing_measured = grouped_sessions(merge(table, (; counted=fill(missing, 6))))
        @test_throws ArgumentError(
            "MeasurementDownstreamModel reads the measurement counted from the column counted, which has no value for any timestep. With impute_missing_data = true, the model samples the measurement of every timestep without one, as a prediction of it.",
        ) prepare(counted; sessions=nothing_measured)
        @test prepare(counted; sessions=nothing_measured, impute_missing_data=true).units.counted.session_of_each_unit ==
            [1, 1, 2, 2, 3, 4]

        #An action that is missing and isn't imputed can't be measured, on a timestep with a measured value
        missing_choice = merge(
            table, (; choice=[true, missing, true, missing, false, true])
        )
        not_imputed = MultipleSessionsInfo(
            SessionCounter(),
            missing_choice;
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        )
        @test_throws ArgumentError(
            "MeasurementDownstreamModel measures the action choice in the column seen_choice, but it is missing and isn't imputed on 2 of the 6 timesteps that the measurement has a row for, the first of them timestep 2 of the session \"S1\". The sessions sample a missing observation or action unless they are made with impute_missing_observations = false or impute_missing_actions = false, and the measured values then inform what is sampled.",
        ) prepare(seen_choice; sessions=not_imputed)

        #Where the measured value is missing too, the timestep has no row, and nothing is amiss
        without_those = merge(
            missing_choice, (; seen_choice=[1.0, missing, 1.0, missing, 0.0, 1.0])
        )
        not_imputed_or_measured = MultipleSessionsInfo(
            SessionCounter(),
            without_those;
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        )
        @test prepare(
            seen_choice; sessions=not_imputed_or_measured, impute_missing_data=false
        ).units.seen_choice ==
            (; session_of_each_unit=[1, 2, 3, 4], timestep_of_each_unit=[1, 1, 1, 1])
    end
end
