#What the tutorial on regressions on parameters gave when it ran: the effects that the learning rates were simulated with,
#from the fits of one regression and of a distributional regression, and the regressions that it only makes, each of which
#a full model of its sessions takes in the place of the one it fits

@testset "The fits find the effects that the learning rates were simulated with" begin
    @test effects.age ≈ 0.8 atol = 0.4
    @test effects.treatment_drug ≈ -1 atol = 0.5
    @test mean(effect_on_sd) ≈ 0.5 atol = 0.4
    #Older participants differ more from each other in most samples
    @test mean(>(0), effect_on_sd) > 0.9
end

@testset "Every other regression of the page gives a value for each session, within the domain of its parameter" begin
    #The parameters of every session at one sample from the priors, with the regressions given for the parameters
    default_priors = DefaultRegressionPriors(;
        intercept=Normal(0, 1),
        continuous_predictor=Normal(0, 1),
        categorical_predictor=Normal(0, 1),
        varying_intercept=Exponential(1),
        correlation=LKJCholeskyPrior(2.0),
    )
    function sampled_parameters(regressions...)
        prepared = CognitiveModeling.prepare_parameters_model(
            HierarchicalRegressionParameters(regressions...; default_priors), sessions_info
        )
        turing_model = CognitiveModeling.turing_parameters_model(prepared, sessions_info)
        return turing_model().cognitive_parameters
    end

    parameters = sampled_parameters(
        learning_rate_from_beta,
        memory_span,
        starting_rewards,
        selection_probabilities,
        transition_probabilities,
    )
    @test all(value -> 0 <= value <= 1, parameters.learning_rate)
    @test parameters.memory_span isa Vector{Int}
    @test all(value -> length(value) == 2, parameters.starting_rewards)
    @test all(
        value -> length(value) == 3 && sum(value) ≈ 1, parameters.selection_probabilities
    )
    @test all(
        value -> size(value) == (2, 2) && all(sum(value; dims=2) .≈ 1),
        parameters.transition_probabilities,
    )

    parameters = sampled_parameters(learning_rate_from_submodel, correlated_rewards)
    @test all(value -> 0 <= value <= 1, parameters.learning_rate)
    @test length(parameters.learning_rate) == 80
    @test all(value -> length(value) == 2, parameters.starting_rewards)

    parameters = sampled_parameters(both_parameters)
    @test keys(parameters) === (:learning_rate, :inverse_temperature)
    @test all(>(0), parameters.inverse_temperature)
    @test sum(difference_from_mean([1.0, 2.0, 6.0])()) ≈ 0 atol = 1e-12
end

@testset "The full model leaves the sessions without a predictor out, without a warning with the flag true" begin
    #The table without the age of the first participant
    without_an_age = merge(
        table, (; age=[row <= 60 ? missing : age for (row, age) in enumerate(table.age)])
    )
    sessions_without_an_age = MultipleSessionsInfo(
        LearnsTwoOptions(),
        without_an_age;
        observation_columns=(:reward_left, :reward_right),
        action_columns=:chooses_right,
        session_columns=:participant,
        who_starts=EnvironmentStarts(),
    )
    prepared = @test_logs CognitiveModeling.prepare_full_model(
        sessions_without_an_age, parameters_model_without_those_sessions
    )
    @test CognitiveModeling.n_sessions(prepared.sessions_info) == 79
    #With the flag false, the session is an error
    @test_throws "reads the column age, which is missing in 1 of the 80 sessions" CognitiveModeling.prepare_full_model(
        sessions_without_an_age,
        HierarchicalRegressionParameters(
            learning_rate_with_curve,
            Regression(@formula(inverse_temperature ~ 1); transformation=exp);
            default_priors=DefaultRegressionPriors(;
                intercept=Normal(0, 1.5),
                continuous_predictor=Normal(0, 1),
                categorical_predictor=Normal(0, 1),
            ),
            drop_missing_predictor_rows=false,
        ),
    )
end
