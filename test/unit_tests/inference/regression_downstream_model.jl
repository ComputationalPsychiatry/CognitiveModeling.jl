#A model that says the values which its state, its choice and its parameter can take
struct SwitchesStrategy <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::SwitchesStrategy)
    return ModelAttributes(;
        parameters=:mode, states=:strategy, inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.state_domains(::SwitchesStrategy)
    return (; strategy=Domain(; possible_values=(:explore, :exploit, :rest)))
end
function CognitiveModeling.output_domains(::SwitchesStrategy)
    return (; choice=Domain(; possible_values=(true, false)))
end
function CognitiveModeling.parameter_domains(::SwitchesStrategy)
    return (; mode=Domain(; possible_values=1:3))
end

@testset "RegressionDownstreamModel" begin
    #The counter has the parameter probability, the state n_timesteps, the observation reward and the action choice. The four
    #sessions of GROUPS_TABLE have six timesteps, with a rating on every one but the second, and a confidence on the first three
    table = merge(
        GROUPS_TABLE,
        (;
            rating=[0.9, missing, 0.4, 0.6, 0.8, 0.7],
            confidence=[1.0, 2.0, 3.0, -1.0, -1.0, -1.0],
        ),
    )
    sessions_info = grouped_sessions(table)
    #Pair stands in for a distribution, with first for the outcome of the regression and second for its other parameter
    family = DistributionFamily(Pair, (; first=RegressionOutcome(), second=5))
    rating = Regression(
        Intercept(1),
        ContinuousPredictor(:n_timesteps, 2),
        ContinuousPredictor(:wave, 3),
        CategoricalPredictor(:diagnosis, 4);
        name=:rating,
        transformation=family,
    )

    @testset "It keeps a regression for each measurement, named after the measurement, with the defaults of its terms" begin
        downstream_model = RegressionDownstreamModel(rating)
        @test downstream_model isa AbstractDownstreamModel
        @test keys(downstream_model.regressions.parameters) === (:rating,)
        @test downstream_model.units === nothing
        #The regressions can be given under their names, and terms without a prior take the default ones
        with_defaults = RegressionDownstreamModel(
            (;
                rating=Regression(
                    Intercept(), ContinuousPredictor(:n_timesteps); transformation=family
                ),
            );
            default_priors=DefaultRegressionPriors(; intercept=1, continuous_predictor=2),
        )
        terms = with_defaults.regressions.parameters.rating.terms
        @test terms.intercept.prior === 1 && terms.n_timesteps.prior === 2

        #A regression gives the distribution of its measurement, so its transformation is a family
        @test_throws "The regression of rating in a RegressionDownstreamModel gives the distribution of a measurement, so its transformation is a DistributionFamily, such as DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))) for a normal distribution around the outcome of the regression, but it is exp." RegressionDownstreamModel(
            Regression(Intercept(1); name=:rating, transformation=exp)
        )
        @test_throws "A RegressionDownstreamModel takes one Regression for each measurement, but for rating it was given a CombinedRegressions." RegressionDownstreamModel((;
            rating=CombinedRegressions((;
                mean=Regression(Intercept(1)), sd=Regression(Intercept(2))
            )),
        ))
        @test_throws "A RegressionDownstreamModel takes one Regression for each measurement, but for rating it was given a Tuple." RegressionDownstreamModel((;
            rating=(rating, rating),
        ))
    end

    @testset "Its errors name it and its measurements" begin
        #A regression with a name of its own is given under that name
        @test_throws "RegressionDownstreamModel was given the regression of rating for the measurement confidence. The name of a Regression, which the left-hand side of a formula gives, must be the name it is given under." RegressionDownstreamModel(
            (; confidence=rating,); impute_missing_data=false
        )
        #Without the names of the measurements, each regression has a name, and each measurement one regression
        @test_throws "RegressionDownstreamModel was given a Regression without a name. Give it under the name of its measurement in a NamedTuple, as in (; rating = Regression(Intercept(Normal(0, 1)); transformation = DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))))), or give it the name itself, as in name = :rating, or by the left-hand side of a formula." RegressionDownstreamModel(
            rating,
            Regression(Intercept(1); transformation=family);
            impute_missing_data=false,
        )
        @test_throws "RegressionDownstreamModel was given more than one regression of rating. Each measurement has one regression." RegressionDownstreamModel(
            rating, rating; impute_missing_data=false
        )
        @test_throws "RegressionDownstreamModel was given more than one regression of rating. Each measurement has one regression." RegressionDownstreamModel(
            rating,
            Regression(Intercept(1); name=(:confidence, :rating), transformation=family),
            ;
            impute_missing_data=false,
        )

        #A regression with several names stands for one of each measurement, with the same terms
        of_two = RegressionDownstreamModel(
            Regression(
                Intercept(1),
                ContinuousPredictor(:wave, 2);
                name=(:rating, :confidence),
                transformation=family,
            ),
            ;
            impute_missing_data=false,
        )
        @test keys(of_two.regressions.parameters) === (:rating, :confidence)
        @test of_two.regressions.parameters.confidence.terms.wave.prior === 2

        #The priors and their defaults are those of the downstream model
        @test_throws "The term wave of the regression of rating has no prior. Give it one, as in ContinuousPredictor(:age, Normal(0, 1)), or give default_priors = DefaultRegressionPriors(; continuous_predictor = Normal(0, 1)) to the RegressionDownstreamModel, or to the Regression, for every term of its kind without one." RegressionDownstreamModel(
            Regression(ContinuousPredictor(:wave); name=:rating, transformation=family);
            impute_missing_data=false,
        )
        @test_throws "The term intercept of the varying effects id of the regression of rating has no prior. Give it the prior of the standard deviation of its deviations, as in Intercept(Exponential(1)), or give default_priors = DefaultRegressionPriors(; varying_intercept = Exponential(1)) to the RegressionDownstreamModel, or to the Regression, for every term of its kind without one." RegressionDownstreamModel(
            Regression(
                Intercept(1),
                VaryingEffects(:id, Intercept());
                name=:rating,
                transformation=family,
            ),
            ;
            impute_missing_data=false,
        )
        @test_throws "so their default prior is given to the RegressionDownstreamModel, as in default_priors = DefaultRegressionPriors(; correlation = LKJCholeskyPrior(1.0))" RegressionDownstreamModel(
            Regression(
                Intercept(1);
                name=:rating,
                transformation=family,
                default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(1.0)),
            ),
            ;
            impute_missing_data=false,
        )

        #Varying effects with several coefficients need the prior of their correlations when the model is prepared
        uncorrelated = RegressionDownstreamModel(
            Regression(
                Intercept(1),
                VaryingEffects(:id, Intercept(2), ContinuousPredictor(:n_timesteps, 3));
                name=:rating,
                transformation=family,
            ),
            ;
            impute_missing_data=false,
        )
        @test_throws "The varying effects id have the coefficients rating.intercept, rating.n_timesteps, whose deviations can be correlated, but no prior of their correlations is given. Give the RegressionDownstreamModel default_priors = DefaultRegressionPriors(; correlation = LKJCholeskyPrior(1.0)) for all varying effects, or correlation_priors = (; id = LKJCholeskyPrior(1.0)) for these, or nothing in either for independent deviations." CognitiveModeling.prepare_downstream_model(
            uncorrelated, sessions_info
        )
    end

    @testset "The sessions save the states, the observations and the actions that its predictors are" begin
        downstream_model = RegressionDownstreamModel(
            rating,
            Regression(
                ContinuousPredictor(:choice, 1),
                ContinuousPredictor(:reward, 2),
                ContinuousPredictor(:probability, 3);
                name=:confidence,
                transformation=family,
            ),
        )
        to_save = CognitiveModeling.trajectories_to_save(downstream_model, sessions_info)
        @test to_save.save_cognitive_trajectories === SaveTrajectories(;
            states=:n_timesteps,
            inputs=:reward,
            outputs=:choice,
            save_initial_timestep=false,
        )
        @test to_save.save_environment_trajectories === SaveTrajectories()
        #Predictors from the table alone need nothing of the sessions
        only_table = RegressionDownstreamModel(
            Regression(ContinuousPredictor(:wave, 3); name=:rating, transformation=family)
        )
        @test CognitiveModeling.trajectories_to_save(only_table, sessions_info).save_cognitive_trajectories ===
            SaveTrajectories(; save_initial_timestep=false)
    end

    @testset "It is prepared with a row for each timestep that has the measurement, whose values its family has as data" begin
        #By default a warning says how many timesteps have no rating, and with impute_missing_data = false nothing is said
        warning = "RegressionDownstreamModel has no value of the measurement rating, from the column rating, for 1 of the 6 timesteps, which are left out of its regression. Set impute_missing_data = false to leave them out without this warning, or true to sample the measurement of each of them."
        prepared = @test_logs (:warn, warning) CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(rating), sessions_info
        )
        @test_logs CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(rating; impute_missing_data=false), sessions_info
        )
        #The second timestep of the first session has no rating, so the regression has the five others
        @test prepared.units.rating == (;
            session_of_each_unit=[1, 2, 2, 3, 4], timestep_of_each_unit=[1, 1, 2, 1, 1]
        )
        design = prepared.regressions.designs.rating
        @test design.design_columns.intercept == ones(5)
        @test design.design_columns.wave == [1.0, 1.0, 1.0, 1.0, 1.0]
        @test design.design_columns.diagnosis_control == [0.0, 1.0, 1.0, 0.0, 1.0]
        @test design.design_columns.n_timesteps === CognitiveModeling.FunctionOfColumns(
            (
                CognitiveModeling.ColumnFromSessions(
                    CognitiveModeling.StateKind(), :n_timesteps
                ),
            ),
            identity,
            :n_timesteps,
        )
        prepared_family = prepared.regressions.parameters.rating.transformation
        @test prepared_family.data === :rating
        @test prepared_family.data_values == [0.9, 0.4, 0.6, 0.8, 0.7]
        @test prepared_family.data_values isa Vector{Float64}
        @test prepared.regressions.correlations === (;)

        #The measurement can be another column than the one of the regression's name, with its own values that stand for a missing one, or a vector with a value for every timestep
        from_column = CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                Regression(
                    Intercept(1);
                    name=:rating,
                    transformation=DistributionFamily(
                        Pair,
                        (; first=RegressionOutcome(), second=5);
                        data=:confidence,
                        missing_data_values=-1.0,
                    ),
                ),
                ;
                impute_missing_data=false,
            ),
            sessions_info,
        )
        @test from_column.units.rating.session_of_each_unit == [1, 1, 2]
        @test from_column.regressions.parameters.rating.transformation.data_values ==
            [1.0, 2.0, 3.0]
        from_vector = CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                Regression(
                    Intercept(1);
                    name=:rating,
                    transformation=DistributionFamily(
                        Pair,
                        (; first=RegressionOutcome(), second=5);
                        data=[missing, 2.0, missing, 4.0, 5.0, missing],
                    ),
                ),
                ;
                impute_missing_data=false,
            ),
            sessions_info,
        )
        @test from_vector.units.rating ==
            (; session_of_each_unit=[1, 2, 3], timestep_of_each_unit=[2, 2, 1])
        @test from_vector.regressions.parameters.rating.transformation.data_values ==
            [2.0, 4.0, 5.0]

        #A measurement without any value, a vector of another length than the timesteps, and a column that the table doesn't have
        @test_throws "RegressionDownstreamModel reads the measurement rating from the column rating, which has no value for any timestep." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(rating; impute_missing_data=false),
            grouped_sessions(merge(table, (; rating=fill(missing, 6)))),
        )
        @test_throws "RegressionDownstreamModel was given the measurement rating as a vector of 2 values, but there are 6 timesteps." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                Regression(
                    Intercept(1);
                    name=:rating,
                    transformation=DistributionFamily(
                        Pair, (; first=RegressionOutcome(), second=5); data=[1.0, 2.0]
                    ),
                ),
                ;
                impute_missing_data=false,
            ),
            sessions_info,
        )
        @test_throws "RegressionDownstreamModel reads the measurement symptoms from the column symptoms, which the table that the sessions were split from doesn't have: its columns are (:id, :diagnosis, :site, :wave, :outcome, :choice, :rating, :confidence). A table that the measurement is predicted for has the column with a value that stands for a missing one in every row, one of (missing,), and a model with impute_missing_data = true samples the measurement of every timestep." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                Regression(Intercept(1); name=:symptoms, transformation=family);
                impute_missing_data=false,
            ),
            sessions_info,
        )
    end

    @testset "With impute_missing_data, every timestep has a row, and a missing measurement is sampled" begin
        imputing = RegressionDownstreamModel(rating; impute_missing_data=true)
        @test imputing.impute_missing_data
        @test RegressionDownstreamModel(rating).impute_missing_data === nothing
        prepared = CognitiveModeling.prepare_downstream_model(imputing, sessions_info)
        @test prepared.impute_missing_data
        @test prepared.units.rating == (;
            session_of_each_unit=[1, 1, 2, 2, 3, 4],
            timestep_of_each_unit=[1, 2, 1, 2, 1, 1],
        )
        @test prepared.regressions.designs.rating.design_columns.wave ==
            [1.0, 2.0, 1.0, 1.0, 1.0, 1.0]

        #The family has the value of every timestep, with the marker where it is missing, and those that it is conditioned on
        prepared_family = prepared.regressions.parameters.rating.transformation
        @test prepared_family.data_values isa CognitiveModeling.DataColumn
        @test prepared_family.data_values[2] === ImputedValue()
        @test prepared_family.values_in_data == [0.9, 0.4, 0.6, 0.8, 0.7]
        @test prepared_family.sessions_with_data == [1, 3, 4, 5, 6]
        @test prepared_family.sessions_without_data == [2]

        #The values that it samples are named after the session and the timestep of each
        numbers = prepared_family.session_numbers
        @test numbers isa CognitiveModeling.SessionAndTimestepNumbers
        @test numbers.session_numbers == [1, 1, 2, 2, 3, 4]
        @test numbers.timesteps == [1, 2, 1, 2, 1, 1]
        @test_throws "Each value has the number of a session and of a timestep, but 2 sessions and 1 timesteps were given." CognitiveModeling.SessionAndTimestepNumbers(
            [1, 2], [1]
        )

        #A measurement without a value for any timestep has every one sampled, and nothing to be conditioned on, whether
        #its column can hold values or not
        for ratings in (fill(missing, 6), Union{Missing,Float64}[missing for _ in 1:6])
            without_values = CognitiveModeling.prepare_downstream_model(
                imputing, grouped_sessions(merge(table, (; rating=ratings)))
            )
            family_without_values =
                without_values.regressions.parameters.rating.transformation
            @test family_without_values.values_in_data === nothing
            @test family_without_values.sessions_with_data == Int[]
            @test family_without_values.sessions_without_data == 1:6
            @test without_values.units.rating.timestep_of_each_unit == [1, 2, 1, 2, 1, 1]
        end

        #When every timestep has the measurement, its values are a vector of them, as without the flag
        with_every_value = CognitiveModeling.prepare_downstream_model(
            imputing,
            grouped_sessions(merge(table, (; rating=[0.9, 0.1, 0.4, 0.6, 0.8, 0.7]))),
        )
        @test with_every_value.regressions.parameters.rating.transformation.data_values isa
            Vector{Float64}

        #The sessions of a new table have the numbers that they have in the model
        other_sessions = grouped_sessions(
            map(column -> column[[6, 3, 4]], merge(table, (; rating=fill(missing, 6))))
        )
        numbered = MultipleSessionsInfo(
            other_sessions.sessions,
            other_sessions.session_ids;
            table=other_sessions.table,
            session_rows=other_sessions.session_rows,
            column_settings=other_sessions.column_settings,
            session_numbers=CognitiveModeling.PreviousModelSessionNumbers(
                [4, 2], sessions_info.session_ids
            ),
        )
        of_other_table = CognitiveModeling.prepare_downstream_model(
            imputing, numbered, prepared
        )
        numbers_of_other_table =
            of_other_table.regressions.parameters.rating.transformation.session_numbers
        @test numbers_of_other_table.session_numbers == [4, 2, 2]
        @test numbers_of_other_table.timesteps == [1, 1, 2]
    end

    @testset "A row without a value of a predictor is left out, with a warning by default, without it with drop_missing_predictor_rows = true, and is an error with false" begin
        #The wave is missing in the first timestep of the second session. The models leave the timestep without a rating out, which they are told to do, so that only what is said of the predictors shows
        without_a_wave = grouped_sessions(merge(table, (; wave=[1, 2, missing, 1, 1, 1])))
        by_default = RegressionDownstreamModel(rating; impute_missing_data=false)
        @test by_default.regressions.drop_missing_predictor_rows === nothing
        prepared_by_default = @test_logs (
            :warn,
            "RegressionDownstreamModel leaves 1 of the 5 timesteps out of the regression of rating, since they have no value of a predictor: the column wave in 1 timestep. Set drop_missing_predictor_rows = true to leave them out without this warning, or false to make a missing predictor an error.",
        ) CognitiveModeling.prepare_downstream_model(by_default, without_a_wave)
        @test prepared_by_default.units.rating ==
            (; session_of_each_unit=[1, 2, 3, 4], timestep_of_each_unit=[1, 2, 1, 1])

        #With the flag false, it is an error that names the predictor, how many rows lack it and the first of them
        @test_throws "RegressionDownstreamModel predicts rating from the column wave, which is missing in 1 of the 5 timesteps that the regression has a row for, the first of them timestep 1 of the session \"S2\". A regression needs a value of every predictor in every row, and drop_missing_predictor_rows is false. With true, or by default with a warning, the rows without one are left out of the regression." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                rating; impute_missing_data=false, drop_missing_predictor_rows=false
            ),
            without_a_wave,
        )

        #With the flag true, the regression has the rows with every predictor, without a message
        dropping = RegressionDownstreamModel(
            rating; impute_missing_data=false, drop_missing_predictor_rows=true
        )
        @test dropping.regressions.drop_missing_predictor_rows === true
        prepared = @test_logs CognitiveModeling.prepare_downstream_model(
            dropping, without_a_wave
        )
        @test prepared.units.rating ==
            (; session_of_each_unit=[1, 2, 3, 4], timestep_of_each_unit=[1, 2, 1, 1])
        @test prepared.regressions.parameters.rating.transformation.data_values ==
            [0.9, 0.6, 0.8, 0.7]
        @test prepared.regressions.designs.rating.design_columns.wave == ones(4)

        #Nothing is said when every row has its predictors, and a timestep without the measurement isn't a row
        @test_logs CognitiveModeling.prepare_downstream_model(dropping, sessions_info)
        @test_logs CognitiveModeling.prepare_downstream_model(
            dropping, grouped_sessions(merge(table, (; wave=[1, missing, 1, 1, 1, 1])))
        )

        #A row without two of them is left out once, and the columns of the levels and the groups of varying effects are read too
        with_varying = RegressionDownstreamModel(
            Regression(
                ContinuousPredictor(:wave, 1),
                VaryingEffects(:id, Intercept(2); group_by=:site);
                name=:rating,
                transformation=family,
            );
            impute_missing_data=false,
        )
        without_two = grouped_sessions(
            merge(
                table,
                (; wave=[1, 2, missing, 1, 1, missing], site=[1, 1, missing, 1, 2, 2]),
            ),
        )
        prepared_without_two = @test_logs (
            :warn,
            r"^RegressionDownstreamModel leaves 2 of the 5 timesteps out of the regression of rating, since they have no value of a predictor: the column wave in 2 timesteps; the column site in 1 timestep\.",
        ) CognitiveModeling.prepare_downstream_model(with_varying, without_two)
        @test prepared_without_two.units.rating ==
            (; session_of_each_unit=[1, 2, 3], timestep_of_each_unit=[1, 2, 1])

        #An observation or an action that is missing and isn't imputed has no value either
        on_reward = Regression(
            ContinuousPredictor(:reward, 1),
            ContinuousPredictor(:n_timesteps, 2);
            name=:rating,
            transformation=family,
        )
        without_a_reward = MultipleSessionsInfo(
            SessionCounter(),
            merge(table, (; outcome=[1.0, 0.0, 1.0, missing, 0.0, 1.0]));
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            impute_missing_observations=false,
        )
        @test_throws "RegressionDownstreamModel predicts rating from the observation reward, which is missing in 1 of the 5 timesteps that the regression has a row for, the first of them timestep 2 of the session \"S2\"." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                on_reward; impute_missing_data=false, drop_missing_predictor_rows=false
            ),
            without_a_reward,
        )
        prepared_without_reward = @test_logs CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                on_reward; impute_missing_data=false, drop_missing_predictor_rows=true
            ),
            without_a_reward,
        )
        @test prepared_without_reward.units.rating ==
            (; session_of_each_unit=[1, 2, 3, 4], timestep_of_each_unit=[1, 1, 1, 1])

        #With the measurements sampled, every timestep is a row, and the one without a predictor is left out
        both = RegressionDownstreamModel(
            rating; drop_missing_predictor_rows=true, impute_missing_data=true
        )
        prepared_both = @test_logs CognitiveModeling.prepare_downstream_model(
            both, without_a_wave
        )
        @test prepared_both.units.rating.session_of_each_unit == [1, 1, 2, 3, 4]
        @test prepared_both.regressions.parameters.rating.transformation.sessions_without_data ==
            [2]

        #A regression without a row left is an error
        @test_throws "RegressionDownstreamModel has no row left for the regression of rating: each of its 5 timesteps is left out, since it has no value of a predictor." CognitiveModeling.prepare_downstream_model(
            dropping, grouped_sessions(merge(table, (; wave=fill(missing, 6))))
        )
    end

    @testset "The columns that the sessions give are read for the rows of each regression" begin
        prepared = CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                rating,
                Regression(
                    ContinuousPredictor(:probability, 1),
                    VaryingEffects(:id, Intercept(2), ContinuousPredictor(:n_timesteps, 3));
                    name=:confidence,
                    transformation=DistributionFamily(
                        Pair,
                        (; first=RegressionOutcome(), second=5);
                        missing_data_values=-1.0,
                    ),
                );
                impute_missing_data=false,
                default_priors=DefaultRegressionPriors(; correlation=nothing),
            ),
            sessions_info,
        )
        output = ParametersModelOutput((; probability=[0.1, 0.2, 0.3, 0.4]))
        trajectories_of(counts) = SessionTrajectories(
            [(; n_timesteps=count) for count in counts],
            [(;) for _ in counts],
            [(;) for _ in counts],
            (;),
            NoEnvironment(),
            NoInitialValue(),
            true,
            length(counts),
            nothing,
        )
        saved = [
            trajectories_of([1.0, 2.0]),
            trajectories_of([1.5, 2.5]),
            trajectories_of([3.0]),
            trajectories_of([4.0]),
        ]
        designs = CognitiveModeling.fill_designs(prepared, output, saved)
        #The rating has the five timesteps with a rating, and the confidence the first three timesteps
        @test designs.rating.design_columns.n_timesteps == [1.0, 1.5, 2.5, 3.0, 4.0]
        @test designs.rating.design_columns.wave == [1.0, 1.0, 1.0, 1.0, 1.0]
        @test designs.confidence.design_columns.probability == [0.1, 0.1, 0.2]
        @test designs.confidence.varying_effects.id.design_columns.n_timesteps ==
            [1.0, 2.0, 1.5]
        @test designs.confidence.varying_effects.id.levels.level_of_each_unit == [1, 1, 2]
        @test (@inferred CognitiveModeling.fill_designs(prepared, output, saved)) == designs
    end

    @testset "A full model prepares it, and its sessions save what it reads" begin
        prepared = @test_logs (
            :warn, r"^The downstream model, a RegressionDownstreamModel, reads trajectories"
        ) CognitiveModeling.prepare_full_model(
            sessions_info,
            IdenticalParameters((; probability=1));
            downstream_model=RegressionDownstreamModel(rating; impute_missing_data=false),
        )
        @test prepared.downstream_model.units.rating.session_of_each_unit == [1, 2, 2, 3, 4]
        @test first(prepared.sessions_info.sessions).save_cognitive_trajectories.states ===
            (:n_timesteps,)
        @test prepared.unprepared_downstream_model.units === nothing
    end

    @testset "Varying effects that are correlated between two regressions need the same levels in both" begin
        varying(name; settings...) = Regression(
            Intercept(1),
            VaryingEffects(:id, Intercept(2));
            name,
            transformation=DistributionFamily(
                Pair, (; first=RegressionOutcome(), second=5); settings...
            ),
        )
        correlated(table) = CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                varying(:rating),
                varying(:confidence);
                impute_missing_data=false,
                default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
            ),
            grouped_sessions(table),
        )
        #Both measurements on every timestep: the sessions are the levels of both
        prepared = correlated(merge(table, (; rating=[0.9, 0.5, 0.4, 0.6, 0.8, 0.7])))
        @test keys(prepared.regressions.correlations) === (:id,)
        @test prepared.regressions.designs.rating.varying_effects.id.correlated_rows == 1:1
        @test prepared.regressions.designs.confidence.varying_effects.id.correlated_rows ==
            2:2
        #The confidence of the last three timesteps stands for a missing one, so the confidence has no rows of S3 and S4
        @test_throws "The varying effects id are correlated between the regressions of rating, confidence in a RegressionDownstreamModel, but they don't have the same levels in each, since a level has rows with one of the measurements and none with another. Give correlation_priors = (; id = nothing) for independent deviations." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                varying(:rating),
                varying(:confidence; missing_data_values=-1.0);
                impute_missing_data=false,
                default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
            ),
            sessions_info,
        )
    end

    @testset "A regression given as per_session has a row for each session" begin
        #The symptoms of each session, which the third session lacks
        with_symptoms = merge(table, (; symptoms=[3.0, 3.0, 5.0, 5.0, missing, 7.0]))
        sessions_with_symptoms = grouped_sessions(with_symptoms)
        last_of_each(trajectories) = map(last, trajectories)
        symptoms = Regression(
            Intercept(1),
            ContinuousPredictor(:probability, 2),
            ContinuousPredictor(:n_timesteps, 3; preprocessing=last_of_each),
            ContinuousPredictor(:site, 4);
            name=:symptoms,
            transformation=family,
        )

        #It is kept after those with a row for each timestep, and the model has its name
        downstream_model = RegressionDownstreamModel(
            rating; impute_missing_data=false, per_session=symptoms
        )
        @test downstream_model.names_per_session === (:symptoms,)
        @test keys(downstream_model.regressions.parameters) === (:rating, :symptoms)
        @test RegressionDownstreamModel(rating; impute_missing_data=false).names_per_session ===
            ()
        #Several are given in a tuple, or under the names of their measurements, and a model can have only such regressions
        @test RegressionDownstreamModel(
            rating; impute_missing_data=false, per_session=(symptoms,)
        ).names_per_session === (:symptoms,)
        only_per_session = RegressionDownstreamModel(;
            impute_missing_data=false,
            per_session=(; symptoms=Regression(Intercept(1); transformation=family)),
        )
        @test only_per_session.names_per_session === (:symptoms,)
        @test keys(only_per_session.regressions.parameters) === (:symptoms,)

        #The third session has no symptoms, so the regression has the three others, with their value of each column
        prepared = CognitiveModeling.prepare_downstream_model(
            downstream_model, sessions_with_symptoms
        )
        @test prepared.units.symptoms ==
            (; session_of_each_unit=[1, 2, 4], timestep_of_each_unit=nothing)
        @test prepared.units.rating.timestep_of_each_unit == [1, 1, 2, 1, 1]
        design = prepared.regressions.designs.symptoms
        @test design.design_columns.site == [1.0, 1.0, 2.0]
        @test design.design_columns.probability === CognitiveModeling.FunctionOfColumns(
            (
                CognitiveModeling.ColumnFromSessions(
                    CognitiveModeling.ParameterKind(), :probability
                ),
            ),
            identity,
            :probability,
        )
        prepared_family = prepared.regressions.parameters.symptoms.transformation
        @test prepared_family.data_values == [3.0, 5.0, 7.0]
        #The values that it samples are named after the numbers of its sessions
        @test prepared_family.session_numbers.numbers == [1, 2, 4]

        #The columns that the sessions give have the parameter of each of its sessions, and what the preprocessing makes of
        #the values of a state over the timesteps of each
        output = ParametersModelOutput((; probability=[0.1, 0.2, 0.3, 0.4]))
        trajectories_of(counts) = SessionTrajectories(
            [(; n_timesteps=count) for count in counts],
            [(;) for _ in counts],
            [(;) for _ in counts],
            (;),
            NoEnvironment(),
            NoInitialValue(),
            true,
            length(counts),
            nothing,
        )
        saved = [
            trajectories_of([1.0, 2.0]),
            trajectories_of([1.5, 2.5]),
            trajectories_of([3.0]),
            trajectories_of([4.0]),
        ]
        designs = CognitiveModeling.fill_designs(prepared, output, saved)
        @test designs.symptoms.design_columns.probability == [0.1, 0.2, 0.4]
        @test designs.symptoms.design_columns.n_timesteps == [2.0, 2.5, 4.0]
        @test designs.rating.design_columns.n_timesteps == [1.0, 1.5, 2.5, 3.0, 4.0]

        #The sessions save the state that it reads
        @test CognitiveModeling.trajectories_to_save(
            RegressionDownstreamModel(; impute_missing_data=false, per_session=symptoms),
            sessions_with_symptoms,
        ).save_cognitive_trajectories ===
            SaveTrajectories(; states=:n_timesteps, save_initial_timestep=false)

        #With the measurements sampled, every session has a row, and the family has the session without one
        imputing = CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(; per_session=symptoms, impute_missing_data=true),
            sessions_with_symptoms,
        )
        @test imputing.units.symptoms.session_of_each_unit == [1, 2, 3, 4]
        imputing_family = imputing.regressions.parameters.symptoms.transformation
        @test imputing_family.sessions_without_data == [3]
        @test imputing_family.session_numbers.numbers == [1, 2, 3, 4]

        #The measurement can be a vector with the value of each session
        from_vector = CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(;
                impute_missing_data=false,
                per_session=Regression(
                    Intercept(1);
                    name=:symptoms,
                    transformation=DistributionFamily(
                        Pair,
                        (; first=RegressionOutcome(), second=5);
                        data=[3.0, missing, 5.0, 7.0],
                    ),
                ),
            ),
            sessions_info,
        )
        @test from_vector.units.symptoms.session_of_each_unit == [1, 3, 4]
        @test from_vector.regressions.parameters.symptoms.transformation.data_values ==
            [3.0, 5.0, 7.0]

        #A session without a value of a column, which is missing in every one of its rows, is an error, or is left out
        without_a_site = grouped_sessions(
            merge(with_symptoms, (; site=[1, 1, 1, 1, 2, missing]))
        )
        @test_throws "RegressionDownstreamModel predicts symptoms from the column site, which is missing in 1 of the 3 sessions that the regression has a row for, the first of them the session \"S4\". A regression needs a value of every predictor in every row, and drop_missing_predictor_rows is false. With true, or by default with a warning, the rows without one are left out of the regression." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(;
                per_session=symptoms,
                impute_missing_data=false,
                drop_missing_predictor_rows=false,
            ),
            without_a_site,
        )
        dropped = @test_logs CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(;
                per_session=symptoms,
                impute_missing_data=false,
                drop_missing_predictor_rows=true,
            ),
            without_a_site,
        )
        @test dropped.units.symptoms.session_of_each_unit == [1, 2]

        #A measurement of a session is one value, a measurement has one regression, and a model has a regression
        @test_throws "RegressionDownstreamModel reads the measurement symptoms of each session from the column symptoms, which has the values [3.0, 4.0] in the session \"S1\". Each session must have one value of every column that is read for the sessions." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(; impute_missing_data=false, per_session=symptoms),
            grouped_sessions(merge(table, (; symptoms=[3.0, 4.0, 5.0, 5.0, 6.0, 7.0]))),
        )
        @test_throws "RegressionDownstreamModel reads the measurement symptoms from the column symptoms, which has no value for any session. With impute_missing_data = true, the model samples the measurement of every session without one, as a prediction of it." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(; impute_missing_data=false, per_session=symptoms),
            grouped_sessions(merge(table, (; symptoms=fill(missing, 6)))),
        )
        @test_throws "RegressionDownstreamModel was given the measurement symptoms as a vector of 6 values, but there are 4 sessions. The data of a DistributionFamily in a RegressionDownstreamModel has the value of every session, in the order of the sessions." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(;
                impute_missing_data=false,
                per_session=Regression(
                    Intercept(1);
                    name=:symptoms,
                    transformation=DistributionFamily(
                        Pair, (; first=RegressionOutcome(), second=5); data=collect(1.0:6.0)
                    ),
                ),
            ),
            sessions_info,
        )
        @test_throws "RegressionDownstreamModel was given a regression of rating with a row for each timestep and another with a row for each session. Each measurement has one regression." RegressionDownstreamModel(
            rating; impute_missing_data=false, per_session=(; rating=rating)
        )
        @test_throws "A RegressionDownstreamModel needs a regression: one with a row for each timestep, given first, or one with a row for each session, given as per_session." RegressionDownstreamModel(;
            impute_missing_data=false
        )
        @test_throws "The per_session of a RegressionDownstreamModel has its regressions with a row for each session: a Regression, several in a tuple, or a NamedTuple of them under the names of their measurements, but it was given a Int64." RegressionDownstreamModel(
            rating; impute_missing_data=false, per_session=5
        )
    end

    @testset "A categorical predictor can be what the sessions give, with the possible values of its domain as its levels" begin
        sessions_of(given_table) = MultipleSessionsInfo(
            SwitchesStrategy(),
            given_table;
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        strategy_sessions = sessions_of(table)
        on_strategy = RegressionDownstreamModel(
            Regression(
                Intercept(1),
                ContinuousPredictor(:wave, 2),
                CategoricalPredictor(:strategy, 3),
                CategoricalPredictor(:choice, 4; reference_level=false),
                CategoricalPredictor(:mode, 5; coding=:effects),
                Interaction((:strategy, :wave), 6);
                name=:rating,
                transformation=family,
            ),
            ;
            impute_missing_data=false,
        )
        prepared = CognitiveModeling.prepare_downstream_model(
            on_strategy, strategy_sessions
        )
        design = prepared.regressions.designs.rating

        #The levels are the possible values in their order, and the first is the reference level unless one is given
        @test keys(design.design_columns) === (
            :intercept,
            :wave,
            :strategy_exploit,
            :strategy_rest,
            :choice_true,
            :mode_2,
            :mode_3,
            :strategy_exploit_by_wave,
            :strategy_rest_by_wave,
        )
        @test design.levels_of_predictors.strategy == [:explore, :exploit, :rest]
        @test design.reference_levels.strategy === :explore
        @test design.levels_of_predictors.choice == [true, false]
        @test design.reference_levels.choice === false
        @test design.levels_of_predictors.mode == [1, 2, 3]
        @test design.design_columns.strategy_exploit isa CognitiveModeling.FunctionOfColumns

        #The sessions save the state and the action, and the columns are made of their values when the model runs
        @test CognitiveModeling.trajectories_to_save(on_strategy, strategy_sessions).save_cognitive_trajectories ===
            SaveTrajectories(;
            states=:strategy, outputs=:choice, save_initial_timestep=false
        )
        trajectories_of(strategies, choices) = SessionTrajectories(
            [(; strategy) for strategy in strategies],
            [(;) for _ in strategies],
            [(; choice) for choice in choices],
            (;),
            NoEnvironment(),
            NoInitialValue(),
            true,
            length(strategies),
            nothing,
        )
        saved = [
            trajectories_of([:explore, :exploit], [true, false]),
            trajectories_of([:exploit, :rest], [true, true]),
            trajectories_of([:rest], [false]),
            trajectories_of([:explore], [true]),
        ]
        output = ParametersModelOutput((; mode=[1, 2, 3, 2]))
        columns =
            CognitiveModeling.fill_designs(prepared, output, saved).rating.design_columns
        #The five timesteps with a rating: the first of S1, both of S2, and those of S3 and S4
        @test columns.strategy_exploit == [0.0, 1.0, 0.0, 0.0, 0.0]
        @test columns.strategy_rest == [0.0, 0.0, 1.0, 1.0, 0.0]
        @test columns.choice_true == [1.0, 1.0, 1.0, 0.0, 1.0]
        #With effects coding, the rows of the reference level have -1 in every column
        @test columns.mode_2 == [-1.0, 1.0, 1.0, 0.0, 1.0]
        @test columns.mode_3 == [-1.0, 0.0, 0.0, 1.0, 0.0]
        @test columns.strategy_rest_by_wave == [0.0, 0.0, 1.0, 1.0, 0.0]
        @test (@inferred CognitiveModeling.fill_designs(prepared, output, saved)) isa
            NamedTuple

        #A value that isn't one of the possible values is an error when the model runs
        @test_throws "The categorical predictor strategy of a regression got the value :sleep from the sessions, which isn't one of the possible values that the cognitive model gives it, (:explore, :exploit, :rest)." CognitiveModeling.fill_designs(
            prepared,
            output,
            [trajectories_of([:sleep, :exploit], [true, false]), saved[2:4]...],
        )

        #For a new table, the levels and the reference level of the model are kept
        prepared_again = CognitiveModeling.prepare_downstream_model(
            on_strategy, sessions_of(map(column -> column[[3, 4]], table)), prepared
        )
        @test CognitiveModeling.names_from_table(prepared_again) ==
            CognitiveModeling.names_from_table(prepared)

        #A reference level that isn't a possible value is an error, which lists them
        @test_throws "The reference level of the categorical predictor strategy of rating is :sleep, which isn't one of the possible values that the cognitive model gives strategy. Its possible values are [:explore, :exploit, :rest]: give one of them as reference_level." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                Regression(
                    CategoricalPredictor(:strategy, 3; reference_level=:sleep);
                    name=:rating,
                    transformation=family,
                ),
                ;
                impute_missing_data=false,
            ),
            strategy_sessions,
        )

        #In a regression with a row for each session, a parameter is a categorical predictor, and a state isn't
        of_sessions(predictor) = CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(;
                impute_missing_data=false,
                per_session=Regression(predictor; name=:rating, transformation=family),
            ),
            sessions_of(merge(table, (; rating=[0.9, 0.9, 0.4, 0.4, 0.8, 0.7]))),
        )
        per_session = of_sessions(CategoricalPredictor(:mode, 5))
        @test CognitiveModeling.fill_designs(per_session, output, saved).rating.design_columns ==
            (; mode_2=[0.0, 1.0, 0.0, 1.0], mode_3=[0.0, 0.0, 1.0, 0.0])
        @test_throws "RegressionDownstreamModel predicts rating from strategy as a categorical predictor, but strategy is a state of the cognitive model, which has a value on every timestep of a session, where the regression has a row for each session. A categorical predictor that the sessions give is a parameter in such a regression." of_sessions(
            CategoricalPredictor(:strategy, 3)
        )

        #Its levels are known before its values, so with a preprocessing it needs them given, and without, the model must give its possible values
        @test_throws "RegressionDownstreamModel predicts rating from strategy as a categorical predictor with a preprocessing, but strategy is a state of the cognitive model, whose values are only known when the model runs, so the levels that the preprocessing makes of them aren't known when the model is made. Give them as levels: a tuple of the values that the preprocessing can return, such as levels = (\"low\", \"high\")." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                Regression(
                    CategoricalPredictor(:strategy, 3; preprocessing=reverse);
                    name=:rating,
                    transformation=family,
                ),
                ;
                impute_missing_data=false,
            ),
            strategy_sessions,
        )
        @test_throws "RegressionDownstreamModel predicts rating from n_timesteps as a categorical predictor, which is a state of the cognitive model. Without levels of its own, its levels are the possible values that the model gives it, since its values are only known when the model runs, but the model gives it no domain. Give the predictor its levels, as in levels = (:explore, :exploit), or add a method of CognitiveModeling.state_domains for the model which returns them, as in (; n_timesteps = Domain(; possible_values = (:explore, :exploit)))." CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(
                Regression(
                    CategoricalPredictor(:n_timesteps, 3);
                    name=:rating,
                    transformation=family,
                ),
                ;
                impute_missing_data=false,
            ),
            sessions_info,
        )
    end

    @testset "A categorical predictor that the sessions give can be given its levels, which it needs with a preprocessing or with other columns" begin
        strategy_sessions = MultipleSessionsInfo(
            SwitchesStrategy(),
            table;
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        with_predictor(predictor) = RegressionDownstreamModel(
            Regression(predictor; name=:rating, transformation=family);
            impute_missing_data=false,
        )
        function prepared_with(predictor)
            return CognitiveModeling.prepare_downstream_model(
                with_predictor(predictor), strategy_sessions
            )
        end
        trajectories_of(strategies) = SessionTrajectories(
            [(; strategy) for strategy in strategies],
            [(;) for _ in strategies],
            [(; choice=true) for _ in strategies],
            (;),
            NoEnvironment(),
            NoInitialValue(),
            true,
            length(strategies),
            nothing,
        )
        saved = [
            trajectories_of([:explore, :exploit]),
            trajectories_of([:exploit, :rest]),
            trajectories_of([:rest]),
            trajectories_of([:explore]),
        ]
        output = ParametersModelOutput((; mode=[1, 2, 3, 2]))
        function columns_of(prepared)
            return CognitiveModeling.fill_designs(prepared, output, saved).rating.design_columns
        end

        #Levels that are given put the possible values in another order, and the first is the reference level
        reordered = prepared_with(
            CategoricalPredictor(:strategy, 3; levels=(:rest, :explore, :exploit))
        )
        @test reordered.regressions.designs.rating.reference_levels.strategy === :rest
        #The five timesteps with a rating: the first of S1, both of S2, and those of S3 and S4
        @test columns_of(reordered) == (;
            strategy_explore=[1.0, 0.0, 0.0, 0.0, 1.0],
            strategy_exploit=[0.0, 1.0, 0.0, 0.0, 0.0],
        )
        @test_throws "The categorical predictor strategy of rating was given the levels (:explore, :exploit), but the cognitive model gives strategy, a state, the possible values (:explore, :exploit, :rest), which are the values that it can have. Give those as its levels, in any order." prepared_with(
            CategoricalPredictor(:strategy, 3; levels=(:explore, :exploit))
        )

        #With a preprocessing, the levels are what it returns for the values of every timestep when the model runs
        resting = prepared_with(
            CategoricalPredictor(
                :strategy,
                3;
                preprocessing=strategies -> strategies .== :rest,
                levels=(false, true),
            ),
        )
        @test columns_of(resting) == (; strategy_true=[0.0, 0.0, 1.0, 1.0, 0.0])
        @test (@inferred CognitiveModeling.fill_designs(resting, output, saved)) isa
            NamedTuple
        active_or_resting(strategies) =
            map(strategy -> strategy === :rest ? "resting" : "active", strategies)
        misspelled = prepared_with(
            CategoricalPredictor(
                :strategy, 3; preprocessing=active_or_resting, levels=("active", "rest")
            ),
        )
        @test_throws "The categorical predictor strategy of a regression has the level \"resting\" after its preprocessing when the model runs, which isn't one of the levels that it was given, (\"active\", \"rest\"). Its levels must have every value that its preprocessing returns." columns_of(
            misspelled
        )

        #A predictor of a column of the table and one that the sessions give has the levels that it is given, such as the combinations of their values
        cells = Tuple(
            (; diagnosis, strategy) for diagnosis in ("control", "clinical") for
            strategy in (:explore, :exploit, :rest)
        )
        by_cell = prepared_with(
            CategoricalPredictor((:diagnosis, :strategy), 7; levels=cells)
        )
        design_columns = by_cell.regressions.designs.rating.design_columns
        @test keys(design_columns) == (
            :diagnosis_control__strategy_exploit,
            :diagnosis_control__strategy_rest,
            :diagnosis_clinical__strategy_explore,
            :diagnosis_clinical__strategy_exploit,
            :diagnosis_clinical__strategy_rest,
        )
        @test design_columns.diagnosis_clinical__strategy_rest isa
            CognitiveModeling.FunctionOfColumns
        #S1 and S3 are clinical, and S4 has the reference level
        @test columns_of(by_cell) == (;
            diagnosis_control__strategy_exploit=[0.0, 1.0, 0.0, 0.0, 0.0],
            diagnosis_control__strategy_rest=[0.0, 0.0, 1.0, 0.0, 0.0],
            diagnosis_clinical__strategy_explore=[1.0, 0.0, 0.0, 0.0, 0.0],
            diagnosis_clinical__strategy_exploit=[0.0, 0.0, 0.0, 0.0, 0.0],
            diagnosis_clinical__strategy_rest=[0.0, 0.0, 0.0, 1.0, 0.0],
        )
        @test (@inferred CognitiveModeling.fill_designs(by_cell, output, saved)) isa
            NamedTuple
        #The sessions save the state that it reads
        @test CognitiveModeling.trajectories_to_save(
            with_predictor(CategoricalPredictor((:diagnosis, :strategy), 7; levels=cells)),
            strategy_sessions,
        ).save_cognitive_trajectories ===
            SaveTrajectories(; states=:strategy, save_initial_timestep=false)
        #A combination that isn't among the levels is an error when the model runs, and without levels the predictor is an error
        without_last = prepared_with(
            CategoricalPredictor((:diagnosis, :strategy), 7; levels=cells[1:5])
        )
        @test_throws "The categorical predictor diagnosis__strategy of a regression has the value (diagnosis = \"clinical\", strategy = :rest) when the model runs, which isn't one of the levels that it was given" columns_of(
            without_last
        )
        @test_throws "RegressionDownstreamModel predicts rating from diagnosis and strategy as a categorical predictor, but strategy is a state of the cognitive model, whose values are only known when the model runs, so the levels of the predictor aren't known when the model is made. Give them as levels: a tuple of the NamedTuples of the values of the columns that the predictor can have, or of the values that its preprocessing can return." prepared_with(
            CategoricalPredictor((:diagnosis, :strategy), 7)
        )
    end

    @testset "The state of one model of a selection whose selected model a fit sums out isn't a predictor" begin
        sessions_of(selection) = MultipleSessionsInfo(
            selection,
            table;
            observation_columns=:outcome,
            action_columns=:choice,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )
        counters = (; fast=SessionCounter(), slow=SessionCounter())
        on_state(state; keywords...) = RegressionDownstreamModel(
            Regression(
                ContinuousPredictor(state, 1; keywords...);
                name=:rating,
                transformation=family,
            ),
            ;
            impute_missing_data=false,
        )
        count_of(states) = map(state -> state.n_timesteps, states)

        #The sessions have the state of every model, each on the hypothesis that it is selected, and no selected model
        marginalized = sessions_of(ModelSelection(counters))
        @test_throws "RegressionDownstreamModel predicts rating from fast, the state of one of the models of a ModelSelection whose selected model the fit sums out, with MarginalizedFitting(). The sessions then run every model on the hypothesis that it is the selected one, and the fit weighs the models by their posterior probabilities, so a regression on the state of one of them would take that model to be selected in every session. Give the selection SampledFitting(), so that the fit samples the selected model, or write a downstream model of your own that mixes over the models." CognitiveModeling.prepare_downstream_model(
            on_state(:fast; preprocessing=count_of), marginalized
        )
        @test_throws "RegressionDownstreamModel predicts rating from selected_model, the selected model of a ModelSelection, but the fit sums the selected model out, with MarginalizedFitting(), so the sessions have none. The state log_model_selection_posterior has the posterior probability of each model, and with SampledFitting() the fit samples the selected model." CognitiveModeling.prepare_downstream_model(
            on_state(:selected_model), marginalized
        )
        #The posterior probability of each model is a state of the session
        probability_of_fast(states) = map(state -> exp(state.fast), states)
        @test CognitiveModeling.prepare_downstream_model(
            on_state(:log_model_selection_posterior; preprocessing=probability_of_fast),
            marginalized,
        ).units.rating.session_of_each_unit == [1, 2, 2, 3, 4]

        #A fit that samples the selected model has it, and the state of each model
        sampled = sessions_of(ModelSelection(counters, SampledFitting()))
        @test CognitiveModeling.prepare_downstream_model(
            on_state(:fast; preprocessing=count_of), sampled
        ).units.rating.session_of_each_unit == [1, 2, 2, 3, 4]
        @test CognitiveModeling.prepare_downstream_model(
            on_state(:selected_model), sampled
        ).regressions.designs.rating.design_columns.selected_model isa
            CognitiveModeling.FunctionOfColumns
    end

    @testset "A predictor can be a state or a parameter of the environment model, named with the prefix environment__, and the sessions then run their environment" begin
        #The environment counts the rewards that it gave, n_given, has a weather, whose possible values it says, and has the parameter scale. The symptoms of each session are those of a regression with a row for each session, which the third session lacks
        with_symptoms = merge(table, (; symptoms=[3.0, 3.0, 5.0, 5.0, missing, 7.0]))
        sessions_with_environment(given_table=with_symptoms; keywords...) =
            MultipleSessionsInfo(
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
        given_per_timestep(counts, numbers_given) = numbers_given ./ counts
        total_of_each(trajectories) = map(sum, trajectories)
        on_environment = RegressionDownstreamModel(
            Regression(
                Intercept(1),
                ContinuousPredictor(:environment__n_given, 2),
                ContinuousPredictor(:environment__scale, 3),
                CategoricalPredictor(:environment__weather, 4),
                ContinuousPredictor(
                    (:n_timesteps, :environment__n_given),
                    5;
                    name=:given_per_timestep,
                    preprocessing=given_per_timestep,
                );
                name=:rating,
                transformation=family,
            );
            impute_missing_data=false,
            per_session=Regression(
                ContinuousPredictor(:environment__scale, 1),
                ContinuousPredictor(:environment__n_given, 2; preprocessing=total_of_each);
                name=:symptoms,
                transformation=family,
            ),
        )
        environment_state = CognitiveModeling.OfEnvironment(CognitiveModeling.StateKind())
        environment_parameter = CognitiveModeling.OfEnvironment(
            CognitiveModeling.ParameterKind()
        )

        #The sessions save the states of the environment model that are read, under their names there, beside the state of the cognitive model. A parameter needs nothing saved
        to_save = CognitiveModeling.trajectories_to_save(on_environment, with_environment)
        @test to_save.save_cognitive_trajectories ===
            SaveTrajectories(; states=:n_timesteps, save_initial_timestep=false)
        @test to_save.save_environment_trajectories ===
            SaveTrajectories(; states=(:n_given, :weather), save_initial_timestep=false)
        only_parameter = RegressionDownstreamModel(
            Regression(
                ContinuousPredictor(:environment__scale, 3);
                name=:rating,
                transformation=family,
            ),
        )
        @test CognitiveModeling.trajectories_to_save(only_parameter, with_environment).save_environment_trajectories ===
            SaveTrajectories()

        #The design has a column to fill for each, with its kind and its name in the environment model, and the levels of the weather are its possible values
        prepared = CognitiveModeling.prepare_downstream_model(
            on_environment, with_environment
        )
        design = prepared.regressions.designs.rating
        @test keys(design.design_columns) === (
            :intercept,
            :environment__n_given,
            :environment__scale,
            :environment__weather_rain,
            :given_per_timestep,
        )
        @test design.design_columns.environment__n_given ===
            CognitiveModeling.FunctionOfColumns(
            (CognitiveModeling.ColumnFromSessions(environment_state, :n_given),),
            identity,
            :environment__n_given,
        )
        @test design.design_columns.environment__scale ===
            CognitiveModeling.FunctionOfColumns(
            (CognitiveModeling.ColumnFromSessions(environment_parameter, :scale),),
            identity,
            :environment__scale,
        )
        @test design.levels_of_predictors.environment__weather == [:sun, :rain]
        @test design.reference_levels.environment__weather === :sun

        #What the sessions gave: the parameter of the environment of each of the four sessions, and its states after each of their timesteps
        output = ParametersModelOutput((;
            probability=[0.1, 0.2, 0.3, 0.4], environment__scale=[1.5, 2.5, 3.5, 4.5]
        ))
        trajectories_of(counts, numbers_given, weathers) = SessionTrajectories(
            [(; n_timesteps=count) for count in counts],
            [(;) for _ in counts],
            [(;) for _ in counts],
            (;),
            (;
                states=[
                    (; n_given, weather) for
                    (n_given, weather) in zip(numbers_given, weathers)
                ],
                observations=[(;) for _ in counts],
                actions=[(;) for _ in counts],
                observation_distributions=[(;) for _ in counts],
            ),
            NoInitialValue(),
            true,
            length(counts),
            nothing,
        )
        saved = [
            trajectories_of([1.0, 2.0], [1.0, 1.0], [:sun, :rain]),
            trajectories_of([1.0, 2.0], [0.0, 1.0], [:rain, :sun]),
            trajectories_of([1.0], [0.0], [:rain]),
            trajectories_of([1.0], [1.0], [:sun]),
        ]
        designs = CognitiveModeling.fill_designs(prepared, output, saved)
        #The five timesteps with a rating: the first of S1, both of S2, and those of S3 and S4
        columns = designs.rating.design_columns
        @test columns.environment__n_given == [1.0, 0.0, 1.0, 0.0, 1.0]
        @test columns.environment__scale == [1.5, 2.5, 2.5, 3.5, 4.5]
        @test columns.environment__weather_rain == [0.0, 1.0, 0.0, 1.0, 0.0]
        @test columns.given_per_timestep == [1.0, 0.0, 0.5, 0.0, 1.0]
        #The three sessions with symptoms: the parameter of each, and what the preprocessing makes of the state over its timesteps
        @test designs.symptoms.design_columns.environment__scale == [1.5, 2.5, 4.5]
        @test designs.symptoms.design_columns.environment__n_given == [2.0, 1.0, 1.0]
        #The columns of the timesteps are read with types that the compiler knows
        units_of_rating = prepared.units.rating
        @test (@inferred CognitiveModeling.fill_design_columns(
            design.design_columns,
            output,
            saved,
            units_of_rating.session_of_each_unit,
            units_of_rating.timestep_of_each_unit,
        )) == columns

        #No value of the data is missing, so the sessions alone leave their environment out, and those of a full model with the regressions include it
        @test !any(session -> session.includes_environment, with_environment.sessions)
        prepared_model = @test_logs (
            :warn,
            r"^The downstream model, a RegressionDownstreamModel, reads trajectories that the sessions weren't made to save, so the sessions of the full model save them too: of the cognitive model, the states n_timesteps; of the environment model, the states n_given, weather\.",
        ) CognitiveModeling.prepare_full_model(
            with_environment,
            IndependentParameters((; probability=1, environment__scale=2));
            downstream_model=on_environment,
        )
        @test all(
            session -> session.includes_environment, prepared_model.sessions_info.sessions
        )

        #A value of the weather that isn't one of its possible values is an error when the model runs
        @test_throws "The categorical predictor environment__weather of a regression got the value :snow from the sessions, which isn't one of the possible values that the environment model gives it, (:sun, :rain)." CognitiveModeling.fill_designs(
            prepared,
            output,
            [trajectories_of([1.0, 2.0], [1.0, 1.0], [:snow, :rain]), saved[2:4]...],
        )

        #The errors about a name of the environment model say what is amiss with it
        on(predictor; keywords...) = RegressionDownstreamModel(
            Regression(predictor; name=:rating, transformation=family);
            impute_missing_data=false,
            keywords...,
        )
        prepare(predictor; sessions=with_environment) =
            CognitiveModeling.prepare_downstream_model(on(predictor), sessions)
        @test_throws ArgumentError(
            "RegressionDownstreamModel predicts rating from environment__n_given, which starts with environment__, the prefix of a state or a parameter of the environment model, but the sessions have no environment model.",
        ) prepare(ContinuousPredictor(:environment__n_given, 2); sessions=sessions_info)
        @test_throws ArgumentError(
            "RegressionDownstreamModel predicts rating from environment__choice, which starts with environment__, the prefix of a state or a parameter of the environment model, but the environment model has neither under the name choice: its states are (:n_given, :weather) and its parameters (:scale,). What the environment model receives and gives are the actions and the observations of the sessions, which are named as the cognitive model names them, without the prefix.",
        ) prepare(ContinuousPredictor(:environment__choice, 2))
        @test_throws ArgumentError(
            "RegressionDownstreamModel predicts rating from n_given, which is a state of the environment model, and is read from it with the prefix environment__, as environment__n_given.",
        ) prepare(ContinuousPredictor(:n_given, 2))
        @test_throws ArgumentError(
            "RegressionDownstreamModel predicts rating from scale, which is a parameter of the environment model, and is read from it with the prefix environment__, as environment__scale.",
        ) prepare(ContinuousPredictor(:scale, 2))

        #A state of the environment with the name of a column of the table, and one where a column of the table is needed
        with_column = sessions_with_environment(
            merge(with_symptoms, (; environment__n_given=1:6))
        )
        @test_throws ArgumentError(
            "RegressionDownstreamModel predicts rating from environment__n_given, which is both a column of the table and a state of the environment model. Rename the column of the table, so that the name says which of the two is meant.",
        ) prepare(ContinuousPredictor(:environment__n_given, 2); sessions=with_column)
        @test_throws "RegressionDownstreamModel has varying effects of rating for each value of environment__n_given, which is a state of the environment model, where a column of the table is needed." prepare(
            VaryingEffects(:environment__n_given, Intercept(2))
        )

        #A categorical predictor without levels of its own needs the possible values of the environment model, and levels that it is given must be those
        @test_throws ArgumentError(
            "RegressionDownstreamModel predicts rating from environment__n_given as a categorical predictor, which is a state of the environment model. Without levels of its own, its levels are the possible values that the model gives it, since its values are only known when the model runs, but the model gives it no domain. Give the predictor its levels, as in levels = (:explore, :exploit), or add a method of CognitiveModeling.state_domains for the model which returns them, as in (; n_given = Domain(; possible_values = (:explore, :exploit))).",
        ) prepare(CategoricalPredictor(:environment__n_given, 3))
        @test_throws ArgumentError(
            "The categorical predictor environment__weather of rating was given the levels (:sun, :snow), but the environment model gives environment__weather, a state, the possible values (:sun, :rain), which are the values that it can have. Give those as its levels, in any order.",
        ) prepare(CategoricalPredictor(:environment__weather, 3; levels=(:sun, :snow)))
        @test prepare(
            CategoricalPredictor(:environment__weather, 3; levels=(:rain, :sun))
        ).regressions.designs.rating.levels_of_predictors.environment__weather ==
            [:rain, :sun]

        #In a regression with a row for each session, a state of the environment is a vector over the timesteps, which isn't a level, and is a number only after a preprocessing
        of_sessions(predictor) = CognitiveModeling.prepare_downstream_model(
            RegressionDownstreamModel(;
                impute_missing_data=false,
                per_session=Regression(predictor; name=:symptoms, transformation=family),
            ),
            with_environment,
        )
        @test_throws "RegressionDownstreamModel predicts symptoms from environment__weather as a categorical predictor, but environment__weather is a state of the environment model, which has a value on every timestep of a session, where the regression has a row for each session. A categorical predictor that the sessions give is a parameter in such a regression." of_sessions(
            CategoricalPredictor(:environment__weather, 3)
        )
        @test_throws "The predictor environment__n_given of a regression is a state of the environment model, and needs a number for each of the 3 units of the regression, but after its preprocessing it is 3-element Vector{Vector{Float64}}." CognitiveModeling.fill_designs(
            of_sessions(ContinuousPredictor(:environment__n_given, 2)), output, saved
        )

        #The state of one model of a selection of environment models whose selected model a fit sums out isn't a predictor
        selection_of_environments = sessions_with_environment(;
            environment=ModelSelection((;
                generous=CountsGivenRewards(), stingy=CountsGivenRewards()
            )),
        )
        @test_throws "RegressionDownstreamModel predicts rating from environment__generous, the state of one of the models of a ModelSelection whose selected model the fit sums out, with MarginalizedFitting()." prepare(
            ContinuousPredictor(:environment__generous, 2);
            sessions=selection_of_environments,
        )
    end

    @testset "For the sessions of a new table, it keeps the levels of the model, and takes those that the model doesn't have" begin
        with_varying = RegressionDownstreamModel(
            Regression(
                Intercept(1),
                CategoricalPredictor(:diagnosis, 4),
                VaryingEffects(:id, Intercept(2));
                name=:rating,
                transformation=family,
            ),
            ;
            impute_missing_data=false,
        )
        prepared = CognitiveModeling.prepare_downstream_model(with_varying, sessions_info)
        design_of_previous_model = prepared.regressions.designs.rating
        @test CognitiveModeling.supports_new_tables(with_varying)

        #Two of the control sessions in the other order, and a session that the model doesn't have
        other_table = (;
            id=["S4", "S2", "S2", "S9"],
            diagnosis=fill("control", 4),
            site=[2, 1, 1, 1],
            wave=[1, 1, 1, 1],
            outcome=[1.0, 1.0, 1.0, 0.0],
            choice=[true, true, true, false],
            rating=[0.7, 0.4, 0.6, 0.5],
        )
        other_sessions = grouped_sessions(other_table)
        prepared_again = @test_logs (
            :info,
            r"^The table has 1 level of the varying effects id that the model doesn't have: S9",
        ) CognitiveModeling.prepare_downstream_model(with_varying, other_sessions, prepared)
        design = prepared_again.regressions.designs.rating

        #The levels of the diagnosis are those of the model, so every row has the coefficient of the controls
        @test design.design_columns.diagnosis_control == ones(4)
        @test design.levels_of_predictors == design_of_previous_model.levels_of_predictors
        @test design.reference_levels == design_of_previous_model.reference_levels

        #The levels of the varying effects keep their numbers of the model, and the new one comes after them
        levels = design.varying_effects.id.levels
        @test levels.level_symbol_names ==
            design_of_previous_model.varying_effects.id.levels.level_symbol_names
        @test levels.level_of_each_unit == [4, 2, 2, 5]
        @test levels.new_levels.level_symbol_names == [:S9]
        @test CognitiveModeling.names_from_table(prepared_again) ==
            CognitiveModeling.names_from_table(prepared)
        @test prepared_again.regressions.parameters.rating.transformation.data_values ==
            [0.7, 0.4, 0.6, 0.5]

        #Prepared as for any sessions, it takes its levels from the table, which are others than those of the model, and has one level of the diagnosis
        prepared_anew = @test_logs (
            :warn,
            r"^RegressionDownstreamModel predicts rating from the column diagnosis as a categorical predictor, but every",
        ) CognitiveModeling.prepare_downstream_model(with_varying, other_sessions)
        @test CognitiveModeling.names_from_table(prepared_anew) !=
            CognitiveModeling.names_from_table(prepared)
        @test prepared_anew.regressions.designs.rating.varying_effects.id.levels.level_symbol_names ==
            [:S4, :S2, :S9]
        #A model that wasn't prepared has no levels to keep
        @test_throws "A RegressionDownstreamModel is prepared for the sessions of a new table with the model as it was prepared for the sessions of the first, whose levels it keeps, but it was given one that wasn't prepared, which has no designs." CognitiveModeling.prepare_downstream_model(
            with_varying, other_sessions, with_varying
        )
    end
end
