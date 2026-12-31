### THE DOWNSTREAM MODEL THAT SCORES MEASURED VALUES AROUND WHAT THE SESSIONS DID ###

#A model whose action is its expected reward itself, given as a Deterministic, which a session samples nothing for
struct ReportsExpectedReward <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    ::ReportsExpectedReward, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(::ReportsExpectedReward, context::ModelContext)
    previous = context.previous_state.expected_reward
    expected_reward =
        previous + context.parameters.learning_rate * (context.input.reward - previous)
    return ModelOutput((; report=Deterministic(expected_reward)), (; expected_reward))
end
function CognitiveModeling.attribute_names(::ReportsExpectedReward)
    return ModelAttributes(;
        parameters=:learning_rate, states=:expected_reward, inputs=:reward, outputs=:report
    )
end

@testset "MeasurementDownstreamModel" begin
    #The three sessions of RATING_TABLE, whose rating stands in for a measured value: every timestep but the third has one
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()), RATING_TABLE
    )
    normal_family = DistributionFamily(
        Normal, (; mean=RegressionOutcome(), sd=Exponential(1))
    )
    #The model with the downstream model, whose sessions save what it measures, with a warning
    with_downstream(downstream_model; sessions=sessions_info) = @test_logs (
        :warn,
        r"^The downstream model, a MeasurementDownstreamModel, reads trajectories",
    ) full_model(
        TuringBackend(), sessions, IndependentParameters(FULL_PRIORS); downstream_model
    )
    learning_rates = [0.2, 0.3, 0.4]
    inverse_temperatures = [1.0, 2.0, 3.0]
    session_values = Dict(
        @varname(parameters_model.learning_rate.sessions) => learning_rates,
        @varname(parameters_model.inverse_temperature.sessions) => inverse_temperatures,
    )
    log_prior_of_sessions =
        sum(logpdf.(Beta(2, 2), learning_rates)) +
        sum(logpdf.(LogNormal(0, 0.5), inverse_temperatures))
    log_density_of_sessions =
        log_prior_of_sessions +
        sessions_by_hand(RATING_TABLE, learning_rates, inverse_temperatures)
    ratings = RATING_TABLE.rating[ROWS_WITH_RATING]

    #The expected reward after every timestep, by hand, in the order of the rows of the table
    expected_rewards = expected_rewards_by_hand(learning_rates)
    expected_reward_of_rows = [
        expected_rewards[session][timestep] for
        (session, timestep) in zip(SESSION_OF_EVERY_ROW, TIMESTEP_OF_EVERY_ROW)
    ]
    measures_state(; keywords...) = MeasurementDownstreamModel(
        Measurement(:expected_reward, normal_family; column=:rating); keywords...
    )

    @testset "The measured values are scored around a state of their timestep, for the timesteps that have one, with the other parameter of the family sampled once" begin
        model = with_downstream(measures_state(; impute_missing_data=false))
        #The variable of the family is under downstream_model and the name of the column, and the measured values are data
        @test Set(keys(rand(Xoshiro(1), model))) ==
            Set([keys(session_values)..., @varname(downstream_model.rating.family)])
        values = merge(
            session_values, Dict(@varname(downstream_model.rating.family) => (; sd=0.5))
        )
        log_density_of_measured = sum(
            logpdf.(Normal.(expected_reward_of_rows[ROWS_WITH_RATING], 0.5), ratings)
        )
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Exponential(1), 0.5) +
              log_density_of_measured
        #The measured values are part of the likelihood, with the choices of the sessions
        @test loglikelihood(model, values) ≈
            sessions_by_hand(RATING_TABLE, learning_rates, inverse_temperatures) +
              log_density_of_measured
        #The model returns the measured values under the name of their column: the eight ratings
        @test returned(model, values).downstream_values == (; rating=ratings)

        #By default the timestep without a measured value is left out with a warning, after the one about what the sessions save
        @test_logs (:warn, r"^The downstream model, a MeasurementDownstreamModel") (
            :warn,
            "MeasurementDownstreamModel has no value of the measurement rating, from the column rating, for 1 of the 9 timesteps, which are left out of the measurement. Set impute_missing_data = false to leave them out without this warning, or true to sample the measurement of each of them.",
        ) full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters(FULL_PRIORS);
            downstream_model=measures_state(),
        )
    end

    @testset "A measured value that is missing is sampled from the family when impute_missing_data is true" begin
        model = with_downstream(measures_state(; impute_missing_data=true))
        #The third timestep of the first session has no measured value
        imputed_rating = @varname(downstream_model.rating.sessions[1].timesteps[3].imputed)
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.rating.family) => (; sd=0.5),
                imputed_rating => 0.35,
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        log_density_of_measured = sum(
            logpdf.(Normal.(expected_reward_of_rows[ROWS_WITH_RATING], 0.5), ratings)
        )
        #The sampled value is a variable with the distribution of its timestep, and the others are data
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Exponential(1), 0.5) +
              logpdf(Normal(expected_reward_of_rows[3], 0.5), 0.35) +
              log_density_of_measured
        @test loglikelihood(model, values) ≈
            sessions_by_hand(RATING_TABLE, learning_rates, inverse_temperatures) +
              log_density_of_measured
        #The model returns the value of every timestep, with the sampled one in its place
        @test returned(model, values).downstream_values ==
            (; rating=[0.9, 0.2, 0.35, 0.4, 0.6, 0.8, 0.7, 0.1, 0.5])

        @testset "The measured values of a table without them are predicted from a fit" begin
            chain = sample(Xoshiro(5), model, Prior(), 200; progress=false)
            #A copy for the table without its measured values samples the value of every timestep
            without_ratings = merge(RATING_TABLE, (; rating=fill(missing, 9)))
            copy = condition_sessions(model, without_ratings)
            names_of_copy = keys(rand(Xoshiro(1), copy))
            @test all(
                @varname(
                    downstream_model.rating.sessions[session].timesteps[timestep].imputed
                ) in names_of_copy for
                (session, timestep) in zip(SESSION_OF_EVERY_ROW, TIMESTEP_OF_EVERY_ROW)
            )
            predictions = sampled_downstream_values(
                copy, chain; sample_new_variables=true, rng=Xoshiro(6)
            )
            @test size(predictions) == (200, 1)
            #An entry for the measured values of each session, with the value of each of its timesteps
            ratings_of_sessions = (
                vec(predictions[@varname(S1.rating)]),
                vec(predictions[@varname(S2.rating)]),
                vec(predictions[@varname(S3.rating)]),
            )
            @test map(ratings -> unique(length.(ratings)), ratings_of_sessions) ==
                ([3], [2], [4])
            function rating_of_row(sample, row)
                ratings_of_session = ratings_of_sessions[SESSION_OF_EVERY_ROW[row]]
                return ratings_of_session[sample][TIMESTEP_OF_EVERY_ROW[row]]
            end

            #The value that the fit sampled has the value of each sample, and the others are sampled
            @test [rating_of_row(sample, 3) for sample in 1:200] == vec(chain[imputed_rating])

            #Each sampled value is around the state of its sample: with that state and the standard deviation of its
            #sample taken out, the sampled values are standard normal
            sds = vec(chain[@varname(downstream_model.rating.family)])
            sampled_learning_rates = vec(
                chain[@varname(parameters_model.learning_rate.sessions)]
            )
            standardized = Float64[]
            for sample in eachindex(sds)
                rewards_of_sample = expected_rewards_by_hand(sampled_learning_rates[sample])
                for row in ROWS_WITH_RATING
                    state_of_row = rewards_of_sample[SESSION_OF_EVERY_ROW[row]][TIMESTEP_OF_EVERY_ROW[row]]
                    push!(
                        standardized,
                        (rating_of_row(sample, row) - state_of_row) / sds[sample].sd,
                    )
                end
            end
            @test abs(mean(standardized)) < 0.1
            @test 0.9 < std(standardized) < 1.1
        end
    end

    @testset "An observation and an action are measured, each in a column of its own, also with a function of what was measured in the family" begin
        seen_rewards = [0.8, 0.1, 1.2, -0.1, 0.9, 1.1, 0.7, 0.2, 1.0]
        seen_choices = [0.6, -0.9, 1.1, -1.2, 0.8, 1.0, 0.9, -0.7, 1.3]
        table = merge(RATING_TABLE, (; seen_reward=seen_rewards, seen_choice=seen_choices))
        #The choice is seen as 1 or -1, with noise
        sign_family = DistributionFamily(
            (choice, sd) -> Normal(2 * choice - 1, sd),
            (; choice=RegressionOutcome(), sd=Exponential(1)),
        )
        model = with_downstream(
            MeasurementDownstreamModel(
                Measurement(:reward, normal_family; column=:seen_reward),
                Measurement(:choice, sign_family; column=:seen_choice),
            );
            sessions=sessions_for_test(WithDefaultParameters(DistributionsJl()), table),
        )
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.seen_reward.family) => (; sd=0.5),
                @varname(downstream_model.seen_choice.family) => (; sd=0.3),
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Exponential(1), 0.5) +
              logpdf(Exponential(1), 0.3) +
              sum(logpdf.(Normal.(RATING_TABLE.reward, 0.5), seen_rewards)) +
              sum(logpdf.(Normal.(2 .* RATING_TABLE.choice .- 1, 0.3), seen_choices))
        @test returned(model, values).downstream_values ==
            (; seen_reward=seen_rewards, seen_choice=seen_choices)
    end

    @testset "An action that was never recorded is sampled on every timestep, and the measured values are scored around what is sampled" begin
        seen_choices = [0.6, -0.9, 1.1, -1.2, 0.8, 1.0, 0.9, -0.7, 1.3]
        never_recorded = merge(
            RATING_TABLE, (; choice=fill(missing, 9), seen_choice=seen_choices)
        )
        sign_family = DistributionFamily(
            (choice, sd) -> Normal(2 * choice - 1, sd),
            (; choice=RegressionOutcome(), sd=Exponential(1)),
        )
        model = with_downstream(
            MeasurementDownstreamModel(
                Measurement(:choice, sign_family; column=:seen_choice)
            );
            sessions=sessions_for_test(
                WithDefaultParameters(DistributionsJl()), never_recorded
            ),
        )
        #The choice of every timestep is a variable of its session, and the family's is the downstream model's
        sampled_choices = [true, false, true, false, false, true, true, false, true]
        choice_values = Dict(
            @varname(sessions[session].timesteps[timestep].choice.imputed) => choice for
            (session, timestep, choice) in
            zip(SESSION_OF_EVERY_ROW, TIMESTEP_OF_EVERY_ROW, sampled_choices)
        )
        values = merge(
            session_values,
            choice_values,
            Dict(@varname(downstream_model.seen_choice.family) => (; sd=0.3)),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        #The sampled choices have the density that the sessions give them, and the measured values are scored around them
        with_sampled_choices = merge(never_recorded, (; choice=sampled_choices))
        log_density_of_measured = sum(
            logpdf.(Normal.(2 .* sampled_choices .- 1, 0.3), seen_choices)
        )
        @test logjoint(model, values) ≈
            log_prior_of_sessions +
              sessions_by_hand(with_sampled_choices, learning_rates, inverse_temperatures) +
              logpdf(Exponential(1), 0.3) +
              log_density_of_measured
        #Only the measured values are data
        @test loglikelihood(model, values) ≈ log_density_of_measured
    end

    @testset "A Deterministic action that was never recorded is measured without a variable for it" begin
        seen_reports = [0.7, 0.4, 0.8, 0.3, 0.6, 0.9, 0.8, 0.5, 0.7]
        table = (;
            id=RATING_TABLE.id,
            reward=RATING_TABLE.reward,
            report=fill(missing, 9),
            seen_report=seen_reports,
        )
        sessions = MultipleSessionsInfo(
            ReportsExpectedReward(),
            table;
            observation_columns=:reward,
            action_columns=:report,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            impute_missing_actions=true,
        )
        model = @test_logs (:warn, r"^The downstream model, a MeasurementDownstreamModel") full_model(
            TuringBackend(),
            sessions,
            IndependentParameters((; learning_rate=Beta(2, 2)));
            downstream_model=MeasurementDownstreamModel(
                Measurement(:report, normal_family; column=:seen_report)
            ),
        )
        values = Dict(
            @varname(parameters_model.learning_rate.sessions) => learning_rates,
            @varname(downstream_model.seen_report.family) => (; sd=0.2),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        #The report of a timestep is the expected reward after it
        @test logjoint(model, values) ≈
            sum(logpdf.(Beta(2, 2), learning_rates)) +
              logpdf(Exponential(1), 0.2) +
              sum(logpdf.(Normal.(expected_reward_of_rows, 0.2), seen_reports))
    end

    @testset "Beside a regression in a NamedTuple, the variables and the values of each are under its name" begin
        seen_rewards = [0.8, 0.1, 1.2, -0.1, 0.9, 1.1, 0.7, 0.2, 1.0]
        table = merge(RATING_TABLE, (; seen_reward=seen_rewards))
        model = @test_logs (:warn, r"^The downstream model, a CompositeDownstreamModel") full_model(
            TuringBackend(),
            sessions_for_test(WithDefaultParameters(DistributionsJl()), table),
            IndependentParameters(FULL_PRIORS);
            downstream_model=(;
                camera=MeasurementDownstreamModel(
                    Measurement(:reward, normal_family; column=:seen_reward)
                ),
                ratings=RegressionDownstreamModel(
                    Regression(
                        Intercept(Normal(0, 1)); name=:rating, transformation=normal_family
                    );
                    impute_missing_data=false,
                ),
            ),
        )
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.camera.seen_reward.family) => (; sd=0.5),
                @varname(downstream_model.ratings.rating.coef) => (; intercept=0.4),
                @varname(downstream_model.ratings.rating.family) => (; sd=0.3),
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(RATING_TABLE.reward, 0.5), seen_rewards)) +
              logpdf(Normal(0, 1), 0.4) +
              logpdf(Exponential(1), 0.3) +
              sum(logpdf.(Normal(0.4, 0.3), ratings))
        @test returned(model, values).downstream_values ==
            (; camera=(; seen_reward=seen_rewards), ratings=(; rating=ratings))
    end

    @testset "A state of the environment model is measured, named with the prefix environment__, and the sessions run their environment for it" begin
        #The level of the environment rises with every choice of true that it receives, by a parameter of each session, and the rewards are scored around it
        seen_levels = [0.1, 0.6, 0.4, -0.2, 0.3, 0.2, 0.9, 1.4, 1.1]
        table = merge(RATING_TABLE, (; seen_level=seen_levels))
        priors = merge(FULL_PRIORS, (; environment__rise=Normal(0, 1)))
        measures_level = MeasurementDownstreamModel(
            Measurement(:environment__level, normal_family; column=:seen_level)
        )
        rises = [0.5, -0.3, 0.8]
        values = merge(
            session_values,
            Dict(
                @varname(parameters_model.environment__rise.sessions) => rises,
                @varname(downstream_model.seen_level.family) => (; sd=0.5),
            ),
        )
        rows_of_sessions = [findall(==(id), table.id) for id in unique(table.id)]
        #The level after the timestep of every row, by hand, in the order of the rows
        levels_of_rows(who_starts) = reduce(
            vcat,
            [
                levels_by_hand(table.choice[rows], rises[session], who_starts) for
                (session, rows) in enumerate(rows_of_sessions)
            ],
        )
        #The log density of the choices of the sessions by hand, for either side starting
        choices_by_hand(who_starts) = sum(
            session_by_hand(
                table.reward[rows],
                table.choice[rows],
                learning_rates[session],
                inverse_temperatures[session],
                who_starts,
            )[1] for (session, rows) in enumerate(rows_of_sessions)
        )

        for who_starts in (EnvironmentStarts(), AgentStarts())
            sessions = sessions_for_test(
                WithDefaultParameters(DistributionsJl()),
                table;
                environment=RewardsAroundRisingLevel(),
                who_starts,
            )
            #No value of the data is missing, so the sessions alone leave their environment out
            @test !any(session -> session.includes_environment, sessions.sessions)
            model = @test_logs (
                :warn,
                "The downstream model, a MeasurementDownstreamModel, reads trajectories that the sessions weren't made to save, so the sessions of the full model save them too: of the environment model, the states level. Saving adds a cost to each gradient. Sessions that are made to save them, with save_cognitive_trajectories and save_environment_trajectories, give no warning.",
            ) full_model(
                TuringBackend(),
                sessions,
                IndependentParameters(priors);
                downstream_model=measures_level,
            )
            @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))

            #The environment runs, so the rewards are scored around its level, and the measured values around the level after their timestep
            levels = levels_of_rows(who_starts)
            log_density_of_rewards = sum(logpdf.(Normal.(levels, 1.0), table.reward))
            log_density_of_measured = sum(logpdf.(Normal.(levels, 0.5), seen_levels))
            @test logjoint(model, values) ≈
                log_prior_of_sessions +
                  sum(logpdf.(Normal(0, 1), rises)) +
                  choices_by_hand(who_starts) +
                  log_density_of_rewards +
                  logpdf(Exponential(1), 0.5) +
                  log_density_of_measured
            @test loglikelihood(model, values) ≈
                choices_by_hand(who_starts) +
                  log_density_of_rewards +
                  log_density_of_measured
            @test returned(model, values).downstream_values == (; seen_level=seen_levels)
        end

        #The levels differ between the two orders, so the test tells them apart
        @test levels_of_rows(EnvironmentStarts()) ≈
            [0.0, 0.5, 0.5, 0.0, 0.0, 0.0, 0.8, 1.6, 1.6]
        @test levels_of_rows(AgentStarts()) ≈ [0.5, 0.5, 1.0, 0.0, -0.3, 0.8, 1.6, 1.6, 2.4]

        #The sessions of a new table run their environment too
        model = @test_logs (:warn, r"^The downstream model, a MeasurementDownstreamModel") full_model(
            TuringBackend(),
            sessions_for_test(
                WithDefaultParameters(DistributionsJl()),
                table;
                environment=RewardsAroundRisingLevel(),
            ),
            IndependentParameters(priors);
            downstream_model=measures_level,
        )
        other_levels = [0.3, 0.2, 0.8, 0.1, -0.4, 0.5, 0.6, 1.9, 1.2]
        copy = condition_sessions(model, merge(table, (; seen_level=other_levels)))
        levels = levels_of_rows(EnvironmentStarts())
        @test logjoint(copy, values) ≈
            log_prior_of_sessions +
              sum(logpdf.(Normal(0, 1), rises)) +
              choices_by_hand(EnvironmentStarts()) +
              sum(logpdf.(Normal.(levels, 1.0), table.reward)) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(levels, 0.5), other_levels))

        #Its parameter is needed, since the environment runs
        @test_logs (:warn, r"^The downstream model, a MeasurementDownstreamModel") @test_throws ArgumentError(
            "The parameter model, a IndependentParameters, doesn't give the parameters (:environment__rise,) of an environment model of type RewardsAroundRisingLevel, which have no default values.",
        ) full_model(
            TuringBackend(),
            sessions_for_test(
                WithDefaultParameters(DistributionsJl()),
                table;
                environment=RewardsAroundRisingLevel(),
            ),
            IndependentParameters(FULL_PRIORS);
            downstream_model=measures_level,
        )
    end

    @testset "A model that wasn't prepared is refused" begin
        @test_throws ArgumentError(
            "A MeasurementDownstreamModel must be prepared for the sessions with CognitiveModeling.prepare_downstream_model(downstream_model, sessions_info) before turing_downstream_model makes its Turing.jl model, as full_model does.",
        ) CognitiveModeling.turing_downstream_model(
            measures_state(), sessions_info, ParametersModelOutput((;)), []
        )
    end
end
