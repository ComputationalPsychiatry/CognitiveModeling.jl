#What the model of the tutorial gave when it ran: responses with a choice and a response time, read from two columns of
#the data, a fit that recovers the drift rate and the non-decision time of each participant, a log-likelihood for each
#response, which add up to that of the sample, and a PSIS-LOO that prefers parameters for each participant to shared
#ones, and whose estimates are unreliable only at the fastest responses, responses with a missing component, the DDM's
#distributions of each component, and fits that score a component on its own and impute a missing response time
using SequentialSamplingModels: SequentialSamplingModels
using Statistics: mean

@testset "Each response is a NamedTuple of a choice and a response time" begin
    responses = [action.response for action in trajectories.actions]
    @test length(responses) == 5
    @test all(response -> response.choice in (1, 2) && response.rt > 0.3, responses)
    @test eltype(first(sessions_info.sessions).actions.response) ==
        @NamedTuple{choice::Int64, rt::Float64}
end

@testset "NUTS recovers the drift rate and the non-decision time of each participant" begin
    drift_rates = [
        mean(session_parameters[@varname($participant.drift_rate)]) for
        participant in (:P1, :P2, :P3)
    ]
    @test issorted(drift_rates)
    @test all(abs.(drift_rates .- true_drift_rates) .< 0.6)
    non_decision_times = [
        mean(session_parameters[@varname($participant.non_decision_time)]) for
        participant in (:P1, :P2, :P3)
    ]
    @test all(abs.(non_decision_times .- 0.3) .< 0.05)
end

@testset "Each response has a log-likelihood, which add up to that of the sample, and PSIS-LOO prefers parameters for each participant" begin
    @test size(log_likelihood) == (500, 1, 3 * n_trials)
    @test sum(log_likelihood[1, 1, :]) ≈
        loglikelihood(model, Turing.FlexiChains.parameters_at(chain; iter=1, chain=1))
    @test isfinite(independent_parameters_loo.estimates.elpd)
    #The estimates that are unreliable are those of the fastest responses, as the tutorial says
    @test !isempty(unreliable_responses) &&
        issubset(unreliable_responses, fastest_responses)
    @test comparison.rank[findfirst(
        ==(:independent_parameters), collect(comparison.name)
    )] == 1
end

@testset "A response with a missing column has that component missing, and one without either is missing as a whole" begin
    responses = first(sessions_info_with_missing.sessions).actions.response
    @test responses[5] ===
        (; choice=data.choice[5], rt=CognitiveModeling.UnimputedMissingValue())
    @test responses[6] ===
        (; choice=CognitiveModeling.UnimputedMissingValue(), rt=data.rt[6])
    @test responses[7] isa CognitiveModeling.UnimputedMissingValue
    @test count(
        response -> response isa CognitiveModeling.UnimputedMissingValue, responses
    ) == 1
end

@testset "The DDM gives each component on its own, and given the other, which together give the whole response" begin
    ddm = DDM(1.0, 1.2, 0.5, 0.25)

    #The probability of a choice is the DDM's, which its cumulative distribution gives at a long time, with a drift toward either boundary, and a number with a drift so strong that the ratio of expm1(-2ναz) and expm1(-2να) would overflow
    for drift_ddm in (ddm, DDM(-1.0, 1.2, 0.5, 0.25)), choice in (1, 2)
        @test choice_probability(drift_ddm, choice) ≈
            SequentialSamplingModels.cdf(drift_ddm, choice, 60.0)
    end
    @test choice_probability(DDM(-400.0, 2.0, 0.5, 0.25), 2) ≈ 1
    for choice in (1, 2)
        marginal = CognitiveModeling.marginal_distribution(ddm, Val((:choice,)))
        @test logpdf(marginal, (; choice)) ≈ log(choice_probability(ddm, choice))
    end

    #The response time on its own is summed over both choices
    marginal = CognitiveModeling.marginal_distribution(ddm, Val((:rt,)))
    @test logpdf(marginal, (; rt=0.5)) ≈ log(pdf(ddm, 1, 0.5) + pdf(ddm, 2, 0.5))

    #Each component given the other, with the other on its own, gives the whole response
    for (choice, rt) in ((1, 0.5), (2, 0.9))
        @test log(choice_probability(ddm, choice)) + logpdf(
            CognitiveModeling.conditional_distribution(ddm, Val(:rt), (; choice)), rt
        ) ≈ logpdf(ddm, choice, rt)
        @test logpdf(marginal, (; rt)) + logpdf(
            CognitiveModeling.conditional_distribution(ddm, Val(:choice), (; rt)), choice
        ) ≈ logpdf(ddm, choice, rt)
    end

    #A response time drawn given a choice is longer than the non-decision time
    conditional = CognitiveModeling.conditional_distribution(ddm, Val(:rt), (; choice=2))
    @test all(rt -> rt > 0.25, rand(Xoshiro(1), conditional, 20))
end

@testset "The fits with missing components recover the drift rates, and impute a missing response time as a latent variable" begin
    for (fitted_model, fitted_chain) in (
        (model_with_missing, chain_with_missing),
        (model_with_missing_time, chain_with_missing_time),
    )
        parameters = sampled_session_parameters(fitted_model, fitted_chain)
        drift_rates = [
            mean(parameters[@varname($participant.drift_rate)]) for
            participant in (:P1, :P2, :P3)
        ]
        @test issorted(drift_rates)
        @test all(abs.(drift_rates .- true_drift_rates) .< 0.6)
    end
    @test endswith(string(imputed_time_name), "timesteps[5].response.rt.imputed")
    imputed_times = vec(chain_with_missing_time[imputed_time_name])
    non_decision_times = vec(
        chain_with_missing_time[@varname(
            cognitive_parameters_model.non_decision_time.sessions
        )],
    )
    @test all(
        index -> imputed_times[index] > non_decision_times[index][1],
        eachindex(imputed_times),
    )
end
