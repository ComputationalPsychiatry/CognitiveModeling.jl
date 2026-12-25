#A downstream model of its own, which regresses a measurement of each session on its last expected reward and on its age: it says that it reads the expected rewards, so that the sessions save them, and reads the ages from the table when it is prepared, as a model of another type
struct RegressesOnStateAndAge{T} <: AbstractDownstreamModel
    measurements::T
end
struct PreparedRegressionOnStateAndAge{T} <: AbstractDownstreamModel
    measurements::T
    ages::Vector{Float64}
end
function CognitiveModeling.trajectories_to_save(
    ::RegressesOnStateAndAge, sessions_info::MultipleSessionsInfo
)
    return (;
        save_cognitive_trajectories=SaveTrajectories(;
            states=:expected_reward, save_initial_timestep=false
        ),
        save_environment_trajectories=SaveTrajectories(),
    )
end
function CognitiveModeling.prepare_downstream_model(
    downstream_model::RegressesOnStateAndAge, sessions_info::MultipleSessionsInfo
)
    ages = map(
        ages_of_session -> Float64(first(ages_of_session)),
        CognitiveModeling.session_column_values(sessions_info, :age),
    )
    return PreparedRegressionOnStateAndAge(downstream_model.measurements, ages)
end
Turing.@model function CognitiveModeling.turing_downstream_model(
    downstream_model::PreparedRegressionOnStateAndAge,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    slope ~ Normal(0, 1)
    age_slope ~ Normal(0, 1)
    last_expected_rewards = [
        saved.states[end].expected_reward for saved in saved_trajectories
    ]
    predictions =
        slope .* last_expected_rewards .+ age_slope .* downstream_model.ages ./ 100
    downstream_model.measurements ~ MvNormal(predictions, 1.0)
    return slope
end

@testset "condition_sessions on a Turing.jl model" begin
    #The deconditioned full model of sessions of one, two and five timesteps, and a sample from its prior, whose choices
    #are simulated with the sample's parameters
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()), DIFFERENT_LENGTHS_TABLE
    )
    imputing = full_model(
        TuringBackend(), sessions_info, IndependentParameters(FULL_PRIORS)
    )
    deconditioned = decondition_sessions(imputing)
    one_sample = @test_logs match_mode = :any rand(Xoshiro(1), deconditioned)
    simulated_choices = Turing.DynamicPPL.subset(one_sample, [@varname(simulated_sessions)])
    parameter_names = [
        @varname(parameters_model.learning_rate.sessions),
        @varname(parameters_model.inverse_temperature.sessions),
    ]
    #Two sets of parameters to evaluate the models at
    some_parameters = Dict(
        @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4],
        @varname(parameters_model.inverse_temperature.sessions) => [1.0, 2.0, 3.0],
    )
    other_parameters = Dict(
        @varname(parameters_model.learning_rate.sessions) => [0.9, 0.5, 0.1],
        @varname(parameters_model.inverse_temperature.sessions) => [4.0, 0.5, 1.5],
    )

    @testset "The simulated choices are the data of the copy, which has only the parameters as variables" begin
        conditioned = condition_sessions(deconditioned, simulated_choices)
        @test conditioned.f === deconditioned.f
        for (i, n_timesteps) in enumerate((1, 2, 5))
            @test conditioned.args.prepared_full_model.sessions_info.sessions[i].actions.choice ==
                [
                one_sample[@varname(simulated_sessions[i].timesteps[t].choice.simulated)]
                for t in 1:n_timesteps
            ]
        end
        samples = @test_logs match_mode = :any sample(
            Xoshiro(2), conditioned, Prior(), 3; progress=false
        )
        @test issetequal(Turing.FlexiChains.parameters(samples), parameter_names)
        #Their data isn't simulated any more, so the sessions are named as those of a fit again
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        @test extension.name_of_session(
            conditioned.args.prepared_full_model.sessions_info, 2
        ) == @varname(sessions[2])
    end

    @testset "It gives the same log joint as Turing.jl's condition on the same variables" begin
        conditioned = condition_sessions(deconditioned, simulated_choices)
        turing_conditioned = condition(deconditioned, simulated_choices)
        for parameters in (some_parameters, other_parameters)
            @test logjoint(conditioned, parameters) ≈
                logjoint(turing_conditioned, parameters)
        end
    end

    @testset "A value that has no place in the data is an error, which names it" begin
        #The sample's parameters aren't data
        @test_throws "the sessions have none for parameters_model.inverse_temperature.sessions, parameters_model.learning_rate.sessions. Such variables are named as in simulated_sessions[1].timesteps[1].choice.simulated" condition_sessions(
            deconditioned, one_sample
        )
        #Nor is a choice at a timestep that the session doesn't have, or one that is data already
        @test_throws "none for simulated_sessions[1].timesteps[2].choice.simulated" condition_sessions(
            deconditioned,
            Dict(@varname(simulated_sessions[1].timesteps[2].choice.simulated) => true),
        )
        #Nor is a choice under the name of the fit's sessions
        @test_throws "none for sessions[1].timesteps[1].choice.simulated" condition_sessions(
            deconditioned, Dict(@varname(sessions[1].timesteps[1].choice.simulated) => true)
        )
        @test_throws "none for sessions[2].timesteps[1].choice.imputed" condition_sessions(
            imputing, Dict(@varname(sessions[2].timesteps[1].choice.imputed) => true)
        )
        #Only the first five are named
        @test_throws "and 2 more" condition_sessions(
            deconditioned,
            Dict(
                @varname(simulated_sessions[1].timesteps[t].choice.simulated) => true for
                t in 2:8
            ),
        )
    end

    @testset "Choices without a value stay simulated, and the sessions keep one type" begin
        values_of_second_session = Dict(
            @varname(simulated_sessions[2].timesteps[t].choice.simulated) =>
                one_sample[@varname(simulated_sessions[2].timesteps[t].choice.simulated)]
            for t in 1:2
        )
        conditioned = condition_sessions(deconditioned, values_of_second_session)
        sessions = conditioned.args.prepared_full_model.sessions_info.sessions
        @test all(==(SimulatedMissingValue()), sessions[1].actions.choice)
        @test all(==(SimulatedMissingValue()), sessions[3].actions.choice)
        @test sessions[2].actions.choice == [
            one_sample[@varname(simulated_sessions[2].timesteps[t].choice.simulated)] for
            t in 1:2
        ]
        @test all(
            session -> eltype(session.actions.choice) == Union{SimulatedMissingValue,Bool},
            sessions,
        )
        samples = @test_logs match_mode = :any sample(
            Xoshiro(3), conditioned, Prior(), 3; progress=false
        )
        #Their data is still simulated, so the sessions keep their names
        @test issetequal(
            Turing.FlexiChains.parameters(samples),
            [
                parameter_names
                @varname(simulated_sessions[1].timesteps[1].choice.simulated)
                [
                    @varname(simulated_sessions[3].timesteps[t].choice.simulated) for
                    t in 1:5
                ]
            ],
        )
    end

    @testset "A choice that a fit imputes takes a value too, which makes it data" begin
        #S2's choice at timestep 2 and S3's at timestep 5 are imputed in the fit
        conditioned = condition_sessions(
            imputing, Dict(@varname(sessions[3].timesteps[5].choice.imputed) => true)
        )
        sessions = conditioned.args.prepared_full_model.sessions_info.sessions
        @test sessions[3].actions.choice[5] === true
        @test sessions[2].actions.choice[2] === ImputedMissingValue()
    end

    @testset "With an environment, the simulated observations are data too, and the scores of the environment are what differs from Turing.jl's condition" begin
        deconditioned_with_environment = decondition_sessions(
            some_sessions_running_environment()
        )
        sample_with_environment = @test_logs match_mode = :any rand(
            Xoshiro(4), deconditioned_with_environment
        )
        simulated_data = Turing.DynamicPPL.subset(
            sample_with_environment, [@varname(simulated_sessions)]
        )
        conditioned = condition_sessions(deconditioned_with_environment, simulated_data)
        sessions = conditioned.args.prepared_full_model.sessions_info.sessions
        @test sessions[3].observations.reward == [
            sample_with_environment[@varname(
                simulated_sessions[3].timesteps[t].environment.reward.simulated
            )] for t in 1:4
        ]
        #Nothing within the sessions is left to sample, so they leave out their environment, whose mean is fixed, and
        #the log joint differs from that of Turing.jl's condition by the scores of the rewards, which are the same for
        #every value of the parameters
        @test !any(session -> session.includes_environment, sessions)
        turing_conditioned = condition(deconditioned_with_environment, simulated_data)
        differences = [
            logjoint(conditioned, parameters) - logjoint(turing_conditioned, parameters) for
            parameters in (some_parameters, other_parameters)
        ]
        @test !(differences[1] ≈ 0) && differences[1] ≈ differences[2]
    end

    @testset "Each session ends after its last timestep with data, as a simulation that a model stopped" begin
        deconditioned_with_environment = decondition_sessions(
            some_sessions_running_environment()
        )
        sample_with_environment = @test_logs match_mode = :any rand(
            Xoshiro(4), deconditioned_with_environment
        )
        #The values of a sample in which S3 stopped after two of its four timesteps
        simulated_data = Turing.DynamicPPL.subset(
            sample_with_environment, [@varname(simulated_sessions)]
        )
        stopped_early = Dict(
            name => simulated_data[name] for name in keys(simulated_data) if
            !any(t -> startswith(string(name), "simulated_sessions[3].timesteps[$t]."), 3:4)
        )
        conditioned = condition_sessions(deconditioned_with_environment, stopped_early)
        cut_sessions = conditioned.args.prepared_full_model.sessions_info
        #S3 has the two timesteps with values, and the others every timestep
        @test map(session -> session.n_timesteps, cut_sessions.sessions) == [3, 2, 2]
        @test cut_sessions.sessions[3].actions.choice == [
            sample_with_environment[@varname(
                simulated_sessions[3].timesteps[t].choice.simulated
            )] for t in 1:2
        ]
        @test cut_sessions.sessions[3].observations.reward == [
            sample_with_environment[@varname(
                simulated_sessions[3].timesteps[t].environment.reward.simulated
            )] for t in 1:2
        ]
        #The sessions of a full model come without their table, so they have no rows in it
        @test cut_sessions.table === CognitiveModeling.LeftOutTable()
        @test cut_sessions.session_rows === nothing
        #A model of several sessions keeps the table of the sessions it was given, and the rows of a session in it are
        #those of the timesteps it has left: the same sessions with given parameters, where S3 stopped after two timesteps
        sessions_with_environment = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            TWO_MISSING_REWARDS_TABLE;
            environment=RewardsAroundMean(),
            impute_missing_actions=false,
        )
        several = decondition_sessions(
            multiple_sessions_model(
                TuringBackend(),
                sessions_with_environment,
                (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0]),
                (; mean_reward=fill(0.6, 3)),
            ),
        )
        sample_of_several = @test_logs match_mode = :any rand(Xoshiro(4), several)
        several_stopped_early = Dict(
            name => sample_of_several[name] for name in keys(sample_of_several) if
            !any(t -> startswith(string(name), "simulated_sessions[3].timesteps[$t]."), 3:4)
        )
        cut_several = condition_sessions(several, several_stopped_early).args.sessions_info
        rows_before = several.args.sessions_info.session_rows
        @test cut_several.table === TWO_MISSING_REWARDS_TABLE
        @test map(session -> session.n_timesteps, cut_several.sessions) == [3, 2, 2]
        @test cut_several.session_rows ==
            [rows_before[1], rows_before[2], rows_before[3][1:2]]
        #So nothing within the sessions is left to sample, and their data continues to their last timestep
        @test issetequal(keys(rand(Xoshiro(5), conditioned)), parameter_names)
        @test cut_sessions.sessions[3].n_timesteps == 2 &&
            cut_sessions.sessions[3].last_timestep_with_action == 2
        #A value on a later timestep keeps the timesteps before it, whose other values stay simulated
        only_a_late_choice = Dict(
            @varname(simulated_sessions[3].timesteps[3].choice.simulated) =>
                sample_with_environment[@varname(
                    simulated_sessions[3].timesteps[3].choice.simulated
                )],
        )
        with_late_choice = condition_sessions(
            deconditioned_with_environment, only_a_late_choice
        ).args.prepared_full_model.sessions_info.sessions[3]
        @test with_late_choice.n_timesteps == 3
        @test with_late_choice.actions.choice[1:2] == fill(SimulatedMissingValue(), 2)
        #The sizes of the timesteps are cut with the data
        session_info = SessionInfo(
            WithDefaultParameters(DistributionsJl()),
            (; reward=[1.0, 0.0, 1.0]),
            (; choice=[true, false, true]);
            who_starts=EnvironmentStarts(),
            environment=RewardsAroundMean(),
            timestep_sizes=[0.5, 1.0, 2.0],
        )
        deconditioned_session = decondition_sessions(
            session_model(
                TuringBackend(),
                session_info,
                (; learning_rate=0.3, inverse_temperature=2.0),
                (; mean_reward=0.6),
            ),
        )
        first_timestep = Dict(
            @varname(simulated_session.timesteps[1].choice.simulated) => true,
            @varname(simulated_session.timesteps[1].environment.reward.simulated) => 0.4,
        )
        cut_session =
            condition_sessions(deconditioned_session, first_timestep).args.session_info
        @test cut_session.n_timesteps == 1 && cut_session.timestep_sizes == [0.5]
        @test cut_session.actions.choice == [true] &&
            cut_session.observations.reward == [0.4]
    end

    @testset "An output of the environment that the map doesn't pass on has no place in the data" begin
        session_info = SessionInfo(
            WithDefaultParameters(DistributionsJl()),
            (; reward=[1.0, 0.0]),
            (; choice=[true, false]);
            who_starts=EnvironmentStarts(),
            environment=NoisyPayoffsAndCues(),
            observation_map=NameMap(:payoff => :reward),
            action_map=NameMap(:choice => :pull),
        )
        deconditioned_session = decondition_sessions(
            session_model(
                TuringBackend(),
                session_info,
                (; learning_rate=0.3, inverse_temperature=2.0),
            ),
        )
        session_sample = @test_logs match_mode = :any rand(
            Xoshiro(5), deconditioned_session
        )
        @test_throws "none for simulated_session.timesteps[1].environment.cue.simulated, simulated_session.timesteps[2].environment.cue.simulated. Such variables are named as in simulated_session.timesteps[1].choice.simulated" condition_sessions(
            deconditioned_session, session_sample
        )
        #Without the cues, the payoffs are the rewards in the data, and the session then leaves out its environment
        without_cues = Dict(
            name => session_sample[name] for
            name in keys(session_sample) if !occursin("cue", string(name))
        )
        conditioned = condition_sessions(deconditioned_session, without_cues)
        @test conditioned.args.session_info.observations.reward == [
            session_sample[@varname(
                simulated_session.timesteps[t].environment.payoff.simulated
            )] for t in 1:2
        ]
        @test !conditioned.args.session_info.includes_environment
    end

    @testset "A single session takes the values of its variables, which are under simulated_session" begin
        single = decondition_sessions(
            session_model(
                TuringBackend(),
                sessions_info.sessions[3],
                (; learning_rate=0.3, inverse_temperature=2.0),
            ),
        )
        single_sample = @test_logs match_mode = :any rand(Xoshiro(6), single)
        conditioned_single = condition_sessions(single, single_sample)
        @test conditioned_single.args.session_info.actions.choice == [
            single_sample[@varname(simulated_session.timesteps[t].choice.simulated)] for
            t in 1:5
        ]
        @test isempty(keys(rand(Xoshiro(7), conditioned_single)))
        #It keeps the prefix that decondition_sessions gave it
        partly = condition_sessions(
            single,
            Dict(
                @varname(simulated_session.timesteps[1].choice.simulated) =>
                    single_sample[@varname(
                        simulated_session.timesteps[1].choice.simulated
                    )],
            ),
        )
        @test issetequal(
            keys(rand(Xoshiro(8), partly)),
            [@varname(simulated_session.timesteps[t].choice.simulated) for t in 2:5],
        )
    end

    @testset "The values can be given as pairs, a table of several sessions, or the data of a single session" begin
        #Pairs, as Turing.jl's condition takes them, give the same as a Dict
        first_choice = @varname(simulated_sessions[1].timesteps[1].choice.simulated)
        third_choice = @varname(simulated_sessions[3].timesteps[2].choice.simulated)
        from_pairs = condition_sessions(
            deconditioned, first_choice => true, third_choice => false
        )
        from_dict = condition_sessions(
            deconditioned, Dict(first_choice => true, third_choice => false)
        )
        @test from_pairs.args.prepared_full_model.sessions_info.sessions[1].actions.choice ==
            [true]
        @test isequal(
            map(
                session -> session.actions,
                from_pairs.args.prepared_full_model.sessions_info.sessions,
            ),
            map(
                session -> session.actions,
                from_dict.args.prepared_full_model.sessions_info.sessions,
            ),
        )
        #A table with the simulated choices, read as the sessions were read, gives the same log joint as the values
        simulated_table = (;
            DIFFERENT_LENGTHS_TABLE...,
            choice=[
                one_sample[@varname(simulated_sessions[i].timesteps[t].choice.simulated)]
                for (i, n_timesteps) in enumerate((1, 2, 5)) for t in 1:n_timesteps
            ],
        )
        from_table = condition_sessions(deconditioned, simulated_table)
        for parameters in (some_parameters, other_parameters)
            @test logjoint(from_table, parameters) ≈
                logjoint(condition_sessions(deconditioned, simulated_choices), parameters)
        end
        #A table with a session that the model doesn't have gives it a number above those of the model's sessions, and says so
        with_new_session = @test_logs (
            :info, r"The table has 1 session that the model doesn't have: \"S9\"\."
        ) match_mode = :any condition_sessions(
            deconditioned, (; id=["S9"], reward=[1.0], choice=[true])
        )
        @test with_new_session.args.prepared_full_model.sessions_info.session_numbers.numbers ==
            [4]
        #A table for a single session is an error
        single = session_model(
            TuringBackend(),
            sessions_info.sessions[3],
            (; learning_rate=0.3, inverse_temperature=2.0),
        )
        @test_throws "gives several sessions the data in a table, but the model has a single session" condition_sessions(
            single, simulated_table
        )
        #A single session takes its observations and actions, also with other timesteps
        conditioned_single = condition_sessions(
            decondition_sessions(single), (; reward=[1.0, 0.0]), (; choice=[true, false])
        )
        @test conditioned_single.args.session_info.actions.choice == [true, false]
        @test conditioned_single.args.session_info.n_timesteps == 2
        @test_throws "gives a single session its data, but the model has several sessions" condition_sessions(
            deconditioned, (; reward=[1.0]), (; choice=[true])
        )
    end

    @testset "A table with other predictors or groups gives the parameter model of a full model those of the table" begin
        #The learning rate of each session by a regression on its age, and the inverse temperature with a mean for each group
        parameters_model = (
            HierarchicalRegressionParameters((;
                learning_rate=Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:age, Normal(0, 0.5));
                    transformation=to_unit_interval,
                ),
            )),
            HierarchicalGroupedParameters((;
                inverse_temperature=HierarchicalParameter(
                    GROUP_PRIORS; transformation=exp, group_by=:group
                ),
            )),
        )
        function made_with(table)
            return full_model(
                TuringBackend(),
                sessions_for_test(WithDefaultParameters(DistributionsJl()), table),
                parameters_model,
            )
        end
        regression_of(model) = model.args.prepared_full_model.parameters_model.parts[1]
        groups_of(model) = model.args.prepared_full_model.parameters_model.parts[2].groups
        model = made_with(REGRESSION_FULL_TABLE)

        #A new table of the same sessions, with other ages, with S3 in the other group, and with other choices
        other_table = merge(
            REGRESSION_FULL_TABLE,
            (;
                age=[25, 25, 25, 50, 50, 35, 35, 35, 35],
                group=["a", "a", "a", "b", "b", "b", "b", "b", "b"],
                choice=[false, false, true, true, true, false, true, missing, true],
            ),
        )
        conditioned = condition_sessions(model, other_table)
        from_other_table = made_with(other_table)

        #The copy has the predictors and the groups of the new table, and is the model that the new table gives
        @test regression_of(conditioned).designs.learning_rate.design_columns.age ==
            [25.0, 50.0, 35.0]
        @test groups_of(conditioned).inverse_temperature.group_of_each_session == [1, 2, 2]
        one_sample = rand(Xoshiro(1), from_other_table)
        @test logjoint(conditioned, one_sample) ≈ logjoint(from_other_table, one_sample)
        #The new table was read when the two models were prepared again, and isn't kept with the sessions either
        @test conditioned.args.prepared_full_model.sessions_info.table ===
            CognitiveModeling.LeftOutTable()

        #The model keeps those it was made with
        @test regression_of(model).designs.learning_rate.design_columns.age ==
            [20.0, 30.0, 40.0]
        @test groups_of(model).inverse_temperature.group_of_each_session == [1, 2, 1]

        #The copy keeps the parameter model as it was before it was prepared, so it takes the first table again
        @test conditioned.args.prepared_full_model.unprepared_parameters_model ===
            model.args.prepared_full_model.unprepared_parameters_model
        back_again = condition_sessions(conditioned, REGRESSION_FULL_TABLE)
        own_sample = rand(Xoshiro(2), model)
        @test logjoint(back_again, own_sample) ≈ logjoint(model, own_sample)

        #A table whose groups come in another order keeps the groups of the model, so that every session has the group whose variables were estimated for it
        swapped_groups = merge(
            REGRESSION_FULL_TABLE, (; group=["b", "b", "b", "a", "a", "b", "b", "b", "b"])
        )
        with_swapped_groups = condition_sessions(model, swapped_groups)
        @test groups_of(with_swapped_groups).inverse_temperature.group_symbol_names ==
            [:a, :b]
        @test groups_of(with_swapped_groups).inverse_temperature.group_of_each_session ==
            [2, 1, 2]
        #With the values of the two groups exchanged, the copy has the log density of the model, since every session has changed group and the groups have the same priors
        exchanged = Dict{Turing.VarName,Any}(
            name => own_sample[name] for name in keys(own_sample)
        )
        for parameter in (
            @varname(parameters_model.inverse_temperature.mean.group),
            @varname(parameters_model.inverse_temperature.sd.group),
        )
            (; a, b) = own_sample[parameter]
            exchanged[parameter] = (; a=b, b=a)
        end
        @test logjoint(with_swapped_groups, exchanged) ≈ logjoint(model, own_sample)
        @test !(logjoint(with_swapped_groups, own_sample) ≈ logjoint(model, own_sample))
        #A group that the model doesn't have is an error
        other_group = merge(
            REGRESSION_FULL_TABLE, (; group=["a", "a", "a", "c", "c", "a", "a", "a", "a"])
        )
        @test_throws "The table has the value \"c\" in the column group, which isn't among the groups of inverse_temperature in the model: a, b, those of the table that the model was made with." condition_sessions(
            model, other_group
        )
        #A table must have every column that the parameter model reads
        @test_throws "The table that the sessions were split from has no column age." condition_sessions(
            model, GROUPED_FULL_TABLE
        )
    end

    @testset "A table with the levels of a regression in another order, or with one of them only, gives every session what was estimated for its levels" begin
        #The learning rate of each session by its group, with a deviation for its participant: S1 and S3 are of P1, in group a, and S2 is of P2, in group b
        parameters_model = HierarchicalRegressionParameters((;
            learning_rate=Regression(
                Intercept(Normal(0, 1)),
                CategoricalPredictor(:group, Normal(0, 1)),
                VaryingEffects(:participant, Intercept(Exponential(1)));
                transformation=to_unit_interval,
            ),
            inverse_temperature=Regression(Intercept(Normal(0, 0.5)); transformation=exp),
        ))
        model = full_model(
            TuringBackend(),
            sessions_for_test(
                WithDefaultParameters(DistributionsJl()),
                REGRESSION_FULL_TABLE;
                impute_missing_actions=false,
            ),
            parameters_model,
        )
        chain = sample(Xoshiro(4), model, Prior(), 4; progress=false)

        #The learning rate of a session by hand, from the group and the participant it has
        coefficients = vec(chain[@varname(parameters_model.learning_rate.coef)])
        standard_deviations = vec(
            chain[@varname(parameters_model.learning_rate.participant.intercept.sd)]
        )
        standard_normals = vec(
            chain[@varname(
                parameters_model.learning_rate.participant.intercept.deviation_z
            )],
        )
        function learning_rates_by_hand(in_group_b, participant)
            return map(
                coefficients, standard_deviations, standard_normals
            ) do coefficient, sd, z
                return to_unit_interval(
                    coefficient.intercept +
                    coefficient.group_b * in_group_b +
                    sd * z[participant],
                )
            end
        end
        #The model itself: S2 alone is in group b, and of the second participant
        own = sampled_session_parameters(model, chain)
        @test vec(own[@varname(S1.learning_rate)]) ≈ learning_rates_by_hand(0, 1)
        @test vec(own[@varname(S2.learning_rate)]) ≈ learning_rates_by_hand(1, 2)

        #A table where the first session is in group b, of the second participant, which would make them the first level if they were found again
        other_order = merge(
            REGRESSION_FULL_TABLE,
            (;
                group=["b", "b", "b", "a", "a", "b", "b", "b", "b"],
                participant=["P2", "P2", "P2", "P1", "P1", "P2", "P2", "P2", "P2"],
            ),
        )
        reordered = sampled_session_parameters(
            condition_sessions(model, other_order), chain
        )
        @test vec(reordered[@varname(S1.learning_rate)]) ≈ learning_rates_by_hand(1, 2)
        @test vec(reordered[@varname(S2.learning_rate)]) ≈ learning_rates_by_hand(0, 1)
        @test vec(reordered[@varname(S3.learning_rate)]) ≈ learning_rates_by_hand(1, 2)

        #A table where every session is in group b, which nothing warns about, since the coefficient of the group was estimated already
        all_in_b = merge(REGRESSION_FULL_TABLE, (; group=fill("b", 9)))
        with_one_level = @test_logs condition_sessions(model, all_in_b)
        in_b = sampled_session_parameters(with_one_level, chain)
        @test vec(in_b[@varname(S1.learning_rate)]) ≈ learning_rates_by_hand(1, 1)
        @test vec(in_b[@varname(S3.learning_rate)]) ≈ learning_rates_by_hand(1, 1)

        #A level of a categorical predictor that the model doesn't have is an error
        @test_throws "The table has the value \"c\" in the column group, which isn't a level of the categorical predictor group of learning_rate in the model. Its levels are [\"a\", \"b\"]" condition_sessions(
            model, merge(REGRESSION_FULL_TABLE, (; group=fill("c", 9)))
        )
    end

    @testset "A level of varying effects that the model doesn't have has deviations of its own, which are sampled with the standard deviations of each sample" begin
        sessions_info = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            REGRESSION_FULL_TABLE;
            impute_missing_actions=false,
        )
        #The second session as a session of a participant that the model doesn't have, P9, in group b as the session is: S1 and S3 stay of P1, in group a
        with_new_participant = merge(
            REGRESSION_FULL_TABLE,
            (; participant=["P1", "P1", "P1", "P9", "P9", "P1", "P1", "P1", "P1"]),
        )
        #The Turing.jl model of a parameter model which was prepared for the sessions of the model, and again for those of a new table
        function model_for_other_table(parameters_model, table=with_new_participant)
            sessions_of_table = sessions_for_test(
                WithDefaultParameters(DistributionsJl()),
                table;
                impute_missing_actions=false,
            )
            prepared_again = Base.CoreLogging.with_logger(Base.CoreLogging.NullLogger()) do
                CognitiveModeling.prepare_parameters_model_again(
                    parameters_model,
                    CognitiveModeling.prepare_parameters_model(
                        parameters_model, sessions_info
                    ),
                    sessions_of_table,
                )
            end
            return CognitiveModeling.turing_parameters_model(
                prepared_again, sessions_of_table
            )
        end
        learning_rate_with(varying_effects) = HierarchicalRegressionParameters((;
            learning_rate=Regression(Intercept(Normal(0, 1)), varying_effects)
        ))

        @testset "Independent deviations, as standard normal values and centered" begin
            #The standard normal value of the new participant is a variable of its own, which the standard deviation scales as it scales those of P1 and P2
            model = model_for_other_table(
                learning_rate_with(VaryingEffects(:participant, Intercept(Exponential(1))))
            )
            given = Dict(
                @varname(learning_rate.coef) => (; intercept=0.1),
                @varname(learning_rate.participant.intercept.sd) => 2.0,
                @varname(learning_rate.participant.intercept.deviation_z) => [0.3, -0.4],
                @varname(learning_rate.participant.intercept.deviation_z_of_new_levels) =>
                    [0.5],
            )
            @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
            @test returned(model, given).cognitive_parameters.learning_rate ≈
                [0.1 + 2.0 * 0.3, 0.1 + 2.0 * 0.5, 0.1 + 2.0 * 0.3]
            @test logjoint(model, given) ≈
                logpdf(Normal(0, 1), 0.1) +
                  logpdf(Exponential(1), 2.0) +
                  sum(logpdf.(Normal(), [0.3, -0.4, 0.5]))

            #Centered, its deviation is a variable of its own, from the normal distribution of the deviations
            model = model_for_other_table(
                learning_rate_with(
                    VaryingEffects(:participant, Intercept(Exponential(1)); centered=true)
                ),
            )
            given = Dict(
                @varname(learning_rate.coef) => (; intercept=0.1),
                @varname(learning_rate.participant.intercept.sd) => 2.0,
                @varname(learning_rate.participant.intercept.deviation) => [0.6, -0.8],
                @varname(learning_rate.participant.intercept.deviation_of_new_levels) =>
                    [1.5],
            )
            @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
            @test returned(model, given).cognitive_parameters.learning_rate ≈
                [0.1 + 0.6, 0.1 + 1.5, 0.1 + 0.6]
            @test logjoint(model, given) ≈
                logpdf(Normal(0, 1), 0.1) +
                  logpdf(Exponential(1), 2.0) +
                  sum(logpdf.(Normal(0, 2.0), [0.6, -0.8, 1.5]))
        end

        @testset "With groups, the deviations of a new level have the standard deviation of its group" begin
            #P1 is in group a and P2 in group b, and the new participant is in group b, as its session is
            grouped = learning_rate_with(
                VaryingEffects(:participant, Intercept(Exponential(0.5)); group_by=:group)
            )
            given = Dict(
                @varname(learning_rate.coef) => (; intercept=0.1),
                @varname(learning_rate.participant.intercept.sd) => (; a=0.5, b=3.0),
                @varname(learning_rate.participant.intercept.deviation_z) => [0.3, -0.4],
                @varname(learning_rate.participant.intercept.deviation_z_of_new_levels) =>
                    [0.5],
            )
            model = model_for_other_table(grouped)
            @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
            @test returned(model, given).cognitive_parameters.learning_rate ≈
                [0.1 + 0.5 * 0.3, 0.1 + 3.0 * 0.5, 0.1 + 0.5 * 0.3]
            #In a table where its session is in group a, it has the standard deviation of group a
            model = model_for_other_table(
                grouped, merge(with_new_participant, (; group=fill("a", 9)))
            )
            @test returned(model, given).cognitive_parameters.learning_rate ≈
                [0.1 + 0.5 * 0.3, 0.1 + 0.5 * 0.5, 0.1 + 0.5 * 0.3]

            #Centered, its deviation is sampled with the standard deviation of its group
            model = model_for_other_table(
                learning_rate_with(
                    VaryingEffects(
                        :participant,
                        Intercept(Exponential(0.5));
                        group_by=:group,
                        centered=true,
                    ),
                ),
            )
            given = Dict(
                @varname(learning_rate.coef) => (; intercept=0.1),
                @varname(learning_rate.participant.intercept.sd) => (; a=0.5, b=3.0),
                @varname(learning_rate.participant.intercept.deviation) => [0.6, -0.8],
                @varname(learning_rate.participant.intercept.deviation_of_new_levels) =>
                    [1.5],
            )
            @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
            @test returned(model, given).cognitive_parameters.learning_rate ≈
                [0.1 + 0.6, 0.1 + 1.5, 0.1 + 0.6]
            @test logjoint(model, given) ≈
                logpdf(Normal(0, 1), 0.1) +
                  sum(logpdf.(Exponential(0.5), [0.5, 3.0])) +
                  logpdf(Normal(0, 0.5), 0.6) +
                  logpdf(Normal(0, 3.0), -0.8) +
                  logpdf(Normal(0, 3.0), 1.5)
        end

        @testset "Correlated, the standard normal values of a new level are correlated by the correlation matrix, that of its group when the levels are grouped" begin
            #The standard normal values of P1 and P2, with a row for each coefficient, and those of the new participant
            standard_normals = [0.3 -0.5; 1.0 0.2; -0.4 0.7]
            of_new_participant = [0.9, -0.6, 0.25]
            values_of_levels = Dict(
                @varname(learning_rate.coef) => (; intercept=0.2),
                @varname(inverse_temperature.coef) => (; intercept=0.5),
                @varname(learning_rate.participant.intercept.deviation_z) => [0.3, -0.5],
                @varname(learning_rate.participant.age.deviation_z) => [1.0, 0.2],
                @varname(inverse_temperature.participant.intercept.deviation_z) =>
                    [-0.4, 0.7],
                @varname(learning_rate.participant.intercept.deviation_z_of_new_levels) =>
                    [0.9],
                @varname(learning_rate.participant.age.deviation_z_of_new_levels) => [-0.6],
                @varname(
                    inverse_temperature.participant.intercept.deviation_z_of_new_levels
                ) => [0.25],
            )
            #S1 and S3 are of P1, aged 20 and 40, and S2 is of the new participant, aged 30, whose values are in the third column
            ages = [20, 30, 40]
            level_of_session = [1, 3, 1]

            model = model_for_other_table(
                regressions_of_participants(;
                    correlation_priors=(; participant=LKJCholeskyPrior(2.0))
                ),
            )
            factor = cholesky_factor(CORRELATION_OF_THREE)
            given = merge(
                values_of_levels,
                Dict(
                    @varname(learning_rate.participant.intercept.sd) => 0.8,
                    @varname(learning_rate.participant.age.sd) => 0.01,
                    @varname(inverse_temperature.participant.intercept.sd) => 0.6,
                    @varname(varying_effects.participant.correlation) => factor,
                ),
            )
            @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
            correlated = factor.L * hcat(standard_normals, of_new_participant)
            parameters = returned(model, given).cognitive_parameters
            @test parameters.learning_rate ≈ [
                to_unit_interval(
                    0.2 +
                    0.8 * correlated[1, level_of_session[s]] +
                    0.01 * correlated[2, level_of_session[s]] * ages[s],
                ) for s in 1:3
            ]
            @test parameters.inverse_temperature ≈
                [exp(0.5 + 0.6 * correlated[3, level_of_session[s]]) for s in 1:3]
            @test logjoint(model, given) ≈
                logpdf(Normal(0, 1), 0.2) +
                  logpdf(Normal(0, 1), 0.5) +
                  logpdf(Exponential(1), 0.8) +
                  logpdf(Exponential(0.02), 0.01) +
                  logpdf(Exponential(0.5), 0.6) +
                  logpdf(LKJCholesky(3, 2.0), factor) +
                  sum(logpdf.(Normal(), standard_normals)) +
                  sum(logpdf.(Normal(), of_new_participant))

            #Grouped, P1 is in group a and the new participant in group b, whose correlation matrix and standard deviations it has
            model = model_for_other_table(
                regressions_of_participants(;
                    group_by=:group,
                    default_priors=DefaultRegressionPriors(;
                        correlation=LKJCholeskyPrior(2.0)
                    ),
                ),
            )
            factor_b = cholesky_factor([1.0 -0.4 0.0; -0.4 1.0 0.6; 0.0 0.6 1.0])
            given = merge(
                values_of_levels,
                Dict(
                    @varname(learning_rate.participant.intercept.sd) => (; a=0.8, b=0.4),
                    @varname(learning_rate.participant.age.sd) => (; a=0.01, b=0.03),
                    @varname(inverse_temperature.participant.intercept.sd) =>
                        (; a=0.6, b=0.2),
                    @varname(varying_effects.participant.correlation) =>
                        (; a=factor, b=factor_b),
                ),
            )
            @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
            of_p1 = factor.L * standard_normals[:, 1]
            of_new = factor_b.L * of_new_participant
            parameters = returned(model, given).cognitive_parameters
            @test parameters.learning_rate ≈ [
                to_unit_interval(0.2 + 0.8 * of_p1[1] + 0.01 * of_p1[2] * 20),
                to_unit_interval(0.2 + 0.4 * of_new[1] + 0.03 * of_new[2] * 30),
                to_unit_interval(0.2 + 0.8 * of_p1[1] + 0.01 * of_p1[2] * 40),
            ]
            @test parameters.inverse_temperature ≈ [
                exp(0.5 + 0.6 * of_p1[3]),
                exp(0.5 + 0.2 * of_new[3]),
                exp(0.5 + 0.6 * of_p1[3]),
            ]
        end

        @testset "With a chain of the model, the deviations of a new level are sampled with the standard deviation of each sample" begin
            #The inverse temperature of each session with a deviation for its participant
            parameters_model = HierarchicalRegressionParameters((;
                learning_rate=Regression(
                    Intercept(Normal(0, 1)); transformation=to_unit_interval
                ),
                inverse_temperature=Regression(
                    Intercept(Normal(0, 0.5)),
                    VaryingEffects(:participant, Intercept(Exponential(1)));
                    transformation=exp,
                ),
            ))
            model = full_model(TuringBackend(), sessions_info, parameters_model)
            chain = sample(Xoshiro(6), model, Prior(), 200; progress=false)
            own = sampled_session_parameters(model, chain)
            copy = @test_logs (
                :info,
                "The table has 1 level of the varying effects participant that the model doesn't have: P9. Nothing was estimated for a level that the model doesn't have, so its deviations are sampled for it from the distribution of the deviations of the levels, with the standard deviations that each sample has, as for a new level.",
            ) condition_sessions(model, with_new_participant)

            #The chain has no deviation for the new participant, so reading what was sampled is an error, which says how to sample it, and predicting samples it
            @test_throws "With sample_new_variables = true, such a variable is sampled from the model" sampled_session_parameters(
                copy, chain
            )
            predicted = sampled_session_parameters(
                copy, chain; sample_new_variables=true, rng=Xoshiro(7)
            )
            #The sessions of P1 have what was sampled for them
            for session in
                (@varname(S1.inverse_temperature), @varname(S3.inverse_temperature))
                @test vec(predicted[session]) == vec(own[session])
            end
            @test vec(predicted[@varname(S2.learning_rate)]) ==
                vec(own[@varname(S2.learning_rate)])
            #The inverse temperature of the session of the new participant, on the scale of the regression: its distance from the sample's intercept in the sample's standard deviations is a standard normal value
            intercepts = map(
                coefficients -> coefficients.intercept,
                vec(chain[@varname(parameters_model.inverse_temperature.coef)]),
            )
            standard_deviations = vec(
                chain[@varname(
                    parameters_model.inverse_temperature.participant.intercept.sd
                )],
            )
            standardized =
                (log.(vec(predicted[@varname(S2.inverse_temperature)])) .- intercepts) ./
                standard_deviations
            @test abs(sum(standardized) / length(standardized)) < 0.25
            @test 0.8 < sqrt(sum(abs2, standardized) / length(standardized)) < 1.2
            #It isn't the deviation of the participant that the session has in the model
            @test vec(predicted[@varname(S2.inverse_temperature)]) !=
                vec(own[@varname(S2.inverse_temperature)])

            #Its trajectories are predicted with those parameters
            trajectories = sampled_session_trajectories(
                decondition_sessions(copy), chain; sample_new_variables=true, rng=Xoshiro(8)
            )
            @test trajectories isa Turing.FlexiChains.FlexiChain

            #The parameter model of the copy has a variable of its own for the standard normal value of the new participant, which reading the chain is an error without the keyword
            @test_throws "The chain has no value for parameters_model.inverse_temperature.participant.intercept.deviation_z_of_new_levels, a variable of the model" sampled_parameters_model(
                copy, chain
            )
            #With it, the other variables have the values of the chain, and the new standard normal value is the one that gave the new participant its inverse temperature above, which the same random number generator samples
            variables = sampled_parameters_model(
                copy, chain; sample_new_variables=true, rng=Xoshiro(7)
            )
            for (name, name_in_chain) in (
                (
                    @varname(learning_rate.coef),
                    @varname(parameters_model.learning_rate.coef),
                ),
                (
                    @varname(inverse_temperature.coef),
                    @varname(parameters_model.inverse_temperature.coef),
                ),
                (
                    @varname(inverse_temperature.participant.intercept.sd),
                    @varname(parameters_model.inverse_temperature.participant.intercept.sd),
                ),
                (
                    @varname(inverse_temperature.participant.intercept.deviation_z),
                    @varname(
                        parameters_model.inverse_temperature.participant.intercept.deviation_z
                    ),
                ),
            )
                @test vec(variables[name]) == vec(chain[name_in_chain])
            end
            new_standard_normal_values = map(
                only,
                vec(
                    variables[@varname(
                        inverse_temperature.participant.intercept.deviation_z_of_new_levels
                    )],
                ),
            )
            @test new_standard_normal_values ≈ standardized
            #The model itself reads its variables from the chain, as before
            @test Set(
                Turing.FlexiChains.parameters(sampled_parameters_model(model, chain))
            ) == setdiff(
                Set(Turing.FlexiChains.parameters(variables)),
                [
                    @varname(
                        inverse_temperature.participant.intercept.deviation_z_of_new_levels
                    ),
                ],
            )
        end
    end

    @testset "The sessions of a new table are those of the model with their data identifiers, whichever of them it has and in whichever order" begin
        #The three sessions without their missing choice imputed, so that every variable is one of the parameter model
        sessions_info = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            REGRESSION_FULL_TABLE;
            impute_missing_actions=false,
        )
        #The third and the first session, in that order: the rows of S3 and then those of S1
        rows_of_two = [6, 7, 8, 9, 1, 2, 3]
        table_of_two = map(column -> column[rows_of_two], REGRESSION_FULL_TABLE)
        sessions_of(model) = model.args.prepared_full_model.sessions_info
        parameter_of(parameters, session, parameter) = vec(
            parameters[Turing.VarName{session}(
                Turing.DynamicPPL.AbstractPPL.Property{parameter}(
                    Turing.DynamicPPL.AbstractPPL.Iden()
                ),
            )],
        )

        parameter_models = (;
            independent=IndependentParameters(FULL_PRIORS),
            grouped=HierarchicalGroupedParameters((;
                learning_rate=HierarchicalParameter(
                    GROUP_PRIORS; transformation=to_unit_interval, group_by=:group
                ),
                inverse_temperature=HierarchicalParameter(
                    GROUP_PRIORS; transformation=exp, centered=true
                ),
            )),
            family=HierarchicalRegressionParameters((;
                learning_rate=Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:age, Normal(0, 0.05));
                    transformation=to_unit_interval,
                ),
                inverse_temperature=Regression(
                    Intercept(Normal(0, 0.5));
                    transformation=DistributionFamily(
                        LogNormal, (; mean=RegressionOutcome(), sd=Exponential(1))
                    ),
                ),
            )),
        )
        @testset "$name parameters" for (name, parameters_model) in pairs(parameter_models)
            model = full_model(TuringBackend(), sessions_info, parameters_model)
            chain = sample(Xoshiro(5), model, Prior(), 4; progress=false)
            own = sampled_session_parameters(model, chain)

            #The copy for the table has the two sessions under the numbers that they have in the model
            copy = condition_sessions(model, table_of_two)
            @test sessions_of(copy).session_ids == ["S3", "S1"]
            @test sessions_of(copy).session_numbers.numbers == [3, 1]

            #Each session has the parameters that the chain has for it, and the session that the table lacks has none
            of_copy = sampled_session_parameters(copy, chain)
            for session in (:S1, :S3), parameter in (:learning_rate, :inverse_temperature)
                @test parameter_of(of_copy, session, parameter) ==
                    parameter_of(own, session, parameter)
            end
            @test !any(
                name -> Turing.DynamicPPL.AbstractPPL.getsym(name) === :S2,
                Turing.FlexiChains.parameters(of_copy),
            )

            #The table with every session in its order gives the model's own numbering again
            @test sessions_of(condition_sessions(copy, REGRESSION_FULL_TABLE)).session_numbers ===
                CognitiveModeling.OwnSessionNumbers()
        end

        @testset "A session that the model doesn't have is sampled from the model, with the values of each sample for the rest" begin
            model = full_model(TuringBackend(), sessions_info, parameter_models.grouped)
            chain = sample(Xoshiro(6), model, Prior(), 200; progress=false)
            own = sampled_session_parameters(model, chain)

            #The first session, and a session S9 with the data of the second, which is in group b
            rows = [1, 2, 3, 4, 5]
            with_new = merge(
                map(column -> column[rows], REGRESSION_FULL_TABLE),
                (; id=["S1", "S1", "S1", "S9", "S9"]),
            )
            copy = @test_logs (
                :info,
                "The table has 1 session that the model doesn't have: \"S9\". Nothing was estimated for a session that the model doesn't have, so what a chain of the model has no values for is sampled from the model for it, with the values of each sample for everything else, as for a new session.",
            ) condition_sessions(model, with_new)
            @test sessions_of(copy).session_numbers.numbers == [1, 4]

            #The chain has no values for the new session, so reading what was sampled is an error, and predicting samples them
            @test_throws Exception sampled_session_parameters(copy, chain)
            predicted = sampled_session_parameters(
                copy, chain; sample_new_variables=true, rng=Xoshiro(7)
            )
            @test parameter_of(predicted, :S1, :learning_rate) ==
                parameter_of(own, :S1, :learning_rate)
            @test parameter_of(predicted, :S1, :inverse_temperature) ==
                parameter_of(own, :S1, :inverse_temperature)

            #The inverse temperature of the new session is sampled from the distribution that each sample has for its sessions: on the scale it is sampled on, its distance from the sample's mean in the sample's standard deviations is a standard normal value
            means = vec(chain[@varname(parameters_model.inverse_temperature.mean.group)])
            standard_deviations = vec(
                chain[@varname(parameters_model.inverse_temperature.sd.group)]
            )
            standardized =
                (log.(parameter_of(predicted, :S9, :inverse_temperature)) .- means) ./
                standard_deviations
            @test abs(sum(standardized) / length(standardized)) < 0.25
            @test 0.8 < sqrt(sum(abs2, standardized) / length(standardized)) < 1.2
            #It isn't the value of a session of the model
            @test parameter_of(predicted, :S9, :inverse_temperature) !=
                parameter_of(own, :S2, :inverse_temperature)

            #Its trajectories are predicted with those parameters
            trajectories = sampled_session_trajectories(
                decondition_sessions(copy), chain; sample_new_variables=true, rng=Xoshiro(8)
            )
            @test trajectories isa Turing.FlexiChains.FlexiChain
        end

        @testset "A fit that imputed choices at different timesteps of different sessions is read with a copy for a new table" begin
            #S2's choice at its second timestep and S3's at its fifth are imputed, so a sample of the chain has values at timesteps of S3 that S2 doesn't have, which FlexiChains.jl can't rebuild a sample from (DynamicPPL 0.42)
            model = full_model(
                TuringBackend(),
                sessions_for_test(
                    WithDefaultParameters(DistributionsJl()), DIFFERENT_LENGTHS_TABLE
                ),
                IndependentParameters(FULL_PRIORS),
            )
            chain = sample(Xoshiro(9), model, Prior(), 10; progress=false)
            own = sampled_session_parameters(model, chain)

            #The third session alone: its parameters are a part of the chain's variables with every session, and its imputed choice is the chain's
            rows_of_third = 4:8
            only_third = map(column -> column[rows_of_third], DIFFERENT_LENGTHS_TABLE)
            copy = condition_sessions(model, only_third)
            @test sessions_of(copy).session_numbers.numbers == [3]
            of_copy = sampled_session_parameters(copy, chain)
            for parameter in (:learning_rate, :inverse_temperature)
                @test parameter_of(of_copy, :S3, parameter) ==
                    parameter_of(own, :S3, parameter)
            end
            trajectories = sampled_session_trajectories(
                copy,
                chain;
                save_cognitive_trajectories=SaveTrajectories(;
                    outputs=:choice, save_initial_timestep=false
                ),
            )
            imputed_choices = vec(chain[@varname(sessions[3].timesteps[5].choice.imputed)])
            @test [choices[5] for choices in vec(trajectories[@varname(S3.choice)])] == imputed_choices

            #With a session that the model doesn't have, whose parameters and whose missing choice are sampled
            with_new = merge(only_third, (; id=["S3", "S3", "S9", "S9", "S9"]))
            copy = Base.CoreLogging.with_logger(Base.CoreLogging.NullLogger()) do
                condition_sessions(model, with_new)
            end
            @test sessions_of(copy).session_numbers.numbers == [3, 4]
            @test_throws Exception sampled_session_parameters(copy, chain)
            predicted = sampled_session_parameters(
                copy, chain; sample_new_variables=true, rng=Xoshiro(10)
            )
            @test parameter_of(predicted, :S3, :learning_rate) ==
                parameter_of(own, :S3, :learning_rate)
            @test parameter_of(predicted, :S9, :learning_rate) !=
                parameter_of(own, :S2, :learning_rate)
            @test sampled_session_trajectories(
                decondition_sessions(copy),
                chain;
                sample_new_variables=true,
                rng=Xoshiro(11),
            ) isa Turing.FlexiChains.FlexiChain
        end

        @testset "The variables of a session keep their names in a copy for a new table" begin
            #With the choice that wasn't recorded imputed, the third session has a variable for it
            imputing = full_model(
                TuringBackend(),
                sessions_for_test(
                    WithDefaultParameters(DistributionsJl()), REGRESSION_FULL_TABLE
                ),
                parameter_models.independent,
            )
            imputed = @varname(sessions[3].timesteps[3].choice.imputed)
            @test imputed in keys(rand(Xoshiro(1), imputing))
            copy = condition_sessions(imputing, table_of_two)
            names = collect(keys(rand(Xoshiro(1), copy)))
            @test imputed in names
            #The values of the sessions are variables of their own, at the places that the sessions have in the model's variable
            @test @varname(parameters_model.learning_rate.sessions[3]) in names
            @test @varname(parameters_model.learning_rate.sessions[1]) in names
            @test !(@varname(parameters_model.learning_rate.sessions) in names)
            @test !(@varname(parameters_model.learning_rate.sessions[2]) in names)
        end

        @testset "A model which takes its sessions by their place only takes its own sessions, in their order" begin
            #A parameter model of one's own which samples a vector with the value of every session
            own_model = full_model(TuringBackend(), sessions_info, SharedLearningRate())
            @test !CognitiveModeling.supports_new_tables(SharedLearningRate())
            @test_throws "The table doesn't have the sessions of the model in their order, but the parameter model, a SharedLearningRate, takes the values of its sessions by their place, so it can only be given the sessions it was made with, in their order." condition_sessions(
                own_model, table_of_two
            )
            #Its own sessions with other data are fine
            other_choices = merge(
                REGRESSION_FULL_TABLE,
                (; choice=[false, true, true, false, true, true, false, missing, true]),
            )
            @test sessions_of(condition_sessions(own_model, other_choices)).session_ids ==
                ["S1", "S2", "S3"]

            #The parameter models of the package support new tables, a composite when its parts do, and a regression unless it has a model of the inference backend as a transformation
            @test all(CognitiveModeling.supports_new_tables, values(parameter_models))
            @test CognitiveModeling.supports_new_tables(
                CompositeParameters(
                    parameter_models.independent, FixedParameters((; bias=0.0))
                ),
            )
            @test !CognitiveModeling.supports_new_tables(
                CompositeParameters(SharedLearningRate(), FixedParameters((; bias=0.0)))
            )
            @test !CognitiveModeling.supports_new_tables(
                HierarchicalRegressionParameters((;
                    learning_rate=Regression(
                        Intercept(Normal(0, 1)); transformation=RegressionSubmodel(identity)
                    ),
                )),
            )

            #A model of several sessions without a parameter model is given the parameters of its sessions by their place
            several = multiple_sessions_model(
                TuringBackend(),
                sessions_info,
                (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0]),
            )
            @test_throws "The table doesn't have the sessions of the model in their order, and a model of several sessions without a parameter model, made by multiple_sessions_model, is given the parameters of each session by its place" condition_sessions(
                several, table_of_two
            )
        end

        @testset "A parameter model of one's own supports new tables when it samples the values of its sessions with turing_variable_per_session" begin
            model = full_model(TuringBackend(), sessions_info, NumbersItsSessions())
            chain = sample(Xoshiro(9), model, Prior(), 4; progress=false)
            own = sampled_session_parameters(model, chain)
            #The model's own sessions have one variable with every session
            @test @varname(parameters_model.sessions) in
                Turing.FlexiChains.parameters(chain)
            copy = condition_sessions(model, table_of_two)
            of_copy = sampled_session_parameters(copy, chain)
            for session in (:S1, :S3)
                @test parameter_of(of_copy, session, :inverse_temperature) ==
                    parameter_of(own, session, :inverse_temperature)
            end
        end
    end

    @testset "A downstream model is prepared for the sessions, which save what it reads, and prepared again for a new table" begin
        downstream_model = RegressesOnStateAndAge([0.4, 0.5, 0.6])
        function made_with(table)
            return full_model(
                TuringBackend(),
                sessions_for_test(WithDefaultParameters(DistributionsJl()), table),
                IndependentParameters(FULL_PRIORS);
                downstream_model,
            )
        end

        #The sessions weren't made to save the expected rewards, so the full model warns that they do
        model = @test_logs (
            :warn, r"^The downstream model, a RegressesOnStateAndAge, reads trajectories"
        ) made_with(REGRESSION_FULL_TABLE)
        @test first(model.args.prepared_full_model.sessions_info.sessions).save_cognitive_trajectories ===
            SaveTrajectories(; states=:expected_reward, save_initial_timestep=false)

        #The model has the downstream model prepared with the ages of the table, and as it was before too
        @test model.args.prepared_full_model.downstream_model isa
            PreparedRegressionOnStateAndAge
        @test model.args.prepared_full_model.downstream_model.ages == [20.0, 30.0, 40.0]
        @test model.args.prepared_full_model.unprepared_downstream_model ===
            downstream_model
        one_sample = rand(Xoshiro(1), model)
        @test isfinite(logjoint(model, one_sample))

        #A new table of the same sessions gives the downstream model the ages of that table, as a model made from it has them
        other_table = merge(
            REGRESSION_FULL_TABLE, (; age=[25, 25, 25, 50, 50, 35, 35, 35, 35])
        )
        conditioned = condition_sessions(model, other_table)
        @test conditioned.args.prepared_full_model.downstream_model.ages ==
            [25.0, 50.0, 35.0]
        @test model.args.prepared_full_model.downstream_model.ages == [20.0, 30.0, 40.0]
        from_other_table = @test_logs (:warn, r"^The downstream model") made_with(
            other_table
        )
        @test logjoint(conditioned, one_sample) ≈ logjoint(from_other_table, one_sample)
        @test !(logjoint(conditioned, one_sample) ≈ logjoint(model, one_sample))

        #The functions that read a fit leave the downstream model out, as it was before it was prepared too
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        left_out = extension.without_downstream_model(model)
        @test left_out.args.prepared_full_model.downstream_model === NoDownstreamModel()
        @test left_out.args.prepared_full_model.unprepared_downstream_model ===
            NoDownstreamModel()
        chain = sample(Xoshiro(2), model, Prior(), 3; progress=false)
        trajectories = sampled_session_trajectories(
            model,
            chain;
            save_cognitive_trajectories=SaveTrajectories(;
                states=:expected_reward, save_initial_timestep=false
            ),
        )
        @test size(trajectories) == (3, 1)
    end

    @testset "A model of one's own is an error, which says what condition_sessions takes" begin
        Turing.@model own_conditioned_model() = (x ~ Normal(); return x)
        @test_throws "condition_sessions(model, values) takes a model made by full_model" condition_sessions(
            own_conditioned_model(), Dict(@varname(x) => 1.0)
        )
    end
end
