### THE DOWNSTREAM MODEL THAT REGRESSES A MEASUREMENT OF EACH TIMESTEP ON WHAT THE SESSIONS DID ###

#The three sessions of FULL_TABLE with every choice recorded, a rating on every timestep but the third, the age of each session, and its participant: S1 and S3 are of P1
const RATING_TABLE = merge(
    FULL_TABLE,
    (;
        choice=[true, false, true, false, true, true, true, false, true],
        rating=[0.9, 0.2, missing, 0.4, 0.6, 0.8, 0.7, 0.1, 0.5],
        age=[20, 20, 20, 30, 30, 40, 40, 40, 40],
        participant=["P1", "P1", "P1", "P2", "P2", "P1", "P1", "P1", "P1"],
    ),
)

#The session and the timestep of each row that has a rating, and the values of the table's columns in those rows
const ROWS_WITH_RATING = [1, 2, 4, 5, 6, 7, 8, 9]
const SESSION_OF_RATING = [1, 1, 2, 2, 3, 3, 3, 3]
const TIMESTEP_OF_RATING = [1, 2, 1, 2, 1, 2, 3, 4]

#The session and the timestep of every row
const SESSION_OF_EVERY_ROW = [1, 1, 1, 2, 2, 3, 3, 3, 3]
const TIMESTEP_OF_EVERY_ROW = [1, 2, 3, 1, 2, 1, 2, 3, 4]

#The expected reward after each timestep of every session, by hand, for the learning rates of the sessions
function expected_rewards_by_hand(learning_rates)
    return map(enumerate(unique(RATING_TABLE.id))) do (session, id)
        rows = findall(==(id), RATING_TABLE.id)
        return session_by_hand(
            RATING_TABLE.reward[rows],
            RATING_TABLE.choice[rows],
            learning_rates[session],
            1.0,
            EnvironmentStarts(),
        )[2]
    end
end

#The baseline of the tests, which says the values that its choice can take
struct WithPossibleChoices{Tdistributions} <: AbstractCognitiveModel
    distributions::Tdistributions
end
function CognitiveModeling.initialize_state(
    model::WithPossibleChoices, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(model::WithPossibleChoices, context::ModelContext)
    return timestep_model(Baseline(model.distributions), context)
end
function CognitiveModeling.attribute_names(model::WithPossibleChoices)
    return CognitiveModeling.attribute_names(Baseline(model.distributions))
end
function CognitiveModeling.output_domains(::WithPossibleChoices)
    return (; choice=Domain(; possible_values=(false, true)))
end

@testset "RegressionDownstreamModel" begin
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()), RATING_TABLE
    )
    normal_family = DistributionFamily(
        Normal, (; mean=RegressionOutcome(), sd=Exponential(1))
    )
    #The model with the downstream model, whose sessions save what it reads, with a warning
    with_downstream(downstream_model; parameters_model=IndependentParameters(FULL_PRIORS)) =
        @test_logs (
            :warn, r"^The downstream model, a RegressionDownstreamModel, reads trajectories"
        ) full_model(TuringBackend(), sessions_info, parameters_model; downstream_model)
    learning_rates = [0.2, 0.3, 0.4]
    inverse_temperatures = [1.0, 2.0, 3.0]
    session_values = Dict(
        @varname(parameters_model.learning_rate.sessions) => learning_rates,
        @varname(parameters_model.inverse_temperature.sessions) => inverse_temperatures,
    )
    log_density_of_sessions =
        sum(logpdf.(Beta(2, 2), learning_rates)) +
        sum(logpdf.(LogNormal(0, 0.5), inverse_temperatures)) +
        sessions_by_hand(RATING_TABLE, learning_rates, inverse_temperatures)
    ratings = RATING_TABLE.rating[ROWS_WITH_RATING]

    @testset "A measurement is regressed on a state, an observation, an action and a parameter of the sessions and on a column of the table, for the timesteps that have it" begin
        model = with_downstream(
            RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:expected_reward, Normal(0, 2)),
                    ContinuousPredictor(:reward, Normal(0, 1)),
                    ContinuousPredictor(:choice, Normal(0, 1)),
                    ContinuousPredictor(:learning_rate, Normal(0, 1)),
                    ContinuousPredictor(:age, Normal(0, 0.1));
                    name=:rating,
                    transformation=normal_family,
                ),
                ;
                impute_missing_data=false,
            ),
        )
        #The variables of the regression are under downstream_model and the name of the measurement, and the ratings are data
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            keys(session_values)...,
            @varname(downstream_model.rating.coef),
            @varname(downstream_model.rating.family),
        ])
        coefficients = (;
            intercept=0.1,
            expected_reward=1.5,
            reward=-0.2,
            choice=0.3,
            learning_rate=-0.4,
            age=0.01,
        )
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.rating.coef) => coefficients,
                @varname(downstream_model.rating.family) => (; sd=0.5),
            ),
        )
        #The mean of the rating of each timestep that has one, by hand: the expected reward after the timestep, its reward and its choice, the learning rate of its session, and the age in its row
        expected_rewards = expected_rewards_by_hand(learning_rates)
        means = map(
            ROWS_WITH_RATING, SESSION_OF_RATING, TIMESTEP_OF_RATING
        ) do row, session, timestep
            return 0.1 +
                   1.5 * expected_rewards[session][timestep] +
                   -0.2 * RATING_TABLE.reward[row] +
                   0.3 * RATING_TABLE.choice[row] +
                   -0.4 * learning_rates[session] +
                   0.01 * RATING_TABLE.age[row]
        end
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 2), 1.5) +
              logpdf(Normal(0, 1), -0.2) +
              logpdf(Normal(0, 1), 0.3) +
              logpdf(Normal(0, 1), -0.4) +
              logpdf(Normal(0, 0.1), 0.01) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), ratings))
        #The ratings are part of the likelihood, with the choices of the sessions
        @test loglikelihood(model, values) ≈
            sessions_by_hand(RATING_TABLE, learning_rates, inverse_temperatures) +
              sum(logpdf.(Normal.(means, 0.5), ratings))
        #The model returns the values of the measurement under its name: the eight ratings
        @test returned(model, values).downstream_values == (; rating=ratings)
    end

    @testset "An interaction with a state, a categorical predictor of the table, and varying effects of a column with a varying slope of a state" begin
        model = with_downstream(
            RegressionDownstreamModel(
                Regression(
                    ContinuousPredictor(:expected_reward, Normal(0, 2)),
                    ContinuousPredictor(:age, Normal(0, 0.1)),
                    CategoricalPredictor(:participant, Normal(0, 1)),
                    Interaction((:expected_reward, :age), Normal(0, 0.1)),
                    VaryingEffects(
                        :id,
                        Intercept(Exponential(1)),
                        ContinuousPredictor(:expected_reward, Exponential(1)),
                    );
                    name=:rating,
                    transformation=normal_family,
                );
                impute_missing_data=false,
                default_priors=DefaultRegressionPriors(; correlation=nothing),
            ),
        )
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.rating.coef) => (;
                    expected_reward=1.5,
                    age=0.01,
                    participant_P2=0.4,
                    expected_reward_by_age=0.02,
                ),
                @varname(downstream_model.rating.id.intercept.sd) => 0.8,
                @varname(downstream_model.rating.id.intercept.deviation_z) =>
                    [0.3, -0.5, 0.2],
                @varname(downstream_model.rating.id.expected_reward.sd) => 0.6,
                @varname(downstream_model.rating.id.expected_reward.deviation_z) =>
                    [1.0, 0.1, -0.7],
                @varname(downstream_model.rating.family) => (; sd=0.5),
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        expected_rewards = expected_rewards_by_hand(learning_rates)
        means = map(
            ROWS_WITH_RATING, SESSION_OF_RATING, TIMESTEP_OF_RATING
        ) do row, session, timestep
            expected_reward = expected_rewards[session][timestep]
            age = RATING_TABLE.age[row]
            return 1.5 * expected_reward +
                   0.01 * age +
                   0.4 * (RATING_TABLE.participant[row] == "P2") +
                   0.02 * expected_reward * age +
                   0.8 * [0.3, -0.5, 0.2][session] +
                   0.6 * [1.0, 0.1, -0.7][session] * expected_reward
        end
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 2), 1.5) +
              logpdf(Normal(0, 0.1), 0.01) +
              logpdf(Normal(0, 1), 0.4) +
              logpdf(Normal(0, 0.1), 0.02) +
              logpdf(Exponential(1), 0.8) +
              sum(logpdf.(Normal(), [0.3, -0.5, 0.2])) +
              logpdf(Exponential(1), 0.6) +
              sum(logpdf.(Normal(), [1.0, 0.1, -0.7])) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), ratings))
    end

    @testset "Two measurements have a regression each, with their own rows, and their varying effects can be correlated" begin
        #The confidence is measured on every timestep, where the rating has eight of the nine
        confidences = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0]
        varying(name; settings...) = Regression(
            ContinuousPredictor(:expected_reward, Normal(0, 2)),
            VaryingEffects(:id, Intercept(Exponential(1)));
            name,
            transformation=DistributionFamily(
                Normal, (; mean=RegressionOutcome(), sd=Exponential(1)); settings...
            ),
        )
        model = with_downstream(
            RegressionDownstreamModel(
                varying(:rating),
                varying(:confidence; data=confidences);
                impute_missing_data=false,
                default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
            ),
        )
        factor = cholesky_factor([1.0 0.5; 0.5 1.0])
        standard_normals = [0.3 -0.5 0.2; 1.0 0.1 -0.7]
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.rating.coef) => (; expected_reward=1.5),
                @varname(downstream_model.confidence.coef) => (; expected_reward=-2.0),
                @varname(downstream_model.rating.id.intercept.sd) => 0.8,
                @varname(downstream_model.confidence.id.intercept.sd) => 0.6,
                @varname(downstream_model.rating.id.intercept.deviation_z) =>
                    standard_normals[1, :],
                @varname(downstream_model.confidence.id.intercept.deviation_z) =>
                    standard_normals[2, :],
                @varname(downstream_model.varying_effects.id.correlation) => factor,
                @varname(downstream_model.rating.family) => (; sd=0.5),
                @varname(downstream_model.confidence.family) => (; sd=2.0),
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        expected_rewards = expected_rewards_by_hand(learning_rates)
        correlated = factor.L * standard_normals
        means_of_ratings = map(SESSION_OF_RATING, TIMESTEP_OF_RATING) do session, timestep
            return 1.5 * expected_rewards[session][timestep] + 0.8 * correlated[1, session]
        end
        means_of_confidences = map(
            [1, 1, 1, 2, 2, 3, 3, 3, 3], [1, 2, 3, 1, 2, 1, 2, 3, 4]
        ) do session, timestep
            return -2.0 * expected_rewards[session][timestep] + 0.6 * correlated[2, session]
        end
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 2), 1.5) +
              logpdf(Normal(0, 2), -2.0) +
              logpdf(Exponential(1), 0.8) +
              logpdf(Exponential(1), 0.6) +
              sum(logpdf.(Normal(), standard_normals)) +
              logpdf(LKJCholesky(2, 2.0), factor) +
              logpdf(Exponential(1), 0.5) +
              logpdf(Exponential(1), 2.0) +
              sum(logpdf.(Normal.(means_of_ratings, 0.5), ratings)) +
              sum(logpdf.(Normal.(means_of_confidences, 2.0), confidences))
        @test returned(model, values).downstream_values ==
            (; rating=ratings, confidence=confidences)

        #The measurements that the data has are one variable of each regression, named timesteps, since each regression has a row for each timestep
        prior_chain = sample(Xoshiro(2), model, Prior(), 2; progress=false)
        observed = string.(
            collect(
                Turing.FlexiChains.parameters(pointwise_loglikelihoods(model, prior_chain))
            ),
        )
        @test "downstream_model.rating.timesteps" in observed
        @test "downstream_model.confidence.timesteps" in observed
    end

    @testset "A fit samples the coefficients with the parameters of the sessions, and the functions that read a fit give its variables" begin
        model = with_downstream(
            RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:expected_reward, Normal(0, 2));
                    name=:rating,
                    transformation=normal_family,
                ),
                ;
                impute_missing_data=false,
            ),
        )
        chain = sample(Xoshiro(3), model, NUTS(), 20; progress=false)
        variables = sampled_downstream_model(model, chain)
        @test Set(Turing.FlexiChains.parameters(variables)) ==
            Set([@varname(rating.coef), @varname(rating.family)])
        #The parameters and the trajectories of the sessions are read without the downstream model
        @test size(sampled_session_parameters(model, chain)[@varname(S1.learning_rate)]) ==
            (20, 1)
    end

    @testset "It runs beside another downstream model in a NamedTuple, each with its variables under its name, and a fit is read part by part" begin
        regression_model = RegressionDownstreamModel(
            Regression(
                Intercept(Normal(0, 1)),
                ContinuousPredictor(:expected_reward, Normal(0, 2));
                name=:rating,
                transformation=normal_family,
            ),
            ;
            impute_missing_data=false,
        )
        symptoms = [0.4, 0.6, 0.5]
        #The sessions save the expected reward for the regression, which the other downstream model reads too
        model = @test_logs (
            :warn, r"^The downstream model, a CompositeDownstreamModel, reads trajectories"
        ) full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters(FULL_PRIORS);
            downstream_model=(;
                ratings=regression_model, symptoms=MeasurementRegression(symptoms)
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            keys(session_values)...,
            @varname(downstream_model.ratings.rating.coef),
            @varname(downstream_model.ratings.rating.family),
            @varname(downstream_model.symptoms.slope),
        ])
        coefficients = (; intercept=0.1, expected_reward=1.5)
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.ratings.rating.coef) => coefficients,
                @varname(downstream_model.ratings.rating.family) => (; sd=0.5),
                @varname(downstream_model.symptoms.slope) => 0.8,
            ),
        )
        #The log joint is that of the sessions, the regression of the ratings and the regression of the symptoms on the last expected reward of each session
        expected_rewards = expected_rewards_by_hand(learning_rates)
        means = map(SESSION_OF_RATING, TIMESTEP_OF_RATING) do session, timestep
            return 0.1 + 1.5 * expected_rewards[session][timestep]
        end
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 2), 1.5) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), ratings)) +
              logpdf(Normal(0, 1), 0.8) +
              logpdf(MvNormal(0.8 .* last.(expected_rewards), 1.0), symptoms)
        #It returns what each part returns, under the name of the part
        @test returned(model, values).downstream_values ==
            (; ratings=(; rating=ratings), symptoms=0.8)

        #The variables of a fit are under the names of the parts, and what the parts returned is read part by part: the ratings of each session, and what the other downstream model returned as one entry
        chain = sample(Xoshiro(3), model, NUTS(), 20; progress=false)
        variables = sampled_downstream_model(model, chain)
        @test Set(Turing.FlexiChains.parameters(variables)) == Set([
            @varname(ratings.rating.coef),
            @varname(ratings.rating.family),
            @varname(symptoms.slope),
        ])
        downstream_values = sampled_downstream_values(model, chain)
        @test Set(Turing.FlexiChains.parameters(downstream_values)) == Set([
            @varname(ratings.S1.rating),
            @varname(ratings.S2.rating),
            @varname(ratings.S3.rating),
            @varname(symptoms.downstream_values),
        ])
        @test size(downstream_values[@varname(symptoms.downstream_values)]) == (20, 1)
        @test vec(downstream_values[@varname(symptoms.downstream_values)]) ==
            vec(variables[@varname(symptoms.slope)])
        @test first(downstream_values[@varname(ratings.S3.rating)]) == ratings[5:8]
    end

    @testset "A copy for a new table keeps the levels of the model, so its rows get what was estimated for their levels" begin
        model = with_downstream(
            RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:expected_reward, Normal(0, 2)),
                    CategoricalPredictor(:participant, Normal(0, 1)),
                    VaryingEffects(:id, Intercept(Exponential(1)));
                    name=:rating,
                    transformation=normal_family,
                ),
                ;
                impute_missing_data=false,
            ),
        )
        regression_values = Dict(
            @varname(downstream_model.rating.coef) =>
                (; intercept=0.1, expected_reward=1.5, participant_P2=0.4),
            @varname(downstream_model.rating.id.intercept.sd) => 0.8,
            @varname(downstream_model.rating.id.intercept.deviation_z) => [0.3, -0.5, 0.2],
            @varname(downstream_model.rating.family) => (; sd=0.5),
        )
        log_density_of_regression =
            logpdf(Normal(0, 1), 0.1) +
            logpdf(Normal(0, 2), 1.5) +
            logpdf(Normal(0, 1), 0.4) +
            logpdf(Exponential(1), 0.8) +
            sum(logpdf.(Normal(), [0.3, -0.5, 0.2])) +
            logpdf(Exponential(1), 0.5)

        #The second session alone, of P2: a table with one participant, who is the second level of the model, and
        #with one session, which is the second level of the varying effects
        rows = [4, 5]
        other_table = map(column -> column[rows], RATING_TABLE)
        copy = condition_sessions(model, other_table)
        values = merge(
            regression_values,
            Dict(
                @varname(parameters_model.learning_rate.sessions[2]) => 0.3,
                @varname(parameters_model.inverse_temperature.sessions[2]) => 2.0,
            ),
        )
        @test Set(keys(rand(Xoshiro(1), copy))) == Set(keys(values))
        expected_rewards = session_by_hand(
            other_table.reward, other_table.choice, 0.3, 1.0, EnvironmentStarts()
        )[2]
        means = [0.1 + 1.5 * expected_rewards[t] + 0.4 + 0.8 * -0.5 for t in 1:2]
        @test logjoint(copy, values) ≈
            logpdf(Beta(2, 2), 0.3) +
              logpdf(LogNormal(0, 0.5), 2.0) +
              sessions_by_hand(other_table, [0.3], [2.0]) +
              log_density_of_regression +
              sum(logpdf.(Normal.(means, 0.5), other_table.rating))

        #A session that the model doesn't have is a level of the varying effects that it doesn't have, whose deviation
        #is a variable of its own
        with_new_session = merge(other_table, (; id=fill("S9", 2)))
        copy_with_new = @test_logs (
            :info,
            r"^The table has 1 level of the varying effects id that the model doesn't have: S9",
        ) match_mode = :any condition_sessions(model, with_new_session)
        values_with_new = merge(
            regression_values,
            Dict(
                @varname(parameters_model.learning_rate.sessions[4]) => 0.3,
                @varname(parameters_model.inverse_temperature.sessions[4]) => 2.0,
                @varname(downstream_model.rating.id.intercept.deviation_z_of_new_levels) =>
                    [1.2],
            ),
        )
        @test Set(keys(rand(Xoshiro(1), copy_with_new))) == Set(keys(values_with_new))
        means_with_new = [0.1 + 1.5 * expected_rewards[t] + 0.4 + 0.8 * 1.2 for t in 1:2]
        @test logjoint(copy_with_new, values_with_new) ≈
            logpdf(Beta(2, 2), 0.3) +
              logpdf(LogNormal(0, 0.5), 2.0) +
              sessions_by_hand(with_new_session, [0.3], [2.0]) +
              log_density_of_regression +
              logpdf(Normal(), 1.2) +
              sum(logpdf.(Normal.(means_with_new, 0.5), other_table.rating))

        #A participant that the model doesn't have is a level of a categorical predictor without a coefficient
        @test_throws ArgumentError condition_sessions(
            model, merge(other_table, (; participant=fill("P9", 2)))
        )
    end

    @testset "With impute_missing_data, a timestep without the measurement has it sampled, under the name of its session and its timestep" begin
        model = with_downstream(
            RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:expected_reward, Normal(0, 2));
                    name=:rating,
                    transformation=normal_family,
                );
                impute_missing_data=true,
            ),
        )
        #The third timestep of the first session has no rating
        imputed_rating = @varname(downstream_model.rating.sessions[1].timesteps[3].imputed)
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.rating.coef) =>
                    (; intercept=0.1, expected_reward=1.5),
                @varname(downstream_model.rating.family) => (; sd=0.5),
                imputed_rating => 0.35,
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))

        #The mean of the rating of every timestep, by hand
        expected_rewards = expected_rewards_by_hand(learning_rates)
        means = [
            0.1 + 1.5 * expected_rewards[session][timestep] for
            (session, timestep) in zip(SESSION_OF_EVERY_ROW, TIMESTEP_OF_EVERY_ROW)
        ]
        log_density_of_ratings = sum(
            logpdf.(Normal.(means[ROWS_WITH_RATING], 0.5), ratings)
        )
        #The sampled rating is a variable with the distribution of its timestep, and the others are data
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 2), 1.5) +
              logpdf(Exponential(1), 0.5) +
              logpdf(Normal(means[3], 0.5), 0.35) +
              log_density_of_ratings
        @test loglikelihood(model, values) ≈
            sessions_by_hand(RATING_TABLE, learning_rates, inverse_temperatures) +
              log_density_of_ratings
        #The model returns the rating of every timestep, with the sampled one in its place
        @test returned(model, values).downstream_values ==
            (; rating=[0.9, 0.2, 0.35, 0.4, 0.6, 0.8, 0.7, 0.1, 0.5])

        @testset "The measurements of a table without them are predicted from a fit" begin
            chain = sample(Xoshiro(5), model, Prior(), 200; progress=false)
            #A copy for the table without its ratings samples the rating of every timestep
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
            #An entry for the ratings of each session, with the value of each of its timesteps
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

            #The rating that the fit sampled has the value of each sample, and the others are sampled
            @test [rating_of_row(sample, 3) for sample in 1:200] == vec(chain[imputed_rating])

            #Each sampled rating is from the regression of its sample: with the mean and the standard deviation of its
            #sample taken out, the sampled ratings are standard normal
            coefficients = vec(chain[@varname(downstream_model.rating.coef)])
            sds = vec(chain[@varname(downstream_model.rating.family)])
            sampled_learning_rates = vec(
                chain[@varname(parameters_model.learning_rate.sessions)]
            )
            standardized = Float64[]
            for sample in eachindex(coefficients)
                rewards_of_sample = expected_rewards_by_hand(sampled_learning_rates[sample])
                for row in ROWS_WITH_RATING
                    mean_of_row =
                        coefficients[sample].intercept +
                        coefficients[sample].expected_reward *
                        rewards_of_sample[SESSION_OF_EVERY_ROW[row]][TIMESTEP_OF_EVERY_ROW[row]]
                    push!(
                        standardized,
                        (rating_of_row(sample, row) - mean_of_row) / sds[sample].sd,
                    )
                end
            end
            @test abs(mean(standardized)) < 0.1
            @test 0.9 < std(standardized) < 1.1

            #A session that the model doesn't have gets its ratings predicted too, under its number after the model's
            of_new_session = merge(
                map(column -> column[[4, 5]], without_ratings), (; id=fill("S9", 2))
            )
            copy_for_new = condition_sessions(model, of_new_session)
            @test @varname(downstream_model.rating.sessions[4].timesteps[2].imputed) in
                keys(rand(Xoshiro(1), copy_for_new))
            predictions_for_new = sampled_downstream_values(
                copy_for_new, chain; sample_new_variables=true, rng=Xoshiro(7)
            )
            @test all(
                ratings -> length(ratings) == 2,
                vec(predictions_for_new[@varname(S9.rating)]),
            )

            #Without the flag, a table without the measurement has no row for the regression
            leaving_out = full_model(
                TuringBackend(),
                sessions_info,
                IndependentParameters(FULL_PRIORS);
                downstream_model=RegressionDownstreamModel(
                    Regression(
                        Intercept(Normal(0, 1)); name=:rating, transformation=normal_family
                    ),
                    ;
                    impute_missing_data=false,
                ),
            )
            @test_throws "RegressionDownstreamModel reads the measurement rating from the column rating, which has no value for any timestep. With impute_missing_data = true, the model samples the measurement of every timestep without one, as a prediction of it." condition_sessions(
                leaving_out, without_ratings
            )

            #It takes a full model and a FlexiChain
            @test_throws "sampled_downstream_values(model, chain) takes a model made by full_model" sampled_downstream_values(
                multiple_sessions_model(TuringBackend(), sessions_info, (;)),
                chain;
                sample_new_variables=true,
            )
        end
    end

    @testset "With drop_missing_predictor_rows = true, a timestep without a value of a predictor has no row, without a message" begin
        #The age is missing in the fourth row, the first timestep of the second session
        sessions_without_an_age = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            merge(RATING_TABLE, (; age=[20, 20, 20, missing, 30, 40, 40, 40, 40])),
        )
        model = @test_logs (:warn, r"^The downstream model") full_model(
            TuringBackend(),
            sessions_without_an_age,
            IndependentParameters(FULL_PRIORS);
            downstream_model=RegressionDownstreamModel(
                Regression(
                    ContinuousPredictor(:expected_reward, Normal(0, 2)),
                    ContinuousPredictor(:age, Normal(0, 0.1));
                    name=:rating,
                    transformation=normal_family,
                );
                impute_missing_data=false,
                drop_missing_predictor_rows=true,
            ),
        )
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.rating.coef) => (; expected_reward=1.5, age=0.01),
                @varname(downstream_model.rating.family) => (; sd=0.5),
            ),
        )
        #The seven rows that have a rating and an age
        rows = [1, 2, 5, 6, 7, 8, 9]
        expected_rewards = expected_rewards_by_hand(learning_rates)
        means = [
            1.5 * expected_rewards[SESSION_OF_EVERY_ROW[row]][TIMESTEP_OF_EVERY_ROW[row]] +
            0.01 * RATING_TABLE.age[row] for row in rows
        ]
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 2), 1.5) +
              logpdf(Normal(0, 0.1), 0.01) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), RATING_TABLE.rating[rows]))
        @test returned(model, values).downstream_values ==
            (; rating=RATING_TABLE.rating[rows])
    end

    @testset "A regression with a row for each session regresses a measurement of the sessions on their parameters and on what their states come to" begin
        #The symptoms of each session, which the second session lacks
        sessions_with_symptoms = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            merge(
                RATING_TABLE,
                (; symptoms=[3.0, 3.0, 3.0, missing, missing, 7.0, 7.0, 7.0, 7.0]),
            ),
        )
        last_of_each(trajectories) = map(last, trajectories)
        symptoms = Regression(
            Intercept(Normal(0, 1)),
            ContinuousPredictor(:learning_rate, Normal(0, 1)),
            ContinuousPredictor(:expected_reward, Normal(0, 2); preprocessing=last_of_each),
            ContinuousPredictor(:age, Normal(0, 0.1));
            name=:symptoms,
            transformation=normal_family,
        )
        model = @test_logs (:warn, r"^The downstream model") full_model(
            TuringBackend(),
            sessions_with_symptoms,
            IndependentParameters(FULL_PRIORS);
            downstream_model=RegressionDownstreamModel(;
                impute_missing_data=false, per_session=symptoms
            ),
        )
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.symptoms.coef) =>
                    (; intercept=0.1, learning_rate=-0.4, expected_reward=1.5, age=0.01),
                @varname(downstream_model.symptoms.family) => (; sd=0.5),
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))

        #The mean of the symptoms of the first and the third session, by hand: the learning rate of the session, its
        #expected reward after its last timestep, and its age
        expected_rewards = expected_rewards_by_hand(learning_rates)
        means = [
            0.1 - 0.4 * learning_rates[session] +
            1.5 * last(expected_rewards[session]) +
            0.01 * age for (session, age) in ((1, 20), (3, 40))
        ]
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 1), -0.4) +
              logpdf(Normal(0, 2), 1.5) +
              logpdf(Normal(0, 0.1), 0.01) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), [3.0, 7.0]))
        @test returned(model, values).downstream_values == (; symptoms=[3.0, 7.0])

        #The symptoms that the data has are one variable, named sessions, since the regression has a row for each session
        prior_chain = sample(Xoshiro(2), model, Prior(), 2; progress=false)
        @test "downstream_model.symptoms.sessions" in string.(
            collect(
                Turing.FlexiChains.parameters(pointwise_loglikelihoods(model, prior_chain))
            ),
        )

        #Beside a regression with a row for each timestep, and with the measurements sampled, the session without
        #symptoms has them in a variable that is named after it, as the timestep without a rating has its rating
        with_both = @test_logs (:warn, r"^The downstream model") full_model(
            TuringBackend(),
            sessions_with_symptoms,
            IndependentParameters(FULL_PRIORS);
            downstream_model=RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)); name=:rating, transformation=normal_family
                );
                per_session=symptoms,
                impute_missing_data=true,
            ),
        )
        names_of_both = keys(rand(Xoshiro(1), with_both))
        @test @varname(downstream_model.symptoms.sessions[2].imputed) in names_of_both
        @test @varname(downstream_model.rating.sessions[1].timesteps[3].imputed) in
            names_of_both
        returned_by_both = returned(
            with_both,
            merge(
                values,
                Dict(
                    @varname(downstream_model.rating.coef) => (; intercept=0.3),
                    @varname(downstream_model.rating.family) => (; sd=0.2),
                    @varname(downstream_model.rating.sessions[1].timesteps[3].imputed) => 0.35,
                    @varname(downstream_model.symptoms.sessions[2].imputed) => 5.5,
                ),
            ),
        ).downstream_values
        @test returned_by_both.symptoms == [3.0, 5.5, 7.0]
        @test returned_by_both.rating == [0.9, 0.2, 0.35, 0.4, 0.6, 0.8, 0.7, 0.1, 0.5]
    end

    @testset "A categorical predictor that the sessions give has the possible values of its domain as its levels" begin
        model = @test_logs (:warn, r"^The downstream model") full_model(
            TuringBackend(),
            sessions_for_test(WithPossibleChoices(DistributionsJl()), RATING_TABLE),
            IndependentParameters(FULL_PRIORS);
            downstream_model=RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)),
                    CategoricalPredictor(:choice, Normal(0, 1));
                    name=:rating,
                    transformation=normal_family,
                ),
                ;
                impute_missing_data=false,
            ),
        )
        #The choice can be false or true, so its coefficient is that of a choice which is true
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.rating.coef) =>
                    (; intercept=0.1, choice_true=0.3),
                @varname(downstream_model.rating.family) => (; sd=0.5),
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        means = [0.1 + 0.3 * RATING_TABLE.choice[row] for row in ROWS_WITH_RATING]
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 1), 0.3) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), ratings))
    end

    @testset "A categorical predictor that the sessions give can have a preprocessing or other columns, with the levels that it is given" begin
        function with_predictor(predictor)
            return @test_logs (:warn, r"^The downstream model") full_model(
                TuringBackend(),
                sessions_for_test(WithPossibleChoices(DistributionsJl()), RATING_TABLE),
                IndependentParameters(FULL_PRIORS);
                downstream_model=RegressionDownstreamModel(
                    Regression(
                        Intercept(Normal(0, 1)),
                        predictor;
                        name=:rating,
                        transformation=normal_family,
                    );
                    impute_missing_data=false,
                ),
            )
        end
        function values_with(coefficients)
            return merge(
                session_values,
                Dict(
                    @varname(downstream_model.rating.coef) => coefficients,
                    @varname(downstream_model.rating.family) => (; sd=0.5),
                ),
            )
        end

        #A choice which is true is a level of its own after the preprocessing, so its coefficient is that of the choice
        passed_or_chose(choices) = ifelse.(choices, "chose", "passed")
        model = with_predictor(
            CategoricalPredictor(
                :choice,
                Normal(0, 1);
                preprocessing=passed_or_chose,
                levels=("passed", "chose"),
            ),
        )
        values = values_with((; intercept=0.1, choice_chose=0.3))
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        means = [0.1 + 0.3 * RATING_TABLE.choice[row] for row in ROWS_WITH_RATING]
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 1), 0.3) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), ratings))

        #The level of a timestep can be its participant and its choice, each with a coefficient but the first
        cells = Tuple(
            (; participant, choice) for participant in ("P1", "P2") for
            choice in (false, true)
        )
        model = with_predictor(
            CategoricalPredictor((:participant, :choice), Normal(0, 1); levels=cells)
        )
        values = values_with((;
            intercept=0.1,
            participant_P1__choice_true=0.3,
            participant_P2__choice_false=-0.2,
            participant_P2__choice_true=0.5,
        ))
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        coefficient_of_cell = Dict(
            ("P1", false) => 0.0,
            ("P1", true) => 0.3,
            ("P2", false) => -0.2,
            ("P2", true) => 0.5,
        )
        means = [
            0.1 +
            coefficient_of_cell[(RATING_TABLE.participant[row], RATING_TABLE.choice[row])]
            for row in ROWS_WITH_RATING
        ]
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 1), 0.1) +
              sum(logpdf.(Normal(0, 1), (0.3, -0.2, 0.5))) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), ratings))
    end

    @testset "A predictor can be what a function makes of several columns, of the table and of the sessions" begin
        #How far the reward of a timestep is from the expected reward after it
        surprise(rewards, expected_rewards) = abs.(rewards .- expected_rewards)
        model = with_downstream(
            RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(
                        (:reward, :expected_reward),
                        Normal(0, 1);
                        name=:surprise,
                        preprocessing=surprise,
                    );
                    name=:rating,
                    transformation=normal_family,
                ),
                ;
                impute_missing_data=false,
            ),
        )
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.rating.coef) => (; intercept=0.1, surprise=0.7),
                @varname(downstream_model.rating.family) => (; sd=0.5),
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        expected_rewards = expected_rewards_by_hand(learning_rates)
        means = map(
            ROWS_WITH_RATING, SESSION_OF_RATING, TIMESTEP_OF_RATING
        ) do row, session, timestep
            return 0.1 +
                   0.7 * abs(RATING_TABLE.reward[row] - expected_rewards[session][timestep])
        end
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 1), 0.7) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), ratings))
    end

    @testset "The state of a submodel is read through the state that has the submodel's name, with a preprocessing" begin
        #The model with submodels has the expected reward in the state of its perception
        sessions_with_submodels = sessions_for_test(
            WithSubmodels(DistributionsJl()), RATING_TABLE
        )
        expected_reward_of(states) = map(state -> state.expected_reward, states)
        model = @test_logs (:warn, r"^The downstream model") full_model(
            TuringBackend(),
            sessions_with_submodels,
            IndependentParameters(FULL_PRIORS);
            downstream_model=RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(
                        :perception,
                        Normal(0, 2);
                        name=:expected_reward,
                        preprocessing=expected_reward_of,
                    );
                    name=:rating,
                    transformation=normal_family,
                ),
                ;
                impute_missing_data=false,
            ),
        )
        values = merge(
            session_values,
            Dict(
                @varname(downstream_model.rating.coef) =>
                    (; intercept=0.1, expected_reward=1.5),
                @varname(downstream_model.rating.family) => (; sd=0.5),
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))

        #The regression is on the expected rewards that the sessions saved, beside the density of the model without it
        saved = returned(model, values).saved_trajectories
        means = [
            0.1 + 1.5 * saved[session].states[timestep].perception.expected_reward for
            (session, timestep) in zip(SESSION_OF_RATING, TIMESTEP_OF_RATING)
        ]
        without_downstream = full_model(
            TuringBackend(), sessions_with_submodels, IndependentParameters(FULL_PRIORS)
        )
        @test logjoint(model, values) ≈
            logjoint(without_downstream, session_values) +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 2), 1.5) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means, 0.5), ratings))
    end

    @testset "A state and a parameter of the environment model are predictors, named with the prefix environment__, and the sessions run their environment for them" begin
        #The level of the environment rises with every choice of true that it receives, by a parameter of each session, and the rewards are scored around it. The symptoms of each session are in a regression with a row for each session, which the second session lacks
        table = merge(
            RATING_TABLE, (; symptoms=[3.0, 3.0, 3.0, missing, missing, 7.0, 7.0, 7.0, 7.0])
        )
        sessions = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            table;
            environment=RewardsAroundRisingLevel(),
        )
        #No value of the data is missing, so the sessions alone leave their environment out
        @test !any(session -> session.includes_environment, sessions.sessions)
        last_of_each(trajectories) = map(last, trajectories)
        model = @test_logs (
            :warn,
            r"^The downstream model, a RegressionDownstreamModel, reads trajectories that the sessions weren't made to save, so the sessions of the full model save them too: of the environment model, the states level\.",
        ) full_model(
            TuringBackend(),
            sessions,
            IndependentParameters(merge(FULL_PRIORS, (; environment__rise=Normal(0, 1))));
            downstream_model=RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:environment__level, Normal(0, 2)),
                    ContinuousPredictor(:environment__rise, Normal(0, 1));
                    name=:rating,
                    transformation=normal_family,
                );
                impute_missing_data=false,
                per_session=Regression(
                    ContinuousPredictor(:environment__rise, Normal(0, 1)),
                    ContinuousPredictor(
                        :environment__level, Normal(0, 2); preprocessing=last_of_each
                    );
                    name=:symptoms,
                    transformation=normal_family,
                ),
            ),
        )
        rises = [0.5, -0.3, 0.8]
        values = merge(
            session_values,
            Dict(
                @varname(parameters_model.environment__rise.sessions) => rises,
                @varname(downstream_model.rating.coef) =>
                    (; intercept=0.1, environment__level=1.5, environment__rise=-0.4),
                @varname(downstream_model.rating.family) => (; sd=0.5),
                @varname(downstream_model.symptoms.coef) =>
                    (; environment__rise=0.7, environment__level=-0.2),
                @varname(downstream_model.symptoms.family) => (; sd=0.3),
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))

        #The level after each timestep of every session, by hand, when the environment starts
        levels = map(enumerate(unique(table.id))) do (session, id)
            return levels_by_hand(
                table.choice[findall(==(id), table.id)], rises[session], EnvironmentStarts()
            )
        end
        level_of_rows = reduce(vcat, levels)
        #The mean of the rating of each timestep that has one: the level after the timestep, and the rise of its session
        means_of_ratings = map(SESSION_OF_RATING, TIMESTEP_OF_RATING) do session, timestep
            return 0.1 + 1.5 * levels[session][timestep] - 0.4 * rises[session]
        end
        #The mean of the symptoms of the first and the third session: the rise of the session, and its level after its last timestep
        means_of_symptoms = [
            0.7 * rises[session] - 0.2 * last(levels[session]) for session in (1, 3)
        ]
        @test logjoint(model, values) ≈
            log_density_of_sessions +
              sum(logpdf.(Normal(0, 1), rises)) +
              sum(logpdf.(Normal.(level_of_rows, 1.0), table.reward)) +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 2), 1.5) +
              logpdf(Normal(0, 1), -0.4) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(means_of_ratings, 0.5), ratings)) +
              logpdf(Normal(0, 1), 0.7) +
              logpdf(Normal(0, 2), -0.2) +
              logpdf(Exponential(1), 0.3) +
              sum(logpdf.(Normal.(means_of_symptoms, 0.3), [3.0, 7.0]))
        @test returned(model, values).downstream_values ==
            (; rating=ratings, symptoms=[3.0, 7.0])
    end

    @testset "One that wasn't prepared is an error when its model is made" begin
        @test_throws "A RegressionDownstreamModel must be prepared for the sessions with CognitiveModeling.prepare_downstream_model(downstream_model, sessions_info) before turing_downstream_model makes its Turing.jl model, as full_model does." CognitiveModeling.turing_downstream_model(
            RegressionDownstreamModel(
                Regression(
                    Intercept(Normal(0, 1)); name=:rating, transformation=normal_family
                ),
                ;
                impute_missing_data=false,
            ),
            sessions_info,
            ParametersModelOutput((; learning_rate=learning_rates)),
            nothing,
        )
    end
end
