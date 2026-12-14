#Uses TURING_EXTENSION, PartitionedDistributions and variable_named from missing_components.jl

## Models for the tests ##
#A cognitive model which rates three options with ratings that depend on each other, from a multivariate normal
#distribution around the payoffs it expects, which it learns from the payoffs of the options
struct RatesDependently <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::RatesDependently, context::InitializationContext
)
    return (; expected_payoffs=[0.5, 0.5, 0.5])
end
function CognitiveModeling.timestep_model(model::RatesDependently, context::ModelContext)
    expected_payoffs = context.previous_state.expected_payoffs
    payoffs = context.input.payoffs
    if !(payoffs isa AbstractNoValue)
        expected_payoffs =
            expected_payoffs .+
            context.parameters.learning_rate .* (payoffs .- expected_payoffs)
    end
    return ModelOutput(
        (;
            ratings=MvNormal(
                expected_payoffs, context.parameters.rating_noise^2 .* RATING_COVARIANCE
            )
        ),
        (; expected_payoffs),
    )
end
function CognitiveModeling.attribute_names(model::RatesDependently)
    return ModelAttributes(;
        parameters=(:learning_rate, :rating_noise),
        states=:expected_payoffs,
        inputs=:payoffs,
        outputs=:ratings,
    )
end
const RATING_COVARIANCE = [1.0 0.5 0.25; 0.5 1.0 0.5; 0.25 0.5 1.0]
const RATING_PARAMETERS = (; learning_rate=0.3, rating_noise=0.8)

#An environment which pays the three options with payoffs that depend on each other, around a level for each
struct PaysDependently <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::PaysDependently, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    environment::PaysDependently, context::ModelContext
)
    return ModelOutput((;
        payoffs=MvNormal(
            PAYOFF_LEVELS, context.parameters.payoff_noise^2 .* RATING_COVARIANCE
        )
    ))
end
function CognitiveModeling.attribute_names(environment::PaysDependently)
    return ModelAttributes(;
        parameters=:payoff_noise, states=(), inputs=:ratings, outputs=:payoffs
    )
end
const PAYOFF_LEVELS = [1.0, 2.0, 3.0]
const PAYOFF_PARAMETERS = (; payoff_noise=0.9)

#Five timesteps of payoffs and ratings. The second rating of the second timestep and the first two of the third are
#missing, and the ratings of the fourth are missing as a whole
const WHOLE_PAYOFFS = [
    [1.0, 0.0, 3.0], [0.0, 2.0, 3.0], [0.0, 2.0, 0.0], [1.0, 0.0, 3.0], [1.0, 2.0, 0.0]
]
const WHOLE_RATINGS = [
    [0.7, 0.2, 2.4], [0.6, 1.1, 2.8], [0.4, 1.4, 0.3], [0.8, 0.9, 1.9], [0.9, 1.5, 0.9]
]
const RATINGS_WITH_MISSING = Vector{Union{Missing,Float64}}[
    [0.7, 0.2, 2.4],
    [0.6, missing, 2.8],
    [missing, missing, 0.3],
    [missing, missing, missing],
    [0.9, 1.5, 0.9],
]

#The log density of the ratings by hand: each under the multivariate normal distribution around the payoffs expected
#after the payoffs that the model has received, or under what `scored` gives for the distribution and the rating
function log_density_of_ratings(payoffs, ratings, who_starts; scored=logpdf)
    expected_payoffs = [0.5, 0.5, 0.5]
    total = 0.0
    for t in eachindex(ratings)
        #The model receives the payoffs of the timestep when the environment starts, and those of the one before otherwise
        received = who_starts isa EnvironmentStarts ? t : t - 1
        if received >= 1
            expected_payoffs =
                expected_payoffs .+
                RATING_PARAMETERS.learning_rate .* (payoffs[received] .- expected_payoffs)
        end
        total += scored(
            MvNormal(
                expected_payoffs, RATING_PARAMETERS.rating_noise^2 .* RATING_COVARIANCE
            ),
            ratings[t],
        )
    end
    return total
end

#A distribution of vectors of one's own, with the distributions of the components of its values by their numbers:
#ratings which are independent, each around its mean
struct IndependentRatings{T<:Real} <: Turing.Distributions.Distribution{
    Turing.Distributions.Multivariate,Turing.Distributions.Continuous
}
    means::Vector{T}
end
Base.length(ratings::IndependentRatings) = length(ratings.means)
function Turing.Distributions.logpdf(ratings::IndependentRatings, values::AbstractVector)
    return sum(logpdf.(Normal.(ratings.means, 0.5), values))
end
function Base.rand(rng::AbstractRNG, ratings::IndependentRatings)
    return ratings.means .+ 0.5 .* randn(rng, length(ratings.means))
end
function CognitiveModeling.marginal_distribution(
    ratings::IndependentRatings, components::AbstractVector{<:Integer}
)
    return IndependentRatings(ratings.means[components])
end
function CognitiveModeling.conditional_distribution(
    ratings::IndependentRatings, component::Integer, known_components::Pair
)
    return Normal(ratings.means[component], 0.5)
end

#A distribution of vectors whose elements are known without randomness, given any of the others
struct KnownRatings <: Turing.Distributions.Distribution{
    Turing.Distributions.Multivariate,Turing.Distributions.Continuous
}
    values::Vector{Float64}
end
function CognitiveModeling.conditional_distribution(
    ratings::KnownRatings, component::Integer, known_components::Pair
)
    return Deterministic(ratings.values[component])
end

@testset "Vectors whose elements are partly missing" begin
    @testset "A vector with missing elements has them imputed given the elements in the data, which are scored on their own, so that together they score as the whole vector" begin
        session = SessionInfo(
            RatesDependently(),
            (; payoffs=WHOLE_PAYOFFS),
            (; ratings=RATINGS_WITH_MISSING);
            who_starts=EnvironmentStarts(),
        )
        model = session_model(TuringBackend(), session, RATING_PARAMETERS)
        values = rand(Xoshiro(1), model)
        @test Set(string.(keys(values))) == Set([
            "timesteps[2].ratings.imputed[2]",
            "timesteps[3].ratings.imputed[1]",
            "timesteps[3].ratings.imputed[2]",
            "timesteps[4].ratings.imputed",
        ])

        #At values of the imputed elements, the log density is that of the whole vectors, with them
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "timesteps[2].ratings.imputed[2]") => 1.1,
            variable_named(values, "timesteps[3].ratings.imputed[1]") => 0.4,
            variable_named(values, "timesteps[3].ratings.imputed[2]") => 1.4,
            variable_named(values, "timesteps[4].ratings.imputed") => [0.8, 0.9, 1.9],
        )
        @test logjoint(model, given) ≈
            log_density_of_ratings(WHOLE_PAYOFFS, WHOLE_RATINGS, EnvironmentStarts())

        #The models receive the vectors with their elements filled in, as vectors
        saving = session_model(
            TuringBackend(),
            SessionInfo(
                session;
                save_cognitive_trajectories=SaveTrajectories(;
                    outputs=:ratings, save_initial_timestep=false
                ),
            ),
            RATING_PARAMETERS,
        )
        received = [
            action.ratings for action in returned(saving, given).saved_trajectories.actions
        ]
        @test received == WHOLE_RATINGS
        @test all(ratings -> ratings isa Vector{Float64}, received)
    end

    @testset "Without imputation, the elements in the data are scored on their own, under their marginal distribution, and the model receives the vector as the session keeps it" begin
        session = SessionInfo(
            RatesDependently(),
            (; payoffs=WHOLE_PAYOFFS),
            (; ratings=RATINGS_WITH_MISSING);
            who_starts=EnvironmentStarts(),
            impute_missing_actions=false,
        )
        model = session_model(TuringBackend(), session, RATING_PARAMETERS)
        @test isempty(keys(rand(Xoshiro(1), model)))

        #Each vector is scored by its elements in the data, under the multivariate normal distribution of those elements
        function marginal_log_density(distribution, rating)
            in_data = findall(!ismissing, rating)
            isempty(in_data) && return 0.0
            return logpdf(
                MvNormal(mean(distribution)[in_data], cov(distribution)[in_data, in_data]),
                Float64.(rating[in_data]),
            )
        end
        @test logjoint(model, (;)) ≈ log_density_of_ratings(
            WHOLE_PAYOFFS,
            RATINGS_WITH_MISSING,
            EnvironmentStarts();
            scored=marginal_log_density,
        )

        #A vector without a missing element is received as the vector, and one with missing elements as it is kept
        saving = session_model(
            TuringBackend(),
            SessionInfo(
                session;
                save_cognitive_trajectories=SaveTrajectories(;
                    outputs=:ratings, save_initial_timestep=false
                ),
            ),
            RATING_PARAMETERS,
        )
        received = [
            action.ratings for action in returned(saving, (;)).saved_trajectories.actions
        ]
        @test received[1] == [0.7, 0.2, 2.4] && received[1] isa Vector{Float64}
        @test received[2] ==
            CognitiveModeling.VectorWithMissingElements{UnimputedMissingValue}(
            [1, 3], [0.6, 2.8], [2]
        )
        @test received[2][2] === UnimputedMissingValue() && received[2][3] == 2.8
        @test received[4] === UnimputedMissingValue()
    end

    @testset "The missing elements of an observation are imputed from what the environment gives, in both orders, beside those of an action" begin
        payoffs = Vector{Union{Missing,Float64}}[
            [1.0, 0.0, 3.0],
            [0.0, missing, 3.0],
            [0.0, 2.0, 0.0],
            [missing, 0.0, missing],
            [1.0, 2.0, 0.0],
        ]
        payoff_distribution = MvNormal(
            PAYOFF_LEVELS, PAYOFF_PARAMETERS.payoff_noise^2 .* RATING_COVARIANCE
        )
        for who_starts in (EnvironmentStarts(), AgentStarts())
            session = SessionInfo(
                RatesDependently(),
                (; payoffs),
                (; ratings=RATINGS_WITH_MISSING);
                who_starts,
                environment=PaysDependently(),
            )
            model = session_model(
                TuringBackend(), session, RATING_PARAMETERS, PAYOFF_PARAMETERS
            )
            values = rand(Xoshiro(1), model)
            @test Set(string.(keys(values))) == Set([
                "timesteps[2].ratings.imputed[2]",
                "timesteps[3].ratings.imputed[1]",
                "timesteps[3].ratings.imputed[2]",
                "timesteps[4].ratings.imputed",
                "timesteps[2].environment.payoffs.imputed[2]",
                "timesteps[4].environment.payoffs.imputed[1]",
                "timesteps[4].environment.payoffs.imputed[3]",
            ])
            given = Dict{Turing.DynamicPPL.VarName,Any}(
                variable_named(values, "timesteps[2].ratings.imputed[2]") => 1.1,
                variable_named(values, "timesteps[3].ratings.imputed[1]") => 0.4,
                variable_named(values, "timesteps[3].ratings.imputed[2]") => 1.4,
                variable_named(values, "timesteps[4].ratings.imputed") => [0.8, 0.9, 1.9],
                variable_named(values, "timesteps[2].environment.payoffs.imputed[2]") =>
                    2.0,
                variable_named(values, "timesteps[4].environment.payoffs.imputed[1]") =>
                    1.0,
                variable_named(values, "timesteps[4].environment.payoffs.imputed[3]") =>
                    3.0,
            )

            #The log density is that of the whole payoffs and the whole ratings, where the model has learned from the payoffs with their imputed elements
            @test logjoint(model, given) ≈
                sum(payoff -> logpdf(payoff_distribution, payoff), WHOLE_PAYOFFS) +
                  log_density_of_ratings(WHOLE_PAYOFFS, WHOLE_RATINGS, who_starts)
        end
    end

    @testset "Distributions.jl's distributions of vectors have the components of their values by number through PartitionedDistributions.jl" begin
        distribution = MvNormal([1.0, 2.0, 3.0], RATING_COVARIANCE)
        marginal = @inferred CognitiveModeling.marginal_distribution(distribution, [1, 3])
        @test mean(marginal) == [1.0, 3.0] && cov(marginal) == [1.0 0.25; 0.25 1.0]

        #One component given another is normal around its mean, moved by the other and with less variance, and given no other it is its marginal
        conditional = @inferred CognitiveModeling.conditional_distribution(
            distribution, 2, [1] => [0.3]
        )
        @test mean(conditional) ≈ 2 + 0.5 * (0.3 - 1) && var(conditional) ≈ 0.75
        @test CognitiveModeling.conditional_distribution(
            distribution, 2, Int[] => Float64[]
        ) == Normal(2.0, 1.0)

        #The marginal of some components and the conditionals of the others, each given those before it, multiply to the whole
        value = [0.3, 1.7, 2.5]
        @test logpdf(CognitiveModeling.marginal_distribution(distribution, [1]), [0.3]) +
              logpdf(
                  CognitiveModeling.conditional_distribution(distribution, 2, [1] => [0.3]),
                  1.7,
              ) +
              logpdf(
                  CognitiveModeling.conditional_distribution(
                      distribution, 3, [1, 2] => [0.3, 1.7]
                  ),
                  2.5,
              ) ≈ logpdf(distribution, value)

        #A product of distributions of numbers has each on its own, also of whole numbers, whose imputed elements keep their type
        product = product_distribution([Bernoulli(0.2), Bernoulli(0.5), Bernoulli(0.9)])
        @test CognitiveModeling.conditional_distribution(product, 2, [1] => [true]) ==
            Bernoulli(0.5)
        model = TURING_EXTENSION.turing_impute_value(
            CognitiveModeling.VectorWithMissingElements{ImputedMissingValue}(
                [1, 3], [true, false], [2]
            ),
            product,
        )
        values = rand(Xoshiro(1), model)
        @test string.(keys(values)) == ["imputed[2]"]
        @test returned(model, values) isa Vector{Bool}

        #A distribution that PartitionedDistributions.jl has no components of is an informative error, which says what to add and how to do without
        dirichlet = Dirichlet([1.0, 2.0, 3.0])
        @test_throws "There is no marginal_distribution method for a distribution of type Dirichlet{Float64, Vector{Float64}, Float64} with the components [1, 3]." CognitiveModeling.marginal_distribution(
            dirichlet, [1, 3]
        )
        @test_throws "A package of distributions can instead add methods of PartitionedDistributions.jl's marginal and conditional for it, which a fit with Turing.jl uses for a distribution of vectors of Distributions.jl without a method of its own. Or treat a value as missing as a whole where any of its components is" CognitiveModeling.conditional_distribution(
            dirichlet, 2, [1] => [0.3]
        )
        @test_throws "A vector is missing as a whole where any of its elements is with a function among the values that stand for a missing one, as in value -> value isa AbstractVector && any(ismissing, value)." CognitiveModeling.marginal_distribution(
            dirichlet, [1, 3]
        )
    end

    @testset "A distribution of vectors of one's own has the components of its values through its own methods" begin
        ratings = IndependentRatings([1.0, 2.0, 3.0])
        model = TURING_EXTENSION.turing_impute_value(
            CognitiveModeling.VectorWithMissingElements{ImputedMissingValue}(
                [2], [1.8], [1, 3]
            ),
            ratings,
        )
        values = rand(Xoshiro(1), model)
        @test Set(string.(keys(values))) == Set(["imputed[1]", "imputed[3]"])
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "imputed[1]") => 0.6,
            variable_named(values, "imputed[3]") => 3.3,
        )
        @test logjoint(model, given) ≈
            logpdf(Normal(1.0, 0.5), 0.6) + logpdf(Normal(3.0, 0.5), 3.3)
        @test returned(model, given) == [0.6, 1.8, 3.3]

        #An element whose distribution given the others is without randomness is its value, with nothing to sample
        known = TURING_EXTENSION.turing_impute_value(
            CognitiveModeling.VectorWithMissingElements{ImputedMissingValue}(
                [2], [1.8], [1, 3]
            ),
            KnownRatings([0.5, 1.8, 2.5]),
        )
        @test isempty(keys(rand(Xoshiro(1), known)))
        @test returned(known, (;)) == [0.5, 1.8, 2.5]

        #The elements in the data are scored under the marginal distribution that it gives for them
        @test TURING_EXTENSION.log_density_of_value_to_condition_on(
            ratings,
            CognitiveModeling.VectorWithMissingElements{ImputedMissingValue}(
                [2], [1.8], [1, 3]
            ),
        ) ≈ logpdf(Normal(2.0, 0.5), 1.8)
        @test TURING_EXTENSION.log_density_of_value_to_condition_on(
            ratings,
            CognitiveModeling.VectorWithMissingElements{ImputedMissingValue}(
                [1, 2, 3], [0.6, 1.8, 3.3], Int[]
            ),
        ) ≈ logpdf(ratings, [0.6, 1.8, 3.3])
    end

    @testset "The missing elements of a vector among the outputs of a ModelSelection which a fit sums out, and whose models give more than one output, are imputed given the other outputs of the timestep" begin
        covariance = [1.0 0.5; 0.5 1.0]
        weights = (0.4, 0.6)
        ratings_of_models = (
            MvNormal([1.0, 2.0], covariance), MvNormal([0.0, 0.0], covariance)
        )
        bets_of_models = (Normal(1.0, 1.0), Normal(-1.0, 2.0))
        outputs = (;
            ratings=TURING_EXTENSION.JointlyMixedOutput(log.(weights), ratings_of_models),
            bet=TURING_EXTENSION.JointlyMixedOutput(log.(weights), bets_of_models),
        )

        #The joint density of the ratings and a bet, and that of the first rating and the bet, which are in the data
        joint(ratings, bet) = log(
            sum(
                weight * exp(logpdf(ratings_of_model, ratings) + logpdf(bet_of_model, bet)) for
                (weight, ratings_of_model, bet_of_model) in
                zip(weights, ratings_of_models, bets_of_models)
            ),
        )
        of_first_rating(rating, bet) = log(
            sum(
                weight * exp(
                    logpdf(Normal(mean(ratings_of_model)[1], 1.0), rating) +
                    logpdf(bet_of_model, bet),
                ) for (weight, ratings_of_model, bet_of_model) in
                zip(weights, ratings_of_models, bets_of_models)
            ),
        )
        first_rating_in_data = CognitiveModeling.VectorWithMissingElements{
            ImputedMissingValue
        }(
            [1], [0.3], [2]
        )

        #The second rating is imputed given the first and the bet, so that its log density is that of the whole timestep less that of what is in the data
        model = TURING_EXTENSION.turing_impute_missing_values(
            (; ratings=first_rating_in_data, bet=0.3), outputs
        )
        values = rand(Xoshiro(1), model)
        @test string.(keys(values)) == ["ratings.imputed[2]"]
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "ratings.imputed[2]") => 1.4
        )
        @test logjoint(model, given) ≈ joint([0.3, 1.4], 0.3) - of_first_rating(0.3, 0.3)
        @test returned(model, given) == (; ratings=[0.3, 1.4], bet=0.3)

        #With the bet missing too, it is imputed given the ratings with their imputed element
        model = TURING_EXTENSION.turing_impute_missing_values(
            (; ratings=first_rating_in_data, bet=ImputedMissingValue()), outputs
        )
        values = rand(Xoshiro(1), model)
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "ratings.imputed[2]") => 1.4,
            variable_named(values, "bet.imputed") => -0.5,
        )
        first_rating_alone = log(
            sum(
                weight * pdf(Normal(mean(ratings_of_model)[1], 1.0), 0.3) for
                (weight, ratings_of_model) in zip(weights, ratings_of_models)
            ),
        )
        @test logjoint(model, given) ≈ joint([0.3, 1.4], -0.5) - first_rating_alone

        #The values to condition on of a session, where the ratings have only their first element, are scored together
        product = TURING_EXTENSION.ProductOfJointlyMixedOutputs((;
            ratings=[
                TURING_EXTENSION.JointlyMixedOutputForConditioning(outputs.ratings, true)
            ],
            bet=[TURING_EXTENSION.JointlyMixedOutputForConditioning(outputs.bet, true)],
        ))
        @test logpdf(product, (; ratings=[first_rating_in_data], bet=[0.3])) ≈
            of_first_rating(0.3, 0.3)
    end

    @testset "The sessions of a table whose vectors are partly missing have one type, and a fit of them is read" begin
        table = (;
            id=["S1", "S1", "S1", "S2", "S2", "S2", "S2"],
            payoffs=[WHOLE_PAYOFFS[1:3]; WHOLE_PAYOFFS[1:4]],
            ratings=Vector{Union{Missing,Float64}}[
                [0.7, 0.2, 2.4],
                [0.6, 1.1, 2.8],
                [0.4, 1.4, 0.3],
                [0.7, missing, 2.4],
                [0.6, 1.1, 2.8],
                [missing, 1.4, missing],
                [0.8, 0.9, 1.9],
            ],
        )
        sessions = MultipleSessionsInfo(
            RatesDependently(),
            table;
            observation_columns=:payoffs,
            action_columns=:ratings,
            session_columns=:id,
            who_starts=EnvironmentStarts(),
        )

        #The session without a missing element keeps its vectors as the other does, so that the two have one type
        @test isconcretetype(eltype(sessions.sessions))
        @test eltype(sessions.sessions[1].actions.ratings) ===
            CognitiveModeling.VectorWithMissingElements{ImputedMissingValue,Float64}
        model = full_model(
            TuringBackend(),
            sessions,
            IndependentParameters((;
                learning_rate=Beta(2, 2), rating_noise=LogNormal(-0.5, 0.5)
            )),
        )
        chain = sample(Xoshiro(1), model, NUTS(), 30; progress=false)
        names = string.(collect(keys(rand(Xoshiro(1), model))))
        @test count(name -> occursin("ratings.imputed[", name), names) == 3
        trajectories = sampled_session_trajectories(
            model,
            chain;
            save_cognitive_trajectories=SaveTrajectories(;
                outputs=:ratings, save_initial_timestep=false
            ),
        )
        @test trajectories isa Any
    end

    @testset "A session with a missing element calls nothing whose type the compiler doesn't know" begin
        #Elements missing on two timesteps, so that the latents of a timestep are those of some elements or none
        model = session_model(
            TuringBackend(),
            SessionInfo(
                RatesDependently(),
                (; payoffs=WHOLE_PAYOFFS[[1, 2, 3, 5]]),
                (; ratings=RATINGS_WITH_MISSING[[1, 2, 3, 5]]);
                who_starts=EnvironmentStarts(),
            ),
            RATING_PARAMETERS,
        )
        for (f, types) in (
            (rand, (Xoshiro, typeof(model))),
            (logjoint, (typeof(model), typeof(rand(Xoshiro(1), model)))),
        )
            reports = JET.get_reports(
                JET.report_opt(
                    f, types; target_modules=(CognitiveModeling, TURING_EXTENSION)
                ),
            )
            @test isempty(reports)
            isempty(reports) || foreach(report -> show(stdout, report), reports)
        end
    end
end
