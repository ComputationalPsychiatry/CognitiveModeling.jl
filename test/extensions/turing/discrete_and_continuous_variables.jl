#Each test reads the names of the discrete and of the continuous variables of a Turing.jl model with the lines that the tutorial on discrete parameters shows, as they are written there. They are all Turing.jl's and DynamicPPL.jl's own, so these tests say when a new version of either changes what the tutorial shows

#A Turing.jl model that has nothing to do with sessions, with discrete and continuous variables of one value and of several
Turing.@model function model_with_both_kinds_of_variables(observed_value)
    n_components ~ Poisson(3)
    component ~ Categorical([0.2, 0.3, 0.5])
    means ~ filldist(Normal(0, 1), 3)
    sd ~ Exponential(1)
    flags ~ filldist(Bernoulli(0.5), 2)
    #A discrete distribution whose values aren't whole numbers
    grid_value ~ DiscreteNonParametric([0.1, 0.5, 0.9], [0.2, 0.3, 0.5])
    return observed_value ~ Normal(means[component] + grid_value, sd)
end

@testset "The discrete and the continuous variables of a model, as the tutorial reads them" begin
    @testset "A variable is discrete when its distribution is, in any Turing.jl model" begin
        model = model_with_both_kinds_of_variables(0.3)
        priors = Turing.DynamicPPL.extract_priors(model)
        names = collect(keys(priors))
        discrete = filter(name -> priors[name] isa DiscreteDistribution, names)
        continuous = filter(name -> !(priors[name] isa DiscreteDistribution), names)
        @test discrete == [
            @varname(n_components),
            @varname(component),
            @varname(flags),
            @varname(grid_value),
        ]
        @test continuous == [@varname(means), @varname(sd)]
    end

    @testset "A discrete parameter of the sessions and an imputed choice are discrete variables, and each kind takes a sampler" begin
        parameters_model = IndependentParameters((;
            learning_rate=Beta(2, 2), uses_rewards=Bernoulli(0.5)
        ))
        model = full_model(
            TuringBackend(),
            sessions_for_test(LearnsOrNot(); impute_missing_actions=true),
            parameters_model,
        )
        priors = Turing.DynamicPPL.extract_priors(model)
        names = collect(keys(priors))
        discrete = filter(name -> priors[name] isa DiscreteDistribution, names)
        continuous = filter(name -> !(priors[name] isa DiscreteDistribution), names)
        @test discrete == [
            @varname(cognitive_parameters_model.uses_rewards.sessions),
            @varname(sessions[3].timesteps[3].choice.imputed),
        ]
        @test continuous == [@varname(cognitive_parameters_model.learning_rate.sessions)]

        #A sampler which uses gradients can't sample the model
        @test_throws ArgumentError sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        #With a sampler for each kind, and adaptation steps that are left out of the chain, the variables of both kinds change between samples
        sampler = Gibbs(continuous => NUTS(), discrete => MH())
        chain = sample(
            Xoshiro(1), model, sampler, 60; nadapts=30, discard_initial=30, progress=false
        )
        @test size(chain, 1) == 60
        sampled_parameters = map(
            sampled -> sampled.cognitive_parameters, returned(model, chain)
        )
        @test all(
            parameters -> parameters.uses_rewards isa Vector{Bool}, sampled_parameters
        )
        @test length(
            unique(map(parameters -> parameters.learning_rate, sampled_parameters))
        ) > 1
        @test length(
            unique(map(parameters -> parameters.uses_rewards, sampled_parameters))
        ) > 1
    end

    @testset "The variables of a regression with a family are of both kinds" begin
        learning_rate = RegressionParameter(
            Intercept(Normal(0, 1)),
            VaryingEffects(:id, Intercept(Exponential(1)));
            transformation=to_unit_interval,
        )
        uses_rewards = RegressionParameter(Intercept(Normal(0, 1)); family=BernoulliLogit)
        model = full_model(
            TuringBackend(),
            sessions_for_test(
                LearnsOrNot(), REGRESSION_FULL_TABLE; impute_missing_actions=false
            ),
            HierarchicalRegressionParameters((; learning_rate, uses_rewards)),
        )
        priors = Turing.DynamicPPL.extract_priors(model)
        names = collect(keys(priors))
        discrete = filter(name -> priors[name] isa DiscreteDistribution, names)
        continuous = filter(name -> !(priors[name] isa DiscreteDistribution), names)
        @test discrete == [@varname(cognitive_parameters_model.uses_rewards.sessions)]
        @test continuous == [
            @varname(cognitive_parameters_model.learning_rate.coef),
            @varname(cognitive_parameters_model.learning_rate.id.intercept.sd),
            @varname(cognitive_parameters_model.learning_rate.id.intercept.deviation_z),
            @varname(cognitive_parameters_model.uses_rewards.coef),
        ]
    end

    @testset "A model without discrete variables has none" begin
        model = full_model(
            TuringBackend(),
            sessions_for_test(; impute_missing_actions=false),
            IndependentParameters(FULL_PRIORS),
        )
        priors = Turing.DynamicPPL.extract_priors(model)
        names = collect(keys(priors))
        discrete = filter(name -> priors[name] isa DiscreteDistribution, names)
        continuous = filter(name -> !(priors[name] isa DiscreteDistribution), names)
        @test isempty(discrete)
        @test continuous == [
            @varname(cognitive_parameters_model.learning_rate.sessions),
            @varname(cognitive_parameters_model.inverse_temperature.sessions),
        ]
    end
end
