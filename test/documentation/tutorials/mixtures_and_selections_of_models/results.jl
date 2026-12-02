#What the tutorial on mixtures and selections of models gave when it ran: the names of the mixture's parameters, the
#weights and the probability of the learner on each trial from the fit of the mixture, the variables of the selection
#by kind, the table with the probability of each model for each session and its DataFrame, and the variables with one
#selected model for the group. The tutorial is a sketch which takes very few samples, so its fits are only checked for
#their form

@testset "The mixture has its weights, and the parameters of its models named after them" begin
    @test mixture_parameter_names == (
        :mixture_weights,
        :learner__learning_rate,
        :learner__inverse_temperature,
        :guesser__bias,
    )
end

@testset "The fit of the mixture gives a weight of the learner for each participant" begin
    @test size(mixture_chain) == (50, 1)
    @test 0 < weight_of_learner_P1 < 1
    @test 0 < weight_of_learner_P4 < 1
end

@testset "Each trial has a probability that the learner made its choice, from the distributions that the fit saved" begin
    @test size(distributions_of_P4) == (50, 1)
    @test all(distributions -> length(distributions) == 100, distributions_of_P4)
    @test length(choices_of_P4) == 100
    @test length(probability_of_learner_on_each_trial) == 100
    @test all(probability -> 0 <= probability <= 1, probability_of_learner_on_each_trial)
end

@testset "The selected models are the discrete variable of the selection, and each session has a probability for each model" begin
    @test discrete == [@varname(cognitive_parameters_model.selected_model.sessions)]
    @test Set(continuous) == Set([
        @varname(cognitive_parameters_model.learner__learning_rate.sessions),
        @varname(cognitive_parameters_model.learner__inverse_temperature.sessions),
        @varname(cognitive_parameters_model.guesser__bias.sessions),
    ])
    @test size(selection_chain) == (100, 1)
    @test keys(probabilities_of_models) == (:session_id, :learner, :guesser)
    @test probabilities_of_models.session_id == ["P1", "P2", "P3", "P4"]
    @test probabilities_of_models.learner .+ probabilities_of_models.guesser ≈ ones(4)
    @test names(probabilities_data_frame) == ["session_id", "learner", "guesser"]
    @test probabilities_data_frame.learner == probabilities_of_models.learner
end

@testset "With one selected model for the group, it is a single value among the variables" begin
    @test "cognitive_parameters_model.selected_model.shared" in group_variable_names
    @test "cognitive_parameters_model.learner__learning_rate.sessions" in
        group_variable_names
end
