## The parameter models on their own, with the three sessions of FULL_TABLE, S1, S2 and S3 ##

#The Turing.jl model of a parameter model prepared for the sessions, as the full model prepares it
function prepared_turing_model(parameters_model, sessions_info)
    return CognitiveModeling.turing_parameters_model(
        CognitiveModeling.prepare_parameters_model(parameters_model, sessions_info),
        sessions_info,
    )
end

#Parameter models of their own for the parts of a composite, each giving one parameter and something beside it: the
#learning rate of every session with its logit, and the inverse temperatures with their sum
struct LearningRateWithItsLogit <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::LearningRateWithItsLogit, sessions_info::MultipleSessionsInfo
)
    learning_rate ~ Beta(2, 2)
    return ParametersModelOutput(
        (; learning_rate=fill(learning_rate, CognitiveModeling.n_sessions(sessions_info)));
        additional_output=(; logit_learning_rate=log(learning_rate / (1 - learning_rate))),
    )
end
struct InverseTemperaturesWithTheirSum <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::InverseTemperaturesWithTheirSum, sessions_info::MultipleSessionsInfo
)
    inverse_temperature ~
    filldist(LogNormal(0, 0.5), CognitiveModeling.n_sessions(sessions_info))
    return ParametersModelOutput(
        (; inverse_temperature);
        additional_output=(; sum_of_inverse_temperatures=sum(inverse_temperature)),
    )
end

#A parameter model of its own which gives the inverse temperatures with their logit under the name that
#LearningRateWithItsLogit gives its own under, so that the two can't be parts of one composite
struct InverseTemperaturesWithSameEntry <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::InverseTemperaturesWithSameEntry, sessions_info::MultipleSessionsInfo
)
    inverse_temperature ~
    filldist(LogNormal(0, 0.5), CognitiveModeling.n_sessions(sessions_info))
    return ParametersModelOutput(
        (; inverse_temperature); additional_output=(; logit_learning_rate=0.0)
    )
end

@testset "turing_parameters_model" begin
    sessions_info = sessions_for_test(; impute_missing_actions=false)

    @testset "NoParameters gives no parameters, and samples nothing" begin
        model = CognitiveModeling.turing_parameters_model(NoParameters(), sessions_info)
        @test model() === ParametersModelOutput((;))
        @test isempty(keys(rand(Xoshiro(1), model)))
    end

    @testset "FixedParameters gives every session the same values, and samples nothing" begin
        model = CognitiveModeling.turing_parameters_model(
            FixedParameters((; learning_rate=0.3, inverse_temperature=2.0)), sessions_info
        )
        @test model().cognitive_parameters ==
            (; learning_rate=fill(0.3, 3), inverse_temperature=fill(2.0, 3))
        @test isempty(keys(rand(Xoshiro(1), model)))
        @test logjoint(model, (;)) == 0
    end

    @testset "SessionwiseFixedParameters gives each session its own values, found by its data identifier, and samples nothing" begin
        model = CognitiveModeling.turing_parameters_model(
            SessionwiseFixedParameters((;
                S3=(; learning_rate=0.4, inverse_temperature=3.0),
                S1=(; learning_rate=0.2, inverse_temperature=1.0),
                S2=(; learning_rate=0.3, inverse_temperature=2.0),
            )),
            sessions_info,
        )
        @test model().cognitive_parameters ==
            (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0])
        @test isempty(keys(rand(Xoshiro(1), model)))
        #The same from a dictionary keyed by the sessions' data identifiers
        from_dictionary = CognitiveModeling.turing_parameters_model(
            SessionwiseFixedParameters(
                Dict(
                    "S3" => (; learning_rate=0.4, inverse_temperature=3.0),
                    "S1" => (; learning_rate=0.2, inverse_temperature=1.0),
                    "S2" => (; learning_rate=0.3, inverse_temperature=2.0),
                ),
            ),
            sessions_info,
        )
        @test from_dictionary().cognitive_parameters == model().cognitive_parameters
        @test_throws "SessionwiseFixedParameters has no parameters for the session S3. It has parameters for (:S1, :S2)." CognitiveModeling.turing_parameters_model(
            SessionwiseFixedParameters((;
                S1=(; learning_rate=0.2), S2=(; learning_rate=0.3)
            )),
            sessions_info,
        )()
    end

    @testset "IdenticalParameters samples each parameter once, as name.shared, and gives its value to every session" begin
        model = CognitiveModeling.turing_parameters_model(
            IdenticalParameters(FULL_PRIORS), sessions_info
        )
        @test Set(keys(rand(Xoshiro(1), model))) ==
            Set([@varname(learning_rate.shared), @varname(inverse_temperature.shared)])
        given = Dict(
            @varname(learning_rate.shared) => 0.3,
            @varname(inverse_temperature.shared) => 2.0,
        )
        @test returned(model, given).cognitive_parameters ==
            (; learning_rate=fill(0.3, 3), inverse_temperature=fill(2.0, 3))
        @test logjoint(model, given) ≈
            logpdf(Beta(2, 2), 0.3) + logpdf(LogNormal(0, 0.5), 2.0)
    end

    @testset "IndependentParameters samples each parameter for every session, as the vector name.sessions" begin
        model = CognitiveModeling.turing_parameters_model(
            IndependentParameters(FULL_PRIORS), sessions_info
        )
        values = rand(Xoshiro(1), model)
        @test Set(keys(values)) == Set([
            @varname(learning_rate.sessions), @varname(inverse_temperature.sessions)
        ])
        @test length(values[@varname(learning_rate.sessions)]) == 3
        given = Dict(
            @varname(learning_rate.sessions) => [0.2, 0.3, 0.4],
            @varname(inverse_temperature.sessions) => [1.0, 2.0, 3.0],
        )
        @test returned(model, given).cognitive_parameters ==
            (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0])
        @test logjoint(model, given) ≈
            sum(logpdf.(Beta(2, 2), [0.2, 0.3, 0.4])) +
              sum(logpdf.(LogNormal(0, 0.5), [1.0, 2.0, 3.0]))
    end

    @testset "Without priors, the kinds that sample give no parameters, and sample nothing" begin
        for parameters_model in (IdenticalParameters((;)), IndependentParameters((;)))
            model = CognitiveModeling.turing_parameters_model(
                parameters_model, sessions_info
            )
            @test model().cognitive_parameters === (;)
            @test isempty(keys(rand(Xoshiro(1), model)))
        end
    end
end

## The parameter models which sample from the distributions of groups, or combine others ##

@testset "HierarchicalGroupedParameters and CompositeParameters" begin
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()),
        GROUPED_FULL_TABLE;
        impute_missing_actions=false,
    )

    @testset "Each session's value is its group's mean plus a standard normal value times its group's standard deviation, transformed" begin
        hierarchical = HierarchicalGroupedParameters((;
            learning_rate=HierarchicalParameter(
                GROUP_PRIORS; transformation=to_unit_interval, group_by=:group
            ),
            inverse_temperature=HierarchicalParameter(GROUP_PRIORS; transformation=exp),
        ))
        model = CognitiveModeling.turing_parameters_model(
            CognitiveModeling.prepare_parameters_model(hierarchical, sessions_info),
            sessions_info,
        )
        #The learning rate has two groups, with the values of each parameter of its distribution under their names, the inverse temperature one value of each, and every session has a standard normal value, session_z
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(learning_rate.mean.group),
            @varname(learning_rate.sd.group),
            @varname(learning_rate.session_z),
            @varname(inverse_temperature.mean.group),
            @varname(inverse_temperature.sd.group),
            @varname(inverse_temperature.session_z),
        ])
        @test keys(rand(Xoshiro(1), model)[@varname(learning_rate.mean.group)]) == (:a, :b)
        @test rand(Xoshiro(1), model)[@varname(inverse_temperature.mean.group)] isa Real
        values = Dict(
            @varname(learning_rate.mean.group) => (; a=0.5, b=-1.0),
            @varname(learning_rate.sd.group) => (; a=1.0, b=2.0),
            @varname(learning_rate.session_z) => [0.1, 0.2, -0.3],
            @varname(inverse_temperature.mean.group) => 0.3,
            @varname(inverse_temperature.sd.group) => 0.5,
            @varname(inverse_temperature.session_z) => [1.0, 0.0, -1.0],
        )
        parameters = returned(model, values).cognitive_parameters
        @test parameters.learning_rate ≈
            to_unit_interval.([0.5 + 1.0 * 0.1, -1.0 + 2.0 * 0.2, 0.5 + 1.0 * -0.3])
        @test parameters.inverse_temperature ≈ exp.(0.3 .+ 0.5 .* [1.0, 0.0, -1.0])
        @test logjoint(model, values) ≈
            sum(logpdf.(Normal(0, 1), [0.5, -1.0, 0.3])) +
              sum(logpdf.(Exponential(1), [1.0, 2.0, 0.5])) +
              sum(logpdf.(Normal(), [0.1, 0.2, -0.3, 1.0, 0.0, -1.0]))
        #A model that wasn't prepared is an error, which says how to prepare it
        @test_throws "A HierarchicalGroupedParameters must be prepared for the sessions with prepare_parameters_model(parameters_model, sessions_info) before turing_parameters_model makes its Turing.jl model, as full_model does." CognitiveModeling.turing_parameters_model(
            hierarchical, sessions_info
        )
    end

    @testset "A centered parameter is sampled from the distribution of its group, as name.sessions" begin
        centered = HierarchicalGroupedParameters((;
            learning_rate=HierarchicalParameter(
                GROUP_PRIORS;
                transformation=to_unit_interval,
                group_by=:group,
                centered=true,
            ),
        ))
        model = CognitiveModeling.turing_parameters_model(
            CognitiveModeling.prepare_parameters_model(centered, sessions_info),
            sessions_info,
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(learning_rate.mean.group),
            @varname(learning_rate.sd.group),
            @varname(learning_rate.sessions),
        ])
        values = Dict(
            @varname(learning_rate.mean.group) => (; a=0.5, b=-1.0),
            @varname(learning_rate.sd.group) => (; a=1.0, b=2.0),
            @varname(learning_rate.sessions) => [0.6, -0.6, 0.2],
        )
        @test returned(model, values).cognitive_parameters.learning_rate ≈
            to_unit_interval.([0.6, -0.6, 0.2])
        @test logjoint(model, values) ≈
            sum(logpdf.(Normal(0, 1), [0.5, -1.0])) +
              sum(logpdf.(Exponential(1), [1.0, 2.0])) +
              logpdf(Normal(0.5, 1.0), 0.6) +
              logpdf(Normal(-1.0, 2.0), -0.6) +
              logpdf(Normal(0.5, 1.0), 0.2)
    end

    @testset "Another distribution takes the group's values of its parameters, in the order of the priors" begin
        with_laplace = HierarchicalGroupedParameters((;
            learning_rate=HierarchicalParameter(
                (; location=Normal(0, 1), spread=Exponential(1));
                distribution=(location, spread) -> Laplace(location, spread),
                transformation=to_unit_interval,
            ),
        ))
        model = CognitiveModeling.turing_parameters_model(
            CognitiveModeling.prepare_parameters_model(with_laplace, sessions_info),
            sessions_info,
        )
        values = Dict(
            @varname(learning_rate.location.group) => 0.5,
            @varname(learning_rate.spread.group) => 2.0,
            @varname(learning_rate.sessions) => [0.6, -0.6, 0.2],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        @test logjoint(model, values) ≈
            logpdf(Normal(0, 1), 0.5) +
              logpdf(Exponential(1), 2.0) +
              sum(logpdf.(Laplace(0.5, 2.0), [0.6, -0.6, 0.2]))
    end

    @testset "A composite runs each part with its own variables, and merges what they give" begin
        composite = CompositeParameters(
            HierarchicalGroupedParameters((;
                learning_rate=HierarchicalParameter(
                    GROUP_PRIORS; transformation=to_unit_interval
                )
            )),
            IndependentParameters((; inverse_temperature=LogNormal(0, 0.5))),
        )
        model = CognitiveModeling.turing_parameters_model(
            CognitiveModeling.prepare_parameters_model(composite, sessions_info),
            sessions_info,
        )
        values = Dict(
            @varname(learning_rate.mean.group) => 0.5,
            @varname(learning_rate.sd.group) => 1.0,
            @varname(learning_rate.session_z) => [0.1, 0.2, -0.3],
            @varname(inverse_temperature.sessions) => [1.0, 2.0, 3.0],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        parameters = returned(model, values).cognitive_parameters
        @test keys(parameters) == (:learning_rate, :inverse_temperature)
        @test parameters.learning_rate ≈ to_unit_interval.(0.5 .+ [0.1, 0.2, -0.3])
        @test parameters.inverse_temperature == [1.0, 2.0, 3.0]
        #Parts that don't tell which parameters they give are checked when the model runs
        twice = CompositeParameters(SharedLearningRate(), SharedLearningRate())
        @test_throws "Two parts of CompositeParameters give the parameters (:learning_rate, :inverse_temperature). Each parameter must come from one part." rand(
            Xoshiro(1), CognitiveModeling.turing_parameters_model(twice, sessions_info)
        )
        #The parts that come with the package compute nothing beside their parameters, so neither does their composite
        @test returned(model, values).additional_output === (;)
    end

    @testset "CompositeParameters merges what its parts computed beside their parameters, by the rule of the parameters" begin
        with_name = CompositeParameters(
            LearningRateWithItsLogit(); temperature=InverseTemperaturesWithTheirSum()
        )
        model = CognitiveModeling.turing_parameters_model(with_name, sessions_info)
        values = Dict(
            @varname(learning_rate) => 0.5,
            @varname(temperature.inverse_temperature) => [1.0, 2.0, 3.0],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        output = returned(model, values)
        @test output isa ParametersModelOutput
        @test output.cognitive_parameters ==
            (; learning_rate=fill(0.5, 3), inverse_temperature=[1.0, 2.0, 3.0])
        #The entries of the parts are merged as they are, also those of a part with a name, whose name is for its variables
        @test output.additional_output ===
            (; logit_learning_rate=0.0, sum_of_inverse_temperatures=6.0)
        without_names = CompositeParameters(
            LearningRateWithItsLogit(), InverseTemperaturesWithTheirSum()
        )
        @test returned(
            CognitiveModeling.turing_parameters_model(without_names, sessions_info),
            Dict(
                @varname(learning_rate) => 0.5,
                @varname(inverse_temperature) => [1.0, 2.0, 3.0],
            ),
        ).additional_output === (; logit_learning_rate=0.0, sum_of_inverse_temperatures=6.0)
        #Two parts can't give an entry of the same name, as they can't give the same parameter
        same_entry = CompositeParameters(
            LearningRateWithItsLogit(), InverseTemperaturesWithSameEntry()
        )
        @test_throws "Two parts of CompositeParameters give the additional outputs (:logit_learning_rate,). Each entry of the additional output must come from one part." returned(
            CognitiveModeling.turing_parameters_model(same_entry, sessions_info),
            Dict(
                @varname(learning_rate) => 0.5,
                @varname(inverse_temperature) => [1.0, 2.0, 3.0],
            ),
        )
        #A part that computes something beside parts that compute nothing else gives it alone, as when the other parameters are fixed
        with_fixed = CompositeParameters(
            InverseTemperaturesWithTheirSum(), FixedParameters((; learning_rate=0.3))
        )
        @test returned(
            CognitiveModeling.turing_parameters_model(with_fixed, sessions_info),
            Dict(@varname(inverse_temperature) => [1.0, 2.0, 3.0]),
        ).additional_output === (; sum_of_inverse_temperatures=6.0)
        with_plain_part = CompositeParameters(
            LearningRateWithItsLogit(),
            IndependentParameters((; inverse_temperature=LogNormal(0, 0.5))),
        )
        @test returned(
            CognitiveModeling.turing_parameters_model(with_plain_part, sessions_info),
            Dict(
                @varname(learning_rate) => 0.5,
                @varname(inverse_temperature.sessions) => [1.0, 2.0, 3.0],
            ),
        ).additional_output === (; logit_learning_rate=0.0)
        #A part that returns its parameters in a NamedTuple alone is an error, which names the part
        @test_throws "but that of the ReturnsParametersAlone returned a @NamedTuple{learning_rate::Vector{Float64}, inverse_temperature::Vector{Float64}}." CognitiveModeling.turing_parameters_model(
            CompositeParameters(ReturnsParametersAlone()), sessions_info
        )()
        #In a full model, what the composite's parts computed is returned, and the downstream model gets it with the parameters
        full = full_model(
            TuringBackend(),
            sessions_info,
            with_name;
            downstream_model=ReturnsWhatItReceives(),
        )
        returned_value = returned(
            full,
            Dict(
                @varname(parameters_model.learning_rate) => 0.5,
                @varname(parameters_model.temperature.inverse_temperature) =>
                    [1.0, 2.0, 3.0],
            ),
        )
        @test returned_value.parameters_model_output.additional_output ===
            (; logit_learning_rate=0.0, sum_of_inverse_temperatures=6.0)
        @test returned_value.downstream_values.parameters_model_output.additional_output ===
            returned_value.parameters_model_output.additional_output
        @test returned_value.downstream_values.parameters_model_output.cognitive_parameters ==
            (; learning_rate=fill(0.5, 3), inverse_temperature=[1.0, 2.0, 3.0])
    end

    @testset "Values that were looked up for every session are given as they are" begin
        looked_up = CognitiveModeling.prepare_parameters_model(
            SessionwiseFixedParameters(
                Dict(
                    "S3" => (; learning_rate=0.4, inverse_temperature=3.0),
                    "S1" => (; learning_rate=0.2, inverse_temperature=1.0),
                    "S2" => (; learning_rate=0.3, inverse_temperature=2.0),
                ),
            ),
            sessions_info,
        )
        model = CognitiveModeling.turing_parameters_model(looked_up, sessions_info)
        @test model().cognitive_parameters ==
            (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0])
        @test isempty(keys(rand(Xoshiro(1), model)))
    end

    @testset "The full model fits the sessions with the parameters of their groups" begin
        hierarchical = HierarchicalGroupedParameters((;
            learning_rate=HierarchicalParameter(
                GROUP_PRIORS; transformation=to_unit_interval, group_by=:group
            ),
            inverse_temperature=HierarchicalParameter(GROUP_PRIORS; transformation=exp),
        ))
        model = full_model(TuringBackend(), sessions_info, hierarchical)
        values = Dict(
            @varname(parameters_model.learning_rate.mean.group) => (; a=0.5, b=-1.0),
            @varname(parameters_model.learning_rate.sd.group) => (; a=1.0, b=2.0),
            @varname(parameters_model.learning_rate.session_z) => [0.1, 0.2, -0.3],
            @varname(parameters_model.inverse_temperature.mean.group) => 0.3,
            @varname(parameters_model.inverse_temperature.sd.group) => 0.5,
            @varname(parameters_model.inverse_temperature.session_z) => [1.0, 0.0, -1.0],
        )
        learning_rates = to_unit_interval.([
            0.5 + 1.0 * 0.1, -1.0 + 2.0 * 0.2, 0.5 + 1.0 * -0.3
        ])
        inverse_temperatures = exp.(0.3 .+ 0.5 .* [1.0, 0.0, -1.0])
        @test returned(model, values).parameters_model_output.cognitive_parameters.learning_rate ≈
            learning_rates
        @test logjoint(model, values) ≈
            sum(logpdf.(Normal(0, 1), [0.5, -1.0, 0.3])) +
              sum(logpdf.(Exponential(1), [1.0, 2.0, 0.5])) +
              sum(logpdf.(Normal(), [0.1, 0.2, -0.3, 1.0, 0.0, -1.0])) +
              sessions_by_hand(FULL_TABLE, learning_rates, inverse_temperatures)
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test size(chain, 1) == 20
    end
end

## The parameter model which gives each parameter by a regression on columns of the table ##

#The three sessions of GROUPED_FULL_TABLE with the age and the participant of each: S1 and S3 are of P1, in group a, and S2 is of P2, in group b
const REGRESSION_FULL_TABLE = merge(
    GROUPED_FULL_TABLE,
    (;
        age=[20, 20, 20, 30, 30, 40, 40, 40, 40],
        participant=["P1", "P1", "P1", "P2", "P2", "P1", "P1", "P1", "P1"],
    ),
)

#A Rescorla-Wagner model which only learns from its rewards when uses_rewards is true, a discrete parameter, with an inverse temperature of 5
struct LearnsOrNot <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::LearnsOrNot, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(model::LearnsOrNot, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = if context.parameters.uses_rewards
        V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    else
        V₋₁
    end
    return ModelOutput((; choice=BernoulliLogit(5 * (Vₜ - 0.5))), (; expected_reward=Vₜ))
end
function CognitiveModeling.attribute_names(model::LearnsOrNot)
    return ModelAttributes(;
        parameters=(:learning_rate, :uses_rewards),
        states=:expected_reward,
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.parameter_domains(model::LearnsOrNot)
    return (; learning_rate=Domain(; lower=0, upper=1), uses_rewards=Domain(; type=Bool))
end

#Turing.jl models for a RegressionSubmodel: the values of the sessions from a normal distribution around their outcomes, sampled non-centered, and the difference of each outcome from the mean of them all, which samples nothing
Turing.@model function normal_around_outcomes(outcomes)
    sd ~ Exponential(1)
    deviation_z ~ filldist(Normal(), length(outcomes))
    return outcomes .+ sd .* deviation_z
end
Turing.@model function difference_from_mean(outcomes)
    return outcomes .- sum(outcomes) / length(outcomes)
end

@testset "HierarchicalRegressionParameters" begin
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()),
        REGRESSION_FULL_TABLE;
        impute_missing_actions=false,
    )
    #The deviations of the varying effects are independent here; their correlations are tested below
    regression = HierarchicalRegressionParameters(
        (;
            learning_rate=Regression(
                Intercept(Normal(0, 1)),
                ContinuousPredictor(:age, Normal(0, 0.5)),
                CategoricalPredictor(:group, Normal(0, 2)),
                Interaction((:age, :group), Normal(0, 0.3)),
                VaryingEffects(
                    :participant,
                    Intercept(Exponential(1)),
                    ContinuousPredictor(:age, Exponential(0.2)),
                ),
                VaryingEffects(:id, Intercept(Exponential(0.5)); name=:session);
                transformation=to_unit_interval,
            ),
            inverse_temperature=Regression(Intercept(Normal(0, 1)); transformation=exp),
        );
        default_priors=DefaultRegressionPriors(; correlation=nothing),
    )
    values = Dict(
        @varname(learning_rate.coef) =>
            (; intercept=0.5, age=0.01, group_b=-1.0, age_by_group_b=0.02),
        @varname(learning_rate.participant.intercept.sd) => 2.0,
        @varname(learning_rate.participant.intercept.deviation_z) => [0.3, -0.4],
        @varname(learning_rate.participant.age.sd) => 0.1,
        @varname(learning_rate.participant.age.deviation_z) => [0.5, -1.0],
        @varname(learning_rate.session.intercept.sd) => 0.5,
        @varname(learning_rate.session.intercept.deviation_z) => [0.1, 0.2, -0.3],
        @varname(inverse_temperature.coef) => (; intercept=0.7),
    )
    #The sum of each session by hand: the intercept, the effects of its age, its group and their product, the deviations of its participant's intercept and of its participant's slope of the age times its age, and the deviation of the session itself
    learning_rates = to_unit_interval.([
        0.5 + 0.01 * 20 + 2.0 * 0.3 + 0.1 * 0.5 * 20 + 0.5 * 0.1,
        0.5 + 0.01 * 30 - 1.0 + 0.02 * 30 + 2.0 * -0.4 + 0.1 * -1.0 * 30 + 0.5 * 0.2,
        0.5 + 0.01 * 40 + 2.0 * 0.3 + 0.1 * 0.5 * 40 + 0.5 * -0.3,
    ])
    log_prior =
        logpdf(Normal(0, 1), 0.5) +
        logpdf(Normal(0, 0.5), 0.01) +
        logpdf(Normal(0, 2), -1.0) +
        logpdf(Normal(0, 0.3), 0.02) +
        logpdf(Exponential(1), 2.0) +
        sum(logpdf.(Normal(), [0.3, -0.4])) +
        logpdf(Exponential(0.2), 0.1) +
        sum(logpdf.(Normal(), [0.5, -1.0])) +
        logpdf(Exponential(0.5), 0.5) +
        sum(logpdf.(Normal(), [0.1, 0.2, -0.3])) +
        logpdf(Normal(0, 1), 0.7)

    @testset "Each session's value is the sum of the effects of the coefficients and of the deviations of its levels of the varying effects, transformed" begin
        model = CognitiveModeling.turing_parameters_model(
            CognitiveModeling.prepare_parameters_model(regression, sessions_info),
            sessions_info,
        )
        #The coefficients are one variable under the parameter, and the variables of varying effects are under their name and the name of each coefficient
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))
        parameters = returned(model, values).cognitive_parameters
        @test parameters.learning_rate ≈ learning_rates
        @test parameters.inverse_temperature ≈ fill(exp(0.7), 3)
        @test logjoint(model, values) ≈ log_prior
        #A model that wasn't prepared is an error, which says how to prepare it
        @test_throws "A HierarchicalRegressionParameters must be prepared for the sessions with prepare_parameters_model(parameters_model, sessions_info) before turing_parameters_model makes its Turing.jl model, as full_model does." CognitiveModeling.turing_parameters_model(
            regression, sessions_info
        )
    end

    @testset "Centered varying effects are sampled as deviation, and grouped ones have a standard deviation for each group, under the group's name" begin
        centered_and_grouped = HierarchicalRegressionParameters((;
            learning_rate=Regression(
                VaryingEffects(:participant, Intercept(Exponential(1)); centered=true),
                VaryingEffects(
                    :id, Intercept(Exponential(0.5)); group_by=:group, name=:session
                ),
            ),
        ))
        model = prepared_turing_model(centered_and_grouped, sessions_info)
        given = Dict(
            @varname(learning_rate.participant.intercept.sd) => 2.0,
            @varname(learning_rate.participant.intercept.deviation) => [0.6, -0.8],
            @varname(learning_rate.session.intercept.sd) => (; a=0.5, b=3.0),
            @varname(learning_rate.session.intercept.deviation_z) => [0.1, 0.2, -0.3],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        #S1 and S3 are in group a and S2 in group b, which scales its standard normal value by its own standard deviation
        @test returned(model, given).cognitive_parameters.learning_rate ≈
            [0.6 + 0.5 * 0.1, -0.8 + 3.0 * 0.2, 0.6 + 0.5 * -0.3]
        @test logjoint(model, given) ≈
            logpdf(Exponential(1), 2.0) +
              sum(logpdf.(Normal(0, 2.0), [0.6, -0.8])) +
              sum(logpdf.(Exponential(0.5), [0.5, 3.0])) +
              sum(logpdf.(Normal(), [0.1, 0.2, -0.3]))
        #Centered and grouped, each deviation is sampled with the standard deviation of its group
        both = HierarchicalRegressionParameters((;
            learning_rate=Regression(
                VaryingEffects(
                    :id,
                    Intercept(Exponential(0.5));
                    group_by=:group,
                    centered=true,
                    name=:session,
                ),
            ),
        ))
        model = prepared_turing_model(both, sessions_info)
        given = Dict(
            @varname(learning_rate.session.intercept.sd) => (; a=0.5, b=3.0),
            @varname(learning_rate.session.intercept.deviation) => [0.1, 0.2, -0.3],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        @test returned(model, given).cognitive_parameters.learning_rate ≈ [0.1, 0.2, -0.3]
        @test logjoint(model, given) ≈
            sum(logpdf.(Exponential(0.5), [0.5, 3.0])) +
              logpdf(Normal(0, 0.5), 0.1) +
              logpdf(Normal(0, 3.0), 0.2) +
              logpdf(Normal(0, 0.5), -0.3)
    end

    @testset "With an intercept and a varying intercept over the sessions alone, it gives what HierarchicalGroupedParameters gives without groups" begin
        for centered in (false, true)
            as_regression = prepared_turing_model(
                HierarchicalRegressionParameters((;
                    learning_rate=Regression(
                        Intercept(GROUP_PRIORS.mean),
                        VaryingEffects(
                            :id, Intercept(GROUP_PRIORS.sd); centered, name=:session
                        );
                        transformation=to_unit_interval,
                    ),
                )),
                sessions_info,
            )
            as_groups = prepared_turing_model(
                HierarchicalGroupedParameters((;
                    learning_rate=HierarchicalParameter(
                        GROUP_PRIORS; transformation=to_unit_interval, centered
                    ),
                )),
                sessions_info,
            )
            #The same values of the mean, the standard deviation and the sessions, as each model names them. A centered regression samples the deviations from the mean, and the groups the values themselves
            regression_values = Dict(
                @varname(learning_rate.coef) => (; intercept=0.5),
                @varname(learning_rate.session.intercept.sd) => 2.0,
                if centered
                    @varname(learning_rate.session.intercept.deviation) => [0.2, 0.4, -0.6]
                else
                    @varname(learning_rate.session.intercept.deviation_z) =>
                        [0.1, 0.2, -0.3]
                end,
            )
            group_values = Dict(
                @varname(learning_rate.mean.group) => 0.5,
                @varname(learning_rate.sd.group) => 2.0,
                if centered
                    @varname(learning_rate.sessions) => [0.7, 0.9, -0.1]
                else
                    @varname(learning_rate.session_z) => [0.1, 0.2, -0.3]
                end,
            )
            @test returned(as_regression, regression_values).cognitive_parameters.learning_rate ≈
                returned(as_groups, group_values).cognitive_parameters.learning_rate
            @test logjoint(as_regression, regression_values) ≈
                logjoint(as_groups, group_values)
        end
    end

    @testset "With a coefficient for every level of a categorical predictor and no intercept, the coefficient of each level is its value" begin
        every_level = prepared_turing_model(
            HierarchicalRegressionParameters((;
                learning_rate=Regression(
                    CategoricalPredictor(:group, Normal(0, 1); coding=:full_dummy);
                    transformation=to_unit_interval,
                ),
            )),
            sessions_info,
        )
        given = Dict(@varname(learning_rate.coef) => (; group_a=0.2, group_b=-0.3))
        @test Set(keys(rand(Xoshiro(1), every_level))) == Set(keys(given))
        #S1 and S3 are in group a, and S2 in group b
        @test returned(every_level, given).cognitive_parameters.learning_rate ≈
            to_unit_interval.([0.2, -0.3, 0.2])
        @test logjoint(every_level, given) ≈
            logpdf(Normal(0, 1), 0.2) + logpdf(Normal(0, 1), -0.3)
    end

    @testset "As a part of a composite it gives its parameters next to the others, with its variables under the name of the part" begin
        composite = CompositeParameters(
            FixedParameters((; inverse_temperature=2.0));
            learning=HierarchicalRegressionParameters((;
                learning_rate=Regression(
                    Intercept(Normal(0, 1)), ContinuousPredictor(:age, Normal(0, 0.5))
                ),
            )),
        )
        model = CognitiveModeling.turing_parameters_model(
            CognitiveModeling.prepare_parameters_model(composite, sessions_info),
            sessions_info,
        )
        given = Dict(@varname(learning.learning_rate.coef) => (; intercept=0.1, age=0.01))
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        @test returned(model, given).cognitive_parameters == (;
            inverse_temperature=fill(2.0, 3),
            learning_rate=[0.1 + 0.01 * 20, 0.1 + 0.01 * 30, 0.1 + 0.01 * 40],
        )
    end

    @testset "The full model fits the sessions with the parameters of their regressions, for the cognitive model and for the environment" begin
        model = full_model(TuringBackend(), sessions_info, regression)
        #The variables of the regression are under parameters_model
        full_model_values = Dict(
            @varname(parameters_model.learning_rate.coef) =>
                (; intercept=0.5, age=0.01, group_b=-1.0, age_by_group_b=0.02),
            @varname(parameters_model.learning_rate.participant.intercept.sd) => 2.0,
            @varname(parameters_model.learning_rate.participant.intercept.deviation_z) =>
                [0.3, -0.4],
            @varname(parameters_model.learning_rate.participant.age.sd) => 0.1,
            @varname(parameters_model.learning_rate.participant.age.deviation_z) =>
                [0.5, -1.0],
            @varname(parameters_model.learning_rate.session.intercept.sd) => 0.5,
            @varname(parameters_model.learning_rate.session.intercept.deviation_z) =>
                [0.1, 0.2, -0.3],
            @varname(parameters_model.inverse_temperature.coef) => (; intercept=0.7),
        )
        @test returned(model, full_model_values).parameters_model_output.cognitive_parameters.learning_rate ≈
            learning_rates
        @test logjoint(model, full_model_values) ≈
            log_prior + sessions_by_hand(FULL_TABLE, learning_rates, fill(exp(0.7), 3))
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test size(chain, 1) == 20
        #Conditioned on the coefficients of one regression by their name, it samples the other variables given them
        coefficients = @varname(parameters_model.learning_rate.coef)
        given_coefficients = model | (coefficients => full_model_values[coefficients],)
        @test logjoint(
            given_coefficients, filter(!=(coefficients) ∘ first, full_model_values)
        ) ≈ logjoint(model, full_model_values)
        chain = sample(Xoshiro(1), given_coefficients, NUTS(), 20; progress=false)
        @test Set(Turing.FlexiChains.parameters(chain)) ==
            setdiff(keys(full_model_values), [coefficients])
        #A parameter that is fixed is given next to those of the regression
        with_fixed = full_model(
            TuringBackend(),
            sessions_info,
            HierarchicalRegressionParameters((;
                learning_rate=Regression(
                    Intercept(Normal(0, 1)); transformation=to_unit_interval
                ),
            ));
            fixed_parameters=(; inverse_temperature=3.0),
        )
        @test returned(
            with_fixed,
            Dict(@varname(parameters_model.learning_rate.coef) => (; intercept=0.0)),
        ).parameters_model_output.cognitive_parameters ==
            (; learning_rate=fill(0.5, 3), inverse_temperature=fill(3.0, 3))
        #The mean reward of the environment of each session, by its group
        with_environment = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            REGRESSION_FULL_TABLE;
            environment=RewardsAroundMean(),
            impute_missing_actions=false,
        )
        model = full_model(
            TuringBackend(),
            with_environment,
            (
                FixedParameters((; learning_rate=0.3)),
                HierarchicalRegressionParameters((;
                    environment__mean_reward=Regression(
                        Intercept(Normal(0, 1)), CategoricalPredictor(:group, Normal(0, 2))
                    ),
                )),
            ),
        )
        given = Dict(
            @varname(parameters_model.environment__mean_reward.coef) =>
                (; intercept=0.6, group_b=-0.2),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        @test returned(model, given).parameters_model_output.environment_parameters.mean_reward ≈
            [0.6, 0.4, 0.6]
    end

    @testset "With a DistributionFamily, the value of every session is sampled from its distribution, as name.sessions" begin
        with_families = HierarchicalRegressionParameters((;
            #A distribution whose only parameter is the outcome of the regression
            uses_rewards=Regression(
                Intercept(Normal(0, 1)),
                ContinuousPredictor(:age, Normal(0, 0.05));
                transformation=DistributionFamily(BernoulliLogit),
            ),
            #One whose only parameter is a function of the outcome
            planning_steps=Regression(
                Intercept(Normal(0, 1));
                transformation=DistributionFamily(outcome -> Poisson(exp(outcome))),
            ),
            #A distribution with another parameter after the one that the regression gives
            inverse_temperature=Regression(
                Intercept(Normal(0, 1));
                transformation=DistributionFamily(
                    LogNormal, (; mean=RegressionOutcome(), sd=Exponential(1))
                ),
            ),
            #A distribution with another parameter before the one that the regression gives, which is a function of the outcome
            bias=Regression(
                Intercept(Normal(0, 1));
                transformation=DistributionFamily(
                    (mean, log_sd) -> Normal(mean, exp(log_sd)),
                    (; mean=Normal(0, 2), log_sd=RegressionOutcome()),
                ),
            ),
        ))
        model = prepared_turing_model(with_families, sessions_info)
        given = Dict(
            @varname(uses_rewards.coef) => (; intercept=0.5, age=-0.01),
            @varname(uses_rewards.sessions) => [true, false, true],
            @varname(planning_steps.coef) => (; intercept=0.4),
            @varname(planning_steps.sessions) => [0, 2, 3],
            @varname(inverse_temperature.coef) => (; intercept=0.7),
            @varname(inverse_temperature.family) => (; sd=0.4),
            @varname(inverse_temperature.sessions) => [1.5, 2.0, 2.5],
            @varname(bias.coef) => (; intercept=0.1),
            @varname(bias.family) => (; mean=-0.3),
            @varname(bias.sessions) => [0.2, -0.5, 0.9],
        )
        #The values of the sessions are a variable of their own, and the other parameters of the distribution are one variable, under family
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        #The model gives the sampled values, which are of the type that the distribution gives
        parameters = returned(model, given).cognitive_parameters
        @test parameters == (;
            uses_rewards=[true, false, true],
            planning_steps=[0, 2, 3],
            inverse_temperature=[1.5, 2.0, 2.5],
            bias=[0.2, -0.5, 0.9],
        )
        @test rand(Xoshiro(1), model)[@varname(uses_rewards.sessions)] isa Vector{Bool}
        #Each is scored against the distribution of its outcome, which is in the place of RegressionOutcome: the ages of the sessions are 20, 30 and 40
        log_odds = 0.5 .- 0.01 .* [20, 30, 40]
        @test logjoint(model, given) ≈
            logpdf(Normal(0, 1), 0.5) +
              logpdf(Normal(0, 0.05), -0.01) +
              sum(logpdf.(BernoulliLogit.(log_odds), [true, false, true])) +
              logpdf(Normal(0, 1), 0.4) +
              sum(logpdf.(Poisson(exp(0.4)), [0, 2, 3])) +
              logpdf(Normal(0, 1), 0.7) +
              logpdf(Exponential(1), 0.4) +
              sum(logpdf.(LogNormal(0.7, 0.4), [1.5, 2.0, 2.5])) +
              logpdf(Normal(0, 1), 0.1) +
              logpdf(Normal(0, 2), -0.3) +
              sum(logpdf.(Normal(-0.3, exp(0.1)), [0.2, -0.5, 0.9]))
    end

    @testset "The other parameters of a DistributionFamily can be of any kind, such as the cutpoints between ordered levels" begin
        ordered_levels = HierarchicalRegressionParameters((;
            planning_steps=Regression(
                ContinuousPredictor(:age, Normal(0, 0.05));
                transformation=DistributionFamily(
                    OrderedLogistic,
                    (;
                        location=RegressionOutcome(),
                        cutpoints=Turing.Bijectors.ordered(filldist(Normal(0, 2), 3)),
                    ),
                ),
            ),
        ))
        model = prepared_turing_model(ordered_levels, sessions_info)
        given = Dict(
            @varname(planning_steps.coef) => (; age=0.02),
            @varname(planning_steps.family) => (; cutpoints=[-1.0, 0.5, 1.5]),
            @varname(planning_steps.sessions) => [1, 3, 4],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        @test returned(model, given).cognitive_parameters == (; planning_steps=[1, 3, 4])
        @test logjoint(model, given) ≈
            logpdf(Normal(0, 0.05), 0.02) +
              logpdf(
                  Turing.Bijectors.ordered(filldist(Normal(0, 2), 3)), [-1.0, 0.5, 1.5]
              ) +
              sum(
                  logpdf.(
                      OrderedLogistic.(0.02 .* [20, 30, 40], Ref([-1.0, 0.5, 1.5])),
                      [1, 3, 4],
                  ),
              )
    end

    @testset "A RegressionSubmodel gives the values of the sessions from the outcomes of them all, with its variables under submodel" begin
        with_submodels = HierarchicalRegressionParameters((;
            #One that samples variables of its own
            learning_rate=Regression(
                Intercept(Normal(0, 1)),
                ContinuousPredictor(:age, Normal(0, 0.05));
                transformation=RegressionSubmodel(normal_around_outcomes),
            ),
            #One that samples nothing, whose value of a session depends on the outcomes of the others
            bias=Regression(
                Intercept(Normal(0, 1)),
                ContinuousPredictor(:age, Normal(0, 0.05));
                transformation=RegressionSubmodel(difference_from_mean),
            ),
        ))
        model = prepared_turing_model(with_submodels, sessions_info)
        given = Dict(
            @varname(learning_rate.coef) => (; intercept=0.5, age=0.01),
            @varname(learning_rate.submodel.sd) => 0.4,
            @varname(learning_rate.submodel.deviation_z) => [0.1, -0.2, 0.3],
            @varname(bias.coef) => (; intercept=0.7, age=0.02),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        #The ages of the sessions are 20, 30 and 40, so that their mean is 30
        parameters = returned(model, given).cognitive_parameters
        @test parameters.learning_rate ≈
            0.5 .+ 0.01 .* [20, 30, 40] .+ 0.4 .* [0.1, -0.2, 0.3]
        @test parameters.bias ≈ [-0.2, 0.0, 0.2]
        @test logjoint(model, given) ≈
            logpdf(Normal(0, 1), 0.5) +
              logpdf(Normal(0, 0.05), 0.01) +
              logpdf(Exponential(1), 0.4) +
              sum(logpdf.(Normal(), [0.1, -0.2, 0.3])) +
              logpdf(Normal(0, 1), 0.7) +
              logpdf(Normal(0, 0.05), 0.02)
    end

    @testset "A transformation without the object that its kind needs, and a submodel that isn't one, are errors when the model is evaluated" begin
        evaluate(transformation) = rand(
            Xoshiro(1),
            full_model(
                TuringBackend(),
                sessions_info,
                HierarchicalRegressionParameters((;
                    learning_rate=Regression(Intercept(Normal(0, 1)); transformation)
                ));
                fixed_parameters=(; inverse_temperature=2.0),
            ),
        )
        @test_throws "The transformation of a parameter's regression gave a distribution for each session, such as" evaluate(
            BernoulliLogit
        )
        @test_throws "is given in a DistributionFamily, as in transformation = DistributionFamily(BernoulliLogit)." evaluate(
            outcome -> Normal(outcome, 1)
        )
        @test_throws "The transformation of a parameter's regression gave a Turing.jl model for each session. A Turing.jl model which gives the values of the sessions is given in a RegressionSubmodel, as in transformation = RegressionSubmodel(my_model), and takes the outcomes of all sessions." evaluate(
            normal_around_outcomes
        )
        @test_throws "A RegressionSubmodel takes a function which makes a Turing.jl model of the outcomes of the sessions, such as one written with @model, but its function returned a value of type Vector{Float64}. A function of the outcome of each session is given as the transformation itself, and one of the outcomes of all sessions can be written with @model without any ~." evaluate(
            RegressionSubmodel(outcomes -> outcomes .+ 1)
        )
        #A submodel gives a value for every session, as every parameter model does
        Turing.@model only_the_first(outcomes) = outcomes[1:1]
        @test_throws "The parameter model gave 1 values of learning_rate, but there are 3 sessions." evaluate(
            RegressionSubmodel(only_the_first)
        )
    end

    @testset "The full model fits a discrete parameter of the sessions, with a sampler for each kind of variable" begin
        discrete_sessions = sessions_for_test(
            LearnsOrNot(), REGRESSION_FULL_TABLE; impute_missing_actions=false
        )
        learning_rate = Regression(Intercept(Normal(0, 1)); transformation=to_unit_interval)
        uses_rewards = Regression(
            Intercept(Normal(0, 1)),
            ContinuousPredictor(:age, Normal(0, 0.05));
            transformation=DistributionFamily(BernoulliLogit),
        )
        model = full_model(
            TuringBackend(),
            discrete_sessions,
            HierarchicalRegressionParameters((; learning_rate, uses_rewards)),
        )
        given = Dict(
            @varname(parameters_model.learning_rate.coef) => (; intercept=0.2),
            @varname(parameters_model.uses_rewards.coef) => (; intercept=0.5, age=-0.01),
            @varname(parameters_model.uses_rewards.sessions) => [true, false, true],
        )
        @test returned(model, given).parameters_model_output.cognitive_parameters.uses_rewards ==
            [true, false, true]
        #A session that doesn't use its rewards is one with a learning rate of 0
        log_odds = 0.5 .- 0.01 .* [20, 30, 40]
        log_prior =
            logpdf(Normal(0, 1), 0.2) +
            logpdf(Normal(0, 1), 0.5) +
            logpdf(Normal(0, 0.05), -0.01) +
            sum(logpdf.(BernoulliLogit.(log_odds), [true, false, true]))
        learning_rates = [to_unit_interval(0.2), 0.0, to_unit_interval(0.2)]
        @test logjoint(model, given) ≈
            log_prior + sessions_by_hand(FULL_TABLE, learning_rates, fill(5.0, 3))

        #The coefficients are sampled with gradients, and the values of the sessions without. Inside Gibbs, NUTS only adapts when sample is given the number of adaptation steps
        sampler = Gibbs(
            (
                @varname(parameters_model.learning_rate.coef),
                @varname(parameters_model.uses_rewards.coef),
            ) => NUTS(),
            @varname(parameters_model.uses_rewards.sessions) => MH(),
        )
        chain = sample(
            Xoshiro(1), model, sampler, 20; nadapts=20, discard_initial=20, progress=false
        )
        @test size(chain, 1) == 20
        @test all(
            sampled ->
                sampled.parameters_model_output.cognitive_parameters.uses_rewards isa
                Vector{Bool},
            returned(model, chain),
        )
        #The values of the sessions after the fit, under each session's symbol name
        parameters_chain = sampled_session_parameters(model, chain)
        @test Turing.FlexiChains.get_name.(keys(parameters_chain)) == [
            @varname(S1.learning_rate),
            @varname(S1.uses_rewards),
            @varname(S2.learning_rate),
            @varname(S2.uses_rewards),
            @varname(S3.learning_rate),
            @varname(S3.uses_rewards),
        ]
        @test all(value -> value isa Bool, parameters_chain[@varname(S2.uses_rewards)])

        #A discrete parameter needs a DistributionFamily: without one, the value of a session isn't one that its domain takes, which stops the evaluation
        without_family = full_model(
            TuringBackend(),
            discrete_sessions,
            HierarchicalRegressionParameters((;
                learning_rate,
                uses_rewards=Regression(
                    Intercept(Normal(0, 1)); transformation=to_unit_interval
                ),
            )),
        )
        @test_throws "of type Float64, but its domain takes true and false, or 0 and 1." logjoint(
            without_family,
            Dict(
                @varname(parameters_model.learning_rate.coef) => (; intercept=0.2),
                @varname(parameters_model.uses_rewards.coef) => (; intercept=0.5),
            ),
        )
    end

    @testset "A value that a regression gives outside a domain stops the evaluation" begin
        bounded_sessions = sessions_for_test(
            WithDomains(DistributionsJl()),
            REGRESSION_FULL_TABLE;
            impute_missing_actions=false,
        )
        model = full_model(
            TuringBackend(),
            bounded_sessions,
            HierarchicalRegressionParameters((;
                learning_rate=Regression(Intercept(Normal(0, 1))),
                inverse_temperature=Regression(Intercept(Normal(0, 1)); transformation=exp),
            )),
        )
        given_intercept(intercept) = Dict(
            @varname(parameters_model.learning_rate.coef) => (; intercept),
            @varname(parameters_model.inverse_temperature.coef) => (; intercept=0.0),
        )
        @test isfinite(logjoint(model, given_intercept(0.3)))
        @test_throws ParameterDomainError(
            "The parameter learning_rate of a cognitive model of type WithDomains{DistributionsJl} is 1.5, which is outside its domain, from 0 to 1.",
        ) logjoint(model, given_intercept(1.5))
    end
end

## Correlated varying effects ##

#The regressions of the learning rate, with a varying intercept and a varying slope of the age of the participants, and
#of the inverse temperature, with a varying intercept of the participants, grouped by group or not, with the keywords of
#the parameter model
function regressions_of_participants(; group_by=nothing, keywords...)
    return HierarchicalRegressionParameters(
        (;
            learning_rate=Regression(
                Intercept(Normal(0, 1)),
                VaryingEffects(
                    :participant,
                    Intercept(Exponential(1)),
                    ContinuousPredictor(:age, Exponential(0.02));
                    group_by,
                );
                transformation=to_unit_interval,
            ),
            inverse_temperature=Regression(
                Intercept(Normal(0, 1)),
                VaryingEffects(:participant, Intercept(Exponential(0.5)); group_by);
                transformation=exp,
            ),
        );
        keywords...,
    )
end

#A correlation matrix of three coefficients and its Cholesky factor, as LKJCholesky gives it
const CORRELATION_OF_THREE = [1.0 0.5 0.3; 0.5 1.0 -0.2; 0.3 -0.2 1.0]
cholesky_factor(correlation) = Cholesky(cholesky(correlation).L)

@testset "Correlated varying effects" begin
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()),
        REGRESSION_FULL_TABLE;
        impute_missing_actions=false,
    )
    #The values of the variables that every model below has: the coefficients, the standard deviations and the standard normal values of P1 and P2
    shared_values = Dict(
        @varname(parameters_model.learning_rate.coef) => (; intercept=0.2),
        @varname(parameters_model.inverse_temperature.coef) => (; intercept=0.5),
        @varname(parameters_model.learning_rate.participant.intercept.sd) => 0.8,
        @varname(parameters_model.learning_rate.participant.age.sd) => 0.01,
        @varname(parameters_model.inverse_temperature.participant.intercept.sd) => 0.6,
        @varname(parameters_model.learning_rate.participant.intercept.deviation_z) =>
            [0.3, -0.5],
        @varname(parameters_model.learning_rate.participant.age.deviation_z) => [1.0, 0.2],
        @varname(parameters_model.inverse_temperature.participant.intercept.deviation_z) =>
            [-0.4, 0.7],
    )
    standard_normals = [0.3 -0.5; 1.0 0.2; -0.4 0.7]
    #The parameters of S1, S2 and S3, whose participants are P1, P2 and P1, aged 20, 30 and 40, from the correlated standard normal values of P1 and P2
    function parameters_by_hand(correlated)
        participant_of_session = [1, 2, 1]
        ages = [20, 30, 40]
        learning_rates = [
            to_unit_interval(
                0.2 +
                0.8 * correlated[1, participant_of_session[s]] +
                0.01 * correlated[2, participant_of_session[s]] * ages[s],
            ) for s in 1:3
        ]
        inverse_temperatures = [
            exp(0.5 + 0.6 * correlated[3, participant_of_session[s]]) for s in 1:3
        ]
        return learning_rates, inverse_temperatures
    end

    @testset "The correlation matrix is a variable of its own, and the variables of each coefficient keep their names" begin
        model = full_model(
            TuringBackend(),
            sessions_info,
            regressions_of_participants(;
                correlation_priors=(; participant=LKJCholeskyPrior(2.0))
            ),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            keys(shared_values)...,
            @varname(parameters_model.varying_effects.participant.correlation),
        ])
        #Each session has the parameters of its participant, from the standard normal values correlated by the Cholesky factor of the correlation matrix
        factor = cholesky_factor(CORRELATION_OF_THREE)
        values = merge(
            shared_values,
            Dict(
                @varname(parameters_model.varying_effects.participant.correlation) => factor
            ),
        )
        learning_rates, inverse_temperatures = parameters_by_hand(
            factor.L * standard_normals
        )
        @test returned(model, values).parameters_model_output.cognitive_parameters.learning_rate ≈
            learning_rates
        @test returned(model, values).parameters_model_output.cognitive_parameters.inverse_temperature ≈
            inverse_temperatures
        @test logjoint(model, values) ≈
            logpdf(Normal(0, 1), 0.2) +
              logpdf(Normal(0, 1), 0.5) +
              logpdf(Exponential(1), 0.8) +
              logpdf(Exponential(0.02), 0.01) +
              logpdf(Exponential(0.5), 0.6) +
              logpdf(LKJCholesky(3, 2.0), factor) +
              sum(logpdf.(Normal(), standard_normals)) +
              sessions_by_hand(FULL_TABLE, learning_rates, inverse_temperatures)
        #A correlation matrix of the identity gives the independent model's log density, with the prior of the correlation matrix
        independent = full_model(
            TuringBackend(),
            sessions_info,
            regressions_of_participants(;
                default_priors=DefaultRegressionPriors(; correlation=nothing)
            ),
        )
        identity_factor = cholesky_factor([1.0 0.0 0.0; 0.0 1.0 0.0; 0.0 0.0 1.0])
        with_identity = merge(
            shared_values,
            Dict(
                @varname(parameters_model.varying_effects.participant.correlation) =>
                    identity_factor,
            ),
        )
        @test logjoint(model, with_identity) ≈
            logjoint(independent, shared_values) +
              logpdf(LKJCholesky(3, 2.0), identity_factor)
    end

    @testset "Grouped varying effects have a correlation matrix for each group" begin
        model = full_model(
            TuringBackend(),
            sessions_info,
            regressions_of_participants(;
                group_by=:group,
                default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
            ),
        )
        #P1 is in group a and P2 in group b, and the standard deviations have a value for each group
        factor_a = cholesky_factor(CORRELATION_OF_THREE)
        factor_b = cholesky_factor([1.0 -0.4 0.0; -0.4 1.0 0.6; 0.0 0.6 1.0])
        grouped_values = Dict(
            @varname(parameters_model.learning_rate.coef) => (; intercept=0.2),
            @varname(parameters_model.inverse_temperature.coef) => (; intercept=0.5),
            @varname(parameters_model.learning_rate.participant.intercept.sd) =>
                (; a=0.8, b=0.8),
            @varname(parameters_model.learning_rate.participant.age.sd) =>
                (; a=0.01, b=0.01),
            @varname(parameters_model.inverse_temperature.participant.intercept.sd) =>
                (; a=0.6, b=0.6),
            @varname(parameters_model.learning_rate.participant.intercept.deviation_z) =>
                [0.3, -0.5],
            @varname(parameters_model.learning_rate.participant.age.deviation_z) =>
                [1.0, 0.2],
            @varname(
                parameters_model.inverse_temperature.participant.intercept.deviation_z
            ) => [-0.4, 0.7],
            @varname(parameters_model.varying_effects.participant.correlation) =>
                (; a=factor_a, b=factor_b),
        )
        correlated = hcat(
            factor_a.L * standard_normals[:, 1], factor_b.L * standard_normals[:, 2]
        )
        learning_rates, inverse_temperatures = parameters_by_hand(correlated)
        @test returned(model, grouped_values).parameters_model_output.cognitive_parameters.learning_rate ≈
            learning_rates
        @test returned(model, grouped_values).parameters_model_output.cognitive_parameters.inverse_temperature ≈
            inverse_temperatures
    end

    @testset "An LKJCholesky can be given directly with a row for each coefficient, and other priors are errors when the model is evaluated" begin
        #The Turing.jl model makes the distribution of the correlation matrix from its prior when it is evaluated, so an error comes then
        with_correlation_prior(prior) = full_model(
            TuringBackend(),
            sessions_info,
            regressions_of_participants(; correlation_priors=(; participant=prior)),
        )
        @test @varname(parameters_model.varying_effects.participant.correlation) in
            keys(rand(Xoshiro(1), with_correlation_prior(LKJCholesky(3, 2.0))))
        @test_throws "The varying effects participant have the 3 coefficients learning_rate.intercept, learning_rate.age, inverse_temperature.intercept, but the prior of their correlations is an LKJCholesky of size 2. Give it one of size 3, or an LKJCholeskyPrior, which takes the number of coefficients from the model." rand(
            Xoshiro(1), with_correlation_prior(LKJCholesky(2, 2.0))
        )
        @test_throws "The prior of the correlations of the varying effects participant is 2.0, but the Turing.jl extension takes an LKJCholeskyPrior, or an LKJCholesky with a row for each coefficient." rand(
            Xoshiro(1), with_correlation_prior(2.0)
        )
    end

    @testset "It can be sampled, and sampled_parameters_model gives the correlation matrix under the name of the varying effects" begin
        model = full_model(
            TuringBackend(),
            sessions_info,
            regressions_of_participants(;
                correlation_priors=(; participant=LKJCholeskyPrior(2.0))
            ),
        )
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test size(chain, 1) == 20
        @test @varname(varying_effects.participant.correlation) in
            Turing.FlexiChains.parameters(sampled_parameters_model(model, chain))
    end

    @testset "A varying effect is correlated across a parameter of the cognitive model and one of the environment, which the parameter model names with the prefix environment__" begin
        #The environment of every session runs, since its mean reward is estimated
        with_environment = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            REGRESSION_FULL_TABLE;
            environment=RewardsAroundMean(),
            impute_missing_actions=false,
        )
        #The learning rate of a participant and the mean reward of their environment vary together, as the parameters of the two agents of a dyad can
        model = full_model(
            TuringBackend(),
            with_environment,
            HierarchicalRegressionParameters(
                (;
                    learning_rate=Regression(
                        Intercept(Normal(0, 1)),
                        VaryingEffects(:participant, Intercept(Exponential(1)));
                        transformation=to_unit_interval,
                    ),
                    environment__mean_reward=Regression(
                        Intercept(Normal(0, 1)),
                        VaryingEffects(:participant, Intercept(Exponential(0.5))),
                    ),
                );
                correlation_priors=(; participant=LKJCholeskyPrior(2.0)),
            );
            fixed_parameters=(; inverse_temperature=2.0),
        )
        @test all(
            session -> session.includes_environment,
            model.args.prepared_full_model.sessions_info.sessions,
        )
        factor = cholesky_factor([1.0 0.6; 0.6 1.0])
        values = Dict(
            @varname(parameters_model.learning_rate.coef) => (; intercept=0.2),
            @varname(parameters_model.learning_rate.participant.intercept.sd) => 0.8,
            @varname(parameters_model.learning_rate.participant.intercept.deviation_z) =>
                [0.3, -0.5],
            @varname(parameters_model.environment__mean_reward.coef) => (; intercept=0.5),
            @varname(parameters_model.environment__mean_reward.participant.intercept.sd) =>
                0.3,
            @varname(
                parameters_model.environment__mean_reward.participant.intercept.deviation_z
            ) => [-0.4, 0.7],
            @varname(parameters_model.varying_effects.participant.correlation) => factor,
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(values))

        #Each session has the values of its participant, P1, P2 and P1, from the standard normal values of the two intercepts correlated by the Cholesky factor
        standard_normals = [0.3 -0.5; -0.4 0.7]
        correlated = factor.L * standard_normals
        participant_of_session = [1, 2, 1]
        learning_rates = [
            to_unit_interval(0.2 + 0.8 * correlated[1, participant_of_session[s]]) for
            s in 1:3
        ]
        mean_rewards = [0.5 + 0.3 * correlated[2, participant_of_session[s]] for s in 1:3]
        returned_values = returned(model, values)
        @test returned_values.parameters_model_output.cognitive_parameters.learning_rate ≈
            learning_rates
        @test returned_values.parameters_model_output.cognitive_parameters.inverse_temperature ==
            fill(2.0, 3)
        @test returned_values.parameters_model_output.environment_parameters.mean_reward ≈
            mean_rewards

        #The rewards of each session are scored against the mean reward of its environment
        rewards_by_hand = sum(
            sum(
                logpdf.(
                    Normal(mean_rewards[s], 1.0), FULL_TABLE.reward[FULL_TABLE.id .== id]
                ),
            ) for (s, id) in enumerate(["S1", "S2", "S3"])
        )
        @test logjoint(model, values) ≈
            logpdf(Normal(0, 1), 0.2) +
              logpdf(Exponential(1), 0.8) +
              logpdf(Normal(0, 1), 0.5) +
              logpdf(Exponential(0.5), 0.3) +
              logpdf(LKJCholesky(2, 2.0), factor) +
              sum(logpdf.(Normal(), standard_normals)) +
              sessions_by_hand(FULL_TABLE, learning_rates, fill(2.0, 3)) +
              rewards_by_hand
    end

    @testset "The Turing.jl model of the regressions and the correlated values have types that the compiler knows" begin
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        prepared = CognitiveModeling.prepare_parameters_model(
            regressions_of_participants(;
                correlation_priors=(; participant=LKJCholeskyPrior(2.0))
            ),
            sessions_info,
        )

        #A full model makes the Turing.jl model of its parameter model on every evaluation, from the names that the prepared model has in its types
        @test isconcretetype(
            only(
                Base.return_types(
                    CognitiveModeling.turing_parameters_model,
                    (typeof(prepared), typeof(sessions_info)),
                ),
            ),
        )

        #The model of the correlated values calls nothing whose type the compiler doesn't know, so the regressions, which take the values, are called with their types known. A Turing.jl model which calls itself for what comes after the first doesn't give that
        blocks = map(
            extension.turing_correlation_block,
            keys(prepared.correlations),
            values(prepared.correlations),
        )
        correlated_values = extension.turing_correlated_varying_effects(
            NamedTuple{keys(prepared.correlations)}(blocks)
        )
        result = JET.report_opt(
            rand,
            (Xoshiro, typeof(correlated_values));
            target_modules=(CognitiveModeling, extension),
        )
        @test isempty(JET.get_reports(result))
    end

    @testset "The varying effects of two names have a correlation matrix each" begin
        #The participants' intercept and slope of the learning rate, and the sessions' intercepts of the two parameters
        regressions(; keywords...) = HierarchicalRegressionParameters(
            (;
                learning_rate=Regression(
                    Intercept(Normal(0, 1)),
                    VaryingEffects(
                        :participant,
                        Intercept(Exponential(1)),
                        ContinuousPredictor(:age, Exponential(0.02)),
                    ),
                    VaryingEffects(:id, Intercept(Exponential(0.5)); name=:session);
                    transformation=to_unit_interval,
                ),
                inverse_temperature=Regression(
                    Intercept(Normal(0, 1)),
                    VaryingEffects(:id, Intercept(Exponential(0.5)); name=:session);
                    transformation=exp,
                ),
            );
            keywords...,
        )
        correlated = full_model(
            TuringBackend(),
            sessions_info,
            regressions(;
                default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0))
            ),
        )
        independent = full_model(
            TuringBackend(),
            sessions_info,
            regressions(; default_priors=DefaultRegressionPriors(; correlation=nothing)),
        )
        correlation_names = [
            @varname(parameters_model.varying_effects.participant.correlation),
            @varname(parameters_model.varying_effects.session.correlation),
        ]
        draw = rand(Xoshiro(1), independent)
        @test Set(keys(rand(Xoshiro(1), correlated))) ==
            Set([keys(draw)..., correlation_names...])

        #With both correlation matrices the identity, the log density is the independent model's, with the prior of each matrix
        identity_factor = cholesky_factor([1.0 0.0; 0.0 1.0])
        values = Dict{Turing.DynamicPPL.VarName,Any}(
            name => draw[name] for name in keys(draw)
        )
        with_identities = merge(
            values, Dict(name => identity_factor for name in correlation_names)
        )
        @test logjoint(correlated, with_identities) ≈
            logjoint(independent, values) +
              2 * logpdf(LKJCholesky(2, 2.0), identity_factor)
    end
end

## Several regressions combined into one parameter ##

#A Turing.jl model for a RegressionSubmodel of two regressions: the values of each session from a multivariate normal distribution around their outcomes, sampled non-centered
Turing.@model function correlated_around_outcomes(outcomes)
    correlation ~ LKJCholesky(2, 2.0)
    sd ~ filldist(Exponential(1), 2)
    deviation_z ~ filldist(Normal(), 2, length(outcomes))
    deviations = (sd .* correlation.L) * deviation_z
    return [outcomes[session] .+ deviations[:, session] for session in eachindex(outcomes)]
end

#The probabilities of options, from the outcomes of a regression for each but the first, whose outcome is zero
function probabilities_with_reference(outcomes)
    weights = exp.([0.0; outcomes])
    return weights ./ sum(weights)
end

@testset "Combined regressions" begin
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()),
        REGRESSION_FULL_TABLE;
        impute_missing_actions=false,
    )
    #Two regressions of their own, whose outcomes for S1, S2 and S3, which are of age 20, 30 and 40, are those below at the coefficients given with them
    of_age = Regression(Intercept(Normal(0, 1)), ContinuousPredictor(:age, Normal(0, 0.05)))
    of_intercept = Regression(Intercept(Normal(0, 2)); transformation=exp)
    coefficients_of_age = (; intercept=0.5, age=-0.01)
    coefficients_of_intercept = (; intercept=0.2)
    values_of_age = 0.5 .- 0.01 .* [20, 30, 40]
    value_of_intercept = exp(0.2)
    log_prior_of_coefficients =
        logpdf(Normal(0, 1), 0.5) +
        logpdf(Normal(0, 0.05), -0.01) +
        logpdf(Normal(0, 2), 0.2)

    @testset "Without a transformation, the values of a session are in the form that the regressions are given in, each with its variables under its name, or under regressions and its number" begin
        combined = HierarchicalRegressionParameters((;
            from_vector=[of_age, of_intercept],
            from_tuple=(of_age, of_intercept),
            from_named_tuple=(; left=of_age, right=of_intercept),
            on_its_own=of_age,
        ))
        model = prepared_turing_model(combined, sessions_info)
        given = Dict(
            @varname(from_vector.regressions[1].coef) => coefficients_of_age,
            @varname(from_vector.regressions[2].coef) => coefficients_of_intercept,
            @varname(from_tuple.regressions[1].coef) => coefficients_of_age,
            @varname(from_tuple.regressions[2].coef) => coefficients_of_intercept,
            @varname(from_named_tuple.left.coef) => coefficients_of_age,
            @varname(from_named_tuple.right.coef) => coefficients_of_intercept,
            @varname(on_its_own.coef) => coefficients_of_age,
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        parameters = returned(model, given).cognitive_parameters
        #Each regression applies the transformation of its own first
        @test parameters.from_vector ≈
            [[value, value_of_intercept] for value in values_of_age]
        @test parameters.from_tuple isa Vector{Tuple{Float64,Float64}}
        @test collect.(parameters.from_tuple) ≈ parameters.from_vector
        @test parameters.from_named_tuple isa
            Vector{@NamedTuple{left::Float64,right::Float64}}
        @test collect.(values.(parameters.from_named_tuple)) ≈ parameters.from_vector
        @test parameters.on_its_own ≈ values_of_age
        @test logjoint(model, given) ≈
            3 * log_prior_of_coefficients +
              logpdf(Normal(0, 1), 0.5) +
              logpdf(Normal(0, 0.05), -0.01)
    end

    @testset "A function takes the values of a session together" begin
        combined = HierarchicalRegressionParameters((;
            probabilities=CombinedRegressions(
                [of_age, of_intercept]; transformation=probabilities_with_reference
            ),
            total=CombinedRegressions(
                (; left=of_age, right=of_intercept);
                transformation=outcomes -> outcomes.left + outcomes.right,
            ),
        ))
        model = prepared_turing_model(combined, sessions_info)
        given = Dict(
            @varname(probabilities.regressions[1].coef) => coefficients_of_age,
            @varname(probabilities.regressions[2].coef) => coefficients_of_intercept,
            @varname(total.left.coef) => coefficients_of_age,
            @varname(total.right.coef) => coefficients_of_intercept,
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        parameters = returned(model, given).cognitive_parameters
        @test parameters.probabilities ≈ [
            probabilities_with_reference([value, value_of_intercept]) for
            value in values_of_age
        ]
        @test all(probabilities -> sum(probabilities) ≈ 1, parameters.probabilities)
        @test parameters.total ≈ values_of_age .+ value_of_intercept
    end

    @testset "A DistributionFamily has the values of a session as its outcome: a distributional regression, and one of vectors with another parameter" begin
        combined = HierarchicalRegressionParameters((;
            #The mean and the standard deviation of a normal distribution from a regression each
            bias=CombinedRegressions(
                (; mean=of_age, sd=of_intercept);
                transformation=DistributionFamily(
                    outcomes -> Normal(outcomes.mean, outcomes.sd)
                ),
            ),
            #The probabilities of three options around those of the regressions. Its variables are named beside regressions, under which the regressions have their numbers
            probabilities=CombinedRegressions(
                [of_age, of_intercept];
                transformation=DistributionFamily(
                    (outcomes, concentration) ->
                        Dirichlet(concentration .* probabilities_with_reference(outcomes)),
                    (; outcomes=RegressionOutcome(), concentration=Gamma(2, 2)),
                ),
            ),
            #Which of three strategies a session uses, a discrete parameter
            strategy=CombinedRegressions(
                (of_age, of_intercept);
                transformation=DistributionFamily(
                    outcomes -> Categorical(probabilities_with_reference(collect(outcomes)))
                ),
            ),
        ))
        model = prepared_turing_model(combined, sessions_info)
        sampled_probabilities = [0.6 0.2 0.3; 0.3 0.2 0.5; 0.1 0.6 0.2]
        given = Dict(
            @varname(bias.mean.coef) => coefficients_of_age,
            @varname(bias.sd.coef) => coefficients_of_intercept,
            @varname(bias.sessions) => [0.4, -1.0, 0.1],
            @varname(probabilities.regressions[1].coef) => coefficients_of_age,
            @varname(probabilities.regressions[2].coef) => coefficients_of_intercept,
            @varname(probabilities.family) => (; concentration=5.0),
            @varname(probabilities.sessions) => sampled_probabilities,
            @varname(strategy.regressions[1].coef) => coefficients_of_age,
            @varname(strategy.regressions[2].coef) => coefficients_of_intercept,
            @varname(strategy.sessions) => [1, 3, 2],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        #Each session gets the vector of its own from a distribution of vectors
        parameters = returned(model, given).cognitive_parameters
        @test parameters == (;
            bias=[0.4, -1.0, 0.1],
            probabilities=[[0.6, 0.3, 0.1], [0.2, 0.2, 0.6], [0.3, 0.5, 0.2]],
            strategy=[1, 3, 2],
        )
        probabilities_of_sessions = [
            probabilities_with_reference([value, value_of_intercept]) for
            value in values_of_age
        ]
        @test logjoint(model, given) ≈
            3 * log_prior_of_coefficients +
              sum(logpdf.(Normal.(values_of_age, value_of_intercept), [0.4, -1.0, 0.1])) +
              logpdf(Gamma(2, 2), 5.0) +
              sum(
                  logpdf(
                      Dirichlet(5.0 .* probabilities_of_sessions[session]),
                      sampled_probabilities[:, session],
                  ) for session in 1:3
              ) +
              sum(
                  log(probabilities_of_sessions[session][(1, 3, 2)[session]]) for
                  session in 1:3
              )
    end

    @testset "A regression in an array or a Tuple has its variables, also those of its own transformation, under regressions and its index, apart from those of the combination" begin
        #A regression whose values are sampled around its outcomes, and one with a submodel, in a combination with a distribution of its own
        with_noise = Regression(
            Intercept(Normal(0, 1)),
            ContinuousPredictor(:age, Normal(0, 0.05));
            transformation=DistributionFamily(
                Normal, (; mean=RegressionOutcome(), sd=Exponential(1))
            ),
        )
        with_submodel = Regression(
            Intercept(Normal(0, 2));
            transformation=RegressionSubmodel(normal_around_outcomes),
        )
        combined = HierarchicalRegressionParameters((;
            rewards=CombinedRegressions(
                [with_noise, with_submodel];
                transformation=DistributionFamily(
                    (outcomes, sd) -> MvNormal(outcomes, sd^2 * I),
                    (; outcomes=RegressionOutcome(), sd=Exponential(1)),
                ),
            ),
        ))
        model = prepared_turing_model(combined, sessions_info)
        values_of_first = [0.4, 0.1, 0.3]
        deviation_z = [0.5, -1.0, 0.2]
        values_of_second = 0.2 .+ 0.8 .* deviation_z
        sampled = [1.0 0.5 0.2; 0.3 -0.4 0.6]
        given = Dict(
            @varname(rewards.regressions[1].coef) => coefficients_of_age,
            @varname(rewards.regressions[1].family) => (; sd=0.5),
            @varname(rewards.regressions[1].sessions) => values_of_first,
            @varname(rewards.regressions[2].coef) => coefficients_of_intercept,
            @varname(rewards.regressions[2].submodel.sd) => 0.8,
            @varname(rewards.regressions[2].submodel.deviation_z) => deviation_z,
            @varname(rewards.family) => (; sd=0.3),
            @varname(rewards.sessions) => sampled,
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        #Each session gets the vector that is sampled around the values of the two regressions
        @test returned(model, given).cognitive_parameters.rewards ==
            [sampled[:, session] for session in 1:3]
        @test logjoint(model, given) ≈
            log_prior_of_coefficients +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Normal.(values_of_age, 0.5), values_of_first)) +
              logpdf(Exponential(1), 0.8) +
              sum(logpdf.(Normal(), deviation_z)) +
              logpdf(Exponential(1), 0.3) +
              sum(
                  logpdf(
                      MvNormal(
                          [values_of_first[session], values_of_second[session]], 0.3^2 * I
                      ),
                      sampled[:, session],
                  ) for session in 1:3
              )
    end

    @testset "Regressions in a matrix give each session a matrix, which the transformation takes, and are named by their row and column" begin
        #The probabilities of moving from each of two states to each, with a softmax over each row, and a matrix without a transformation
        softmax_rows(outcomes) =
            stack(map(row -> exp.(row) ./ sum(exp.(row)), eachrow(outcomes)); dims=1)
        combined = HierarchicalRegressionParameters((;
            transitions=CombinedRegressions(
                [of_age of_intercept; of_intercept of_age]; transformation=softmax_rows
            ),
            weights=[of_age of_intercept],
        ))
        model = prepared_turing_model(combined, sessions_info)
        given = Dict(
            @varname(transitions.regressions[1, 1].coef) => coefficients_of_age,
            @varname(transitions.regressions[2, 1].coef) => coefficients_of_intercept,
            @varname(transitions.regressions[1, 2].coef) => coefficients_of_intercept,
            @varname(transitions.regressions[2, 2].coef) => coefficients_of_age,
            @varname(weights.regressions[1, 1].coef) => coefficients_of_age,
            @varname(weights.regressions[1, 2].coef) => coefficients_of_intercept,
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        #Each regression applies the transformation of its own first
        parameters = returned(model, given).cognitive_parameters
        @test parameters.weights ≈ [[value value_of_intercept] for value in values_of_age]
        @test parameters.weights isa Vector{Matrix{Float64}}
        @test parameters.transitions ≈ [
            softmax_rows([value value_of_intercept; value_of_intercept value]) for
            value in values_of_age
        ]
        @test logjoint(model, given) ≈ 3 * log_prior_of_coefficients
    end

    @testset "A RegressionSubmodel takes a vector with the values of each session" begin
        combined = HierarchicalRegressionParameters((;
            rewards=CombinedRegressions(
                [of_age, of_intercept];
                transformation=RegressionSubmodel(correlated_around_outcomes),
            ),
            #One that samples nothing, and takes the outcomes of all sessions
            bias=CombinedRegressions(
                (; left=of_age, right=of_intercept);
                transformation=RegressionSubmodel(
                    outcomes -> difference_from_mean(map(sum, outcomes))
                ),
            ),
        ))
        model = prepared_turing_model(combined, sessions_info)
        factor = cholesky_factor([1.0 0.4; 0.4 1.0])
        deviation_z = [0.1 -0.2 0.3; 0.5 0.4 -0.6]
        given = Dict(
            @varname(rewards.regressions[1].coef) => coefficients_of_age,
            @varname(rewards.regressions[2].coef) => coefficients_of_intercept,
            @varname(rewards.submodel.correlation) => factor,
            @varname(rewards.submodel.sd) => [0.5, 2.0],
            @varname(rewards.submodel.deviation_z) => deviation_z,
            @varname(bias.left.coef) => coefficients_of_age,
            @varname(bias.right.coef) => coefficients_of_intercept,
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        parameters = returned(model, given).cognitive_parameters
        @test parameters.rewards ≈ [
            [values_of_age[session], value_of_intercept] .+
            [0.5, 2.0] .* (factor.L * deviation_z[:, session]) for session in 1:3
        ]
        @test parameters.bias ≈ values_of_age .- sum(values_of_age) / 3 atol = 1e-12
        @test logjoint(model, given) ≈
            2 * log_prior_of_coefficients +
              logpdf(LKJCholesky(2, 2.0), factor) +
              sum(logpdf.(Exponential(1), [0.5, 2.0])) +
              sum(logpdf.(Normal(), deviation_z))
    end

    @testset "Varying effects of one name are correlated across the regressions of a combination and of other parameters" begin
        with_participant(sd_prior) = Regression(
            Intercept(Normal(0, 1)), VaryingEffects(:participant, Intercept(sd_prior))
        )
        combined = HierarchicalRegressionParameters(
            (;
                bias=with_participant(Exponential(1)),
                rewards=fill(with_participant(Exponential(2)), 2),
            );
            correlation_priors=(; participant=LKJCholeskyPrior(2.0)),
        )
        model = prepared_turing_model(combined, sessions_info)
        factor = cholesky_factor(CORRELATION_OF_THREE)
        standard_normals = [0.3 -0.5; 1.0 0.2; -0.4 0.7]
        given = Dict(
            @varname(varying_effects.participant.correlation) => factor,
            @varname(bias.coef) => (; intercept=0.1),
            @varname(bias.participant.intercept.sd) => 0.5,
            @varname(bias.participant.intercept.deviation_z) => standard_normals[1, :],
            @varname(rewards.regressions[1].coef) => (; intercept=0.2),
            @varname(rewards.regressions[1].participant.intercept.sd) => 1.5,
            @varname(rewards.regressions[1].participant.intercept.deviation_z) =>
                standard_normals[2, :],
            @varname(rewards.regressions[2].coef) => (; intercept=0.3),
            @varname(rewards.regressions[2].participant.intercept.sd) => 2.5,
            @varname(rewards.regressions[2].participant.intercept.deviation_z) =>
                standard_normals[3, :],
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        #The participants of S1, S2 and S3 are P1, P2 and P1
        correlated = (factor.L * standard_normals)[:, [1, 2, 1]]
        parameters = returned(model, given).cognitive_parameters
        @test parameters.bias ≈ 0.1 .+ 0.5 .* correlated[1, :]
        @test parameters.rewards ≈
            [[0.2, 0.3] .+ [1.5, 2.5] .* correlated[2:3, session] for session in 1:3]
        @test logjoint(model, given) ≈
            logpdf(LKJCholesky(3, 2.0), factor) +
              sum(logpdf.(Normal(), standard_normals)) +
              sum(logpdf.(Normal(0, 1), [0.1, 0.2, 0.3])) +
              logpdf(Exponential(1), 0.5) +
              sum(logpdf.(Exponential(2), [1.5, 2.5]))
    end

    @testset "A combination can be a part of a composite, and the full model fits a parameter that it gives" begin
        #The inverse temperature from the sum of two regressions, beside a learning rate of another part
        parameters_model = CompositeParameters(
            IndependentParameters((; learning_rate=Beta(2, 2)));
            temperatures=HierarchicalRegressionParameters((;
                inverse_temperature=CombinedRegressions(
                    (; baseline=of_intercept, change=of_age);
                    transformation=outcomes -> outcomes.baseline * exp(outcomes.change),
                )
            )),
        )
        model = full_model(TuringBackend(), sessions_info, parameters_model)
        given = Dict(
            @varname(parameters_model.learning_rate.sessions) => [0.2, 0.3, 0.4],
            @varname(parameters_model.temperatures.inverse_temperature.baseline.coef) =>
                coefficients_of_intercept,
            @varname(parameters_model.temperatures.inverse_temperature.change.coef) =>
                coefficients_of_age,
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        inverse_temperatures = value_of_intercept .* exp.(values_of_age)
        @test returned(model, given).parameters_model_output.cognitive_parameters.inverse_temperature ≈
            inverse_temperatures
        @test logjoint(model, given) ≈
            sum(logpdf.(Beta(2, 2), [0.2, 0.3, 0.4])) +
              log_prior_of_coefficients +
              sessions_by_hand(FULL_TABLE, [0.2, 0.3, 0.4], inverse_temperatures)
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test size(chain, 1) == 20
    end
end

## The compiler follows the Turing.jl model of each kind of parameter model ##

#What JET.jl reports along one evaluation of the log density of a Turing.jl model, in the package and its extension: the calls whose method the compiler can't tell beforehand, and the variables whose type it doesn't know
function reports_along_log_density(model)
    extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
    log_density_function = Turing.DynamicPPL.LogDensityFunction(model)
    result = JET.report_opt(
        Turing.DynamicPPL.LogDensityProblems.logdensity,
        (typeof(log_density_function), Vector{Float64});
        target_modules=(CognitiveModeling, extension),
    )
    return JET.get_reports(result)
end

@testset "A DistributionFamily with the values of the sessions as its data" begin
    #The three sessions, of age 20, 30 and 40, with a column that has a measured inverse temperature of each, one with whether each uses its rewards, and one with a vector of probabilities of each
    measured_probabilities = [[0.6, 0.3, 0.1], [0.2, 0.2, 0.6], [0.3, 0.5, 0.2]]
    rows_of_sessions = [1, 1, 1, 2, 2, 3, 3, 3, 3]
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()),
        merge(
            REGRESSION_FULL_TABLE,
            (;
                measured=[1.5, 2.0, 2.5][rows_of_sessions],
                measured_in_two=[1.5, missing, 2.5][rows_of_sessions],
                uses_rewards=[true, false, true][rows_of_sessions],
                probabilities=measured_probabilities[rows_of_sessions],
            ),
        );
        impute_missing_actions=false,
    )
    terms = (Intercept(Normal(0, 1)), ContinuousPredictor(:age, Normal(0, 0.05)))
    coefficients = (; intercept=0.5, age=-0.01)
    outcomes = 0.5 .- 0.01 .* [20, 30, 40]
    log_prior_of_coefficients = logpdf(Normal(0, 1), 0.5) + logpdf(Normal(0, 0.05), -0.01)

    @testset "The sessions have the values, which aren't sampled, and the log density of the values under the distribution of each session is added" begin
        function inverse_temperature_with(data; missing_data_values=(missing,))
            return HierarchicalRegressionParameters((;
                inverse_temperature=Regression(
                    terms...;
                    transformation=DistributionFamily(
                        LogNormal,
                        (; mean=RegressionOutcome(), sd=Exponential(1));
                        data,
                        missing_data_values,
                    ),
                ),
            ))
        end
        sampled = prepared_turing_model(inverse_temperature_with(nothing), sessions_info)
        given = Dict(
            @varname(inverse_temperature.coef) => coefficients,
            @varname(inverse_temperature.family) => (; sd=0.4),
        )
        #The values of a column and those of a vector are conditioned on alike
        @testset "$(data isa Symbol ? "a column" : "a vector")" for data in (
            :measured, [1.5, 2.0, 2.5]
        )
            model = prepared_turing_model(inverse_temperature_with(data), sessions_info)
            #The values of the sessions aren't a variable, and the other parameters of the distribution still are
            @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
            @test returned(model, given).cognitive_parameters ==
                (; inverse_temperature=[1.5, 2.0, 2.5])
            @test logjoint(model, given) ≈
                log_prior_of_coefficients +
                  logpdf(Exponential(1), 0.4) +
                  sum(logpdf.(LogNormal.(outcomes, 0.4), [1.5, 2.0, 2.5]))
            #That is the log density of the model which samples the values, at these values
            @test logjoint(model, given) ≈ logjoint(
                sampled,
                merge(
                    given, Dict(@varname(inverse_temperature.sessions) => [1.5, 2.0, 2.5])
                ),
            )
        end

        #A session without a value in the data has its value sampled, in a variable of its own which is named after its number, as a missing action of a session is after its timestep
        imputed = @varname(inverse_temperature.sessions[2].imputed)
        with_imputed = merge(given, Dict{Turing.VarName,Any}(imputed => 1.8))
        @testset "The second session has no value in $description" for (
            description, data, missing_data_values
        ) in (
            ("a column", :measured_in_two, (missing,)),
            ("a vector", [1.5, missing, 2.5], (missing,)),
            ("a vector where -1 stands for a missing value", [1.5, -1.0, 2.5], -1),
        )
            model = prepared_turing_model(
                inverse_temperature_with(data; missing_data_values), sessions_info
            )
            @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(with_imputed))
            #The sessions have the values in the data and the imputed one, in their order
            @test returned(model, with_imputed).cognitive_parameters ==
                (; inverse_temperature=[1.5, 1.8, 2.5])
            @test logjoint(model, with_imputed) ≈
                log_prior_of_coefficients +
                  logpdf(Exponential(1), 0.4) +
                  sum(logpdf.(LogNormal.(outcomes, 0.4), [1.5, 1.8, 2.5]))
            #That is the log density of the model which samples every value, at these values
            @test logjoint(model, with_imputed) ≈ logjoint(
                sampled,
                merge(
                    given, Dict(@varname(inverse_temperature.sessions) => [1.5, 1.8, 2.5])
                ),
            )
        end

        #Several sessions without a value have a variable each
        two_missing = prepared_turing_model(
            inverse_temperature_with([missing, 2.0, missing]), sessions_info
        )
        with_two_imputed = merge(
            given,
            Dict{Turing.VarName,Any}(
                @varname(inverse_temperature.sessions[1].imputed) => 1.2,
                @varname(inverse_temperature.sessions[3].imputed) => 2.9,
            ),
        )
        @test Set(keys(rand(Xoshiro(1), two_missing))) == Set(keys(with_two_imputed))
        @test returned(two_missing, with_two_imputed).cognitive_parameters ==
            (; inverse_temperature=[1.2, 2.0, 2.9])
        @test logjoint(two_missing, with_two_imputed) ≈
            log_prior_of_coefficients +
              logpdf(Exponential(1), 0.4) +
              sum(logpdf.(LogNormal.(outcomes, 0.4), [1.2, 2.0, 2.9]))
    end

    @testset "A missing value of a discrete parameter and of a parameter that is a vector are sampled as the value of a session is" begin
        #Whether the second session uses its rewards isn't in the data, so it is a discrete variable
        of_uses_rewards = prepared_turing_model(
            HierarchicalRegressionParameters((;
                uses_rewards=Regression(
                    terms...;
                    transformation=DistributionFamily(
                        BernoulliLogit; data=[true, missing, true]
                    ),
                ),
            )),
            sessions_info,
        )
        given_for_uses_rewards = Dict{Turing.VarName,Any}(
            @varname(uses_rewards.coef) => coefficients,
            @varname(uses_rewards.sessions[2].imputed) => false,
        )
        @test Set(keys(rand(Xoshiro(1), of_uses_rewards))) ==
            Set(keys(given_for_uses_rewards))
        @test rand(Xoshiro(1), of_uses_rewards)[@varname(
            uses_rewards.sessions[2].imputed
        )] isa Bool
        @test returned(of_uses_rewards, given_for_uses_rewards).cognitive_parameters ==
            (; uses_rewards=[true, false, true])
        @test logjoint(of_uses_rewards, given_for_uses_rewards) ≈
            log_prior_of_coefficients +
              sum(logpdf.(BernoulliLogit.(outcomes), [true, false, true]))

        #The probabilities of three options of the second session aren't in the data, so the vector of them is a variable
        of_probabilities = prepared_turing_model(
            HierarchicalRegressionParameters((;
                probabilities=CombinedRegressions(
                    [
                        Regression(terms...),
                        Regression(Intercept(Normal(0, 2)); transformation=exp),
                    ];
                    transformation=DistributionFamily(
                        (outcomes, concentration) -> Dirichlet(
                            concentration .* probabilities_with_reference(outcomes)
                        ),
                        (; outcomes=RegressionOutcome(), concentration=Gamma(2, 2));
                        data=[
                            measured_probabilities[1], missing, measured_probabilities[3]
                        ],
                    ),
                ),
            )),
            sessions_info,
        )
        imputed_probabilities = [0.5, 0.25, 0.25]
        given_for_probabilities = Dict{Turing.VarName,Any}(
            @varname(probabilities.regressions[1].coef) => coefficients,
            @varname(probabilities.regressions[2].coef) => (; intercept=0.2),
            @varname(probabilities.family) => (; concentration=5.0),
            @varname(probabilities.sessions[2].imputed) => imputed_probabilities,
        )
        @test Set(keys(rand(Xoshiro(1), of_probabilities))) ==
            Set(keys(given_for_probabilities))
        probabilities_of_sessions_in_order = [
            measured_probabilities[1], imputed_probabilities, measured_probabilities[3]
        ]
        @test returned(of_probabilities, given_for_probabilities).cognitive_parameters ==
            (; probabilities=probabilities_of_sessions_in_order)
        expected_probabilities = [
            probabilities_with_reference([outcome, exp(0.2)]) for outcome in outcomes
        ]
        @test logjoint(of_probabilities, given_for_probabilities) ≈
            log_prior_of_coefficients +
              logpdf(Normal(0, 2), 0.2) +
              logpdf(Gamma(2, 2), 5.0) +
              sum(
                  logpdf(
                      Dirichlet(5.0 .* expected_probabilities[session]),
                      probabilities_of_sessions_in_order[session],
                  ) for session in 1:3
              )
    end

    @testset "A discrete parameter that is conditioned on leaves only continuous variables" begin
        model = prepared_turing_model(
            HierarchicalRegressionParameters((;
                uses_rewards=Regression(
                    terms...;
                    transformation=DistributionFamily(BernoulliLogit; data=:uses_rewards),
                ),
            )),
            sessions_info,
        )
        given = Dict(@varname(uses_rewards.coef) => coefficients)
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        @test returned(model, given).cognitive_parameters ==
            (; uses_rewards=[true, false, true])
        @test logjoint(model, given) ≈
            log_prior_of_coefficients +
              sum(logpdf.(BernoulliLogit.(outcomes), [true, false, true]))
    end

    @testset "The family of a combination, the family of one of its regressions, and a family of vectors are conditioned on their own values" begin
        of_age = Regression(terms...)
        of_intercept = Regression(Intercept(Normal(0, 2)); transformation=exp)
        model = prepared_turing_model(
            HierarchicalRegressionParameters((;
                #The mean and the standard deviation of the distribution of the measured values, from a regression each
                bias=CombinedRegressions(
                    (; mean=of_age, sd=of_intercept);
                    transformation=DistributionFamily(
                        outcomes -> Normal(outcomes.mean, outcomes.sd); data=:measured
                    ),
                ),
                #The first of two values of each session is measured, and the second is sampled
                both=CombinedRegressions([
                    Regression(
                        terms...;
                        transformation=DistributionFamily(
                            Normal,
                            (; mean=RegressionOutcome(), sd=Exponential(1));
                            data=:measured,
                        ),
                    ),
                    Regression(
                        Intercept(Normal(0, 2));
                        transformation=DistributionFamily(
                            Normal, (; mean=RegressionOutcome(), sd=Exponential(1))
                        ),
                    ),
                ]),
                #The probabilities of three options of each session are measured
                probabilities=CombinedRegressions(
                    [of_age, of_intercept];
                    transformation=DistributionFamily(
                        (outcomes, concentration) -> Dirichlet(
                            concentration .* probabilities_with_reference(outcomes)
                        ),
                        (; outcomes=RegressionOutcome(), concentration=Gamma(2, 2));
                        data=:probabilities,
                    ),
                ),
            )),
            sessions_info,
        )
        given = Dict(
            @varname(bias.mean.coef) => coefficients,
            @varname(bias.sd.coef) => (; intercept=0.2),
            @varname(both.regressions[1].coef) => coefficients,
            @varname(both.regressions[1].family) => (; sd=0.4),
            @varname(both.regressions[2].coef) => (; intercept=0.2),
            @varname(both.regressions[2].family) => (; sd=0.3),
            @varname(both.regressions[2].sessions) => [0.4, -1.0, 0.1],
            @varname(probabilities.regressions[1].coef) => coefficients,
            @varname(probabilities.regressions[2].coef) => (; intercept=0.2),
            @varname(probabilities.family) => (; concentration=5.0),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set(keys(given))
        #Each session has its measured value, also as one of two values and as a vector
        parameters = returned(model, given).cognitive_parameters
        @test parameters == (;
            bias=[1.5, 2.0, 2.5],
            both=[[1.5, 0.4], [2.0, -1.0], [2.5, 0.1]],
            probabilities=measured_probabilities,
        )
        probabilities_of_sessions = [
            probabilities_with_reference([outcome, exp(0.2)]) for outcome in outcomes
        ]
        @test logjoint(model, given) ≈
            3 * log_prior_of_coefficients +
              3 * logpdf(Normal(0, 2), 0.2) +
              sum(logpdf.(Normal.(outcomes, exp(0.2)), [1.5, 2.0, 2.5])) +
              logpdf(Exponential(1), 0.4) +
              sum(logpdf.(Normal.(outcomes, 0.4), [1.5, 2.0, 2.5])) +
              logpdf(Exponential(1), 0.3) +
              sum(logpdf.(Normal(0.2, 0.3), [0.4, -1.0, 0.1])) +
              logpdf(Gamma(2, 2), 5.0) +
              sum(
                  logpdf(
                      Dirichlet(5.0 .* probabilities_of_sessions[session]),
                      measured_probabilities[session],
                  ) for session in 1:3
              )
    end

    @testset "The full model runs the sessions with the values, and a fit samples the other variables" begin
        model = full_model(
            TuringBackend(),
            sessions_info,
            HierarchicalRegressionParameters((;
                learning_rate=Regression(
                    Intercept(Normal(0, 1)); transformation=to_unit_interval
                ),
                inverse_temperature=Regression(
                    terms...;
                    transformation=DistributionFamily(
                        LogNormal,
                        (; mean=RegressionOutcome(), sd=Exponential(1));
                        data=:measured,
                    ),
                ),
            )),
        )
        given = Dict(
            @varname(parameters_model.learning_rate.coef) => (; intercept=0.0),
            @varname(parameters_model.inverse_temperature.coef) => coefficients,
            @varname(parameters_model.inverse_temperature.family) => (; sd=0.4),
        )
        @test logjoint(model, given) ≈
            logpdf(Normal(0, 1), 0.0) +
              log_prior_of_coefficients +
              logpdf(Exponential(1), 0.4) +
              sum(logpdf.(LogNormal.(outcomes, 0.4), [1.5, 2.0, 2.5])) +
              sessions_by_hand(FULL_TABLE, fill(0.5, 3), [1.5, 2.0, 2.5])
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test Set(Turing.FlexiChains.parameters(chain)) == Set(keys(given))
        #Every draw gives each session its measured inverse temperature
        parameters = sampled_session_parameters(model, chain)
        @test all(==(1.5), parameters[@varname(S1.inverse_temperature)])
        @test all(==(2.0), parameters[@varname(S2.inverse_temperature)])
        @test all(==(2.5), parameters[@varname(S3.inverse_temperature)])

        #With no value for the second session, a fit samples its inverse temperature, which the session runs with
        with_missing = full_model(
            TuringBackend(),
            sessions_info,
            HierarchicalRegressionParameters((;
                learning_rate=Regression(
                    Intercept(Normal(0, 1)); transformation=to_unit_interval
                ),
                inverse_temperature=Regression(
                    terms...;
                    transformation=DistributionFamily(
                        LogNormal,
                        (; mean=RegressionOutcome(), sd=Exponential(1));
                        data=:measured_in_two,
                    ),
                ),
            )),
        )
        imputed = @varname(parameters_model.inverse_temperature.sessions[2].imputed)
        given_with_imputed = merge(given, Dict{Turing.VarName,Any}(imputed => 1.8))
        @test logjoint(with_missing, given_with_imputed) ≈
            logpdf(Normal(0, 1), 0.0) +
              log_prior_of_coefficients +
              logpdf(Exponential(1), 0.4) +
              sum(logpdf.(LogNormal.(outcomes, 0.4), [1.5, 1.8, 2.5])) +
              sessions_by_hand(FULL_TABLE, fill(0.5, 3), [1.5, 1.8, 2.5])
        chain_with_missing = sample(Xoshiro(1), with_missing, NUTS(), 20; progress=false)
        @test Set(Turing.FlexiChains.parameters(chain_with_missing)) ==
            Set(keys(given_with_imputed))
        parameters_with_missing = sampled_session_parameters(
            with_missing, chain_with_missing
        )
        @test all(==(1.5), parameters_with_missing[@varname(S1.inverse_temperature)])
        @test all(==(2.5), parameters_with_missing[@varname(S3.inverse_temperature)])
        @test vec(parameters_with_missing[@varname(S2.inverse_temperature)]) ==
            vec(chain_with_missing[imputed])
        @test length(unique(vec(chain_with_missing[imputed]))) > 1
        #The variables of the parameter model have the imputed value under its name without parameters_model
        @test @varname(inverse_temperature.sessions[2].imputed) in
            Turing.FlexiChains.parameters(
            sampled_parameters_model(with_missing, chain_with_missing)
        )
    end

    @testset "A family whose values weren't read for the sessions is an error when its model is made" begin
        @test_throws ArgumentError(
            "A DistributionFamily has the column measured as its data, whose values weren't read for the sessions. A HierarchicalRegressionParameters reads them when it is prepared with prepare_parameters_model(parameters_model, sessions_info), as full_model does.",
        ) Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt).turing_regression_transformation(
            DistributionFamily(Normal; data=:measured), [0.0]
        )
        @test_throws "A DistributionFamily has a vector of values as its data, whose values weren't read for the sessions." Base.get_extension(
            CognitiveModeling, :CognitiveModelingTuringExt
        ).turing_regression_transformation(
            DistributionFamily(Normal; data=[0.5]), [0.0]
        )
    end
end

@testset "Sessions without a predictor are left out of a full model with drop_missing_predictor_rows" begin
    #The three sessions, of age 20, 30 and 40, where the second has no age in the table
    table = merge(
        REGRESSION_FULL_TABLE, (; age=[20, 20, 20, missing, missing, 40, 40, 40, 40])
    )
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()), table; impute_missing_actions=false
    )
    function regressions_on_age(; keywords...)
        return HierarchicalRegressionParameters(
            (;
                learning_rate=Regression(
                    Intercept(Normal(0, 1)); transformation=to_unit_interval
                ),
                inverse_temperature=Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:age, Normal(0, 0.05));
                    transformation=exp,
                ),
            );
            keywords...,
        )
    end

    #Without the flag, the full model can't be made
    @test_throws "HierarchicalRegressionParameters reads the column age, which is missing in 1 of the 3 sessions, the first of them \"S2\"." full_model(
        TuringBackend(), sessions_info, regressions_on_age()
    )

    #With it, the full model has the first and the third session, and says which one it leaves out
    info = (
        :info,
        "HierarchicalRegressionParameters leaves 1 of the 3 sessions out of the full model, since drop_missing_predictor_rows is true and they have no value of a column that its regressions read: age in the session \"S2\".",
    )
    model = @test_logs info full_model(
        TuringBackend(),
        sessions_info,
        regressions_on_age(; drop_missing_predictor_rows=true),
    )
    @test model.args.prepared_full_model.sessions_info.session_ids == ["S1", "S3"]

    #Its log density is that of the two sessions, with the parameters that their ages give
    given = Dict(
        @varname(parameters_model.learning_rate.coef) => (; intercept=0.0),
        @varname(parameters_model.inverse_temperature.coef) => (; intercept=0.5, age=-0.01),
    )
    rows_of_two = [1, 2, 3, 6, 7, 8, 9]
    table_of_two = map(column -> column[rows_of_two], table)
    @test logjoint(model, given) ≈
        logpdf(Normal(0, 1), 0.0) +
          logpdf(Normal(0, 1), 0.5) +
          logpdf(Normal(0, 0.05), -0.01) +
          sessions_by_hand(table_of_two, fill(0.5, 2), exp.(0.5 .- 0.01 .* [20, 40]))

    #A fit has the variables of the regressions, and gives the parameters of the two sessions under their data identifiers
    chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
    @test Set(Turing.FlexiChains.parameters(chain)) == Set(keys(given))
    names = Turing.FlexiChains.parameters(sampled_session_parameters(model, chain))
    @test @varname(S1.inverse_temperature) in names
    @test @varname(S3.inverse_temperature) in names
    @test !(@varname(S2.inverse_temperature) in names)

    #Another table for the sessions leaves the session out as well, and gives the other two its data
    other_table = merge(
        table, (; choice=[false, true, true, false, true, true, false, missing, true])
    )
    conditioned = @test_logs info condition_sessions(model, other_table)
    sessions_of_conditioned = conditioned.args.prepared_full_model.sessions_info
    @test sessions_of_conditioned.session_ids == ["S1", "S3"]
    @test sessions_of_conditioned.sessions[1].actions.choice == [false, true, true]
end

@testset "The compiler follows the Turing.jl model of each kind of parameter model" begin
    extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()),
        REGRESSION_FULL_TABLE;
        impute_missing_actions=false,
    )
    priors_of_three = (;
        learning_rate=Beta(2, 2), inverse_temperature=LogNormal(0, 0.5), bias=Normal(0, 1)
    )
    by_group(; settings...) = HierarchicalParameter(
        GROUP_PRIORS; transformation=to_unit_interval, group_by=:group, settings...
    )
    regression_of_learning_rate = Regression(
        Intercept(Normal(0, 1)),
        ContinuousPredictor(:age, Normal(0, 0.5)),
        VaryingEffects(
            :participant,
            Intercept(Exponential(1)),
            ContinuousPredictor(:age, Exponential(0.2)),
        ),
        VaryingEffects(:id, Intercept(Exponential(0.5)); name=:session);
        transformation=to_unit_interval,
    )

    #A model which calls itself for the parameters after the first is followed when its submodels are made beforehand and both of its statements have the same name on their left, so each kind has more than one of what it goes through: parameters, parameters of a group-level distribution, parts, grouping columns and varying coefficients
    parameter_models = [
        "IndependentParameters" => IndependentParameters(priors_of_three),
        "IdenticalParameters" => IdenticalParameters(priors_of_three),
        "HierarchicalGroupedParameters" => HierarchicalGroupedParameters((;
            learning_rate=by_group(),
            inverse_temperature=HierarchicalParameter(GROUP_PRIORS; transformation=exp),
            bias=by_group(),
        )),
        "HierarchicalGroupedParameters, centered" => HierarchicalGroupedParameters((;
            learning_rate=by_group(; centered=true), bias=by_group(; centered=true)
        )),
        "CompositeParameters" => CompositeParameters(
            HierarchicalGroupedParameters((; learning_rate=by_group())),
            FixedParameters((; bias=0.5));
            noise=IndependentParameters((; inverse_temperature=LogNormal(0, 0.5))),
        ),
        "HierarchicalRegressionParameters" => HierarchicalRegressionParameters(
            (;
                learning_rate=regression_of_learning_rate,
                inverse_temperature=Regression(Intercept(Normal(0, 1)); transformation=exp),
            );
            default_priors=DefaultRegressionPriors(; correlation=nothing),
        ),
        "HierarchicalRegressionParameters with families" =>
            HierarchicalRegressionParameters((;
                inverse_temperature=Regression(
                    Intercept(Normal(0, 1));
                    transformation=DistributionFamily(
                        LogNormal, (; mean=RegressionOutcome(), sd=Exponential(1))
                    ),
                ),
                uses_rewards=Regression(
                    Intercept(Normal(0, 1));
                    transformation=DistributionFamily(BernoulliLogit),
                ),
            )),
        #Families with the values of the sessions as their data: one of a regression, and one of a combination
        "HierarchicalRegressionParameters with families that have data" =>
            HierarchicalRegressionParameters((;
                inverse_temperature=Regression(
                    Intercept(Normal(0, 1));
                    transformation=DistributionFamily(
                        LogNormal,
                        (; mean=RegressionOutcome(), sd=Exponential(1));
                        data=[1.5, 2.0, 2.5],
                    ),
                ),
                bias=CombinedRegressions(
                    (;
                        mean=Regression(Intercept(Normal(0, 1))),
                        sd=Regression(Intercept(Normal(0, 1)); transformation=exp),
                    );
                    transformation=DistributionFamily(
                        outcomes -> Normal(outcomes.mean, outcomes.sd);
                        data=[0.1, -0.4, 0.3],
                    ),
                ),
            )),
        #A family whose data has no value for one session, which is sampled in a variable of its own
        "HierarchicalRegressionParameters with a family whose data misses a value" =>
            HierarchicalRegressionParameters((;
                inverse_temperature=Regression(
                    Intercept(Normal(0, 1));
                    transformation=DistributionFamily(
                        LogNormal,
                        (; mean=RegressionOutcome(), sd=Exponential(1));
                        data=[1.5, missing, 2.5],
                    ),
                ),
            )),
        "HierarchicalRegressionParameters with submodels" =>
            HierarchicalRegressionParameters((;
                learning_rate=Regression(
                    Intercept(Normal(0, 1));
                    transformation=RegressionSubmodel(normal_around_outcomes),
                ),
                bias=Regression(
                    Intercept(Normal(0, 1));
                    transformation=RegressionSubmodel(difference_from_mean),
                ),
            )),
        "HierarchicalRegressionParameters with correlated varying effects" =>
            regressions_of_participants(;
                correlation_priors=(; participant=LKJCholeskyPrior(2.0))
            ),
        #As many regressions with correlated varying effects as the models of the correlated effects have a statement for each of
        "HierarchicalRegressionParameters with as many correlated regressions as are written out" =>
            HierarchicalRegressionParameters(
                (;
                    learning_rates=fill(
                        Regression(
                            Intercept(Normal(0, 1)),
                            VaryingEffects(:participant, Intercept(Exponential(1))),
                        ),
                        extension.MOST_CORRELATED_WRITTEN_OUT,
                    ),
                );
                default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
            ),
        #Several combinations, of every form and with every kind of transformation, whose regressions have correlated varying effects
        "HierarchicalRegressionParameters with combined regressions" =>
            HierarchicalRegressionParameters(
                (;
                    from_vector=fill(regression_of_learning_rate, 3),
                    from_tuple=CombinedRegressions(
                        (regression_of_learning_rate, Regression(Intercept(Normal(0, 1))));
                        transformation=sum,
                    ),
                    from_named_tuple=CombinedRegressions(
                        (;
                            mean=regression_of_learning_rate,
                            sd=Regression(Intercept(Normal(0, 1)); transformation=exp),
                        );
                        transformation=DistributionFamily(
                            outcomes -> Normal(outcomes.mean, outcomes.sd)
                        ),
                    ),
                    from_submodel=CombinedRegressions(
                        fill(Regression(Intercept(Normal(0, 1))), 2);
                        transformation=RegressionSubmodel(correlated_around_outcomes),
                    ),
                    from_matrix=CombinedRegressions(
                        fill(regression_of_learning_rate, 2, 2); transformation=sum
                    ),
                    on_its_own=regression_of_learning_rate,
                );
                default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
            ),
    ]
    @testset "$name" for (name, parameters_model) in parameter_models
        model = prepared_turing_model(parameters_model, sessions_info)
        @test isempty(reports_along_log_density(model))
    end

    #A full model then knows the types of the parameters that it gives its sessions, here those of a table without missing values
    @testset "A full model knows the types of its parameters" begin
        complete_sessions = sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            (; FULL_TABLE..., choice=coalesce.(FULL_TABLE.choice, false)),
        )
        model = full_model(
            TuringBackend(), complete_sessions, IndependentParameters(FULL_PRIORS)
        )
        @test isempty(reports_along_log_density(model))
    end
end
