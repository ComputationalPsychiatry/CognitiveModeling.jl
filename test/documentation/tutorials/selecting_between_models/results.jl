#What the tutorial on selecting between models gave when it ran: the parameters of the selection and their defaults,
#the models that the simulations drew, the posterior probability of each model for each session from the fit which sums
#the selected model out, with other selection probabilities, and from the fit which samples it, the share of learners,
#the fit of a selection per timestep, and the downstream model which mixes over the models of a selection that is summed
#out. The tutorial is a sketch which takes very few samples, so its fits are mostly checked for their form, and for what
#the clear data of its sessions decides

@testset "The selection has its selection probabilities, equal by default, and the parameters of its models named after them" begin
    @test parameter_names == (
        :selection_probabilities,
        :learner__learning_rate,
        :learner__inverse_temperature,
        :guesser__bias,
    )
    @test default_parameters == (; selection_probabilities=[0.5, 0.5])
end

@testset "A simulation samples a model for each session, and one per timestep for each trial" begin
    @test sampled_models == [1, 1, 2, 2]
    @test same_model_throughout
    @test length(models_of_first_trials) == 10
    @test Set(models_of_first_trials) == Set([1, 2])
end

@testset "The fit which sums the selected model out gives each session's posterior probability of each model" begin
    @test size(selection_chain) == (50, 1)
    @test keys(posterior) == (:session_id, :learner, :guesser)
    @test posterior.session_id == ["P1", "P2", "P3", "P4"]
    @test posterior.learner .+ posterior.guesser ≈ ones(4)
    #The learners are told from the guessers by their choices
    @test all(posterior.learner[1:2] .> 0.5) && all(posterior.learner[3:4] .< 0.5)
    @test names(posterior_data_frame) == ["session_id", "learner", "guesser"]
    @test posterior_data_frame.learner == posterior.learner
    @test length(learner_after_each_trial_P1) == 100
    @test all(probability -> 0 <= probability <= 1, learner_after_each_trial_P1)
    @test learner_after_trials_1_to_5 == learner_after_each_trial_P1[1:5]
end

@testset "Other selection probabilities are a fixed parameter, and the two fits of the selected model agree" begin
    @test size(other_prior_chain) == (50, 1)
    @test posterior_with_other_prior.learner .+ posterior_with_other_prior.guesser ≈ ones(4)
    @test size(sampled_chain) == (100, 1)
    @test sampled_posterior.session_id == ["P1", "P2", "P3", "P4"]
    @test all(probability -> probability in (0:100) ./ 100, sampled_posterior.learner)
    #Each session's most probable model is the same in both fits
    @test (sampled_posterior.learner .> 0.5) == (posterior.learner .> 0.5)
end

@testset "The share of learners is a probability, and the selection per timestep gives each participant's share and a row for each trial" begin
    @test size(how_common_chain) == (50, 1)
    @test 0 < share_of_learners < 1
    @test size(switching_chain) == (50, 1)
    @test 0 < learner_share_P1 < 1
    @test 0 < learner_share_P4 < 1
    @test size(trial_posterior, 1) == 400
    @test names(trial_posterior) == ["session_id", "timestep", "learner", "guesser"]
    @test first_trials_of_P4.timestep == 1:5
    @test all(first_trials_of_P4.learner .+ first_trials_of_P4.guesser .≈ 1)
end

#The selection that samples the selected model, with a downstream model that rates the expected reward of each session's
#selected model, for the check below
struct RatesExpectedRewardOfSelectedModel{T} <: AbstractDownstreamModel
    ratings::T
end
Turing.@model function CognitiveModeling.turing_downstream_model(
    downstream_model::RatesExpectedRewardOfSelectedModel,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    noise ~ truncated(Normal(0, 0.5); lower=0)
    for (session, saved) in enumerate(saved_trajectories)
        name = keys(learners)[saved.states[1].selected_model]
        expected_rewards = [getfield(state, name).expected_reward for state in saved.states]
        Turing.@addlogprob! sum(
            logpdf.(Normal.(expected_rewards, noise), downstream_model.ratings[session])
        )
    end
    return noise
end

@testset "A downstream model which mixes over the models of a selection that is summed out gives the log density of the selection that samples them, summed over the models of each session" begin
    sampled_rating_model = full_model(
        TuringBackend(),
        MultipleSessionsInfo(
            ModelSelection(learners, SampledFitting()),
            rated_table;
            observation_columns=:reward,
            action_columns=:choice,
            session_columns=:participant,
            who_starts=EnvironmentStarts(),
            save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
        ),
        IndependentParameters(priors_of_learners);
        downstream_model=RatesExpectedRewardOfSelectedModel(ratings),
    )
    point = Dict(
        @varname(parameters_model.learner__learning_rate.sessions) => fill(0.3, 4),
        @varname(parameters_model.learner__inverse_temperature.sessions) => fill(6.0, 4),
        @varname(parameters_model.gains_and_losses__learning_rate_gains.sessions) =>
            fill(0.6, 4),
        @varname(parameters_model.gains_and_losses__learning_rate_losses.sessions) =>
            fill(0.1, 4),
        @varname(parameters_model.gains_and_losses__inverse_temperature.sessions) =>
            fill(6.0, 4),
        @varname(downstream_model.noise) => 0.1,
    )
    summed_over_models = logsumexp([
        logjoint(
            sampled_rating_model,
            merge(
                point,
                Dict(
                    @varname(sessions[session].initial_state.selected_model) =>
                        models_of_sessions[session] for session in 1:4
                ),
            ),
        ) for models_of_sessions in Iterators.product(ntuple(_ -> 1:2, 4)...)
    ])
    @test logjoint(rating_model, point) ≈ summed_over_models
    #The fit estimates the noise of the ratings, which is 0.1
    @test size(rating_chain) == (50, 1)
    @test 0.05 < rating_noise < 0.2
end
