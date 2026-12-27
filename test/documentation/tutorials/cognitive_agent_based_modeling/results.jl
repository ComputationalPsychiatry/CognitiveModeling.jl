#What the tutorial on cognitive agent-based modeling gave when it ran: the data of the game, the players fitted to it, the
#game that the fitted players played in other groups, and the fit of the whole game, which estimates the contributions
#that weren't saved
using Statistics: cor

@testset "The data has a row for each player in each round, with what the others of the group gave on average" begin
    @test names(data) == ["time", "id", "group", "contribution", "given_by_others"]
    @test size(data, 1) == 20 * 12
    @test all(contribution -> 0 <= contribution <= 20, data.contribution)
    for round in 1:20, group in 1:3
        rows = data[(data.time .== round) .& (data.group .== group), :]
        @test rows.given_by_others ≈ (sum(rows.contribution) .- rows.contribution) ./ 3
    end
end

@testset "The fits find how much each player cooperates" begin
    fitted_cooperation = [player.cooperation for player in fitted_players]
    true_cooperation = [player.cooperation for player in true_players]
    @test all(abs.(fitted_cooperation .- true_cooperation) .< 0.3)
    @test cor(fitted_cooperation, true_cooperation) > 0.7
end

@testset "The players who cooperate the most give more when they are together, and those who cooperate the least give less" begin
    @test issorted(averages.sorted_groups)
    @test last(averages.sorted_groups) > maximum(averages.mixed_groups)
    @test first(averages.sorted_groups) < minimum(averages.mixed_groups)
end

@testset "The log likelihood of a whole game is that of its players' sessions" begin
    game = public_goods_game(
        true_players,
        groups;
        (agent_step!)=score_contribution!,
        properties=Dict(
            :contributions => Matrix{Float64}(reshape(data.contribution, 12, 20)'),
            :log_likelihood => 0.0,
        ),
    )
    step!(game, 20)
    parameters_of_sessions = Dict(
        @varname(parameters_model.learning_rate.sessions) => fill(0.4, 12),
        @varname(parameters_model.cooperation.sessions) =>
            [player.cooperation for player in true_players],
        @varname(parameters_model.noise.sessions) => fill(1.5, 12),
    )
    @test game.log_likelihood ≈ loglikelihood(model, parameters_of_sessions)
end

@testset "The fit of the whole game estimates the contributions that weren't saved" begin
    @test size(chain_of_game) == (300, 1)
    @test length(estimated) == 10
    @test mean(abs, estimated .- lost_contributions) < 3
    @test mean(chain_of_game[@varname(learning_rate)]) ≈ 0.4 atol = 0.3
    @test mean(chain_of_game[@varname(noise)]) ≈ 1.5 atol = 0.5
end
