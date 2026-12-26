#What the tutorial on regressions of measurements gave when it ran: the coefficients of the two regressions, the ratings
#that the fit sampled, and the ratings that it predicts for a table without them

@testset "The fit finds the coefficients that the measurements were simulated with" begin
    @test 0.7 < posterior_means.rating.intercept < 1.3
    @test 1.5 < posterior_means.rating.expected_reward < 2.5
    @test 0.2 < posterior_means.rating.sd < 0.4
    @test 8 < posterior_means.symptoms.intercept < 12
    @test -12 < posterior_means.symptoms.learning_rate < -4
end

@testset "Every rating that is missing in the data is sampled, under the name of its session and its timestep" begin
    @test length(names_of_sampled_ratings) == count(ismissing, table.rating)
    @test all(name -> endswith(string(name), ".imputed"), names_of_sampled_ratings)
    @test all(
        name ->
            occursin(r"^rating\.sessions\[\d+\]\.timesteps\[\d+\]\.imputed$", string(name)),
        names_of_sampled_ratings,
    )
end

@testset "The ratings of a table without them are predicted for every timestep, and follow the data" begin
    @test size(predictions) == (300, 1)
    #An entry for the ratings of each session, with a rating for each of its timesteps
    @test length(rating_entries) == 12
    @test all(
        name -> all(ratings -> length(ratings) == n_timesteps, vec(predictions[name])),
        rating_entries,
    )
    @test correlation_with_data > 0.6
    #The symptom scores are in the table, so the copy has them as data, one for each session
    @test [
        predictions[@varname(P1.symptoms)][1, 1], predictions[@varname(P12.symptoms)][1, 1]
    ] == unique(table.symptoms)[[1, 12]]
    #A rating that the fit sampled keeps the value of each sample in the copy
    first_sampled = first(names_of_sampled_ratings)
    session, timestep = parse.(
        Int, match(r"sessions\[(\d+)\]\.timesteps\[(\d+)\]", string(first_sampled)).captures
    )
    @test [ratings[timestep] for ratings in vec(predictions[rating_entries[session]])] == vec(regression_variables[first_sampled])
end

@testset "The sessions were made to save what the regressions read, so the full model has no warning for them" begin
    @test_logs min_level = Base.CoreLogging.Warn full_model(
        TuringBackend(), sessions_info, parameters_model; downstream_model
    )
end
