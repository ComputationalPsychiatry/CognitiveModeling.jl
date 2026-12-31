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
    family = DistributionFamily(Pair, (; first=PredictedValue(), second=5))
    counted = MeasurementOf(:n_timesteps, family; column=:counted)
    seen_choice = MeasurementOf(:choice, family; column=:seen_choice)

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

    @testset "A MeasurementOf keeps what was measured, the family of the measured values and their column" begin
        @test counted.measured === :n_timesteps
        @test counted.family === family
        @test counted.column === :counted

        #The column is needed, and names the measured values alone
        @test_throws ArgumentError(
            "A MeasurementOf needs the column of the table that has the measured values, as in MeasurementOf(:n_timesteps, family; column = :filmed_n_timesteps), but it was given column = nothing.",
        ) MeasurementOf(:n_timesteps, family)
        @test_throws ArgumentError(
            "The measured values of a MeasurementOf are those of its column, counted, but its DistributionFamily has data of its own, the column rating. Give the family without data.",
        ) MeasurementOf(
            :n_timesteps,
            DistributionFamily(Pair, (; first=PredictedValue(), second=5); data=:rating);
            column=:counted,
        )

        #A distribution that isn't in a family
        @test_throws ArgumentError(
            "A MeasurementOf takes what was measured, as a Symbol, and the distribution of a measured value, as a DistributionFamily, such as MeasurementOf(:landing, DistributionFamily(Normal, (; mean = PredictedValue(), sd = Exponential(1))); column = :filmed_landing), but it was given :n_timesteps and a UnionAll.",
        ) MeasurementOf(:n_timesteps, Pair; column=:counted)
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
            "A MeasurementDownstreamModel needs a measurement, such as MeasurementOf(:landing, DistributionFamily(Normal, (; mean = PredictedValue(), sd = Exponential(1))); column = :filmed_landing).",
        ) MeasurementDownstreamModel()
        @test_throws ArgumentError(
            "MeasurementDownstreamModel was given more than one measurement in the column counted. Each column has one measurement.",
        ) MeasurementDownstreamModel(
            counted, MeasurementOf(:choice, family; column=:counted)
        )
        @test_throws ArgumentError(
            "A MeasurementDownstreamModel takes a MeasurementOf for each column of measured values, such as MeasurementOf(:landing, DistributionFamily(Normal, (; mean = PredictedValue(), sd = Exponential(1))); column = :filmed_landing), but it was given a DistributionFamily.",
        ) MeasurementDownstreamModel(counted, family)
    end

    @testset "The sessions save what was measured: a state, an observation or an action" begin
        to_save = CognitiveModeling.trajectories_to_save(
            MeasurementDownstreamModel(
                counted, seen_choice, MeasurementOf(:reward, family; column=:seen_reward)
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
                counted, MeasurementOf(:n_timesteps, family; column=:counted_again)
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
                MeasurementOf(
                    :n_timesteps,
                    DistributionFamily(
                        Pair,
                        (; first=PredictedValue(), second=5);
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
        ) prepare(MeasurementOf(:landing, family; column=:counted))
        @test_throws ArgumentError(
            "MeasurementDownstreamModel measures probability in the column counted, which is a parameter of the cognitive model. A MeasurementOf is of a state, an observation or an action, which has a value on every timestep.",
        ) prepare(MeasurementOf(:probability, family; column=:counted))

        #The measured values are in a column of their own, which the table has
        @test_throws ArgumentError(
            "MeasurementDownstreamModel reads the measured values of choice from the column choice, which the sessions read the action choice from. The sessions take the values of that column for what the models received and gave, so the measured values are in a column of their own, and the column of the action choice has a missing value where it isn't known.",
        ) prepare(MeasurementOf(:choice, family; column=:choice))
        @test_throws "MeasurementDownstreamModel reads the measurement filmed from the column filmed, which the table that the sessions were split from doesn't have: its columns are (:id, :diagnosis, :site, :wave, :outcome, :choice, :counted, :seen_choice)." prepare(
            MeasurementOf(:n_timesteps, family; column=:filmed)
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
    @testset "A state of the environment model is measured under its name with the prefix environment__, and the sessions then run their environment" begin
        #The environment counts the rewards that it gave, n_given, has a weather, and has the parameter scale
        sessions_with_environment(given_table=table; keywords...) = MultipleSessionsInfo(
            SessionCounter(),
            given_table;
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            environment=CountsGivenRewards(),
            keywords...,
        )
        with_environment = sessions_with_environment()
        downstream_model = MeasurementDownstreamModel(
            MeasurementOf(:environment__n_given, family; column=:counted);
            impute_missing_data=false,
        )
        environment_state = CognitiveModeling.OfEnvironment(CognitiveModeling.StateKind())
        saves_n_given = SaveTrajectories(; states=:n_given, save_initial_timestep=false)

        #The sessions save the state of the environment model, under its name there, and nothing of the cognitive model
        to_save = CognitiveModeling.trajectories_to_save(downstream_model, with_environment)
        @test to_save.save_cognitive_trajectories ===
            SaveTrajectories(; save_initial_timestep=false)
        @test to_save.save_environment_trajectories === saves_n_given

        #It is read from the trajectories of the environment model, on the timestep of each row
        prepared = CognitiveModeling.prepare_downstream_model(
            downstream_model, with_environment
        )
        @test prepared.measured_from_sessions.counted ===
            CognitiveModeling.ColumnFromSessions(environment_state, :n_given)
        trajectories_with_environment(numbers_given) = SessionTrajectories(
            [(;) for _ in numbers_given],
            [(;) for _ in numbers_given],
            [(;) for _ in numbers_given],
            (;),
            (;
                states=[(; n_given) for n_given in numbers_given],
                observations=[(;) for _ in numbers_given],
                actions=[(;) for _ in numbers_given],
                observation_distributions=[(;) for _ in numbers_given],
            ),
            NoInitialValue(),
            true,
            length(numbers_given),
            nothing,
        )
        saved_with_environment = [
            trajectories_with_environment([1.0, 1.0]),
            trajectories_with_environment([1.0, 2.0]),
            trajectories_with_environment([0.0]),
            trajectories_with_environment([1.0]),
        ]
        measured = CognitiveModeling.read_measured_values(
            prepared, output, saved_with_environment
        )
        @test measured.counted == [1.0, 1.0, 2.0, 0.0, 1.0]
        @test (@inferred CognitiveModeling.read_measured_values(
            prepared, output, saved_with_environment
        )) == measured

        #No value of the data is missing, so the sessions alone leave their environment out, and those of a full model with the measurement include it, which its parameters are then needed for
        @test !any(session -> session.includes_environment, with_environment.sessions)
        parameters_model = IndependentParameters((; probability=1, environment__scale=2))
        prepared_model = @test_logs (
            :warn,
            "The downstream model, a MeasurementDownstreamModel, reads trajectories that the sessions weren't made to save, so the sessions of the full model save them too: of the environment model, the states n_given. Saving adds a cost to each gradient. Sessions that are made to save them, with save_cognitive_trajectories and save_environment_trajectories, give no warning.",
        ) CognitiveModeling.prepare_full_model(
            with_environment, parameters_model; downstream_model
        )
        runs_environment_and_saves(session) =
            session.includes_environment &&
            session.save_environment_trajectories === saves_n_given
        @test all(runs_environment_and_saves, prepared_model.sessions_info.sessions)
        @test_logs (:warn, r"^The downstream model, a MeasurementDownstreamModel") @test_throws ArgumentError(
            "The parameter model, a IndependentParameters, doesn't give the parameters (:environment__scale,) of an environment model of type CountsGivenRewards, which have no default values.",
        ) CognitiveModeling.prepare_full_model(
            with_environment, IndependentParameters((; probability=1)); downstream_model
        )

        #The sessions of a new table include their environment too
        other_table = merge(table, (; counted=[missing, 1.9, 0.9, 2.2, missing, 0.8]))
        for_new_table = @test_logs (
            :warn, r"^The downstream model, a MeasurementDownstreamModel"
        ) CognitiveModeling.prepare_full_model_again(
            prepared_model, sessions_with_environment(other_table)
        )
        @test all(runs_environment_and_saves, for_new_table.sessions_info.sessions)
        @test for_new_table.downstream_model.units.counted ==
            (; session_of_each_unit=[1, 2, 2, 4], timestep_of_each_unit=[2, 1, 2, 1])

        #Sessions that are made to leave their environment out can't save its state, here with its parameter fixed, since estimating it needs the environment too
        @test_logs (:warn, r"^The downstream model, a MeasurementDownstreamModel") @test_throws ArgumentError(
            "include_environment = false leaves the environment out of the session, but save_environment_trajectories saves its trajectories.",
        ) CognitiveModeling.prepare_full_model(
            sessions_with_environment(; include_environment=false),
            IndependentParameters((; probability=1));
            downstream_model,
            fixed_parameters=(; environment__scale=2),
        )

        #The errors about a name of the environment model say what is amiss with it
        prepare(measured; sessions=with_environment) =
            CognitiveModeling.prepare_downstream_model(
                MeasurementDownstreamModel(
                    MeasurementOf(measured, family; column=:counted)
                ),
                sessions,
            )
        @test_throws ArgumentError(
            "MeasurementDownstreamModel measures environment__n_given in the column counted, which starts with environment__, the prefix of a state or a parameter of the environment model, but the sessions have no environment model.",
        ) prepare(:environment__n_given; sessions=sessions_info)
        @test_throws ArgumentError(
            "MeasurementDownstreamModel measures environment__choice in the column counted, which starts with environment__, the prefix of a state or a parameter of the environment model, but the environment model has neither under the name choice: its states are (:n_given, :weather) and its parameters (:scale,). What the environment model receives and gives are the actions and the observations of the sessions, which are named as the cognitive model names them, without the prefix.",
        ) prepare(:environment__choice)
        @test_throws ArgumentError(
            "MeasurementDownstreamModel measures n_given in the column counted, which is a state of the environment model, and is read from it with the prefix environment__, as environment__n_given.",
        ) prepare(:n_given)
        @test_throws ArgumentError(
            "MeasurementDownstreamModel measures environment__scale in the column counted, which is a parameter of the environment model. A MeasurementOf is of a state, an observation or an action, which has a value on every timestep.",
        ) prepare(:environment__scale)

        #The state of one model of a selection of environment models whose selected model a fit sums out isn't a state of the session
        selection_of_environments = sessions_with_environment(;
            environment=ModelSelection((;
                generous=CountsGivenRewards(), stingy=CountsGivenRewards()
            )),
        )
        @test_throws "MeasurementDownstreamModel measures environment__generous, the state of one of the models of a ModelSelection whose selected model the fit sums out, with MarginalizedFitting()." prepare(
            :environment__generous; sessions=selection_of_environments
        )
        @test_throws "MeasurementDownstreamModel measures environment__selected_model, the selected model of a ModelSelection, but the fit sums the selected model out, with MarginalizedFitting(), so the sessions have none. The state environment__log_model_selection_posterior has the posterior probability of each model, and with SampledFitting() the fit samples the selected model." prepare(
            :environment__selected_model; sessions=selection_of_environments
        )
    end
end
