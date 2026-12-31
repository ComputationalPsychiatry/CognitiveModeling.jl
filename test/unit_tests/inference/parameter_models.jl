#The data of four sessions as a table, with two columns that group them, and one that changes within a session
const GROUPS_TABLE = (;
    id=["S1", "S1", "S2", "S2", "S3", "S4"],
    diagnosis=["clinical", "clinical", "control", "control", "clinical", "control"],
    site=[1, 1, 1, 1, 2, 2],
    wave=[1, 2, 1, 1, 1, 1],
    outcome=[1.0, 0.0, 1.0, 1.0, 0.0, 1.0],
    choice=[true, false, true, true, false, true],
)

#The sessions of a table with the columns of GROUPS_TABLE
function grouped_sessions(table=GROUPS_TABLE)
    return MultipleSessionsInfo(
        SessionCounter(),
        table;
        observation_columns=:outcome,
        action_columns=:choice,
        session_columns=:id,
        who_starts=EnvironmentStarts(),
    )
end

#The table of GROUPS_TABLE with the age and the participant of each session: S1 and S2 are of P1, and S3 and S4 of P2
const REGRESSION_TABLE = merge(
    GROUPS_TABLE,
    (; age=[30, 30, 40, 40, 50, 60], participant=["P1", "P1", "P1", "P1", "P2", "P2"]),
)

#The sessions as the units of the regression of a parameter, as HierarchicalRegressionParameters gives them to the functions that
#build a design
function units_of(sessions_info)
    return CognitiveModeling.SessionsAsUnits(
        sessions_info, "HierarchicalRegressionParameters"
    )
end

#The regression of one parameter after a HierarchicalRegressionParameters gave its terms their default priors and settings,
#its own and the model's, which are given as keywords
function regression_with_defaults(parameter_regression; keywords...)
    return HierarchicalRegressionParameters(
        (; probability=parameter_regression); keywords...
    ).parameters.probability
end

@testset "Parameter models" begin
    @testset "The models hold their values or their priors in a NamedTuple" begin
        @test NoParameters() isa AbstractParametersModel && isbitstype(NoParameters)
        @test FixedParameters((; scale=2.0)).parameters === (; scale=2.0)
        @test SessionwiseFixedParameters((; S1=(; scale=2.0))).parameters_by_session ===
            (; S1=(; scale=2.0))
        @test IdenticalParameters((; probability=1)).priors === (; probability=1)
        @test IndependentParameters((; probability=1)).priors === (; probability=1)
        @test all(
            parameters_model -> parameters_model isa AbstractParametersModel,
            (
                FixedParameters((;)),
                SessionwiseFixedParameters((;)),
                IdenticalParameters((;)),
                IndependentParameters((;)),
                HierarchicalGroupedParameters((;)),
                HierarchicalRegressionParameters((;)),
                CompositeParameters(),
            ),
        )
        @test_throws MethodError FixedParameters([2.0])
        @test_throws MethodError SessionwiseFixedParameters([(; scale=2.0)])
        @test_throws MethodError IdenticalParameters([1, 2])
        @test_throws MethodError IndependentParameters([1, 2])
    end

    @testset "Whether a model samples is decided by its type, and one of one's own does" begin
        @test !CognitiveModeling.estimates_parameters(NoParameters())
        @test !CognitiveModeling.estimates_parameters(FixedParameters((; scale=2.0)))
        @test !CognitiveModeling.estimates_parameters(SessionwiseFixedParameters((;)))
        @test CognitiveModeling.estimates_parameters(IdenticalParameters((; probability=1)))
        @test CognitiveModeling.estimates_parameters(
            IndependentParameters((; probability=1))
        )
        @test CognitiveModeling.estimates_parameters(
            HierarchicalGroupedParameters((;
                probability=HierarchicalParameter((; mean=1, sd=2))
            )),
        )
        @test CognitiveModeling.estimates_parameters(ParametersModelOfOwn())
    end

    @testset "Each model tells which parameters it gives, and one of one's own doesn't unless it has a method" begin
        @test CognitiveModeling.parameter_names(NoParameters()) === ()
        @test CognitiveModeling.parameter_names(
            FixedParameters((; scale=2.0, offset=0.0))
        ) === (:scale, :offset)
        @test CognitiveModeling.parameter_names(
            SessionwiseFixedParameters((; S1=(; scale=2.0), S2=(; scale=3.0)))
        ) === (:scale,)
        @test CognitiveModeling.parameter_names(
            SessionwiseFixedParameters(Dict("S1" => (; scale=2.0)))
        ) === (:scale,)
        @test CognitiveModeling.parameter_names(SessionwiseFixedParameters((;))) === ()
        @test CognitiveModeling.parameter_names(
            SessionwiseFixedParameters((; scale=[2.0, 3.0], offset=[0.0, 0.1]))
        ) === (:scale, :offset)
        @test CognitiveModeling.parameter_names(IdenticalParameters((; probability=1))) ===
            (:probability,)
        @test CognitiveModeling.parameter_names(
            IndependentParameters((; probability=1, scale=2))
        ) === (:probability, :scale)
        @test CognitiveModeling.parameter_names(
            HierarchicalGroupedParameters((;
                probability=HierarchicalParameter((; mean=1, sd=2))
            )),
        ) === (:probability,)
        @test CognitiveModeling.parameter_names(ParametersModelOfOwn()) === nothing
    end

    @testset "The parameters of each session are found by its symbol name or its data identifier, and become one vector for each parameter in the order of the sessions" begin
        parameters_by_session = (;
            S2=(; scale=2.0, offset=0.1), S1=(; scale=1.0, offset=0.0)
        )
        @test CognitiveModeling.collect_parameters_in_session_order(
            parameters_by_session, ["S1", "S2"]
        ) == (; scale=[1.0, 2.0], offset=[0.0, 0.1])
        #A session from several columns is found by its symbol name, from the name and the value of each column
        @test CognitiveModeling.collect_parameters_in_session_order(
            (; id_S1__block_2=(; scale=3.0)), [(; id="S1", block=2)]
        ) == (; scale=[3.0])
        #A session without parameters, or with other parameters than the first, is an error
        @test_throws "SessionwiseFixedParameters has no parameters for the session S3. It has parameters for (:S2, :S1)." CognitiveModeling.collect_parameters_in_session_order(
            parameters_by_session, ["S1", "S3"]
        )
        @test_throws "SessionwiseFixedParameters gives the session \"S2\" the parameters (:offset,), and the first session the parameters (:scale,). Every session must have the same parameters." CognitiveModeling.collect_parameters_in_session_order(
            (; S1=(; scale=1.0), S2=(; offset=0.0)), ["S1", "S2"]
        )
        #The parameters can be in a dictionary from each session's data identifier too, of one column or of several
        @test CognitiveModeling.collect_parameters_in_session_order(
            Dict("S2" => (; scale=2.0), "S1" => (; scale=1.0)), ["S1", "S2"]
        ) == (; scale=[1.0, 2.0])
        @test CognitiveModeling.collect_parameters_in_session_order(
            Dict((; id="S1", block=2) => (; scale=3.0)), [(; id="S1", block=2)]
        ) == (; scale=[3.0])
        @test_throws "SessionwiseFixedParameters has no parameters for the session \"S3\". It has parameters for the sessions [\"S1\"]." CognitiveModeling.collect_parameters_in_session_order(
            Dict("S1" => (; scale=1.0)), ["S1", "S3"]
        )
        #Parameters that are already one vector for each parameter are kept as they are
        in_order = (; scale=[1.0, 2.0], offset=[0.0, 0.1])
        @test CognitiveModeling.collect_parameters_in_session_order(
            in_order, ["S1", "S2"]
        ) === in_order
    end

    @testset "A HierarchicalParameter keeps its settings, with the defaults of those that aren't given" begin
        priors = (; mean=1, sd=2)
        #The default normal distribution is sampled non-centered, as standard normal values, in one group, without a transformation
        default = HierarchicalParameter(priors)
        @test default.priors === priors &&
            default.distribution === nothing &&
            default.transformation === identity &&
            default.group_by === () &&
            default.centered === false
        #The columns to group by are kept as a tuple of names
        grouped = HierarchicalParameter(
            priors; transformation=exp, group_by=:diagnosis, centered=true
        )
        @test grouped.transformation === exp &&
            grouped.group_by === (:diagnosis,) &&
            grouped.centered === true
        #Any other distribution is sampled from directly
        other = HierarchicalParameter(
            (; location=1); distribution=tuple, group_by=[:diagnosis, :site]
        )
        @test other.distribution === tuple &&
            other.group_by === (:diagnosis, :site) &&
            other.centered === true
        #A distribution given as a type is kept inside a function which makes it, and a function as it is
        of_type = HierarchicalParameter(priors; distribution=Pair)
        @test of_type.distribution === CognitiveModeling.ConstructorOf{Pair}() &&
            of_type.distribution(1, 2) === (1 => 2) &&
            of_type.centered === true
        #HierarchicalGroupedParameters keeps one for each parameter, as they are given
        parameters = (; probability=default, scale=grouped, offset=other)
        @test HierarchicalGroupedParameters(parameters).parameters === parameters
    end

    @testset "The settings of each parameter are checked" begin
        priors = (; mean=1, sd=2)
        #A setting that there isn't is an unsupported keyword argument
        @test_throws MethodError HierarchicalParameter(priors; transfomation=exp)
        @test_throws "A HierarchicalParameter takes the priors of the parameters of its group-level distribution in a NamedTuple, such as (; mean = Normal(0, 1), sd = Exponential(1)), but it was given 1." HierarchicalParameter(
            1
        )
        @test_throws "A HierarchicalParameter takes the priors of the parameters of its group-level distribution in a NamedTuple" HierarchicalParameter(
            (;); transformation=exp
        )
        @test_throws "The group-level distribution of a HierarchicalParameter is a normal distribution by default, which takes two priors, of its mean and its standard deviation, but it was given the priors (:mean,)." HierarchicalParameter((;
            mean=1
        ))
        #Whether it is centered can only be chosen for the default normal distribution
        for centered in (true, false)
            @test_throws "A HierarchicalParameter was given centered = $centered, but centered only applies to the default normal distribution" HierarchicalParameter(
                priors; distribution=tuple, centered
            )
        end
        #Each parameter must be given one
        @test_throws "HierarchicalGroupedParameters takes a HierarchicalParameter for each parameter, such as HierarchicalParameter((; mean = Normal(0, 1), sd = Exponential(1)); transformation = exp), but for probability it was given (priors = (mean = 1, sd = 2),)." HierarchicalGroupedParameters((;
            probability=(; priors)
        ))
    end

    @testset "The terms of a regression keep their priors and settings, and are named after their columns, or an interaction after its predictors, unless given a name" begin
        #An intercept and predictors, with the default settings or others
        @test Intercept(1).prior === 1 && Intercept(1).name === :intercept
        @test Intercept().prior === nothing &&
            Intercept(; name=:baseline).name === :baseline
        age = ContinuousPredictor(:age, 2)
        @test age.columns === (:age,) && age.prior === 2 && age.name === :age
        years = ContinuousPredictor(:age; name=:years)
        @test years.columns === (:age,) && years.prior === nothing && years.name === :years
        #Without a coding, a categorical predictor takes the regression's default coding
        diagnosis = CategoricalPredictor(:diagnosis, 3)
        @test diagnosis.columns === (:diagnosis,) &&
            diagnosis.prior === 3 &&
            diagnosis.reference_level === nothing &&
            diagnosis.coding === nothing &&
            diagnosis.name === :diagnosis
        @test CategoricalPredictor(:diagnosis, 3; coding=:full_dummy).coding === :full_dummy
        #A predictor keeps the function that its column goes through, which changes nothing unless one is given
        @test age.preprocessing === identity && diagnosis.preprocessing === identity
        in_decades(ages) = ages ./ 10
        @test ContinuousPredictor(:age; preprocessing=in_decades).preprocessing ===
            in_decades
        @test CategoricalPredictor(:site; preprocessing=in_decades).preprocessing ===
            in_decades
        #Levels that are given are kept in a tuple, and without them a predictor has none of its own
        @test diagnosis.levels === nothing
        @test CategoricalPredictor(:diagnosis; levels=["control", "clinical"]).levels ===
            ("control", "clinical")
        #Several columns give a name like the symbol name of a session, and an interaction is named after its predictors
        cell = CategoricalPredictor(
            [:diagnosis, :site],
            3;
            reference_level=(; diagnosis="control", site=1),
            coding=:effects,
        )
        @test cell.columns === (:diagnosis, :site) &&
            cell.name === :diagnosis__site &&
            cell.reference_level == (; diagnosis="control", site=1) &&
            cell.coding === :effects
        interaction = Interaction((:age, :diagnosis), 4)
        @test interaction.predictors === (:age, :diagnosis) &&
            interaction.prior === 4 &&
            interaction.name === :age_by_diagnosis
        @test Interaction([:age, :diagnosis, :site]; name=:three_way).name === :three_way
        #A predictor can be given to an interaction itself, and names the interaction as one given by its name does
        slope_of_each_diagnosis = Interaction(
            (
                ContinuousPredictor(:age),
                CategoricalPredictor(:diagnosis; coding=:full_dummy),
            ),
            4,
        )
        @test slope_of_each_diagnosis.predictors === (
            ContinuousPredictor(:age), CategoricalPredictor(:diagnosis; coding=:full_dummy)
        )
        @test slope_of_each_diagnosis.name === :age_by_diagnosis
        @test Interaction((ContinuousPredictor(:age; name=:years), :diagnosis)).name ===
            :years_by_diagnosis
        #Varying effects keep their terms under their names, and their columns and their groups as tuples
        by_participant = VaryingEffects(
            :participant,
            Intercept(5),
            ContinuousPredictor(:age, 6);
            group_by=[:diagnosis, :site],
            centered=true,
        )
        @test by_participant.columns === (:participant,) &&
            by_participant.name === :participant
        @test by_participant.terms ===
            (; intercept=Intercept(5), age=ContinuousPredictor(:age, 6))
        @test by_participant.group_by === (:diagnosis, :site) &&
            by_participant.centered === true
        by_session = VaryingEffects((:id, :block), Intercept(5))
        @test by_session.columns === (:id, :block) &&
            by_session.name === :id__block &&
            by_session.group_by === () &&
            by_session.centered === nothing
        @test VaryingEffects(:id, Intercept(5); name=:session).name === :session
        @test VaryingEffects(:id, Intercept()).terms.intercept.prior === nothing
        #A regression keeps its terms under their names as they are given, with its default priors and settings
        own_priors = DefaultRegressionPriors(;
            intercept=7, continuous_predictor=8, interaction=9
        )
        parameter_regression = Regression(
            Intercept(),
            years,
            diagnosis,
            Interaction((:years, :diagnosis)),
            by_participant;
            transformation=exp,
            default_priors=own_priors,
        )
        @test keys(parameter_regression.terms) ===
            (:intercept, :years, :diagnosis, :years_by_diagnosis, :participant)
        @test parameter_regression.terms.intercept === Intercept() &&
            parameter_regression.terms.years === years
        @test parameter_regression.default_priors === own_priors &&
            parameter_regression.default_settings === DefaultRegressionSettings()
        @test parameter_regression.transformation === exp &&
            parameter_regression.name === nothing
        #A HierarchicalRegressionParameters gives the terms without a prior the default prior of their kind, and those without settings the default settings
        with_defaults = regression_with_defaults(parameter_regression)
        terms = with_defaults.terms
        @test terms.intercept === Intercept(7)
        @test terms.years === ContinuousPredictor(:age, 8; name=:years)
        @test terms.diagnosis === CategoricalPredictor(:diagnosis, 3; coding=:dummy) &&
            terms.years_by_diagnosis.prior === 9
        @test terms.participant === by_participant
        @test with_defaults.transformation === exp &&
            with_defaults.default_priors === own_priors
        @test Regression(Intercept(1)).transformation === identity
        @test Regression(Intercept(1); name=:probability).name === :probability
        #A transformation of any kind is kept as it is given, a family of distributions and a submodel as a function is
        for transformation in (
            DistributionFamily(Pair, (; first=RegressionOutcome(), second=2)),
            RegressionSubmodel(identity),
        )
            @test Regression(Intercept(1); transformation).transformation === transformation
        end
        #The terms of varying effects without a prior get the default prior of the standard deviation of their kind, and keep their settings
        with_varying_defaults = regression_with_defaults(
            Regression(
                VaryingEffects(
                    :participant,
                    Intercept(),
                    ContinuousPredictor(:age),
                    CategoricalPredictor(:diagnosis, 3),
                    Interaction((:age, :diagnosis));
                    group_by=:site,
                    centered=true,
                );
                default_priors=DefaultRegressionPriors(;
                    varying_intercept=5, varying_slope=6
                ),
            ),
        )
        participant = with_varying_defaults.terms.participant
        @test map(term -> term.prior, participant.terms) ===
            (; intercept=5, age=6, diagnosis=3, age_by_diagnosis=6)
        @test participant.group_by === (:site,) &&
            participant.centered === true &&
            participant.name === :participant
        #A categorical predictor that an interaction was given itself takes the default coding, and keeps a coding of its own
        with_predictors_themselves = regression_with_defaults(
            Regression(
                ContinuousPredictor(:age, 1),
                Interaction((:age, CategoricalPredictor(:diagnosis)), 2),
                Interaction((:age, CategoricalPredictor(:site; coding=:full_dummy)), 2);
                default_settings=DefaultRegressionSettings(; coding=:effects),
            ),
        )
        @test with_predictors_themselves.terms.age_by_diagnosis.predictors ===
            (:age, CategoricalPredictor(:diagnosis; coding=:effects))
        @test with_predictors_themselves.terms.age_by_site.predictors ===
            (:age, CategoricalPredictor(:site; coding=:full_dummy))
        #Default priors that aren't given are nothing
        no_defaults = DefaultRegressionPriors()
        @test all(
            isnothing,
            (
                no_defaults.intercept,
                no_defaults.continuous_predictor,
                no_defaults.categorical_predictor,
                no_defaults.interaction,
                no_defaults.varying_intercept,
                no_defaults.varying_slope,
            ),
        )
        #A HierarchicalRegressionParameters keeps one for each parameter, and has no designs until it is prepared
        parameters = (; probability=parameter_regression, scale=Regression(Intercept(1)))
        regression = HierarchicalRegressionParameters(parameters)
        @test keys(regression.parameters) === (:probability, :scale) &&
            regression.parameters.probability.terms === with_defaults.terms &&
            regression.designs === nothing
        @test regression.default_priors === DefaultRegressionPriors() &&
            regression.default_settings === DefaultRegressionSettings()
        @test CognitiveModeling.parameter_names(regression) === (:probability, :scale)
        @test CognitiveModeling.estimates_parameters(regression)
    end

    @testset "DefaultRegressionSettings give the terms without them a coding and a choice of centering, and a term's own settings win" begin
        #Settings that aren't given are nothing, and where neither the regression nor the model gives one, the coding is :dummy and the deviations non-centered
        defaults = DefaultRegressionSettings()
        @test defaults.coding === nothing && defaults.centered === nothing
        without_settings = regression_with_defaults(
            Regression(
                CategoricalPredictor(:diagnosis, 1),
                VaryingEffects(
                    :participant, Intercept(2), CategoricalPredictor(:condition, 3)
                ),
            ),
        )
        @test without_settings.terms.diagnosis.coding === :dummy &&
            without_settings.terms.participant.centered === false &&
            without_settings.terms.participant.terms.condition.coding === :dummy
        #Others are given to every term without them, also within varying effects
        settings = DefaultRegressionSettings(; coding=:effects, centered=true)
        with_settings = regression_with_defaults(
            Regression(
                CategoricalPredictor(:diagnosis, 1),
                CategoricalPredictor(:site, 1; coding=:dummy),
                VaryingEffects(
                    :participant, Intercept(2), CategoricalPredictor(:condition, 3)
                ),
                VaryingEffects(:id, Intercept(2); centered=false);
                default_settings=settings,
            ),
        )
        terms = with_settings.terms
        @test terms.diagnosis.coding === :effects && terms.site.coding === :dummy
        @test terms.participant.centered === true &&
            terms.participant.terms.condition.coding === :effects
        @test terms.id.centered === false
        #The coding without a reference level can be the default, and a predictor with a reference level then needs a coding of its own
        @test regression_with_defaults(
            Regression(
                CategoricalPredictor(:diagnosis, 1);
                default_settings=DefaultRegressionSettings(; coding=:full_dummy),
            ),
        ).terms.diagnosis.coding === :full_dummy
        @test_throws "The categorical predictor diagnosis of the regression of probability has the reference level \"control\", but it takes the coding :full_dummy from the DefaultRegressionSettings, which has a coefficient for every level and no reference level. Give the predictor a coding of its own, such as coding = :dummy." regression_with_defaults(
            Regression(
                CategoricalPredictor(:diagnosis, 1; reference_level="control");
                default_settings=DefaultRegressionSettings(; coding=:full_dummy),
            ),
        )
        @test regression_with_defaults(
            Regression(
                CategoricalPredictor(
                    :diagnosis, 1; reference_level="control", coding=:dummy
                );
                default_settings=DefaultRegressionSettings(; coding=:full_dummy),
            ),
        ).terms.diagnosis.coding === :dummy
        #The coding is checked
        @test_throws "The coding of a DefaultRegressionSettings is :dummy, where each coefficient is the difference between a level and the reference level, :effects, where each is the difference between a level and the mean of the levels, or :full_dummy, where every level has a coefficient, but it was given :sum_to_zero." DefaultRegressionSettings(;
            coding=:sum_to_zero
        )
    end

    @testset "A HierarchicalRegressionParameters gives every regression its default priors and settings, which a regression's own override field by field" begin
        model_priors = DefaultRegressionPriors(;
            intercept=1, continuous_predictor=2, varying_intercept=3
        )
        model_settings = DefaultRegressionSettings(; coding=:effects)
        terms_without_priors() = (
            Intercept(),
            ContinuousPredictor(:age),
            CategoricalPredictor(:diagnosis, 4),
            VaryingEffects(:participant, Intercept()),
        )
        own = Regression(
            terms_without_priors()...;
            default_priors=DefaultRegressionPriors(; continuous_predictor=5),
            default_settings=DefaultRegressionSettings(; centered=true),
        )
        plain = Regression(terms_without_priors()...)
        model = HierarchicalRegressionParameters(
            (; probability=own, scale=plain);
            default_priors=model_priors,
            default_settings=model_settings,
        )
        @test model.default_priors === model_priors &&
            model.default_settings === model_settings
        #The regression's own default prior where it gives one, and the model's where it gives nothing
        own_terms = model.parameters.probability.terms
        @test own_terms.intercept.prior === 1 &&
            own_terms.age.prior === 5 &&
            own_terms.participant.terms.intercept.prior === 3
        plain_terms = model.parameters.scale.terms
        @test plain_terms.intercept.prior === 1 && plain_terms.age.prior === 2
        #The same for the settings, with the coding :dummy and non-centered deviations where neither gives them
        @test own_terms.diagnosis.coding === :effects &&
            own_terms.participant.centered === true
        @test plain_terms.diagnosis.coding === :effects &&
            plain_terms.participant.centered === false
        @test HierarchicalRegressionParameters(
            (; scale=plain); default_priors=model_priors
        ).parameters.scale.terms.diagnosis.coding === :dummy
        #A term's own prior and settings win over both
        with_own = HierarchicalRegressionParameters(
            (;
                scale=Regression(
                    Intercept(9),
                    CategoricalPredictor(:diagnosis, 4; coding=:full_dummy),
                    VaryingEffects(:participant, Intercept(8); centered=true),
                )
            );
            default_priors=model_priors,
            default_settings=model_settings,
        ).parameters.scale.terms
        @test with_own.intercept.prior === 9 &&
            with_own.diagnosis.coding === :full_dummy &&
            with_own.participant.terms.intercept.prior === 8 &&
            with_own.participant.centered === true
    end

    @testset "A DistributionFamily has the parameters of its distribution in their order, with RegressionOutcome for the one that the regression gives" begin
        value_and_spread(value, spread) = (value, spread)
        family = DistributionFamily(
            value_and_spread, (; value=RegressionOutcome(), spread=2)
        )
        @test family.distribution_parameters === (; value=RegressionOutcome(), spread=2)
        @test family.priors === (; spread=2)
        @test family.distribution === value_and_spread
        #A distribution that is given as a type is kept inside a function which makes it
        from_type = DistributionFamily(Pair, (; first=1, second=RegressionOutcome()))
        @test from_type.distribution === CognitiveModeling.ConstructorOf{Pair}()
        @test from_type.priors === (; first=1)
        #Without parameters, the outcome of the regression is the only one
        only_the_outcome = DistributionFamily(tuple)
        @test only_the_outcome ===
            DistributionFamily(tuple, (; outcome=RegressionOutcome()))
        @test only_the_outcome.priors === (;)

        #The distribution of a session has the outcome of the regression in the place of RegressionOutcome, wherever it is, and the sampled values in the places of their priors, given as a NamedTuple or a tuple
        build = CognitiveModeling.build_family_distribution
        @test build(family, 0.5, (; spread=3)) === (0.5, 3)
        @test build(from_type, 0.5, (; first=3)) === (3 => 0.5)
        @test build(from_type, 0.5, (3,)) === (3 => 0.5)
        in_the_middle = DistributionFamily(
            tuple, (; before=1, value=RegressionOutcome(), after=2)
        )
        @test in_the_middle.priors === (; before=1, after=2)
        @test (@inferred build(in_the_middle, 0.5, (; before=10, after=20))) ===
            (10, 0.5, 20)
        @test build(only_the_outcome, 0.5, ()) === (0.5,)

        #What it can't take: something other than a NamedTuple of parameters, and none or several from the regression
        @test_throws "A DistributionFamily takes the parameters of its distribution in a NamedTuple, in the order in which the distribution takes them, with RegressionOutcome() for the one that the regression gives and a prior for each of the others, such as (; mean = RegressionOutcome(), sd = Exponential(1)), but it was given 2." DistributionFamily(
            tuple, 2
        )
        @test_throws "but it was given NamedTuple()." DistributionFamily(tuple, (;))
        @test_throws "A DistributionFamily has RegressionOutcome() in the place of the one parameter of its distribution that the regression gives, as in (; mean = RegressionOutcome(), sd = Exponential(1)), but it has it for none of (:mean, :sd)." DistributionFamily(
            tuple, (; mean=1, sd=2)
        )
        @test_throws "but it has it for mean and sd of (:mean, :sd)." DistributionFamily(
            tuple, (; mean=RegressionOutcome(), sd=RegressionOutcome())
        )

        #A family has no data unless it is given a column or a vector of values, which it keeps, with the values that stand for a missing one, and it has no values of sessions before it is prepared for them
        @test family.data === nothing && family.data_values === nothing
        @test family.missing_data_values === (missing,) && family.values_in_data === nothing
        @test family.sessions_with_data === nothing &&
            family.sessions_without_data === nothing
        on_column = DistributionFamily(tuple; data=:measured)
        @test on_column.data === :measured && on_column.data_values === nothing
        on_vector = DistributionFamily(
            value_and_spread, (; value=RegressionOutcome(), spread=2); data=[0.1, 0.2]
        )
        @test on_vector.data == [0.1, 0.2] && on_vector.priors === (; spread=2)
        #The values that stand for a missing one are a value or several
        @test DistributionFamily(tuple; data=:measured, missing_data_values=-1).missing_data_values ===
            (-1,)
        @test DistributionFamily(
            tuple; data=:measured, missing_data_values=(missing, -1)
        ).missing_data_values === (missing, -1)
        @test_throws ArgumentError(
            "The data of a DistributionFamily is a column of the sessions' table, given by its name, as in data = :measured_bias, or a vector with the value of each session, but it was given data = \"measured\".",
        ) DistributionFamily(tuple; data="measured")
    end

    @testset "A regression with a name must be given for the parameter of that name" begin
        named = Regression(Intercept(1); name=:probability)
        @test HierarchicalRegressionParameters((; probability=named)).parameters.probability.name ===
            :probability
        @test_throws "HierarchicalRegressionParameters was given the regression of probability for the parameter scale. The name of a Regression, which the left-hand side of a formula gives, must be the name it is given under." HierarchicalRegressionParameters((;
            scale=named
        ))
    end

    @testset "A regression with several names stands for one of each, with the same terms and with one transformation or its own" begin
        terms = (Intercept(1), ContinuousPredictor(:age, 2))
        default_priors = DefaultRegressionPriors(; intercept=7)
        default_settings = DefaultRegressionSettings(; centered=true)
        several = Regression(
            terms...;
            name=(:left, :right),
            transformation=exp,
            default_priors,
            default_settings,
        )
        @test several.name === (:left, :right)
        #A vector of names is kept as a tuple
        @test Regression(terms...; name=[:left, :right]).name === (:left, :right)
        split = CognitiveModeling.split_by_name(several)
        @test split === NamedTuple{(:left, :right)}(
            map(
                name -> Regression(
                    terms...; name, transformation=exp, default_priors, default_settings
                ),
                (:left, :right),
            ),
        )
        #A NamedTuple of transformations has that of each, in any order
        own_transformations = CognitiveModeling.split_by_name(
            Regression(
                terms...;
                name=(:left, :right),
                transformation=(; right=sqrt, left=DistributionFamily(Pair)),
            ),
        )
        @test own_transformations.left.transformation === DistributionFamily(Pair)
        @test own_transformations.right.transformation === sqrt

        #What can't be: no names, a name twice, and transformations of other names or of a regression without several
        @test_throws "The names of a Regression are one or more different names, such as name = (:left, :right), but it was given ()." Regression(
            terms...; name=()
        )
        @test_throws "but it was given (:left, :left)." Regression(
            terms...; name=[:left, :left]
        )
        @test_throws "The transformation of a Regression is a NamedTuple with (:left,), but the regression is of the parameters (:left, :right). A NamedTuple of transformations has one for each of them." Regression(
            terms...; name=(:left, :right), transformation=(; left=exp)
        )
        @test_throws "The transformation of a Regression is a NamedTuple with (:left,), which gives each of several parameters its own, but the regression has the one name left. Several names are given as in name = (:left, :right), or by a formula as in @formula(left + right ~ 1 + age)." Regression(
            terms...; name=:left, transformation=(; left=exp)
        )
        @test_throws "but the regression has no name." Regression(
            terms...; transformation=(; left=exp)
        )
        #Varying effects can't have the name of a variable of any of the transformations
        @test_throws "can't be named sessions, which is the name of the values of the sessions." Regression(
            VaryingEffects(:id, Intercept(2); name=:sessions);
            name=(:left, :right),
            transformation=(; left=exp, right=DistributionFamily(Pair)),
        )
    end

    @testset "A CombinedRegressions keeps its regressions, and puts their values for a session together in the form they were given in" begin
        first_regression = Regression(Intercept(1))
        second_regression = Regression(Intercept(2); transformation=exp)
        collect_values = CognitiveModeling.collect_values
        #A vector keeps its regressions in a tuple, so that the type of each is known, with its size in its form
        from_vector = CombinedRegressions([first_regression, second_regression])
        @test from_vector.regressions === (first_regression, second_regression)
        @test from_vector.transformation === identity && from_vector.name === nothing
        @test from_vector.form === CognitiveModeling.ArrayForm((2,))
        @test (@inferred collect_values(from_vector, (0.1, 0.2))) == [0.1, 0.2]
        @test collect_values(from_vector, (0.1, 2)) isa Vector{Float64}
        #So does any other array, in the order of its elements, and a session gets an array of its size
        in_matrix = [first_regression second_regression; second_regression first_regression]
        from_matrix = CombinedRegressions(in_matrix)
        @test from_matrix.regressions === Tuple(in_matrix)
        @test from_matrix.form === CognitiveModeling.ArrayForm((2, 2))
        @test (@inferred collect_values(from_matrix, (0.1, 0.2, 0.3, 0.4))) ==
            [0.1 0.3; 0.2 0.4]
        #A tuple and a NamedTuple are kept as they are, each with a form of its own
        from_tuple = CombinedRegressions(
            (first_regression, second_regression); transformation=sum, name=:bias
        )
        @test from_tuple.regressions === (first_regression, second_regression)
        @test from_tuple.transformation === sum && from_tuple.name === :bias
        @test from_tuple.form === CognitiveModeling.TupleForm()
        @test (@inferred collect_values(from_tuple, (0.1, 2))) === (0.1, 2)
        from_named_tuple = CombinedRegressions((;
            left=first_regression, right=second_regression
        ))
        @test from_named_tuple.regressions ===
            (; left=first_regression, right=second_regression)
        @test from_named_tuple.form === CognitiveModeling.NamedTupleForm()
        @test (@inferred collect_values(from_named_tuple, (0.1, 2))) ===
            (; left=0.1, right=2)
        #A regression with several names is a NamedTuple of regressions
        several = Regression(Intercept(1); name=(:left, :right))
        @test CombinedRegressions(several; transformation=sum, name=:bias) ===
            CombinedRegressions(
            CognitiveModeling.split_by_name(several); transformation=sum, name=:bias
        )
        #Regressions in a vector or a tuple have the name of the parameter that they give together, and those in a NamedTuple the names they are given under
        of_rewards = Regression(Intercept(1); name=:expected_rewards)
        @test CombinedRegressions(fill(of_rewards, 3)).name === :expected_rewards
        @test CombinedRegressions((of_rewards, first_regression)).name === :expected_rewards
        @test CombinedRegressions((;
            left=Regression(Intercept(1); name=:left), right=first_regression
        )).name === nothing
    end

    @testset "What can't be combined is an error which says what can" begin
        regression = Regression(Intercept(1))
        @test_throws "CombinedRegressions takes a Regression for each part, with one name at most, in an array, a Tuple or a NamedTuple, such as (; left = Regression(Intercept(Normal(0, 1))), right = Regression(Intercept(Normal(0, 1)))), but it was given none." CombinedRegressions([])
        @test_throws "but it was given a Regression and a value of type Int64." CombinedRegressions((
            regression, 1
        ))
        #Neither a combination nor a regression with several names can be a part
        @test_throws "but it was given a Regression and a value of type CombinedRegressions." CombinedRegressions((;
            left=regression, right=CombinedRegressions([regression])
        ))
        @test_throws "but it was given a Regression with the names (:left, :right)." CombinedRegressions([
            Regression(Intercept(1); name=(:left, :right))
        ])
        @test_throws "CombinedRegressions was given one Regression, which it only takes with several names, as in name = (:left, :right) or @formula(left + right ~ 1 + age). A single regression gives its parameter itself." CombinedRegressions(
            regression
        )
        @test_throws MethodError CombinedRegressions(1)
        #The transformation takes the values of all the regressions together
        @test_throws "The transformation of a CombinedRegressions is a NamedTuple with (:left, :right), but it takes the values of all its regressions for a session together, such as softmax. The transformation of each regression is given to its Regression." CombinedRegressions(
            (; left=regression, right=regression); transformation=(; left=exp, right=exp)
        )
        #The names of the regressions
        @test_throws "CombinedRegressions was given the regression of middle under the name left. The name of a Regression, which the left-hand side of its formula gives, must be the name it is given under." CombinedRegressions((;
            left=Regression(Intercept(1); name=:middle)
        ))
        @test_throws "The regressions of a CombinedRegressions in an array or a Tuple have the name of the parameter that they give together, but the names given are left and right. Regressions with names of their own are given in a NamedTuple." CombinedRegressions([
            Regression(Intercept(1); name=:left), Regression(Intercept(1); name=:right)
        ])
        @test_throws "but the names given are bias and left." CombinedRegressions(
            (Regression(Intercept(1); name=:left),); name=:bias
        )
        #A regression can't have the name of a variable of the transformation, and can where the transformation has none of that name
        family = DistributionFamily(Pair)
        submodel = RegressionSubmodel(identity)
        @test_throws "A regression of a CombinedRegressions whose transformation is a DistributionFamily can't be named sessions, which is the name of the values of the sessions. Give it another name." CombinedRegressions(
            (; sessions=regression, right=regression); transformation=family
        )
        @test_throws "whose transformation is a DistributionFamily can't be named family, which is the name of the other parameters of its distribution." CombinedRegressions(
            (; family=regression); transformation=family
        )
        @test_throws "whose transformation is a RegressionSubmodel can't be named submodel, which is the name of the variables of its submodel." CombinedRegressions(
            (; submodel=regression); transformation=submodel
        )
        for (name, transformation) in
            ((:sessions, sum), (:family, submodel), (:submodel, family))
            @test CombinedRegressions(
                NamedTuple{(name,)}((regression,)); transformation
            ) isa CombinedRegressions
        end
    end

    @testset "A HierarchicalRegressionParameters takes several regressions for a parameter, and regressions with names without the names of their parameters" begin
        regression = Regression(Intercept(1))
        with_defaults = Regression(Intercept())
        default_priors = DefaultRegressionPriors(; intercept=7)
        #A vector, a tuple, a NamedTuple and a regression with several names are combined without a transformation, and each regression gets its defaults
        for (given, regressions) in (
            [regression, with_defaults] => (regression, Regression(Intercept(7))),
            (regression, with_defaults) => (regression, Regression(Intercept(7))),
            (; left=regression, right=with_defaults) =>
                (; left=regression, right=Regression(Intercept(7))),
            Regression(Intercept(); name=(:left, :right)) => (;
                left=Regression(Intercept(7); name=:left),
                right=Regression(Intercept(7); name=:right),
            ),
        )
            parameters_model = HierarchicalRegressionParameters(
                (; scale=regression, bias=given); default_priors
            )
            @test CognitiveModeling.parameter_names(parameters_model) === (:scale, :bias)
            @test parameters_model.parameters.scale === regression
            bias = parameters_model.parameters.bias
            @test bias isa CombinedRegressions && bias.transformation === identity
            @test bias.regressions === regressions
        end
        #A matrix is combined too, and keeps its size
        from_matrix = HierarchicalRegressionParameters(
            (; bias=[regression regression]); default_priors
        ).parameters.bias
        @test from_matrix isa CombinedRegressions &&
            from_matrix.form === CognitiveModeling.ArrayForm((1, 2))
        #A CombinedRegressions keeps its form and its transformation
        combined = CombinedRegressions([with_defaults, regression]; transformation=sum)
        kept =
            HierarchicalRegressionParameters((; bias=combined); default_priors).parameters.bias
        @test kept.transformation === sum &&
            kept.regressions === (Regression(Intercept(7)), regression)
        @test CognitiveModeling.collect_values(kept, (1, 2)) == [1, 2]
        #Regressions with names are given for the parameters of those names, also those of several names and combinations
        without_names_of_parameters = HierarchicalRegressionParameters(
            Regression(Intercept(); name=:scale),
            Regression(Intercept(); name=(:left, :right)),
            CombinedRegressions([regression, regression]; name=:bias);
            default_priors,
        )
        @test CognitiveModeling.parameter_names(without_names_of_parameters) ===
            (:scale, :left, :right, :bias)
        @test without_names_of_parameters.parameters.right ===
            Regression(Intercept(7); name=:right)
        @test without_names_of_parameters.parameters.bias ===
            CombinedRegressions([regression, regression]; name=:bias)

        #A name that isn't the one it is given under, no name, and a name twice
        @test_throws "HierarchicalRegressionParameters was given the regression of bias for the parameter scale. The name of a CombinedRegressions, which the left-hand side of a formula gives, must be the name it is given under." HierarchicalRegressionParameters((;
            scale=CombinedRegressions([regression]; name=:bias)
        ))
        @test_throws "was given the regression of bias for the parameter scale." HierarchicalRegressionParameters((;
            scale=fill(Regression(Intercept(1); name=:bias), 2)
        ))
        @test_throws "HierarchicalRegressionParameters was given a Regression without a name. Give it under the name of its parameter in a NamedTuple, as in (; bias = Regression(Intercept(Normal(0, 1)))), or give it the name itself, as in name = :bias, or by the left-hand side of a formula." HierarchicalRegressionParameters(
            regression
        )
        @test_throws "was given a CombinedRegressions without a name." HierarchicalRegressionParameters(
            Regression(Intercept(1); name=:scale),
            CombinedRegressions([regression, regression]),
        )
        @test_throws "HierarchicalRegressionParameters was given more than one regression of left. Several regressions that give one parameter together are given in a CombinedRegressions." HierarchicalRegressionParameters(
            Regression(Intercept(1); name=(:left, :right)),
            Regression(Intercept(1); name=:left),
        )
        #The regressions of a combination are named in the errors as their variables are
        @test_throws "The term age of the regression of bias.regressions[2] has no prior." HierarchicalRegressionParameters((;
            bias=[regression, Regression(ContinuousPredictor(:age))]
        ))
        @test_throws "The term age of the regression of bias.regressions[1, 2] has no prior." HierarchicalRegressionParameters((;
            bias=[regression Regression(ContinuousPredictor(:age))]
        ))
        @test_throws "The term age of the regression of bias.right has no prior." HierarchicalRegressionParameters((;
            bias=(; left=regression, right=Regression(ContinuousPredictor(:age)))
        ))
        @test_throws "The term age of the regression of bias.regressions[2] has no prior." HierarchicalRegressionParameters((;
            bias=CombinedRegressions(
                [regression, Regression(ContinuousPredictor(:age))];
                transformation=DistributionFamily(Pair),
            )
        ))
    end

    @testset "The terms of a regression are checked" begin
        #A regression needs terms, and only terms
        @test_throws "A Regression takes the terms of the regression, such as Regression(Intercept(Normal(0, 1)), VaryingEffects(:participant, Intercept(Exponential(1)))), but it was given none." Regression()
        @test_throws "The terms given to a Regression include (intercept = 1,), which isn't a term of a regression. The terms are an Intercept, ContinuousPredictors, CategoricalPredictors, Interactions and VaryingEffects, such as ContinuousPredictor(:age, Normal(0, 1))." Regression((;
            intercept=1
        ))
        @test_throws "The terms given to a Regression include 2, which isn't a term of a regression." Regression(
            Intercept(1), 2
        )
        #Every coefficient needs a prior, of its own or the default prior of its kind, which the model's error names
        @test_throws "The term age of the regression of probability has no prior. Give it one, as in ContinuousPredictor(:age, Normal(0, 1)), or give default_priors = DefaultRegressionPriors(; continuous_predictor = Normal(0, 1)) to the HierarchicalRegressionParameters, or to the Regression, for every term of its kind without one." regression_with_defaults(
            Regression(Intercept(1), ContinuousPredictor(:age))
        )
        @test_throws "default_priors = DefaultRegressionPriors(; interaction = Normal(0, 1))" regression_with_defaults(
            Regression(
                ContinuousPredictor(:age, 1),
                ContinuousPredictor(:site, 1),
                Interaction((:age, :site));
                default_priors=DefaultRegressionPriors(; continuous_predictor=2),
            ),
        )
        @test_throws "The term intercept of the varying effects participant of the regression of probability has no prior. Give it the prior of the standard deviation of its deviations, as in Intercept(Exponential(1)), or give default_priors = DefaultRegressionPriors(; varying_intercept = Exponential(1)) to the HierarchicalRegressionParameters, or to the Regression, for every term of its kind without one." regression_with_defaults(
            Regression(VaryingEffects(:participant, Intercept()))
        )
        @test_throws "DefaultRegressionPriors(; varying_slope = Exponential(1))" regression_with_defaults(
            Regression(
                VaryingEffects(:participant, Intercept(1), ContinuousPredictor(:age));
                default_priors=DefaultRegressionPriors(; varying_intercept=2),
            ),
        )
        #A Regression on its own takes terms without priors, which the model's defaults can give
        @test Regression(Intercept(), ContinuousPredictor(:age)).terms.age.prior === nothing
        #Every term needs a name of its own, and there is one intercept at most
        @test_throws "The terms of a Regression must each have a name of their own, but more than one is named age. A term is named after its column or columns, and an interaction after its predictors, unless it is given another name, as in ContinuousPredictor(:age; name = :years)." Regression(
            ContinuousPredictor(:age, 1), CategoricalPredictor(:age, 2)
        )
        @test_throws "more than one is named participant." Regression(
            ContinuousPredictor(:age, 1; name=:participant),
            VaryingEffects(:participant, Intercept(2)),
        )
        @test_throws "The terms of a Regression include more than one Intercept, but a regression has one intercept at most." Regression(
            Intercept(1), Intercept(2; name=:baseline)
        )
        #An interaction multiplies two or more different predictors of the same regression
        @test_throws "An Interaction multiplies two or more different predictors, each given by its name or itself, such as Interaction((:diagnosis, :condition), Normal(0, 0.5)), but it was given :age." Interaction(
            :age, 1
        )
        @test_throws "but it was given (:age, :age)." Interaction((:age, :age), 1)
        @test_throws "An Interaction multiplies two or more different predictors" Interaction(
            (ContinuousPredictor(:age), :age), 1
        )
        @test_throws "An Interaction multiplies two or more different predictors" Interaction(
            (Intercept(), :age), 1
        )
        @test_throws "The interaction age_by_iq of a Regression multiplies iq, which isn't one of its terms. Its terms are (:age, :age_by_iq). A predictor without a term of its own is given to the interaction itself, as in Interaction((ContinuousPredictor(:age), :diagnosis))." Regression(
            ContinuousPredictor(:age, 1), Interaction((:age, :iq), 2)
        )
        #A predictor that is given to an interaction itself has no coefficients of its own, and so no prior
        @test_throws "The predictor age was given to an Interaction with the prior 1, but a predictor that is given to an interaction itself has no coefficients of its own, and so no prior. The prior of the interaction comes after its predictors, as in Interaction((ContinuousPredictor(:age), :diagnosis), Normal(0, 0.5))." Interaction(
            (ContinuousPredictor(:age, 1), :diagnosis), 2
        )
        @test_throws "The interaction intercept_by_age of a Regression multiplies intercept, which is of type Intercept, but an interaction multiplies ContinuousPredictors and CategoricalPredictors." Regression(
            Intercept(1), ContinuousPredictor(:age, 1), Interaction((:intercept, :age), 2)
        )
        #A continuous predictor reads one column, or several that its function makes one predictor of, with a name of its own
        @test ContinuousPredictor(:age, 1).columns === (:age,)
        @test ContinuousPredictor((:age,), 1; name=:years).name === :years
        @test ContinuousPredictor((:age,), 1).name === :age
        of_two = ContinuousPredictor((:age, :iq), 1; name=:age_per_iq, preprocessing=(./))
        @test of_two.columns === (:age, :iq) && of_two.name === :age_per_iq
        @test_throws "A ContinuousPredictor of the columns (:age, :iq) is what a function makes of them, so it needs a name and a preprocessing, a function which takes a vector with the values of each column and returns the vector of the predictor, as in ContinuousPredictor((:weight, :height); name = :body_mass_index, preprocessing = (weights, heights) -> weights ./ heights .^ 2). The product of several predictors is an Interaction." ContinuousPredictor(
            (:age, :iq), 1
        )
        @test_throws "A ContinuousPredictor of the columns (:age, :iq) is what a function makes of them" ContinuousPredictor(
            (:age, :iq), 1; name=:age_per_iq
        )
        @test_throws "A ContinuousPredictor reads a column, given as a Symbol such as :age, or several in a tuple of Symbols, but it was given \"age\"." ContinuousPredictor(
            "age", 1
        )
        #A categorical predictor reads one or several and is coded in one of three ways, of which one has no reference level
        @test_throws "The coding of a CategoricalPredictor is :dummy, where each coefficient is the difference between a level and the reference level, :effects, where each is the difference between a level and the mean of the levels, or :full_dummy, where every level has a coefficient, but it was given :sum_to_zero." CategoricalPredictor(
            :diagnosis, 1; coding=:sum_to_zero
        )
        @test_throws "A CategoricalPredictor with the coding :full_dummy has a coefficient for every level and no reference level, but it was given the reference level \"control\"." CategoricalPredictor(
            :diagnosis, 1; coding=:full_dummy, reference_level="control"
        )
        @test_throws "A CategoricalPredictor reads one column or several, such as :diagnosis or (:diagnosis, :site), but it was given none." CategoricalPredictor(
            (), 1
        )
        @test_throws TypeError CategoricalPredictor("diagnosis", 1)
        #Levels that are given are a tuple or a vector of one level or more, each once, with the reference level among them
        @test_throws "The levels of the CategoricalPredictor diagnosis are given in a tuple, such as (\"control\", \"clinical\"), but it was given \"control\"." CategoricalPredictor(
            :diagnosis, 1; levels="control"
        )
        @test_throws "The levels of the CategoricalPredictor diagnosis are given in a tuple of one level or more, such as (\"control\", \"clinical\"), but it was given none." CategoricalPredictor(
            :diagnosis, 1; levels=()
        )
        @test_throws "The levels of the CategoricalPredictor diagnosis are each given once, but it was given \"control\" more than once." CategoricalPredictor(
            :diagnosis, 1; levels=("control", "clinical", "control")
        )
        @test_throws "The reference level of the CategoricalPredictor diagnosis is one of its levels, (\"control\", \"clinical\"), but it was given the reference level \"healthy\"." CategoricalPredictor(
            :diagnosis, 1; levels=("control", "clinical"), reference_level="healthy"
        )
        #Varying effects need terms, which aren't varying effects themselves
        @test_throws "The varying effects participant have no terms. VaryingEffects takes the terms whose coefficients deviate for each level, such as VaryingEffects(:participant, Intercept(Exponential(1)))." VaryingEffects(
            :participant
        )
        @test_throws "The varying effects participant have VaryingEffects among their terms, but the terms of varying effects are an Intercept, ContinuousPredictors, CategoricalPredictors and Interactions." VaryingEffects(
            :participant, VaryingEffects(:site, Intercept(1))
        )
        @test_throws "The terms given to the varying effects participant include 1, which isn't a term of a regression." VaryingEffects(
            :participant, 1
        )
        @test_throws "The interaction age_by_diagnosis of the varying effects participant multiplies diagnosis, which isn't one of its terms. Its terms are (:age, :age_by_diagnosis)." VaryingEffects(
            :participant, ContinuousPredictor(:age, 1), Interaction((:age, :diagnosis), 2)
        )
        @test_throws "VaryingEffects reads one column or several" VaryingEffects(
            (), Intercept(1)
        )
        @test_throws TypeError VaryingEffects(
            :participant, Intercept(1); group_by="diagnosis"
        )
        #The coefficients of a regression are named coef, which varying effects can't be named
        @test_throws "VaryingEffects of a Regression can't be named coef, which is the name of the coefficients of the regression." Regression(
            VaryingEffects(:coef, Intercept(1))
        )
        #The variables of a family and of a submodel have names that varying effects can't take, while a predictor can, whose coefficient is under coef, and so can the varying effects of a regression whose transformation doesn't use the name
        family = DistributionFamily(Pair)
        submodel = RegressionSubmodel(identity)
        @test_throws "VaryingEffects of a Regression whose transformation is a DistributionFamily can't be named sessions, which is the name of the values of the sessions. Give them another name, as in VaryingEffects(:id, Intercept(Exponential(1)); name = :by_session)." Regression(
            Intercept(1),
            VaryingEffects(:id, Intercept(2); name=:sessions);
            transformation=family,
        )
        @test_throws "VaryingEffects of a Regression whose transformation is a DistributionFamily can't be named family, which is the name of the other parameters of its distribution." Regression(
            VaryingEffects(:family, Intercept(2)); transformation=family
        )
        @test_throws "VaryingEffects of a Regression whose transformation is a RegressionSubmodel can't be named submodel, which is the name of the variables of its submodel." Regression(
            VaryingEffects(:submodel, Intercept(2)); transformation=submodel
        )
        for (name, transformation) in
            ((:sessions, exp), (:family, submodel), (:submodel, family))
            @test Regression(VaryingEffects(:id, Intercept(2); name); transformation) isa
                Regression
        end
        @test Regression(ContinuousPredictor(:sessions, 1); transformation=family) isa
            Regression
        @test_throws "HierarchicalRegressionParameters takes a Regression for each parameter, such as Regression(Intercept(Normal(0, 1)), VaryingEffects(:participant, Intercept(Exponential(1)))), or several which are combined, in a CombinedRegressions, an array, a Tuple or a NamedTuple, but for probability it was given 1." HierarchicalRegressionParameters((;
            probability=1
        ))
        @test_throws MethodError HierarchicalRegressionParameters([1])
    end

    @testset "The design of a regression has the prior and the values of each coefficient, and the levels and the values of the varying effects of each column" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        regression = HierarchicalRegressionParameters(
            (;
                probability=Regression(
                    Intercept(1),
                    ContinuousPredictor(:age, 2),
                    CategoricalPredictor(:diagnosis, 3),
                    VaryingEffects(
                        :participant,
                        Intercept(4),
                        CategoricalPredictor(:diagnosis, 5);
                        group_by=:site,
                    ),
                    VaryingEffects(:id, Intercept(6); name=:session),
                ),
                scale=Regression(Intercept(1)),
            );
            #The deviations are independent here, and correlated ones are tested below
            default_priors=DefaultRegressionPriors(; correlation=nothing),
        )
        prepared = CognitiveModeling.prepare_parameters_model(regression, sessions_info)
        @test prepared isa HierarchicalRegressionParameters &&
            prepared.parameters === regression.parameters &&
            prepared.correlations === (;)
        design = prepared.designs.probability
        #The intercept has 1 for every session, a continuous predictor its values, and a categorical one a column for each level other than the level of the first session
        @test design.coefficient_priors === (; intercept=1, age=2, diagnosis_control=3)
        @test design.design_columns == (;
            intercept=[1.0, 1.0, 1.0, 1.0],
            age=[30.0, 40.0, 50.0, 60.0],
            diagnosis_control=[0.0, 1.0, 0.0, 1.0],
        )
        @test design.reference_levels == (; diagnosis="clinical")
        #Varying effects have the levels of their column, each in the group of its sessions, and the prior of the standard deviation of each coefficient under the name of each group
        participant = design.varying_effects.participant
        @test participant.levels == (;
            level_of_each_unit=[1, 1, 2, 2],
            n_levels=2,
            level_symbol_names=[:P1, :P2],
            groups=(;
                group_of_each_level=[1, 2],
                n_groups=2,
                group_symbol_names=[Symbol("1"), Symbol("2")],
            ),
            new_levels=nothing,
        )
        @test participant.coefficient_sd_priors === (;
            intercept=NamedTuple{(Symbol("1"), Symbol("2"))}((4, 4)),
            diagnosis_control=NamedTuple{(Symbol("1"), Symbol("2"))}((5, 5)),
        )
        @test participant.design_columns ==
            (; intercept=[1.0, 1.0, 1.0, 1.0], diagnosis_control=[0.0, 1.0, 0.0, 1.0])
        @test participant.reference_levels == (; diagnosis="clinical") &&
            participant.centered === false
        #Varying effects over the column that identifies the sessions have every session as a level of its own
        session = design.varying_effects.session
        @test session.levels == (;
            level_of_each_unit=[1, 2, 3, 4],
            n_levels=4,
            level_symbol_names=[:S1, :S2, :S3, :S4],
            groups=nothing,
            new_levels=nothing,
        )
        @test session.coefficient_sd_priors === (; intercept=6)
        #A regression with an intercept alone has one column and no varying effects
        @test prepared.designs.scale == (;
            coefficient_priors=(; intercept=1),
            design_columns=(; intercept=[1.0, 1.0, 1.0, 1.0]),
            reference_levels=(;),
            levels_of_predictors=(;),
            varying_effects=(;),
        )
        #With an intercept alone, sessions that have no table can be prepared too
        without_table = MultipleSessionsInfo(
            sessions_info.sessions, sessions_info.session_ids
        )
        @test CognitiveModeling.prepare_parameters_model(
            HierarchicalRegressionParameters((; scale=Regression(Intercept(1)))),
            without_table,
        ).designs.scale.design_columns == (; intercept=[1.0, 1.0, 1.0, 1.0])
        #A full model prepares it, and so does a composite, as one of its parts
        @test CognitiveModeling.prepare_full_model(
            sessions_info,
            HierarchicalRegressionParameters((;
                probability=Regression(ContinuousPredictor(:age, 2))
            )),
        ).parameters_model.designs.probability.design_columns ==
            (; age=[30.0, 40.0, 50.0, 60.0])
        @test CognitiveModeling.prepare_parameters_model(
            CompositeParameters(regression), sessions_info
        ).parts[1].designs == prepared.designs
    end

    @testset "The units of a regression are the sessions, or the timesteps of the sessions, and each has a value of every column" begin
        #S1 and S2 have two timesteps each, and S3 and S4 one
        sessions_info = grouped_sessions()
        sessions = units_of(sessions_info)
        timesteps = CognitiveModeling.TimestepsAsUnits(
            sessions_info, "RegressionDownstreamModel"
        )
        @test CognitiveModeling.n_units(sessions) == 4
        @test CognitiveModeling.n_units(timesteps) == 6
        @test timesteps.session_of_each_unit == [1, 1, 2, 2, 3, 4]
        @test timesteps.timestep_of_each_unit == [1, 2, 1, 2, 1, 1]
        @test CognitiveModeling.unit_names(sessions) ==
            (; one="session", several="sessions")
        @test CognitiveModeling.unit_names(timesteps) ==
            (; one="timestep", several="timesteps")

        #A session has the one value of a column, and a timestep the value of its row
        read = CognitiveModeling.read_one_value_of_each_unit
        @test read(sessions, :site, "Reads") == [1, 1, 2, 2]
        @test read(timesteps, :site, "Reads") == [1, 1, 1, 1, 2, 2]
        @test read(timesteps, :wave, "Reads") == [1, 2, 1, 1, 1, 1]
        #The wave differs within the first session, which is an error for the sessions only
        @test_throws "Reads the column wave, which has the values [1, 2] in the session \"S1\"." read(
            sessions, :wave, "Reads"
        )
        #The level of a unit is its value of one column, or a NamedTuple of its values of several
        levels = CognitiveModeling.read_level_of_each_unit
        @test levels(timesteps, (:diagnosis,), "Reads")[[1, 3]] == ["clinical", "control"]
        @test levels(timesteps, (:site, :wave), "Reads")[2] == (; site=1, wave=2)
        @test levels(sessions, (:diagnosis, :site), "Reads")[4] ==
            (; diagnosis="control", site=2)
        #The groups are numbered in the order of their first unit
        @test CognitiveModeling.group_units(timesteps, (:wave,), "Groups") == (;
            group_of_each_unit=[1, 2, 1, 1, 1, 1],
            n_groups=2,
            group_symbol_names=[Symbol("1"), Symbol("2")],
        )
        @test CognitiveModeling.group_units(sessions, (:diagnosis,), "Groups") == (;
            group_of_each_unit=[1, 2, 1, 2],
            n_groups=2,
            group_symbol_names=[:clinical, :control],
        )

        #Some of the timesteps only, such as those with a measurement
        some = CognitiveModeling.TimestepsAsUnits(
            sessions_info, "RegressionDownstreamModel", [1, 2, 4], [2, 1, 1]
        )
        @test CognitiveModeling.n_units(some) == 3
        @test read(some, :wave, "Reads") == [2, 1, 1]
        @test read(some, :id, "Reads") == ["S1", "S2", "S4"]
        @test_throws "A unit of a regression is timestep 2 of session number 3, which the table that the sessions were split from has no row for." CognitiveModeling.TimestepsAsUnits(
            sessions_info, "RegressionDownstreamModel", [3], [2]
        )
        @test_throws "The units of a regression have a session and a timestep each, but 2 sessions and 1 timesteps were given." CognitiveModeling.TimestepsAsUnits(
            sessions_info, "RegressionDownstreamModel", [1, 2], [1]
        )

        #A missing value of a column is an error which names the timestep, unless it is allowed
        with_missing = merge(GROUPS_TABLE, (; wave=[1, missing, 1, 1, 1, 1]))
        timesteps_with_missing = CognitiveModeling.TimestepsAsUnits(
            grouped_sessions(with_missing), "RegressionDownstreamModel"
        )
        @test_throws "Reads the column wave, which is missing in timestep 2 of the session \"S1\". Each timestep that a regression has a row for must have a value of every column that the regression reads." read(
            timesteps_with_missing, :wave, "Reads"
        )
        @test isequal(
            read(timesteps_with_missing, :wave, "Reads"; missing_allowed=true),
            [1, missing, 1, 1, 1, 1],
        )

        #Sessions without the table that they were split from have no rows to read by their timesteps
        without_table = MultipleSessionsInfo(
            sessions_info.sessions, sessions_info.session_ids
        )
        @test_throws "RegressionDownstreamModel reads the table that the sessions were split from by the timesteps of the sessions, but the sessions have no table." CognitiveModeling.TimestepsAsUnits(
            without_table, "RegressionDownstreamModel"
        )
    end

    @testset "The design of a regression with a row for each timestep has the values of the rows, and its messages name the model and the timesteps" begin
        sessions_info = grouped_sessions()
        timesteps = CognitiveModeling.TimestepsAsUnits(
            sessions_info, "RegressionDownstreamModel"
        )
        design = CognitiveModeling.build_regression_design(
            timesteps,
            Regression(
                Intercept(1),
                ContinuousPredictor(:wave, 2),
                CategoricalPredictor(:diagnosis, 3),
                Interaction((:wave, :diagnosis), 4),
                VaryingEffects(:id, Intercept(5), ContinuousPredictor(:wave, 6)),
            ),
            :rating,
        )
        #A row for each of the six timesteps, with the values of its row of the table
        @test design.design_columns == (;
            intercept=ones(6),
            wave=[1.0, 2.0, 1.0, 1.0, 1.0, 1.0],
            diagnosis_control=[0.0, 0.0, 1.0, 1.0, 0.0, 1.0],
            wave_by_diagnosis_control=[0.0, 0.0, 1.0, 1.0, 0.0, 1.0],
        )
        @test design.coefficient_priors ===
            (; intercept=1, wave=2, diagnosis_control=3, wave_by_diagnosis_control=4)
        #The levels of the varying effects are the sessions, which the timesteps of a session share
        levels = design.varying_effects.id.levels
        @test levels.level_of_each_unit == [1, 1, 2, 2, 3, 4]
        @test levels.level_symbol_names == [:S1, :S2, :S3, :S4]
        @test design.varying_effects.id.design_columns.wave ==
            [1.0, 2.0, 1.0, 1.0, 1.0, 1.0]

        #A varying slope whose values are the same within every level
        @test_throws "The varying slope site of the varying effects id of rating has one value in all the timesteps of each level, so it can't be told apart from a varying intercept. A varying slope needs values that differ between the timesteps of a level, such as a condition that changes within a participant." CognitiveModeling.build_regression_design(
            timesteps,
            Regression(VaryingEffects(:id, Intercept(5), ContinuousPredictor(:site, 6))),
            :rating,
        )
        #A predictor with one level
        @test_logs (
            :warn,
            "RegressionDownstreamModel predicts rating from the column choice as a categorical predictor, but every timestep has the value true after its preprocessing, so there is no difference between levels to estimate, and the predictor has no coefficient.",
        ) CognitiveModeling.build_regression_design(
            timesteps,
            Regression(
                CategoricalPredictor(:choice, 3; preprocessing=choices -> fill(true, 6))
            ),
            :rating,
        )
        #A preprocessing takes the value of every timestep
        @test_throws ArgumentError(
            "The preprocessing of the predictor wave of rating takes a vector with the value of each of the 6 timesteps and must return a vector with one for each of them, but it returned Float64.",
        ) CognitiveModeling.build_regression_design(
            timesteps,
            Regression(
                ContinuousPredictor(:wave, 2; preprocessing=waves -> sum(waves) / 6)
            ),
            :rating,
        )
        #A value that isn't a number names the model
        @test_throws "RegressionDownstreamModel predicts rating from the column diagnosis as a continuous predictor, but it has the value \"clinical\", which isn't a number. Give it as a CategoricalPredictor instead." CognitiveModeling.build_regression_design(
            timesteps, Regression(ContinuousPredictor(:diagnosis, 2)), :rating
        )

        #For a new table, the levels of the model are kept, and a level that the model doesn't have comes after them
        other = merge(
            GROUPS_TABLE,
            (;
                id=["S2", "S2", "S9", "S9", "S1", "S1"],
                diagnosis=fill("control", 6),
                wave=[1, 2, 1, 2, 1, 2],
            ),
        )
        other_timesteps = CognitiveModeling.TimestepsAsUnits(
            grouped_sessions(other), "RegressionDownstreamModel"
        )
        again = CognitiveModeling.build_regression_design(
            other_timesteps,
            Regression(
                Intercept(1),
                CategoricalPredictor(:diagnosis, 3),
                VaryingEffects(:id, Intercept(5)),
            ),
            :rating,
            CognitiveModeling.build_regression_design(
                timesteps,
                Regression(
                    Intercept(1),
                    CategoricalPredictor(:diagnosis, 3),
                    VaryingEffects(:id, Intercept(5)),
                ),
                :rating,
            ),
        )
        @test again.design_columns.diagnosis_control == ones(6)
        @test again.reference_levels.diagnosis == "clinical"
        @test again.varying_effects.id.levels.level_of_each_unit == [2, 2, 5, 5, 1, 1]
        @test again.varying_effects.id.levels.new_levels.level_symbol_names == [:S9]
    end

    @testset "A predictor of a regression of data can be what the sessions give when the model runs, which the design has a column to fill for" begin
        #The counter has the parameter probability, the state n_timesteps, the observation reward, which the sessions read from the column outcome, and the action choice
        sessions_info = grouped_sessions()
        names = CognitiveModeling.names_given_by_sessions(sessions_info)
        @test names == (;
            parameters=(:probability,),
            states=(:n_timesteps,),
            observations=(:reward,),
            actions=(:choice,),
            environment_parameters=(),
            environment_states=(),
        )
        timesteps = CognitiveModeling.TimestepsAsUnits(
            sessions_info, "RegressionDownstreamModel"; names_from_sessions=names
        )
        doubled(values) = 2 .* values
        design = CognitiveModeling.build_regression_design(
            timesteps,
            Regression(
                Intercept(1),
                ContinuousPredictor(:n_timesteps, 2),
                ContinuousPredictor(:probability, 3; preprocessing=doubled),
                ContinuousPredictor(:choice, 4),
                ContinuousPredictor(:reward, 5),
                ContinuousPredictor(:wave, 6),
                Interaction((:n_timesteps, :wave), 7),
                VaryingEffects(:id, Intercept(8), ContinuousPredictor(:n_timesteps, 9)),
            ),
            :rating,
        )
        #A column of the table is a vector of values, and what the sessions give is a column to fill: the preprocessing of its predictor, or identity, of the column to read, with its kind and its name
        columns = design.design_columns
        @test columns.intercept == ones(6) && columns.wave == [1.0, 2.0, 1.0, 1.0, 1.0, 1.0]
        read_column(kind, name) = CognitiveModeling.ColumnFromSessions(kind, name)
        @test columns.n_timesteps === CognitiveModeling.FunctionOfColumns(
            (read_column(CognitiveModeling.StateKind(), :n_timesteps),),
            identity,
            :n_timesteps,
        )
        @test columns.probability === CognitiveModeling.FunctionOfColumns(
            (read_column(CognitiveModeling.ParameterKind(), :probability),),
            doubled,
            :probability,
        )
        #The table has a column choice too, which the sessions have their actions from: the predictor is the action of the sessions
        @test columns.choice === CognitiveModeling.FunctionOfColumns(
            (read_column(CognitiveModeling.ActionKind(), :choice),), identity, :choice
        )
        @test columns.reward === CognitiveModeling.FunctionOfColumns(
            (read_column(CognitiveModeling.ObservationKind(), :reward),), identity, :reward
        )
        #An interaction with such a predictor is the product of the columns to fill, and a varying slope of one isn't asked to differ within the levels
        @test columns.n_timesteps_by_wave === CognitiveModeling.FunctionOfColumns(
            (columns.n_timesteps, columns.wave),
            CognitiveModeling.product_of_values,
            :n_timesteps_by_wave,
        )
        @test design.varying_effects.id.design_columns.n_timesteps === columns.n_timesteps
        @test design.coefficient_priors.n_timesteps_by_wave === 7

        #What the sessions gave: the parameter of each of the four sessions, and the state, the observation and the action of each of their timesteps
        output = ParametersModelOutput((; probability=[0.1, 0.2, 0.3, 0.4]))
        trajectories_of(counts, rewards, choices) = SessionTrajectories(
            [(; n_timesteps=count) for count in counts],
            [(; reward) for reward in rewards],
            [(; choice) for choice in choices],
            (;),
            NoEnvironment(),
            NoInitialValue(),
            true,
            length(counts),
            nothing,
        )
        saved = [
            trajectories_of([1.0, 2.0], [1.0, 0.0], [true, false]),
            trajectories_of([1.5, 2.5], [1.0, 1.0], [true, true]),
            trajectories_of([3.0], [0.0], [false]),
            trajectories_of([4.0], [1.0], [true]),
        ]
        filled = CognitiveModeling.fill_design_columns(
            columns,
            output,
            saved,
            timesteps.session_of_each_unit,
            timesteps.timestep_of_each_unit,
        )
        @test filled.intercept === columns.intercept && filled.wave === columns.wave
        #A predictor of several columns, of which the sessions give some, has what its function makes of them
        filled_columns_of(design_columns) = CognitiveModeling.fill_design_columns(
            design_columns,
            output,
            saved,
            timesteps.session_of_each_unit,
            timesteps.timestep_of_each_unit,
        )
        of_two(preprocessing) = CognitiveModeling.build_regression_design(
            timesteps,
            Regression(
                ContinuousPredictor(
                    (:wave, :n_timesteps), 2; name=:count_per_wave, preprocessing
                ),
            ),
            :rating,
        ).design_columns
        per_wave = of_two((waves, counts) -> counts ./ waves)
        @test per_wave.count_per_wave isa CognitiveModeling.FunctionOfColumns
        @test filled_columns_of(per_wave).count_per_wave == [1.0, 1.0, 1.5, 2.5, 3.0, 4.0]
        @test_throws "The predictor count_per_wave of a regression is what its preprocessing makes of 2 columns, of which the sessions give some when the model runs, and needs a number for each of the 6 units of the regression, but its preprocessing returned Float64." filled_columns_of(
            of_two((waves, counts) -> sum(counts))
        )
        @test filled.n_timesteps == [1.0, 2.0, 1.5, 2.5, 3.0, 4.0]
        @test filled.probability == [0.2, 0.2, 0.4, 0.4, 0.6, 0.8]
        @test filled.choice == [true, false, true, true, false, true]
        @test filled.reward == [1.0, 0.0, 1.0, 1.0, 0.0, 1.0]
        @test filled.n_timesteps_by_wave == [1.0, 4.0, 1.5, 2.5, 3.0, 4.0]
        @test (@inferred CognitiveModeling.fill_design_columns(
            columns,
            output,
            saved,
            timesteps.session_of_each_unit,
            timesteps.timestep_of_each_unit,
        )) == filled

        #With a row for each session, a parameter has the value of the session, and a state the vector of its values, which a preprocessing makes a number of
        sessions = CognitiveModeling.SessionsAsUnits(
            sessions_info, "RegressionDownstreamModel"; names_from_sessions=names
        )
        last_of_each(trajectories) = map(last, trajectories)
        per_session = CognitiveModeling.build_regression_design(
            sessions,
            Regression(
                ContinuousPredictor(:probability, 1),
                ContinuousPredictor(:n_timesteps, 2; preprocessing=last_of_each),
                ContinuousPredictor(:site, 3),
            ),
            :symptoms,
        ).design_columns
        filled = CognitiveModeling.fill_design_columns(
            per_session, output, saved, 1:4, nothing
        )
        @test filled.probability == [0.1, 0.2, 0.3, 0.4]
        @test filled.n_timesteps == [2.0, 2.5, 3.0, 4.0]
        @test filled.site == [1.0, 1.0, 2.0, 2.0]
        #A predictor of several columns gets the values of each as they are, so its function can make a number of the vector of a state too
        of_count_and_site = CognitiveModeling.build_regression_design(
            sessions,
            Regression(
                ContinuousPredictor(
                    (:n_timesteps, :site),
                    1;
                    name=:last_count_per_site,
                    preprocessing=(counts, sites) -> last_of_each(counts) ./ sites,
                ),
            ),
            :symptoms,
        ).design_columns
        @test CognitiveModeling.fill_design_columns(
            of_count_and_site, output, saved, 1:4, nothing
        ).last_count_per_site == [2.0, 2.5, 1.5, 2.0]
        #Without a preprocessing, the state of a session is a vector, which isn't a number
        without_preprocessing = CognitiveModeling.build_regression_design(
            sessions, Regression(ContinuousPredictor(:n_timesteps, 2)), :symptoms
        ).design_columns
        @test_throws "The predictor n_timesteps of a regression is a state of the cognitive model, and needs a number for each of the 4 units of the regression, but after its preprocessing it is 4-element Vector{Vector{Float64}}." CognitiveModeling.fill_design_columns(
            without_preprocessing, output, saved, 1:4, nothing
        )

        #A name that is neither a column nor something of the sessions names both
        @test_throws "RegressionDownstreamModel predicts rating from age, which is neither a column of the table that the sessions were split from nor a parameter, a state, an observation or an action of the cognitive model. The table has the columns (:id, :diagnosis, :site, :wave, :outcome, :choice), and the cognitive model has the parameters (:probability,), the states (:n_timesteps,), the observations (:reward,) and the actions (:choice,)." CognitiveModeling.build_regression_design(
            timesteps, Regression(ContinuousPredictor(:age, 2)), :rating
        )
        #The column that the sessions read their observation from is named as the model names the observation
        @test_throws "RegressionDownstreamModel predicts rating from the column outcome, which the sessions read their observation reward from. A predictor is what the sessions have when the model runs, also when they are simulated, so name it as the cognitive model names it, as a continuous predictor." CognitiveModeling.build_regression_design(
            timesteps, Regression(ContinuousPredictor(:outcome, 2)), :rating
        )
        #A parameter or a state with the name of a column of the table
        with_state_column = CognitiveModeling.TimestepsAsUnits(
            grouped_sessions(merge(GROUPS_TABLE, (; n_timesteps=1:6))),
            "RegressionDownstreamModel";
            names_from_sessions=names,
        )
        @test_throws "RegressionDownstreamModel predicts rating from n_timesteps, which is both a column of the table and a state of the cognitive model. Rename the column of the table, so that the name says which of the two is meant." CognitiveModeling.build_regression_design(
            with_state_column, Regression(ContinuousPredictor(:n_timesteps, 2)), :rating
        )
        #A categorical predictor of several columns of which the sessions give one needs its levels, and the levels of varying effects are read from the table
        @test_throws "RegressionDownstreamModel predicts rating from diagnosis and choice as a categorical predictor, but choice is an action of the cognitive model, whose values are only known when the model runs, so the levels of the predictor aren't known when the model is made. Give them as levels: a tuple of the NamedTuples of the values of the columns that the predictor can have, or of the values that its preprocessing can return." CognitiveModeling.build_regression_design(
            timesteps, Regression(CategoricalPredictor((:diagnosis, :choice), 2)), :rating
        )
        @test_throws "RegressionDownstreamModel has varying effects of rating for each value of n_timesteps, which is a state of the cognitive model, where a column of the table is needed." CognitiveModeling.build_regression_design(
            timesteps, Regression(VaryingEffects(:n_timesteps, Intercept(2))), :rating
        )

        #The regression of a parameter only reads the table, since the sessions haven't run when the parameters are given
        @test_throws "The table that the sessions were split from has no column n_timesteps." CognitiveModeling.build_regression_design(
            units_of(sessions_info),
            Regression(ContinuousPredictor(:n_timesteps, 2)),
            :probability,
        )
    end

    @testset "The column of a predictor goes through its preprocessing before the design is built" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        function design_of(terms...)
            return CognitiveModeling.build_regression_design(
                units_of(sessions_info), Regression(terms...), :probability
            )
        end
        #The function of a continuous predictor takes the value of each session, in the order of the sessions, and what it returns is the column of the design
        received = Ref{Any}(nothing)
        function in_decades(ages)
            received[] = ages
            return ages ./ 10
        end
        design = design_of(ContinuousPredictor(:age, 2; preprocessing=in_decades))
        @test received[] == [30, 40, 50, 60]
        @test design.design_columns == (; age=[3.0, 4.0, 5.0, 6.0])
        #It can take the values of every session together, as to center them
        centered(ages) = ages .- sum(ages) / length(ages)
        @test design_of(ContinuousPredictor(:age, 2; preprocessing=centered)).design_columns ==
            (; age=[-15.0, -5.0, 5.0, 15.0])
        #The function of a predictor of several columns takes the values of each, and what it returns is the column of the design
        per_site(ages, sites) = ages ./ sites
        @test design_of(
            ContinuousPredictor(
                (:age, :site), 2; name=:age_per_site, preprocessing=per_site
            ),
        ).design_columns == (; age_per_site=[30.0, 40.0, 25.0, 30.0])
        @test_throws "The preprocessing of the predictor age_per_site of probability takes 2 vectors, one for each column, with the value of each of the 4 sessions and must return a vector with one for each of them, but it returned Float64." design_of(
            ContinuousPredictor(
                (:age, :site),
                2;
                name=:age_per_site,
                preprocessing=(ages, sites) -> sum(ages) / sum(sites),
            ),
        )
        #The function of a categorical predictor takes the level of each session, and what it returns are the levels that have coefficients
        site_names(sites) = ifelse.(sites .== 1, "first", "second")
        design = design_of(CategoricalPredictor(:site, 3; preprocessing=site_names))
        @test design.design_columns == (; site_second=[0.0, 0.0, 1.0, 1.0])
        @test design.reference_levels == (; site="first")
        #The reference level is one of the levels that it returns
        design = design_of(
            CategoricalPredictor(
                :site, 3; preprocessing=site_names, reference_level="second"
            ),
        )
        @test design.design_columns == (; site_first=[1.0, 1.0, 0.0, 0.0])
        #With several columns, the level of a session is a NamedTuple of its values, and the function can make one level of several
        clinical_at_first_site(levels) =
            map(level -> level.diagnosis == "clinical" && level.site == 1, levels)
        design = design_of(
            CategoricalPredictor(
                (:diagnosis, :site), 3; preprocessing=clinical_at_first_site
            ),
        )
        @test design.design_columns == (; var"false"=[0.0, 1.0, 1.0, 1.0])
        @test design.reference_levels == (; diagnosis__site=true)
        #A predictor that an interaction was given itself, and a varying slope, go through their preprocessing too
        design = design_of(
            CategoricalPredictor(:diagnosis, 3),
            Interaction(
                (:diagnosis, ContinuousPredictor(:age; preprocessing=in_decades)), 4
            ),
            VaryingEffects(
                :participant,
                Intercept(5),
                ContinuousPredictor(:age, 6; preprocessing=in_decades),
            ),
        )
        @test design.design_columns.diagnosis_control_by_age == [0.0, 4.0, 0.0, 6.0]
        @test design.varying_effects.participant.design_columns.age == [3.0, 4.0, 5.0, 6.0]
        #The default priors and settings of a HierarchicalRegressionParameters leave the preprocessing of a predictor as it is
        prepared = CognitiveModeling.prepare_parameters_model(
            HierarchicalRegressionParameters(
                (;
                    probability=Regression(
                        ContinuousPredictor(:age; preprocessing=in_decades),
                        CategoricalPredictor(:site; preprocessing=site_names),
                    )
                );
                default_priors=DefaultRegressionPriors(;
                    continuous_predictor=2, categorical_predictor=3
                ),
                default_settings=DefaultRegressionSettings(; coding=:effects),
            ),
            sessions_info,
        )
        @test prepared.designs.probability.coefficient_priors === (; age=2, site_second=3)
        @test prepared.designs.probability.design_columns ==
            (; age=[3.0, 4.0, 5.0, 6.0], site_second=[-1.0, -1.0, 1.0, 1.0])
        #What the function returns must be a vector with an element for each session
        @test_throws ArgumentError(
            "The preprocessing of the predictor age of probability takes a vector with the value of each of the 4 sessions and must return a vector with one for each of them, but it returned Float64.",
        ) design_of(ContinuousPredictor(:age, 2; preprocessing=ages -> sum(ages) / 4))
        @test_throws "The preprocessing of the predictor site of probability takes a vector with the value of each of the 4 sessions and must return a vector with one for each of them, but it returned 2-element Vector{Int64}." design_of(
            CategoricalPredictor(:site, 3; preprocessing=unique)
        )
        #The values of a continuous predictor must be numbers after it, and a categorical one has its levels and its reference level after it
        @test_throws "HierarchicalRegressionParameters predicts probability from the column age as a continuous predictor, but it has the value \"30\" after its preprocessing, which isn't a number. Give it as a CategoricalPredictor instead." design_of(
            ContinuousPredictor(:age, 2; preprocessing=ages -> string.(ages))
        )
        one_level = @test_logs (
            :warn,
            "HierarchicalRegressionParameters predicts probability from the column site as a categorical predictor, but every session has the value \"any\" after its preprocessing, so there is no difference between levels to estimate, and the predictor has no coefficient.",
        ) design_of(CategoricalPredictor(:site, 3; preprocessing=sites -> fill("any", 4)))
        @test isempty(one_level.design_columns)
        @test one_level.reference_levels.site == "any"
        #A reference level is one of the values after the preprocessing
        @test_throws "The reference level of the categorical predictor site of probability is 1, which isn't a value of the column site after its preprocessing. Its values are [\"first\", \"second\"]: give one of them as reference_level." design_of(
            CategoricalPredictor(:site, 3; preprocessing=site_names, reference_level=1)
        )
    end

    @testset "The values of the data of a DistributionFamily are read for the sessions when the model is prepared, with the missing ones marked" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        prepare = CognitiveModeling.prepare_parameters_model
        function prepared_probability(transformation; sessions=sessions_info)
            return prepare(
                HierarchicalRegressionParameters((;
                    probability=Regression(Intercept(1); transformation)
                )),
                sessions,
            ).parameters.probability
        end
        #The value of a column in each session, in the order of the sessions, is kept in the family, with the name of the column
        on_column = prepared_probability(DistributionFamily(tuple; data=:age))
        @test on_column.transformation.data_values == [30, 40, 50, 60]
        @test on_column.transformation.data === :age
        @test on_column.terms === Regression(Intercept(1)).terms
        #A vector has the value of each session already
        ratings = [0.1, 0.2, 0.3, 0.4]
        on_vector = prepared_probability(DistributionFamily(tuple; data=ratings))
        @test on_vector.transformation.data_values == ratings
        #Every session has a value, so the values in the data are all of them
        @test on_vector.transformation.values_in_data ===
            on_vector.transformation.data_values
        @test on_vector.transformation.sessions_with_data == 1:4 &&
            isempty(on_vector.transformation.sessions_without_data)
        #A model that is prepared again reads the column again, for other sessions
        again = prepare(
            prepare(
                HierarchicalRegressionParameters((;
                    probability=Regression(
                        Intercept(1); transformation=DistributionFamily(tuple; data=:age)
                    )
                )),
                sessions_info,
            ),
            grouped_sessions(merge(REGRESSION_TABLE, (; age=[31, 31, 41, 41, 51, 61]))),
        )
        @test again.parameters.probability.transformation.data_values == [31, 41, 51, 61]
        #A regression whose family has no data, and one without a family, are kept as they are
        model = HierarchicalRegressionParameters((;
            probability=Regression(Intercept(1); transformation=DistributionFamily(tuple)),
            scale=Regression(Intercept(1); transformation=exp),
        ))
        @test prepare(model, sessions_info).parameters === model.parameters
        #The family of a combination and those of its regressions each have their own values, and the other regressions are kept
        combined = prepare(
            HierarchicalRegressionParameters((;
                probability=CombinedRegressions(
                    (;
                        mean=Regression(
                            Intercept(1);
                            transformation=DistributionFamily(tuple; data=:site),
                        ),
                        sd=Regression(Intercept(2); transformation=exp),
                    );
                    transformation=DistributionFamily(tuple; data=:age),
                ),
            )),
            sessions_info,
        ).parameters.probability
        @test combined.transformation.data_values == [30, 40, 50, 60]
        @test combined.regressions.mean.transformation.data_values == [1, 1, 2, 2]
        @test combined.regressions.sd.transformation === exp
        @test combined.form === CognitiveModeling.NamedTupleForm()
        #A column must have one value in each session, and a vector a value for each session
        @test_throws "HierarchicalRegressionParameters reads the data of probability from the column wave, which has the values [1, 2] in the session \"S1\". Each session must have one value of every column that is read for the sessions." prepared_probability(
            DistributionFamily(tuple; data=:wave)
        )
        @test_throws "The table that the sessions were split from has no column iq." prepared_probability(
            DistributionFamily(tuple; data=:iq)
        )
        @test_throws ArgumentError(
            "HierarchicalRegressionParameters was given the data of probability as a vector of 3 values, but there are 4 sessions. The data of a DistributionFamily has the value of each session, in the order of the sessions.",
        ) prepared_probability(DistributionFamily(tuple; data=[0.1, 0.2, 0.3]))

        #A value that stands for a missing one is marked as a missing action of a session is, and the family keeps the values of the sessions that have one beside all of them, and the numbers of the sessions with and without one
        with_missing =
            prepared_probability(DistributionFamily(tuple; data=[0.1, 0.2, missing, 0.4])).transformation
        @test with_missing.data_values isa
            CognitiveModeling.DataColumn{Float64,ImputedValue}
        @test with_missing.data_values[3] === ImputedValue()
        @test with_missing.data_values[[1, 2, 4]] == [0.1, 0.2, 0.4]
        @test with_missing.values_in_data == [0.1, 0.2, 0.4]
        @test with_missing.sessions_with_data == [1, 2, 4] &&
            with_missing.sessions_without_data == [3]
        #In a column, a session has the value on each of its rows
        from_column = prepared_probability(
            DistributionFamily(tuple; data=:rating);
            sessions=grouped_sessions(
                merge(REGRESSION_TABLE, (; rating=[0.1, 0.1, missing, missing, 0.3, 0.4])),
            ),
        ).transformation
        @test from_column.values_in_data == [0.1, 0.3, 0.4]
        @test from_column.sessions_with_data == [1, 3, 4] &&
            from_column.sessions_without_data == [2]
        #Another value can stand for a missing one, and missing is then a value like any other
        by_marker = prepared_probability(
            DistributionFamily(tuple; data=[0.1, -1.0, 0.3, 0.4], missing_data_values=-1),
        ).transformation
        @test by_marker.values_in_data == [0.1, 0.3, 0.4] &&
            by_marker.sessions_without_data == [2]
        without_markers = prepared_probability(
            DistributionFamily(
                tuple; data=[0.1, 0.2, missing, 0.4], missing_data_values=()
            ),
        ).transformation
        @test isequal(without_markers.data_values, [0.1, 0.2, missing, 0.4]) &&
            isempty(without_markers.sessions_without_data)
        #A column that can hold a missing value and has none gives the values as they are
        all_there = prepared_probability(
            DistributionFamily(tuple; data=Union{Missing,Float64}[0.1, 0.2, 0.3, 0.4])
        ).transformation
        @test all_there.data_values isa Vector{Float64} &&
            all_there.values_in_data === all_there.data_values
        #Data without a value for any session is an error
        @test_throws ArgumentError(
            "HierarchicalRegressionParameters reads the data of probability from a vector of values, which has no value for any session. A DistributionFamily without data samples the value of every session.",
        ) prepared_probability(DistributionFamily(tuple; data=fill(missing, 4)))
    end

    @testset "The varying effects of one name are correlated across the regressions, with the prior given for them or the default one" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        #Two regressions with varying effects of the participants, three coefficients in all, and one with varying intercepts of the sessions, one coefficient
        regressions = (;
            probability=Regression(
                Intercept(1),
                VaryingEffects(
                    :participant, Intercept(4), CategoricalPredictor(:diagnosis, 5)
                ),
                VaryingEffects(:id, Intercept(6); name=:session),
            ),
            scale=Regression(Intercept(1), VaryingEffects(:participant, Intercept(7))),
        )
        prepare(; keywords...) = CognitiveModeling.prepare_parameters_model(
            HierarchicalRegressionParameters(regressions; keywords...), sessions_info
        )
        correlated = prepare(; correlation_priors=(; participant=LKJCholeskyPrior(2.0)))
        @test keys(correlated.correlations) === (:participant,)
        participant = correlated.correlations.participant
        @test participant.prior === LKJCholeskyPrior(2.0) &&
            participant.n_coefficients === 3
        @test participant.coefficient_paths === (
            (:probability, :intercept),
            (:probability, :diagnosis_control),
            (:scale, :intercept),
        )
        @test participant.coefficients_of_regressions === (;
            probability=(; intercept=nothing, diagnosis_control=nothing),
            scale=(; intercept=nothing),
        )
        @test participant.places_of_regressions === ((Val(:probability),), (Val(:scale),))
        @test participant.rows === (; probability=1:2, scale=3:3)
        @test participant.levels ===
            correlated.designs.probability.varying_effects.participant.levels
        #Each regression has the rows of its coefficients, and independent varying effects have none
        @test correlated.designs.probability.varying_effects.participant.correlated_rows ===
            1:2
        @test correlated.designs.scale.varying_effects.participant.correlated_rows === 3:3
        @test correlated.designs.probability.varying_effects.session.correlated_rows ===
            nothing
        #The default prior of correlations gives the same, and nothing keeps the deviations independent, for all names or for one
        with_default = prepare(;
            default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0))
        )
        @test with_default.correlations.participant.rows === participant.rows
        @test prepare(; default_priors=DefaultRegressionPriors(; correlation=nothing)).correlations ===
            (;)
        @test prepare(;
            default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
            correlation_priors=(; participant=nothing),
        ).correlations === (;)
        #A prior of another kind is kept as it is, for the inference backend
        @test prepare(; correlation_priors=(; participant=:prior_of_a_backend)).correlations.participant.prior ===
            :prior_of_a_backend
    end

    @testset "The regressions of a combination have a design each, and their varying effects are correlated with those of every regression" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        by_participant = VaryingEffects(:participant, Intercept(4))
        prepared = CognitiveModeling.prepare_parameters_model(
            HierarchicalRegressionParameters(
                (;
                    probability=Regression(Intercept(1), by_participant),
                    rewards=[
                        Regression(ContinuousPredictor(:age, 2), by_participant),
                        Regression(Intercept(3)),
                    ],
                    bias=(;
                        mean=Regression(Intercept(1), by_participant),
                        sd=Regression(Intercept(1)),
                    ),
                    strategy=CombinedRegressions(
                        (Regression(Intercept(1), by_participant),);
                        transformation=DistributionFamily(Pair),
                    ),
                );
                correlation_priors=(; participant=LKJCholeskyPrior(2.0)),
            ),
            sessions_info,
        )
        #The designs are in the form that a combination keeps its regressions in
        designs = prepared.designs
        @test keys(designs) === (:probability, :rewards, :bias, :strategy)
        @test designs.rewards isa Tuple{Any,Any} &&
            designs.bias isa NamedTuple{(:mean, :sd)} &&
            designs.strategy isa Tuple{Any}
        @test designs.rewards[1].design_columns == (; age=[30.0, 40.0, 50.0, 60.0])
        @test designs.rewards[2].coefficient_priors === (; intercept=3)
        #The varying effects of one name are correlated across all the regressions, each named as its variables are
        participant = prepared.correlations.participant
        @test participant.coefficient_paths === (
            (:probability, :intercept),
            (Symbol("rewards.regressions[1]"), :intercept),
            (Symbol("bias.mean"), :intercept),
            (Symbol("strategy.regressions[1]"), :intercept),
        )
        @test participant.places_of_regressions === (
            (Val(:probability),),
            (Val(:rewards), Val(:regressions), (1,)),
            (Val(:bias), Val(:mean)),
            (Val(:strategy), Val(:regressions), (1,)),
        )
        @test designs.probability.varying_effects.participant.correlated_rows === 1:1
        @test designs.rewards[1].varying_effects.participant.correlated_rows === 2:2
        @test designs.bias.mean.varying_effects.participant.correlated_rows === 3:3
        @test designs.strategy[1].varying_effects.participant.correlated_rows === 4:4
    end

    @testset "A prior of correlations must be given for varying effects whose coefficients can be correlated, and only for them" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        prepare(regressions; keywords...) = CognitiveModeling.prepare_parameters_model(
            HierarchicalRegressionParameters(regressions; keywords...), sessions_info
        )
        two_coefficients = (;
            probability=Regression(
                Intercept(1),
                VaryingEffects(
                    :participant, Intercept(4), CategoricalPredictor(:diagnosis, 5)
                ),
            ),
        )
        #A prior of correlations isn't given unless it is, which differs from nothing
        @test DefaultRegressionPriors().correlation ===
            CognitiveModeling.CorrelationPriorNotGiven()
        @test_throws "The varying effects participant have the coefficients probability.intercept, probability.diagnosis_control, whose deviations can be correlated, but no prior of their correlations is given. Give the HierarchicalRegressionParameters default_priors = DefaultRegressionPriors(; correlation = LKJCholeskyPrior(1.0)) for all varying effects, or correlation_priors = (; participant = LKJCholeskyPrior(1.0)) for these, or nothing in either for independent deviations." prepare(
            two_coefficients
        )
        #Varying effects with one coefficient need none, and one given for them is an error
        one_coefficient = (;
            probability=Regression(
                Intercept(1), VaryingEffects(:participant, Intercept(4))
            ),
        )
        @test prepare(one_coefficient).correlations === (;)
        @test_throws "but they have one coefficient, probability.intercept, so there is nothing to correlate." prepare(
            one_coefficient; correlation_priors=(; participant=LKJCholeskyPrior(2.0))
        )
        #Centered varying effects aren't correlated by the default prior, a prior given for them is an error, and those of one name are centered alike
        centered = (;
            probability=Regression(
                Intercept(1),
                VaryingEffects(
                    :participant,
                    Intercept(4),
                    CategoricalPredictor(:diagnosis, 5);
                    centered=true,
                ),
            ),
        )
        @test prepare(
            centered;
            default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
        ).correlations === (;)
        @test_throws "but they are centered, and the deviations of centered varying effects aren't correlated. Give them centered = false to correlate their deviations." prepare(
            centered; correlation_priors=(; participant=LKJCholeskyPrior(2.0))
        )
        mixed = (;
            centered...,
            scale=Regression(Intercept(1), VaryingEffects(:participant, Intercept(7))),
        )
        @test_throws "The varying effects participant are centered in the regressions of probability and not in those of scale, so their deviations can't be correlated. Give them the same centered, or give correlation_priors = (; participant = nothing) for independent deviations." prepare(
            mixed;
            default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
        )
        @test prepare(mixed; correlation_priors=(; participant=nothing)).correlations ===
            (;)
        #Correlated varying effects of one name are over the same columns, and grouped alike
        other_columns = (;
            two_coefficients...,
            scale=Regression(
                Intercept(1), VaryingEffects(:id, Intercept(7); name=:participant)
            ),
        )
        @test_throws "The varying effects participant are over the column participant in the regression of probability and over the column id in that of scale, but correlated varying effects of one name must be over the same columns. Give them names of their own to keep them apart." prepare(
            other_columns; correlation_priors=(; participant=LKJCholeskyPrior(2.0))
        )
        other_groups = (;
            two_coefficients...,
            scale=Regression(
                Intercept(1), VaryingEffects(:participant, Intercept(7); group_by=:site)
            ),
        )
        @test_throws "The varying effects participant are not grouped in the regression of probability and grouped by the column site in that of scale, but correlated varying effects of one name must be grouped alike, with a correlation matrix for each group. Give them names of their own to keep them apart." prepare(
            other_groups; correlation_priors=(; participant=LKJCholeskyPrior(2.0))
        )
        #The prior of correlations is the model's, under the names of the varying effects of its regressions
        @test_throws "The default priors of the regression of probability give the correlations the prior" HierarchicalRegressionParameters((;
            probability=Regression(
                Intercept(1);
                default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
            )
        ))
        @test_throws "correlation_priors gives a prior to the correlations of the varying effects subject, but the regressions have no varying effects of that name. Their varying effects are named (:participant,)." HierarchicalRegressionParameters(
            two_coefficients; correlation_priors=(; subject=nothing)
        )
        #The shape of an LKJ prior is positive
        @test LKJCholeskyPrior(2.0).eta === 2.0
        @test_throws "The shape eta of an LKJCholeskyPrior must be positive, but it is 0." LKJCholeskyPrior(
            0
        )
    end

    @testset "A categorical predictor takes a reference level, coefficients that sum to zero or a coefficient for every level, and terms can read several columns" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        function design_of(terms...)
            return CognitiveModeling.build_regression_design(
                units_of(sessions_info), Regression(terms...), :probability
            )
        end
        #A predictor that is given a name reads its column, and its coefficient takes the name
        renamed = design_of(ContinuousPredictor(:age, 2; name=:years))
        @test renamed.coefficient_priors === (; years=2) &&
            renamed.design_columns == (; years=[30.0, 40.0, 50.0, 60.0])
        #A categorical predictor of several columns has the combinations of their values as its levels, whose coefficients are named by their symbol names
        by_cell = design_of(CategoricalPredictor((:diagnosis, :site), 2))
        @test by_cell.coefficient_priors === (;
            diagnosis_control__site_1=2,
            diagnosis_clinical__site_2=2,
            diagnosis_control__site_2=2,
        )
        @test by_cell.design_columns == (;
            diagnosis_control__site_1=[0.0, 1.0, 0.0, 0.0],
            diagnosis_clinical__site_2=[0.0, 0.0, 1.0, 0.0],
            diagnosis_control__site_2=[0.0, 0.0, 0.0, 1.0],
        )
        @test by_cell.reference_levels ==
            (; diagnosis__site=(; diagnosis="clinical", site=1))
        #Its reference level is given as a NamedTuple of values, and a name of its own names the predictor but not its coefficients
        with_cell_reference = design_of(
            CategoricalPredictor(
                (:diagnosis, :site),
                2;
                reference_level=(; diagnosis="control", site=2),
                name=:cell,
            ),
        )
        @test keys(with_cell_reference.design_columns) == (
            :diagnosis_clinical__site_1,
            :diagnosis_control__site_1,
            :diagnosis_clinical__site_2,
        )
        @test with_cell_reference.reference_levels ==
            (; cell=(; diagnosis="control", site=2))
        #With a coefficient for every level there is no reference level, and of several columns this gives a coefficient for every combination of their values
        every_level = design_of(CategoricalPredictor(:diagnosis, 2; coding=:full_dummy))
        @test every_level.coefficient_priors ===
            (; diagnosis_clinical=2, diagnosis_control=2)
        @test every_level.design_columns == (;
            diagnosis_clinical=[1.0, 0.0, 1.0, 0.0], diagnosis_control=[0.0, 1.0, 0.0, 1.0]
        )
        @test every_level.reference_levels == (; diagnosis=nothing)
        every_cell = design_of(
            CategoricalPredictor((:diagnosis, :site), 3; coding=:full_dummy)
        )
        @test every_cell.coefficient_priors === (;
            diagnosis_clinical__site_1=3,
            diagnosis_control__site_1=3,
            diagnosis_clinical__site_2=3,
            diagnosis_control__site_2=3,
        )
        @test every_cell.design_columns.diagnosis_clinical__site_2 == [0.0, 0.0, 1.0, 0.0]
        #Varying effects of several columns have the combinations of their values as their levels, and are named after them
        by_visit = design_of(VaryingEffects((:participant, :site), Intercept(2)))
        @test by_visit.varying_effects.participant__site.levels == (;
            level_of_each_unit=[1, 1, 2, 2],
            n_levels=2,
            level_symbol_names=[:participant_P1__site_1, :participant_P2__site_2],
            groups=nothing,
            new_levels=nothing,
        )
        #Varying effects over the sessions can be grouped too, each session being a level
        grouped = design_of(VaryingEffects(:id, Intercept(5); group_by=:diagnosis))
        @test grouped.varying_effects.id.levels.groups == (;
            group_of_each_level=[1, 2, 1, 2],
            n_groups=2,
            group_symbol_names=[:clinical, :control],
        )
        @test grouped.varying_effects.id.coefficient_sd_priors ===
            (; intercept=(; clinical=5, control=5))
        #The level that is given as the reference level has no coefficient
        with_reference = design_of(
            CategoricalPredictor(:diagnosis, 2; reference_level="control")
        )
        @test with_reference.design_columns == (; diagnosis_clinical=[1.0, 0.0, 1.0, 0.0])
        @test with_reference.reference_levels == (; diagnosis="control")
        #With effects coding, whose coefficients sum to zero, the sessions of the reference level have -1 in every column, and each predictor is coded as it says
        effects_coded = design_of(
            CategoricalPredictor(:diagnosis, 2; coding=:effects),
            CategoricalPredictor(:id, 3; coding=:effects),
            CategoricalPredictor(:site, 4),
        )
        @test effects_coded.coefficient_priors ===
            (; diagnosis_control=2, id_S2=3, id_S3=3, id_S4=3, site_2=4)
        @test effects_coded.design_columns == (;
            diagnosis_control=[-1.0, 1.0, -1.0, 1.0],
            id_S2=[-1.0, 1.0, 0.0, 0.0],
            id_S3=[-1.0, 0.0, 1.0, 0.0],
            id_S4=[-1.0, 0.0, 0.0, 1.0],
            site_2=[0.0, 0.0, 1.0, 1.0],
        )
    end

    @testset "A categorical predictor can be given its levels, which are then its only levels, in their order" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        function design_of(terms...)
            return CognitiveModeling.build_regression_design(
                units_of(sessions_info), Regression(terms...), :probability
            )
        end
        #The levels set the order of the coefficients, and the first is the reference level unless another is given
        by_site = design_of(CategoricalPredictor(:site, 2; levels=(2, 1)))
        @test by_site.design_columns == (; site_1=[1.0, 1.0, 0.0, 0.0])
        @test by_site.reference_levels == (; site=2)
        @test by_site.levels_of_predictors == (; site=[2, 1])
        every_level = design_of(
            CategoricalPredictor(
                :diagnosis, 2; coding=:full_dummy, levels=("control", "clinical")
            ),
        )
        @test keys(every_level.design_columns) == (:diagnosis_control, :diagnosis_clinical)
        with_reference = design_of(
            CategoricalPredictor(
                :diagnosis,
                2;
                coding=:effects,
                levels=("control", "clinical"),
                reference_level="clinical",
            ),
        )
        @test with_reference.design_columns == (; diagnosis_control=[-1.0, 1.0, -1.0, 1.0])
        #The levels are those after the preprocessing, and those of several columns are the NamedTuples of their values
        site_names(sites) = ifelse.(sites .== 1, "first", "second")
        named_sites = design_of(
            CategoricalPredictor(
                :site, 2; preprocessing=site_names, levels=("second", "first")
            ),
        )
        @test named_sites.design_columns == (; site_first=[1.0, 1.0, 0.0, 0.0])
        cells = (
            (; diagnosis="control", site=2),
            (; diagnosis="clinical", site=1),
            (; diagnosis="control", site=1),
            (; diagnosis="clinical", site=2),
        )
        by_cell = design_of(CategoricalPredictor((:diagnosis, :site), 2; levels=cells))
        @test keys(by_cell.design_columns) == (
            :diagnosis_clinical__site_1,
            :diagnosis_control__site_1,
            :diagnosis_clinical__site_2,
        )
        @test by_cell.reference_levels ==
            (; diagnosis__site=(; diagnosis="control", site=2))
        #A predictor that an interaction was given itself keeps its levels
        @test design_of(
            Interaction(
                (ContinuousPredictor(:age), CategoricalPredictor(:site; levels=(2, 1))), 3
            ),
        ).design_columns == (; age_by_site_1=[30.0, 40.0, 0.0, 0.0])
        #The default priors and settings of a HierarchicalRegressionParameters keep the levels
        prepared = CognitiveModeling.prepare_parameters_model(
            HierarchicalRegressionParameters(
                (; probability=Regression(CategoricalPredictor(:site; levels=(2, 1))));
                default_priors=DefaultRegressionPriors(; categorical_predictor=3),
                default_settings=DefaultRegressionSettings(; coding=:effects),
            ),
            sessions_info,
        )
        @test prepared.designs.probability.coefficient_priors === (; site_1=3)
        @test prepared.designs.probability.design_columns ==
            (; site_1=[1.0, 1.0, -1.0, -1.0])
        #A session with a value that isn't among the levels is an error
        @test_throws "The categorical predictor diagnosis of probability was given the levels (\"control\", \"healthy\"), but the session \"S1\" has the value \"clinical\" in the column diagnosis, which isn't one of them. Give every level that the predictor has in its levels." design_of(
            CategoricalPredictor(:diagnosis, 2; levels=("control", "healthy"))
        )
        @test_throws "The categorical predictor site of probability was given the levels (\"first\", \"third\"), but the session \"S3\" has the value \"second\" in the column site after its preprocessing, which isn't one of them. Give every level that the predictor has in its levels." design_of(
            CategoricalPredictor(
                :site, 2; preprocessing=site_names, levels=("first", "third")
            ),
        )
        #A level that no session has keeps its coefficient, which only its prior informs, with a warning that says so
        with_healthy = @test_logs (
            :warn,
            "The categorical predictor diagnosis of probability was given the levels (\"control\", \"clinical\", \"healthy\"), but no session has \"healthy\" in the column diagnosis, so the data say nothing about the coefficient of \"healthy\", which only its prior informs.",
        ) design_of(
            CategoricalPredictor(:diagnosis, 2; levels=("control", "clinical", "healthy"))
        )
        @test with_healthy.design_columns ==
            (; diagnosis_clinical=[1.0, 0.0, 1.0, 0.0], diagnosis_healthy=zeros(4))
        @test with_healthy.levels_of_predictors ==
            (; diagnosis=["control", "clinical", "healthy"])
        #When it is the reference level, the warning says that the data don't determine the intercept, and how to avoid that
        healthy_first = @test_logs (
            :warn,
            "The categorical predictor diagnosis of probability was given the levels (\"healthy\", \"control\", \"clinical\"), but no session has \"healthy\" in the column diagnosis. \"healthy\" is the reference level, so the data don't determine the intercept: they inform it only together with each coefficient, the priors decide the rest, and the posterior is harder to sample. A reference level that the sessions have, given as reference_level, avoids that.",
        ) design_of(
            CategoricalPredictor(:diagnosis, 2; levels=("healthy", "control", "clinical"))
        )
        @test healthy_first.design_columns == (;
            diagnosis_control=[0.0, 1.0, 0.0, 1.0], diagnosis_clinical=[1.0, 0.0, 1.0, 0.0]
        )
        #With the coding effects it says the same of the intercept, whichever level the sessions don't have, and names each level that they don't have
        effects = @test_logs (
            :warn,
            "The categorical predictor diagnosis of probability was given the levels (\"control\", \"clinical\", \"healthy\", \"other\"), but no session has \"healthy\" or \"other\" in the column diagnosis, so the data say nothing about the coefficients of \"healthy\" and \"other\", which only their priors inform. With the coding :effects, the intercept is the mean of every level, so the data don't determine it: they inform it only together with the coefficients, the priors decide the rest, and the posterior is harder to sample.",
        ) design_of(
            CategoricalPredictor(
                :diagnosis,
                2;
                coding=:effects,
                levels=("control", "clinical", "healthy", "other"),
            ),
        )
        @test effects.design_columns == (;
            diagnosis_clinical=[1.0, -1.0, 1.0, -1.0],
            diagnosis_healthy=[0.0, -1.0, 0.0, -1.0],
            diagnosis_other=[0.0, -1.0, 0.0, -1.0],
        )
    end

    @testset "An interaction has a coefficient for each combination of its predictors' coefficients, multiplied by their values after the levels are coded" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        function design_of(terms...)
            return CognitiveModeling.build_regression_design(
                units_of(sessions_info), Regression(terms...), :probability
            )
        end
        #Two continuous predictors give one coefficient, multiplied by the product of their values
        continuous = design_of(
            ContinuousPredictor(:age, 1),
            ContinuousPredictor(:site, 2),
            Interaction((:age, :site), 3),
        )
        @test continuous.coefficient_priors === (; age=1, site=2, age_by_site=3)
        @test continuous.design_columns.age_by_site == [30.0, 40.0, 100.0, 120.0]
        #A continuous and a categorical predictor give one for each coefficient of the categorical predictor, coded as the predictor is
        mixed = design_of(
            ContinuousPredictor(:age, 1),
            CategoricalPredictor(:diagnosis, 2; coding=:effects),
            Interaction((:age, :diagnosis), 3),
        )
        @test mixed.design_columns.age_by_diagnosis_control == [-30.0, 40.0, -50.0, 60.0]
        every_level = design_of(
            ContinuousPredictor(:age, 1),
            CategoricalPredictor(:diagnosis, 2; coding=:full_dummy),
            Interaction((:age, :diagnosis), 3),
        )
        @test every_level.design_columns.age_by_diagnosis_clinical ==
              [30.0, 0.0, 50.0, 0.0] &&
            every_level.design_columns.age_by_diagnosis_control == [0.0, 40.0, 0.0, 60.0]
        #Three predictors are multiplied together
        three_way = design_of(
            ContinuousPredictor(:age, 1),
            ContinuousPredictor(:site, 1),
            CategoricalPredictor(:diagnosis, 1),
            Interaction((:age, :site, :diagnosis), 4),
        )
        @test three_way.design_columns.age_by_site_by_diagnosis_control ==
            [0.0, 40.0, 0.0, 120.0]
        #Two categorical predictors give one for each combination of levels, with the levels of the first predictor changing slowest, whatever the interaction is named
        crossed_sessions = grouped_sessions((;
            id=["S$i" for i in 1:9],
            condition=repeat(["a", "b", "c"]; inner=3),
            group=repeat(["x", "y", "z"], 3),
            outcome=fill(1.0, 9),
            choice=fill(true, 9),
        ))
        crossed = CognitiveModeling.build_regression_design(
            units_of(crossed_sessions),
            Regression(
                CategoricalPredictor(:condition, 1),
                CategoricalPredictor(:group, 2),
                Interaction((:condition, :group), 3; name=:cell),
            ),
            :probability,
        )
        @test keys(crossed.coefficient_priors) == (
            :condition_b,
            :condition_c,
            :group_y,
            :group_z,
            :condition_b_by_group_y,
            :condition_b_by_group_z,
            :condition_c_by_group_y,
            :condition_c_by_group_z,
        )
        @test crossed.design_columns.condition_c_by_group_y ==
            [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0]
        #Predictors that an interaction is given themselves have no coefficients of their own: here each diagnosis has a slope of the age, and no slope is shared
        slope_of_each_diagnosis = design_of(
            Interaction(
                (
                    ContinuousPredictor(:age),
                    CategoricalPredictor(:diagnosis; coding=:full_dummy),
                ),
                3,
            ),
        )
        @test slope_of_each_diagnosis.coefficient_priors ===
            (; age_by_diagnosis_clinical=3, age_by_diagnosis_control=3)
        @test slope_of_each_diagnosis.design_columns == (;
            age_by_diagnosis_clinical=[30.0, 0.0, 50.0, 0.0],
            age_by_diagnosis_control=[0.0, 40.0, 0.0, 60.0],
        )
        #Their reference levels are kept under the name of the interaction
        @test slope_of_each_diagnosis.reference_levels ==
            (; age_by_diagnosis=(; diagnosis=nothing))
        #One predictor by its name and one itself give the main effect of the first only
        with_one_main_effect = design_of(
            ContinuousPredictor(:age, 1),
            Interaction(
                (:age, CategoricalPredictor(:diagnosis; reference_level="control")), 3
            ),
        )
        @test with_one_main_effect.coefficient_priors ===
            (; age=1, age_by_diagnosis_clinical=3)
        @test with_one_main_effect.design_columns.age_by_diagnosis_clinical ==
            [30.0, 0.0, 50.0, 0.0]
        @test with_one_main_effect.reference_levels ==
            (; age_by_diagnosis=(; diagnosis="control"))
        #A predictor that is given itself can have the name of a term, and another coding
        coded_twice = design_of(
            CategoricalPredictor(:diagnosis, 2),
            Interaction(
                (
                    ContinuousPredictor(:age),
                    CategoricalPredictor(:diagnosis; coding=:full_dummy),
                ),
                3,
            ),
        )
        @test keys(coded_twice.coefficient_priors) ===
            (:diagnosis_control, :age_by_diagnosis_clinical, :age_by_diagnosis_control)
        @test coded_twice.reference_levels ==
            (; diagnosis="clinical", age_by_diagnosis=(; diagnosis=nothing))
        #In varying effects, an interaction multiplies predictors of the same varying effects, and gives varying slopes
        in_varying_effects = design_of(
            VaryingEffects(
                :participant,
                Intercept(1),
                ContinuousPredictor(:age, 2),
                CategoricalPredictor(:diagnosis, 3),
                Interaction((:age, :diagnosis), 4),
            ),
        )
        @test in_varying_effects.varying_effects.participant.coefficient_sd_priors ===
            (; intercept=1, age=2, diagnosis_control=3, age_by_diagnosis_control=4)
        @test in_varying_effects.varying_effects.participant.design_columns.age_by_diagnosis_control ==
            [0.0, 40.0, 0.0, 60.0]
        #Or predictors that it is given themselves, which then have no varying slopes of their own
        themselves_in_varying_effects = design_of(
            VaryingEffects(
                :participant,
                Intercept(1),
                Interaction(
                    (ContinuousPredictor(:age), CategoricalPredictor(:diagnosis)), 4
                ),
            ),
        )
        @test themselves_in_varying_effects.varying_effects.participant.coefficient_sd_priors ===
            (; intercept=1, age_by_diagnosis_control=4)
        @test themselves_in_varying_effects.varying_effects.participant.reference_levels ==
            (; age_by_diagnosis=(; diagnosis="clinical"))
    end

    @testset "The columns of a regression must have one value for each session, of the kind its term needs, and inform every coefficient" begin
        sessions_info = grouped_sessions(REGRESSION_TABLE)
        function design_of(terms...; sessions=sessions_info)
            return CognitiveModeling.build_regression_design(
                units_of(sessions), Regression(terms...), :probability
            )
        end
        @test_throws "HierarchicalRegressionParameters predicts probability from the column wave, which has the values [1, 2] in the session \"S1\". Each session must have one value of every column that is read for the sessions." design_of(
            ContinuousPredictor(:wave, 2)
        )
        @test_throws "HierarchicalRegressionParameters has varying effects of probability for each value of the column wave, which has the values [1, 2] in the session \"S1\"." design_of(
            VaryingEffects(:wave, Intercept(2))
        )
        @test_throws "HierarchicalRegressionParameters predicts probability from the column wave, which has the values [1, 2] in the session \"S1\"." design_of(
            CategoricalPredictor((:diagnosis, :wave), 2)
        )
        @test_throws "HierarchicalRegressionParameters predicts probability from the column diagnosis as a continuous predictor, but it has the value \"clinical\", which isn't a number. Give it as a CategoricalPredictor instead." design_of(
            ContinuousPredictor(:diagnosis, 2)
        )
        @test_throws "The table that the sessions were split from has no column iq." design_of(
            ContinuousPredictor(:iq, 2)
        )
        @test_throws "The table that the sessions were split from has no column block." design_of(
            VaryingEffects((:id, :block), Intercept(2))
        )
        #A categorical predictor with one level has no coefficient, or with a coefficient for every level one that is the same in every session, and warns
        one_diagnosis = grouped_sessions(
            merge(REGRESSION_TABLE, (; diagnosis=fill("clinical", 6)))
        )
        without_coefficient = @test_logs (
            :warn,
            "HierarchicalRegressionParameters predicts probability from the column diagnosis as a categorical predictor, but every session has the value \"clinical\", so there is no difference between levels to estimate, and the predictor has no coefficient.",
        ) design_of(
            Intercept(1), CategoricalPredictor(:diagnosis, 2); sessions=one_diagnosis
        )
        @test keys(without_coefficient.design_columns) === (:intercept,)
        @test without_coefficient.reference_levels.diagnosis == "clinical"
        with_one_coefficient = @test_logs (
            :warn,
            "HierarchicalRegressionParameters predicts probability from the column diagnosis as a categorical predictor, but every session has the value \"clinical\", so its one coefficient is the same in every session, and can't be told apart from an intercept if the regression has one.",
        ) design_of(
            CategoricalPredictor(:diagnosis, 2; coding=:full_dummy); sessions=one_diagnosis
        )
        @test with_one_coefficient.design_columns == (; diagnosis_clinical=ones(4))
        @test_logs (
            :warn,
            r"predicts probability from the columns \(:diagnosis, :participant\) as a categorical predictor, but every session has the value",
        ) design_of(
            CategoricalPredictor((:diagnosis, :participant), 2);
            sessions=grouped_sessions(
                merge(
                    REGRESSION_TABLE,
                    (; diagnosis=fill("clinical", 6), participant=fill("P1", 6)),
                ),
            ),
        )
        #Its reference level must be one of its levels, with the coding effects too, and the error lists them
        @test_throws "The reference level of the categorical predictor diagnosis of probability is \"healthy\", which isn't a value of the column diagnosis. Its values are [\"clinical\", \"control\"]: give one of them as reference_level." design_of(
            CategoricalPredictor(:diagnosis, 2; reference_level="healthy")
        )
        @test_throws "isn't a value of the column diagnosis" design_of(
            CategoricalPredictor(:diagnosis, 2; reference_level="healthy", coding=:effects)
        )
        @test_throws "The reference level of the categorical predictor diagnosis__site of probability is (diagnosis = \"healthy\", site = 1), which isn't a value of the columns (:diagnosis, :site)." design_of(
            CategoricalPredictor(
                (:diagnosis, :site), 2; reference_level=(; diagnosis="healthy", site=1)
            ),
        )
        #P1 has a clinical session and a control session, so its level of the varying effects is in no one group
        @test_throws "HierarchicalRegressionParameters groups the varying effects participant of probability by (:diagnosis,), but the sessions of P1 are in the groups clinical, control. The sessions of one level of varying effects must all be in one group." design_of(
            VaryingEffects(:participant, Intercept(2); group_by=:diagnosis)
        )
        #No session is a control at the second site, so nothing informs the coefficient of that combination
        no_control_at_site_2 = grouped_sessions(
            merge(
                REGRESSION_TABLE,
                (;
                    diagnosis=[
                        "clinical", "clinical", "control", "control", "clinical", "clinical"
                    ]
                ),
            ),
        )
        @test_throws "The coefficient diagnosis_control_by_site_2 of the interaction diagnosis_by_site of the regression of probability is multiplied by zero in every session, such as when no session has that combination of levels, so it can't be estimated." design_of(
            CategoricalPredictor(:diagnosis, 2),
            CategoricalPredictor(:site, 3),
            Interaction((:diagnosis, :site), 4);
            sessions=no_control_at_site_2,
        )
        #Each participant has one site, so a varying slope of the site can't be told apart from the varying intercept
        @test_throws "The varying slope site of the varying effects participant of probability has one value in all the sessions of each level, so it can't be told apart from a varying intercept. A varying slope needs values that differ between the sessions of a level, such as a condition that changes within a participant." design_of(
            VaryingEffects(:participant, Intercept(2), ContinuousPredictor(:site, 3))
        )
        #The coefficient of a level can't take the name of another coefficient
        with_clashing_column = grouped_sessions(
            merge(REGRESSION_TABLE, (; diagnosis_control=[1, 1, 2, 2, 3, 4]))
        )
        @test_throws "The coefficients of the regression of probability must each have a name of their own, but more than one is named diagnosis_control. The coefficient of a level of a categorical predictor is named after the predictor and the level, as in diagnosis_clinical." design_of(
            ContinuousPredictor(:diagnosis_control, 2),
            CategoricalPredictor(:diagnosis, 3);
            sessions=with_clashing_column,
        )
        #Sessions that were given already prepared have no table to read a column from
        without_table = MultipleSessionsInfo(
            sessions_info.sessions, sessions_info.session_ids
        )
        @test_throws "The sessions were given already prepared, without the table they came from, so they have no column age." design_of(
            ContinuousPredictor(:age, 2); sessions=without_table
        )
    end

    @testset "A session without a predictor is an error by default, and is left out of the full model with drop_missing_predictor_rows = nothing, with a warning, and with true, without it" begin
        #S2 has no age and S4 no participant, in every one of their rows
        table = merge(
            REGRESSION_TABLE,
            (;
                age=[30, 30, missing, missing, 50, 60],
                participant=["P1", "P1", "P1", "P1", "P2", missing],
            ),
        )
        sessions_info = grouped_sessions(table)
        terms = (
            Intercept(2),
            ContinuousPredictor(:age, 3),
            VaryingEffects(:participant, Intercept(4)),
        )
        regressions_model(; keywords...) = HierarchicalRegressionParameters(
            (; probability=Regression(terms...)); keywords...
        )

        #Each term reads its own columns, a predictor given by its name none, and varying effects those of their levels, their groups and their terms
        @test CognitiveModeling.columns_read_by(Intercept(2)) === ()
        @test CognitiveModeling.columns_read_by(ContinuousPredictor(:age, 2)) === (:age,)
        @test CognitiveModeling.columns_read_by(
            CategoricalPredictor((:diagnosis, :site), 2)
        ) === (:diagnosis, :site)
        @test CognitiveModeling.columns_read_by(
            Interaction((:age, CategoricalPredictor(:diagnosis)), 2)
        ) === (:diagnosis,)
        @test CognitiveModeling.columns_read_by(
            VaryingEffects(
                :participant, Intercept(2), ContinuousPredictor(:age, 3); group_by=:site
            ),
        ) === (:participant, :site, :age)

        #The columns of every regression, each once, in the order they are read in
        two_regressions = HierarchicalRegressionParameters((;
            probability=Regression(terms...),
            scale=Regression(
                Intercept(2),
                CategoricalPredictor(:diagnosis, 3),
                ContinuousPredictor(:age, 3),
            ),
        ))
        @test CognitiveModeling.columns_read_by_regressions(two_regressions) ==
            [:age, :participant, :diagnosis]
        @test CognitiveModeling.sessions_without_predictors(
            two_regressions, sessions_info
        ) == [:age => [2], :participant => [4]]

        #By default the flag is false, no session is left out, and preparing the model is an error that names the first column, how many sessions lack it and the first of them, as it is for the parameter model on its own
        @test regressions_model().drop_missing_predictor_rows === false
        @test CognitiveModeling.sessions_to_leave_out(regressions_model(), sessions_info) ==
            Int[]
        message = "HierarchicalRegressionParameters reads the column age, which is missing in 1 of the 4 sessions, the first of them \"S2\". A regression needs the value of every column that it reads in every session. With drop_missing_predictor_rows = true, a full model leaves the sessions without one out, and with nothing it leaves them out with a warning that names them."
        @test_throws message CognitiveModeling.prepare_full_model(
            sessions_info, regressions_model()
        )
        @test_throws message CognitiveModeling.prepare_parameters_model(
            regressions_model(), sessions_info
        )

        #With the flag nothing, a full model leaves the sessions without a predictor out, with a warning that names them
        warning = "HierarchicalRegressionParameters leaves 2 of the 4 sessions out of the full model, since they have no value of a column that its regressions read: age in the session \"S2\"; participant in the session \"S4\". Set drop_missing_predictor_rows = true to leave them out without this warning, or false to make a session without a predictor an error."
        prepared_with_warning = @test_logs (:warn, warning) CognitiveModeling.prepare_full_model(
            sessions_info, regressions_model(; drop_missing_predictor_rows=nothing)
        )
        @test prepared_with_warning.sessions_info.session_ids == ["S1", "S3"]

        #With the flag true, the full model is prepared for the sessions that are left, without a message
        dropping = regressions_model(; drop_missing_predictor_rows=true)
        @test dropping.drop_missing_predictor_rows === true
        prepared = @test_logs CognitiveModeling.prepare_full_model(sessions_info, dropping)
        @test prepared.sessions_info.session_ids == ["S1", "S3"]
        @test CognitiveModeling.n_sessions(prepared.sessions_info) == 2
        design = prepared.parameters_model.designs.probability
        @test design.design_columns.age == [30.0, 50.0]
        @test design.varying_effects.participant.levels.level_of_each_unit == [1, 2]
        @test prepared.parameters_model.drop_missing_predictor_rows === true

        #The sessions that are left keep their data identifiers and their rows in the table
        left = CognitiveModeling.without_sessions(sessions_info, [2, 4])
        @test left.session_ids == ["S1", "S3"]
        @test left.session_rows == [[1, 2], [5]]
        @test left.table === sessions_info.table
        @test left.column_settings === sessions_info.column_settings

        #A composite leaves out the sessions that any of its parts leaves out, and a parameter model of another kind none
        composite = CompositeParameters(dropping, FixedParameters((; scale=2.0)))
        @test (@test_logs CognitiveModeling.sessions_to_leave_out(
            composite, sessions_info
        )) == [2, 4]
        @test CognitiveModeling.sessions_to_leave_out(
            FixedParameters((; scale=2.0)), sessions_info
        ) == Int[]

        #A column that is missing in some of the rows of a session only has two values there, which stays an error
        partly_missing = grouped_sessions(
            merge(REGRESSION_TABLE, (; age=[30, missing, 40, 40, 50, 60]))
        )
        @test CognitiveModeling.sessions_to_leave_out(dropping, partly_missing) == Int[]
        @test_throws "in the session \"S1\". Each session must have one value of every column" CognitiveModeling.prepare_full_model(
            partly_missing, dropping
        )

        #Leaving every session out is an error
        none_left = grouped_sessions(merge(REGRESSION_TABLE, (; age=fill(missing, 6))))
        @test_throws "The parameter model leaves every one of the 4 sessions out of the full model, so there is no session to fit." CognitiveModeling.prepare_full_model(
            none_left, dropping
        )

        #With many sessions without a value, the first five are named
        @test CognitiveModeling.describe_sessions_without_predictors(
            [:age => [1, 2, 3, 4]], sessions_info
        ) == "age in the sessions \"S1\", \"S2\", \"S3\" and \"S4\""
        many = MultipleSessionsInfo(
            repeat(sessions_info.sessions, 2), ["A", "B", "C", "D", "E", "F", "G", "H"]
        )
        @test CognitiveModeling.describe_sessions_without_predictors(
            [:age => collect(1:7)], many
        ) == "age in the sessions \"A\", \"B\", \"C\", \"D\", \"E\" and 2 others"

        #The same sessions are left out of a new table that the full model is conditioned on, before its sessions are compared with the model's
        other_choices = merge(table, (; choice=[false, true, true, true, true, false]))
        conditioned = @test_logs condition_sessions(prepared, other_choices)
        @test conditioned.sessions_info.session_ids == ["S1", "S3"]
        @test conditioned.sessions_info.sessions[1].actions.choice == [false, true]
        #In a table where S2 has its age, it is a session that the model doesn't have, with a number above those of the model's two sessions
        with_age = merge(other_choices, (; age=[30, 30, 40, 40, 50, 60]))
        with_new_session = @test_logs (
            :info, r"The table has 1 session that the model doesn't have: \"S2\"\."
        ) condition_sessions(prepared, with_age)
        @test with_new_session.sessions_info.session_ids == ["S1", "S2", "S3"]
        @test with_new_session.sessions_info.session_numbers.numbers == [1, 3, 2]
        @test with_new_session.parameters_model.designs.probability.design_columns.age ==
            [30.0, 40.0, 50.0]
    end

    @testset "CompositeParameters takes parts which give different parameters" begin
        sampled = IndependentParameters((; probability=1))
        fixed = FixedParameters((; scale=2.0))
        composite = CompositeParameters(sampled, fixed)
        @test composite.parts === (sampled, fixed)
        @test CognitiveModeling.parameter_names(composite) === (:probability, :scale)
        #A part given by keyword has a name, and comes after the parts without one
        named = CompositeParameters(sampled; noise=fixed)
        @test named.parts === (sampled, fixed)
        @test CognitiveModeling.part_names(named) === (nothing, :noise)
        @test CognitiveModeling.part_names(composite) === (nothing, nothing)
        @test CognitiveModeling.part_names(CompositeParameters(; noise=fixed)) === (:noise,)
        @test CognitiveModeling.parameter_names(named) === (:probability, :scale)
        @test_throws "The part noise of CompositeParameters is of type Float64, but every part must be a parameter model, a subtype of AbstractParametersModel." CompositeParameters(
            sampled; noise=2.0
        )
        @test_throws "Two parts of CompositeParameters give the parameter probability" CompositeParameters(
            sampled; noise=FixedParameters((; probability=0.5))
        )
        #It samples when any part does
        @test CognitiveModeling.estimates_parameters(composite)
        @test !CognitiveModeling.estimates_parameters(
            CompositeParameters(fixed, NoParameters())
        )
        #Two parts can't give the same parameter, which is checked for the parts that tell their parameters
        @test_throws "Two parts of CompositeParameters give the parameter probability, of the types IndependentParameters and FixedParameters. Each parameter must come from one part." CompositeParameters(
            sampled, FixedParameters((; probability=0.5))
        )
        with_own = CompositeParameters(sampled, ParametersModelOfOwn())
        @test CognitiveModeling.parameter_names(with_own) === nothing
        #What the parts give of one kind is merged when it runs, where the others are checked
        @test CognitiveModeling.merge_entries_of_parts(
            (; probability=[0.2, 0.3]), (; scale=[2.0, 2.0]), "parameters", "parameter"
        ) == (; probability=[0.2, 0.3], scale=[2.0, 2.0])
        @test_throws "Two parts of CompositeParameters give the parameters (:scale,). Each parameter must come from one part." CognitiveModeling.merge_entries_of_parts(
            (; probability=[0.2], scale=[1.0]), (; scale=[2.0]), "parameters", "parameter"
        )
        @test @inferred(
            CognitiveModeling.merge_entries_of_parts(
                (; probability=[0.2]), (; scale=[2.0]), "parameters", "parameter"
            )
        ) == (; probability=[0.2], scale=[2.0])
        @test_throws ArgumentError CognitiveModeling.throw_parts_give_same_entries(
            (:scale,), "parameters", "parameter"
        )
        #The names that both have are found when the code is compiled, in the order of the first
        @test @inferred(
            CognitiveModeling.names_in_both(
                (; probability=1, scale=2, bias=3), (; bias=4, noise=5, probability=6)
            )
        ) === (:probability, :bias)
        @test CognitiveModeling.names_in_both((; probability=1), (; scale=2)) === ()
        @test CognitiveModeling.names_in_both((;), (; scale=2)) === ()
        allocated_by_merge(entries, other_entries) = @allocated(
            CognitiveModeling.merge_entries_of_parts(
                entries, other_entries, "parameters", "parameter"
            )
        )
        allocated_by_merge((; probability=[0.2]), (; scale=[2.0]))
        @test allocated_by_merge((; probability=[0.2]), (; scale=[2.0])) == 0
    end

    @testset "What the parts of a CompositeParameters return is merged, with one rule for the parameters and for what they computed beside them" begin
        given_by_first = ParametersModelOutput((; probability=[0.2, 0.3]))
        given_by_second = ParametersModelOutput((;
            scale=[2.0, 2.0], environment__reward_probability=[0.7, 0.8]
        ))
        merged_parameters = CognitiveModeling.merge_outputs_of_parts(
            given_by_first, given_by_second
        )
        @test merged_parameters.cognitive_parameters ==
            (; probability=[0.2, 0.3], scale=[2.0, 2.0])
        @test merged_parameters.environment_parameters == (; reward_probability=[0.7, 0.8])
        @test merged_parameters.additional_output === (;)

        #What the parts computed beside their parameters is merged as it is, whether or not a part has a name
        with_mean = ParametersModelOutput(
            (; probability=[0.2, 0.3]); additional_output=(; mean_probability=0.25)
        )
        with_sum = ParametersModelOutput(
            (; scale=[2.0, 2.0]); additional_output=(; sum_of_scales=4.0)
        )
        @test CognitiveModeling.merge_outputs_of_parts(with_mean, given_by_second).additional_output ===
            (; mean_probability=0.25)
        merged = CognitiveModeling.merge_outputs_of_parts(
            with_mean,
            CognitiveModeling.merge_outputs_of_parts(with_sum, ParametersModelOutput((;))),
        )
        @test merged.cognitive_parameters == (; probability=[0.2, 0.3], scale=[2.0, 2.0])
        @test merged.additional_output === (; mean_probability=0.25, sum_of_scales=4.0)
        @test @inferred(CognitiveModeling.merge_outputs_of_parts(with_mean, with_sum)) isa
            ParametersModelOutput

        #Two parts can't give the same parameter, of either model, or the same entry of the additional output
        @test_throws "Two parts of CompositeParameters give the parameters (:probability,). Each parameter must come from one part." CognitiveModeling.merge_outputs_of_parts(
            with_mean, given_by_first
        )
        @test_throws "Two parts of CompositeParameters give the parameters of the environment (:reward_probability,). Each parameter must come from one part." CognitiveModeling.merge_outputs_of_parts(
            given_by_second,
            ParametersModelOutput((; environment__reward_probability=[0.1, 0.2])),
        )
        @test_throws "Two parts of CompositeParameters give the additional outputs (:mean_probability,). Each entry of the additional output must come from one part." CognitiveModeling.merge_outputs_of_parts(
            with_mean,
            ParametersModelOutput(
                (; scale=[2.0, 2.0]); additional_output=(; mean_probability=0.5)
            ),
        )
    end

    @testset "A tuple or a NamedTuple of parameter models is made into a CompositeParameters" begin
        sampled = IndependentParameters((; probability=1))
        fixed = FixedParameters((; scale=2.0))
        composite = CompositeParameters(sampled, fixed)
        #A tuple of parameter models is made into a composite of them, a NamedTuple into one with each part under its name, and anything else is left as it is
        @test CognitiveModeling.as_parameters_model(sampled) === sampled
        @test CognitiveModeling.as_parameters_model((sampled, fixed)) === composite
        from_named_tuple = CognitiveModeling.as_parameters_model((;
            learning=sampled, noise=fixed
        ))
        @test from_named_tuple === CompositeParameters(; learning=sampled, noise=fixed)
        @test CognitiveModeling.part_names(from_named_tuple) === (:learning, :noise)
        @test CognitiveModeling.as_parameters_model(2.0) === 2.0
        @test_throws "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it was given a tuple whose part 2 has type Float64. A tuple of parameter models is made into a CompositeParameters of them." CognitiveModeling.as_parameters_model((
            sampled, 2.0
        ))
        @test_throws "but it was given a NamedTuple whose noise has type Float64. A NamedTuple of parameter models is made into a CompositeParameters of them, each under its name." CognitiveModeling.as_parameters_model((;
            learning=sampled, noise=2.0
        ))
    end

    @testset "Preparing a model for the sessions looks up values, finds groups, and prepares the parts of a composite" begin
        sessions_info = grouped_sessions()
        by_session = SessionwiseFixedParameters(
            Dict(
                "S4" => (; probability=0.4),
                "S1" => (; probability=0.1),
                "S3" => (; probability=0.3),
                "S2" => (; probability=0.2),
            ),
        )
        #The values are then one vector for each parameter, in the order of the sessions, in the same kind of model
        looked_up = CognitiveModeling.prepare_parameters_model(by_session, sessions_info)
        @test looked_up isa SessionwiseFixedParameters
        @test looked_up.parameters_by_session == (; probability=[0.1, 0.2, 0.3, 0.4])
        @test CognitiveModeling.parameter_names(looked_up) === (:probability,)
        @test !CognitiveModeling.estimates_parameters(looked_up)
        #Preparing it again changes nothing, and the values can be given this way from the start
        @test CognitiveModeling.prepare_parameters_model(looked_up, sessions_info).parameters_by_session ===
            looked_up.parameters_by_session
        @test_throws "SessionwiseFixedParameters has 2 values of probability, but there are 4 sessions. A vector must have one value for every session, in the order of the sessions." CognitiveModeling.prepare_parameters_model(
            SessionwiseFixedParameters((; probability=[0.1, 0.2])), sessions_info
        )

        hierarchical = HierarchicalGroupedParameters((;
            probability=HierarchicalParameter((; mean=1, sd=2); group_by=:diagnosis),
            scale=HierarchicalParameter((; mean=1, sd=2)),
        ))
        #The groups are kept in the same kind of model, in a field that is nothing until then
        @test hierarchical.groups === nothing
        grouped = CognitiveModeling.prepare_parameters_model(hierarchical, sessions_info)
        @test grouped isa HierarchicalGroupedParameters
        @test grouped.parameters === hierarchical.parameters
        @test grouped.groups.probability.group_of_each_session == [1, 2, 1, 2]
        @test grouped.groups.scale.n_groups == 1
        #The priors of the group-level parameters are under the symbol name of each group, and are the priors themselves without groups
        @test grouped.groups.probability.group_priors ===
            (; mean=(; clinical=1, control=1), sd=(; clinical=2, control=2))
        @test grouped.groups.scale.group_priors === (; mean=1, sd=2)
        @test CognitiveModeling.parameter_names(grouped) === (:probability, :scale)

        #A model with nothing to prepare is returned as it is, and so is one of one's own
        sampled = IndependentParameters((; scale=1))
        @test CognitiveModeling.prepare_parameters_model(sampled, sessions_info) === sampled
        @test CognitiveModeling.prepare_parameters_model(
            ParametersModelOfOwn(), sessions_info
        ) === ParametersModelOfOwn()
        composite = CognitiveModeling.prepare_parameters_model(
            CompositeParameters(by_session, sampled), sessions_info
        )
        @test composite.parts[1].parameters_by_session ==
              (; probability=[0.1, 0.2, 0.3, 0.4]) && composite.parts[2] === sampled
        #The parts keep their names
        named = CognitiveModeling.prepare_parameters_model(
            CompositeParameters(sampled; by_session), sessions_info
        )
        @test CognitiveModeling.part_names(named) === (nothing, :by_session) &&
            named.parts[2].parameters_by_session == (; probability=[0.1, 0.2, 0.3, 0.4])
    end
end
