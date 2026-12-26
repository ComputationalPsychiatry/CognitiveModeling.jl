#What the tutorial on predicting for other data gave when it ran: the learning rates that the fit says for other
#treatments, the predictions for sessions and for a participant that the model doesn't have, and the errors that the page
#describes

@testset "The fit says lower learning rates with the drug than with the placebo, for the same sessions" begin
    @test learning_rates_by_treatment.on_drug < learning_rates_by_treatment.on_placebo
    @test 0 < learning_rates_by_treatment.on_drug < 1
    #With one treatment for everyone, the copies still have every session of the model, under its own name
    with_drug = sampled_session_parameters(model_on_drug, chain)
    fitted = sampled_session_parameters(model, chain)
    @test with_drug[@varname(P30_placebo.learning_rate)] ≈
        fitted[@varname(P30_drug.learning_rate)]
end

@testset "A new session of a participant of the model has what was estimated for the participant" begin
    @test learning_rates_of_first_participant.third_session ≈
        learning_rates_of_first_participant.session_after_drug
    #The chain has no values for the choices of the new sessions, so reading what was sampled is an error
    @test_throws Exception sampled_session_parameters(model_of_third_sessions, chain)
    #The choices of every sample are simulated, a choice for each timestep
    @test size(predicted_trajectories[@varname(P1_again.choice)]) == (300, 1)
    @test all(
        choices -> choices isa Vector{Bool} && length(choices) == 50,
        predicted_trajectories[@varname(P2_again.choice)],
    )
    @test all(share -> 0 < share.share_of_choices < 1, shares_of_choices)
end

@testset "A participant that the model doesn't have is sampled, and is more uncertain than one that it has" begin
    width(interval) = interval[2] - interval[1]
    @test width(intervals_of_learning_rates.new_participant) >
        width(intervals_of_learning_rates.participant_of_the_model)
    #Its deviation differs between the samples beyond what the coefficients do: the learning rate of a session after
    #the drug without a deviation, from the coefficients of each sample
    coefficients = vec(chain[@varname(parameters_model.learning_rate.coef)])
    without_deviation = [
        logistic(sample.intercept + sample.treatment_drug) for sample in coefficients
    ]
    @test vec(parameters_of_new_participant[@varname(P99_drug.learning_rate)]) !=
        without_deviation
end

@testset "A table without the column of the choices, and one with a treatment that the model doesn't have, are errors" begin
    without_choices = NamedTuple{(:session, :participant, :treatment, :reward)}(
        new_participant
    )
    @test_throws ArgumentError condition_sessions(model, without_choices)
    @test_throws "isn't a level of the categorical predictor treatment of learning_rate in the model" condition_sessions(
        model, merge(new_participant, (; treatment=fill("other", 50)))
    )
end
