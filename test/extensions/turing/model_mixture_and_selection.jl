#Uses the models of CommonTestFunctionality with the distributions of Distributions.jl: Baseline, WithoutStates,
#WithoutParameters, ContinuousOutput, SamplingWithinTimestep and SampledInitialState

## The data of a session, and the likelihoods of its choices under each model by hand ##
const REWARDS_OF_COMBINED_MODELS = [1.0, 0.0, 1.0, 1.0, 0.0, 1.0]
const CHOICES_OF_COMBINED_MODELS = [true, false, true, true, true, false]

#The likelihood of each choice under the baseline, which learns from the reward of the timestep before it chooses, with the noise that is added to its expected reward on each timestep, and where it starts
function likelihoods_of_learner(
    learning_rate,
    inverse_temperature;
    rewards=REWARDS_OF_COMBINED_MODELS,
    choices=CHOICES_OF_COMBINED_MODELS,
    noise=zeros(length(rewards)),
    initial_value=0.5,
)
    expected_reward = initial_value
    likelihoods = Float64[]
    for t in eachindex(rewards)
        #A timestep without a reward, as the first one when the agent starts, leaves the expected reward as it is
        if rewards[t] !== nothing
            expected_reward += learning_rate * (rewards[t] - expected_reward)
        end
        expected_reward += noise[t]
        logit = inverse_temperature * (expected_reward - 0.5)
        push!(likelihoods, pdf(BernoulliLogit(logit), choices[t]))
    end
    return likelihoods
end

#The likelihood of each choice under the model without states, which chooses by the reward of the timestep, and as with half a reward without one
function likelihoods_of_reactive(
    inverse_temperature;
    rewards=REWARDS_OF_COMBINED_MODELS,
    choices=CHOICES_OF_COMBINED_MODELS,
)
    return map(eachindex(rewards)) do t
        reward = rewards[t] === nothing ? 0.5 : rewards[t]
        return pdf(BernoulliLogit(inverse_temperature * (reward - 0.5)), choices[t])
    end
end

#The likelihood of each choice under the model without parameters, which learns with a rate of a half and chooses with its expected reward as the probability
function likelihoods_without_parameters(;
    rewards=REWARDS_OF_COMBINED_MODELS, choices=CHOICES_OF_COMBINED_MODELS
)
    expected_reward = 0.5
    return map(eachindex(rewards)) do t
        expected_reward = (expected_reward + rewards[t]) / 2
        return pdf(Bernoulli(expected_reward), choices[t])
    end
end

#The session of a combined model on the data, and its Turing.jl model with parameters
function session_of_combined_model(
    model; choices=CHOICES_OF_COMBINED_MODELS, who_starts=EnvironmentStarts(), keywords...
)
    return SessionInfo(
        model,
        (; reward=REWARDS_OF_COMBINED_MODELS),
        (; choice=choices);
        who_starts,
        keywords...,
    )
end
function turing_session_of_combined_model(model, parameters; keywords...)
    return session_model(
        TuringBackend(), session_of_combined_model(model; keywords...), parameters
    )
end

## Models with outputs of other kinds ##
#Gives a choice and a rating on every timestep, which belong together: both from the value of the model
struct ChoiceAndRatingFromValue <: AbstractCognitiveModel
    value::Float64
end
function CognitiveModeling.attribute_names(model::ChoiceAndRatingFromValue)
    return ModelAttributes(;
        parameters=(), states=(), inputs=:reward, outputs=(:choice, :rating)
    )
end
CognitiveModeling.initialize_state(model::ChoiceAndRatingFromValue, parameters) = (;)
function CognitiveModeling.timestep_model(
    model::ChoiceAndRatingFromValue, context::ModelContext
)
    return ModelOutput((;
        choice=BernoulliLogit(model.value), rating=Normal(model.value, 1.0)
    ))
end

#Always chooses true, without randomness
struct AlwaysChoosesTrue <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::AlwaysChoosesTrue)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end
CognitiveModeling.initialize_state(model::AlwaysChoosesTrue, parameters) = (;)
function CognitiveModeling.timestep_model(model::AlwaysChoosesTrue, context::ModelContext)
    return ModelOutput((; choice=Deterministic(true)))
end

@testset "Mixtures and selections of models" begin
    extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
    distributions = DistributionsJl()
    learner_and_reactive = (;
        learner=Baseline(distributions), reactive=WithoutStates(distributions)
    )
    parameters_of_models = (;
        learner__learning_rate=0.3,
        learner__inverse_temperature=2.0,
        reactive__inverse_temperature=1.5,
    )
    learner = likelihoods_of_learner(0.3, 2.0)
    reactive = likelihoods_of_reactive(1.5)

    @testset "The log density of a session of a ModelMixture is the sum over its timesteps of the logarithm of the weighted sum of the models' likelihoods" begin
        mixture = ModelMixture(learner_and_reactive)
        with_weights(weights) = merge((; mixture_weights=weights), parameters_of_models)
        model = turing_session_of_combined_model(mixture, with_weights([0.7, 0.3]))
        @test logjoint(model, (;)) ≈ sum(log.(0.7 .* learner .+ 0.3 .* reactive))

        #It samples nothing of its own, where a simulation draws the model of each timestep
        @test isempty(keys(rand(Xoshiro(1), model)))

        #With all the weight on one model, it is that model's
        @test logjoint(
            turing_session_of_combined_model(mixture, with_weights([1.0, 0.0])), (;)
        ) ≈ sum(log.(learner))
        @test logjoint(
            turing_session_of_combined_model(mixture, with_weights([0.0, 1.0])), (;)
        ) ≈ sum(log.(reactive))
        @test sum(log.(learner)) ≈ logjoint(
            session_model(
                TuringBackend(),
                session_of_combined_model(Baseline(distributions)),
                (; learning_rate=0.3, inverse_temperature=2.0),
            ),
            (;),
        )

        #Three models, which give distributions of different types
        three_models = ModelMixture((;
            learner_and_reactive..., halves=WithoutParameters(distributions)
        ))
        @test logjoint(
            turing_session_of_combined_model(three_models, with_weights([0.2, 0.5, 0.3])),
            (;),
        ) ≈ sum(
            log.(
                0.2 .* learner .+ 0.5 .* reactive .+ 0.3 .* likelihoods_without_parameters()
            ),
        )

        #When the agent starts, every model receives the reward of the timestep before, and none on the first
        previous_rewards = [nothing; REWARDS_OF_COMBINED_MODELS[1:5]]
        @test logjoint(
            turing_session_of_combined_model(
                mixture, with_weights([0.7, 0.3]); who_starts=AgentStarts()
            ),
            (;),
        ) ≈ sum(
            log.(
                0.7 .* likelihoods_of_learner(0.3, 2.0; rewards=previous_rewards) .+
                0.3 .* likelihoods_of_reactive(1.5; rewards=previous_rewards),
            ),
        )

        #Weights that aren't a probability for each model are outside their domain
        @test_throws ParameterDomainError logjoint(
            turing_session_of_combined_model(mixture, with_weights([0.7, 0.4])), (;)
        )
    end

    @testset "The log density of a session of a ModelSelection is that of the selected model" begin
        selection = ModelSelection(learner_and_reactive)
        for (selected, likelihoods) in
            ((1, learner), (2, reactive), (false, learner), (true, reactive))
            model = turing_session_of_combined_model(
                selection, merge((; selected_model=selected), parameters_of_models)
            )
            @test logjoint(model, (;)) ≈ sum(log.(likelihoods))
            @test isempty(keys(rand(Xoshiro(1), model)))
        end
        @test sum(log.(learner)) != sum(log.(reactive))
        @test_throws ParameterDomainError logjoint(
            turing_session_of_combined_model(
                selection, merge((; selected_model=3), parameters_of_models)
            ),
            (;),
        )
    end

    @testset "A session of a ModelMixture or a ModelSelection calls nothing whose type the compiler doesn't know, so that its timesteps cost what those of its models do" begin
        #A Turing.jl model which calls itself for the models after the first hides the types of what it returns, and the session then looks up every call of a timestep while it runs. The methods with a statement for each model don't
        for (model, parameters) in (
            (
                ModelMixture(learner_and_reactive),
                merge((; mixture_weights=[0.7, 0.3]), parameters_of_models),
            ),
            (
                ModelSelection(learner_and_reactive),
                merge((; selected_model=2), parameters_of_models),
            ),
        )
            session = turing_session_of_combined_model(model, parameters)
            result = JET.report_opt(
                logjoint,
                (typeof(session), typeof((;)));
                target_modules=(CognitiveModeling, extension),
            )
            @test isempty(JET.get_reports(result))
        end
    end

    @testset "More models than have a method with a statement for each are run too, with the first taken off until that many are left" begin
        #Nine copies of the model without states, of which the last is selected, with an inverse temperature of its own
        n_models = extension.MOST_MODELS_WRITTEN_OUT + 1
        names = ntuple(index -> Symbol(:reactive_, index), n_models)
        nine_models = NamedTuple{names}(ntuple(_ -> WithoutStates(distributions), n_models))
        inverse_temperatures = NamedTuple{
            map(name -> Symbol(name, :__inverse_temperature), names)
        }(
            ntuple(index -> index / 2, n_models)
        )
        model = turing_session_of_combined_model(
            ModelSelection(nine_models),
            merge((; selected_model=n_models), inverse_temperatures),
        )
        @test logjoint(model, (;)) ≈ sum(log.(likelihoods_of_reactive(n_models / 2)))

        #A mixture of them with all the weight on the first and the last, in halves
        weights = [0.5; zeros(n_models - 2); 0.5]
        mixture = turing_session_of_combined_model(
            ModelMixture(nine_models),
            merge((; mixture_weights=weights), inverse_temperatures),
        )
        @test logjoint(mixture, (;)) ≈ sum(
            log.(
                0.5 .* likelihoods_of_reactive(0.5) .+
                0.5 .* likelihoods_of_reactive(n_models / 2),
            ),
        )
    end

    @testset "A missing choice is a latent variable with the distribution of the combined model" begin
        choices = [true, false, ImputedMissingValue(), true, true, false]
        imputed = @varname(timesteps[3].choice.imputed)
        mixture_model = turing_session_of_combined_model(
            ModelMixture(learner_and_reactive),
            merge((; mixture_weights=[0.7, 0.3]), parameters_of_models);
            choices,
        )
        selection_model = turing_session_of_combined_model(
            ModelSelection(learner_and_reactive),
            merge((; selected_model=2), parameters_of_models);
            choices,
        )
        for model in (mixture_model, selection_model)
            @test collect(keys(rand(Xoshiro(1), model))) == [imputed]
            @test rand(Xoshiro(1), model)[imputed] isa Bool
        end
        for value in (true, false)
            filled = [true, false, value, true, true, false]
            learner_filled = likelihoods_of_learner(0.3, 2.0; choices=filled)
            reactive_filled = likelihoods_of_reactive(1.5; choices=filled)
            @test logjoint(mixture_model, Dict(imputed => value)) ≈
                sum(log.(0.7 .* learner_filled .+ 0.3 .* reactive_filled))
            @test logjoint(selection_model, Dict(imputed => value)) ≈
                sum(log.(reactive_filled))
        end
    end

    @testset "A model which samples within its timesteps or at its start has its variables under its name, whether its outputs are used or not" begin
        models = (;
            noisy=SamplingWithinTimestep(distributions),
            start=SampledInitialState(distributions),
        )
        parameters_of_these = (;
            noisy__learning_rate=0.3,
            noisy__inverse_temperature=2.0,
            noisy__update_noise=0.1,
            start__learning_rate=0.4,
            start__inverse_temperature=1.5,
            start__initial_value=0.6,
            start__initial_noise=0.2,
        )
        noise = [0.05, -0.1, 0.02, 0.0, 0.08, -0.03]
        initial_offset = 0.1
        values = Dict(
            @varname(initial_cognitive_state.start.initial_offset) => initial_offset,
            (@varname(timesteps[t].noisy.noise) => noise[t] for t in 1:6)...,
        )
        noisy = likelihoods_of_learner(0.3, 2.0; noise)
        start = likelihoods_of_learner(0.4, 1.5; initial_value=0.6 + initial_offset)
        log_density_of_latents =
            sum(logpdf.(Normal(0, 0.1), noise)) + logpdf(Normal(0, 0.2), initial_offset)

        mixture_model = turing_session_of_combined_model(
            ModelMixture(models), merge((; mixture_weights=[0.4, 0.6]), parameters_of_these)
        )
        @test Set(keys(rand(Xoshiro(1), mixture_model))) == Set(keys(values))
        @test logjoint(mixture_model, values) ≈
            sum(log.(0.4 .* noisy .+ 0.6 .* start)) + log_density_of_latents

        #A selection has the variables of every model, also of the one that isn't selected
        for (selected, likelihoods) in ((1, noisy), (2, start))
            selection_model = turing_session_of_combined_model(
                ModelSelection(models),
                merge((; selected_model=selected), parameters_of_these),
            )
            @test Set(keys(rand(Xoshiro(1), selection_model))) == Set(keys(values))
            @test logjoint(selection_model, values) ≈
                sum(log.(likelihoods)) + log_density_of_latents
        end
    end

    @testset "A ModelMixture whose models give more than one output is an error when it is fitted, and a ModelSelection of them is fitted" begin
        models = (; low=ChoiceAndRatingFromValue(-0.5), high=ChoiceAndRatingFromValue(1.0))
        ratings = [0.2, -0.4, 1.1, 0.7, 0.9, -0.1]
        session_of(model) = SessionInfo(
            model,
            (; reward=REWARDS_OF_COMBINED_MODELS),
            (; choice=CHOICES_OF_COMBINED_MODELS, rating=ratings);
            who_starts=EnvironmentStarts(),
        )
        @test_throws "The models of a ModelMixture of the models low and high give the outputs (:choice, :rating), but a ModelMixture is only fitted when its models give one output: each output of a timestep is scored on its own, which would let them come from different models. It can be simulated as it is, and a ModelSelection of the same models can be fitted." logjoint(
            session_model(
                TuringBackend(),
                session_of(ModelMixture(models)),
                (; mixture_weights=[0.5, 0.5]),
            ),
            (;),
        )
        for (selected, value) in ((1, -0.5), (2, 1.0))
            @test logjoint(
                session_model(
                    TuringBackend(),
                    session_of(ModelSelection(models)),
                    (; selected_model=selected),
                ),
                (;),
            ) ≈
                sum(logpdf.(BernoulliLogit(value), CHOICES_OF_COMBINED_MODELS)) +
                  sum(logpdf.(Normal(value, 1.0), ratings))
        end
    end

    @testset "The outputs of a ModelMixture are mixed whatever kind they are: numbers, a choice without randomness, and no output" begin
        #Ratings from normal distributions
        ratings = [0.2, 0.4, 0.6, 0.7, 0.5, 0.8]
        raters = ModelMixture((;
            slow=ContinuousOutput(distributions), fast=ContinuousOutput(distributions)
        ))
        rating_model = session_model(
            TuringBackend(),
            SessionInfo(
                raters,
                (; reward=REWARDS_OF_COMBINED_MODELS),
                (; rating=ratings);
                who_starts=EnvironmentStarts(),
            ),
            (;
                mixture_weights=[0.25, 0.75],
                slow__learning_rate=0.1,
                slow__noise=0.3,
                fast__learning_rate=0.8,
                fast__noise=0.2,
            ),
        )
        expected_rewards(learning_rate) = accumulate(
            (expected, reward) -> expected + learning_rate * (reward - expected),
            REWARDS_OF_COMBINED_MODELS;
            init=0.5,
        )
        @test logjoint(rating_model, (;)) ≈ sum(
            log.(
                0.25 .* pdf.(Normal.(expected_rewards(0.1), 0.3), ratings) .+
                0.75 .* pdf.(Normal.(expected_rewards(0.8), 0.2), ratings),
            ),
        )

        #A choice that a model gives without randomness is mixed as a point mass
        with_point_mass = ModelMixture((;
            learner=Baseline(distributions), always=AlwaysChoosesTrue()
        ))
        all_true = fill(true, 6)
        @test logjoint(
            turing_session_of_combined_model(
                with_point_mass,
                (;
                    mixture_weights=[0.6, 0.4],
                    learner__learning_rate=0.3,
                    learner__inverse_temperature=2.0,
                );
                choices=all_true,
            ),
            (;),
        ) ≈ sum(log.(0.6 .* likelihoods_of_learner(0.3, 2.0; choices=all_true) .+ 0.4))
        @test logjoint(
            turing_session_of_combined_model(
                with_point_mass,
                (;
                    mixture_weights=[0.6, 0.4],
                    learner__learning_rate=0.3,
                    learner__inverse_temperature=2.0,
                ),
            ),
            (;),
        ) ≈ sum(log.(0.6 .* learner .+ 0.4 .* CHOICES_OF_COMBINED_MODELS))

        #What the models gave for an output, made into what the mixture gives for it
        @test extension.mixture_output((0.5, 0.5), (NoValue(), NoValue())) === NoValue()
        @test extension.mixture_output((0.5, 0.5), (Deterministic(1.0), Normal(0, 1))).distributions_of_models ===
            (Dirac(1.0), Normal(0, 1))
        @test_throws "On a timestep, some models of a ModelMixture gave an output and others gave none for it, NoValue(), but the output of a mixture is mixed from what every model gives for it, or isn't given when none of them gives it." extension.mixture_output(
            (0.5, 0.5), (NoValue(), Normal(0, 1))
        )
        @test_throws "A model of a ModelMixture gave Deterministic{Symbol}(:left), of type Deterministic{Symbol}, for an output, but a fitted mixture mixes distributions of Distributions.jl, and a Deterministic with a number as a point mass." extension.mixture_output(
            (0.5, 0.5), (Deterministic(:left), Normal(0, 1))
        )
        @test_throws "The models of a ModelMixture or a ModelSelection gave distributions of different forms for one output on a timestep, Univariate and Multivariate, such as a number from one model and a vector from another, which can't be one output." extension.mixture_output(
            (0.5, 0.5), (Normal(0, 1), MvNormal([0.0, 0.0], [1.0 0.0; 0.0 1.0]))
        )
    end

    @testset "MixtureOfOutputs scores a value under the weighted sum of the densities of its models' distributions, and samples from one of them" begin
        mixture = extension.MixtureOfOutputs(
            (0.7, 0.3), (BernoulliLogit(0.2), Bernoulli(0.9))
        )
        @test mixture isa Distribution{Univariate,Discrete}
        @test @inferred(logpdf(mixture, true)) ≈
            log(0.7 * pdf(BernoulliLogit(0.2), true) + 0.3 * 0.9)
        @test logpdf(mixture, false) ≈
            log(0.7 * pdf(BernoulliLogit(0.2), false) + 0.3 * 0.1)

        #A sample is from the distribution that a uniform number draws with the weights, as by hand with the same generator
        rng = Xoshiro(7)
        sampled = [rand(rng, mixture) for _ in 1:200]
        by_hand = Xoshiro(7)
        expected = map(1:200) do _
            drawn = rand(by_hand) < 0.7 ? BernoulliLogit(0.2) : Bernoulli(0.9)
            return rand(by_hand, drawn)
        end
        @test sampled == expected

        #The kind of values is that of the models' distributions, and continuous when a point mass is mixed with a continuous one
        continuous = extension.MixtureOfOutputs((0.5, 0.5), (Normal(0, 1), LogNormal(0, 1)))
        @test continuous isa Distribution{Univariate,Continuous}
        @test extension.MixtureOfOutputs((0.5, 0.5), (Dirac(1.0), Normal(0, 1))) isa
            Distribution{Univariate,Continuous}
        @test logpdf(continuous, -1.0) ≈ log(0.5 * pdf(Normal(0, 1), -1.0))
        @test (minimum(continuous), maximum(continuous)) == (-Inf, Inf)
        @test (minimum(mixture), maximum(mixture)) == (false, true)
        @test insupport(continuous, -1.0) && insupport(mixture, true)
        @test !insupport(
            extension.MixtureOfOutputs((0.5, 0.5), (LogNormal(0, 1), Exponential(1))), -1.0
        )

        #Vectors under a mixture of distributions of vectors, and values that aren't numbers, such as a choice and a time together
        identity_matrix = [1.0 0.0; 0.0 1.0]
        vectors = extension.MixtureOfOutputs(
            (0.4, 0.6),
            (MvNormal([0.0, 0.0], identity_matrix), MvNormal([1.0, 1.0], identity_matrix)),
        )
        @test vectors isa Distribution{Multivariate,Continuous}
        @test length(vectors) == 2 && size(vectors) == (2,)
        @test logpdf(vectors, [0.5, 0.2]) ≈ log(
            0.4 * pdf(MvNormal([0.0, 0.0], identity_matrix), [0.5, 0.2]) +
            0.6 * pdf(MvNormal([1.0, 1.0], identity_matrix), [0.5, 0.2]),
        )
        @test length(rand(Xoshiro(1), vectors)) == 2
        responses = extension.MixtureOfOutputs(
            (0.4, 0.6),
            (
                choice_and_time(distributions, 0.3, 2.0),
                choice_and_time(distributions, 0.8, 1.0),
            ),
        )
        response = (; choice=1, time=0.4)
        @test logpdf(responses, response) ≈ log(
            0.4 * exp(logpdf(choice_and_time(distributions, 0.3, 2.0), response)) +
            0.6 * exp(logpdf(choice_and_time(distributions, 0.8, 1.0), response)),
        )
        @test keys(rand(Xoshiro(1), responses)) === (:choice, :time)
    end

    @testset "SelectedOutput scores and samples the distribution of the selected model, and keeps its type whichever is selected" begin
        distributions_of_models = (BernoulliLogit(0.2), Bernoulli(0.9))
        first_selected = extension.selected_output(1, distributions_of_models)
        second_selected = extension.selected_output(2, distributions_of_models)
        @test typeof(first_selected) === typeof(second_selected)
        @test first_selected isa Distribution{Univariate,Discrete}
        @test @inferred(logpdf(first_selected, true)) ≈ logpdf(BernoulliLogit(0.2), true)
        @test logpdf(second_selected, false) ≈ log(0.1)
        @test [rand(Xoshiro(seed), second_selected) for seed in 1:20] == [rand(Xoshiro(seed), Bernoulli(0.9)) for seed in 1:20]
        of_two_kinds = extension.selected_output(2, (Normal(0, 1), LogNormal(0, 1)))
        @test (minimum(of_two_kinds), maximum(of_two_kinds)) == (0.0, Inf)
        @test insupport(of_two_kinds, 1.0) && !insupport(of_two_kinds, -1.0)

        #When a model gives something else than a distribution, the selected model's is given as it is
        @test extension.selected_output(1, (Deterministic(true), Bernoulli(0.9))) ===
            Deterministic(true)
        @test extension.selected_output(2, (Bernoulli(0.9), NoValue())) === NoValue()
        @test extension.selected_output(1, (Bernoulli(0.9), NoValue())) === Bernoulli(0.9)
    end

    @testset "A full model samples the weights of a ModelMixture with the parameters of its models, with NUTS" begin
        sessions_info = sessions_for_test(
            ModelMixture(learner_and_reactive); impute_missing_actions=false
        )
        model = full_model(
            TuringBackend(),
            sessions_info,
            IndependentParameters((;
                mixture_weights=Dirichlet([2.0, 2.0]),
                learner__learning_rate=Beta(2, 2),
                learner__inverse_temperature=LogNormal(0, 0.5),
                reactive__inverse_temperature=LogNormal(0, 0.5),
            )),
        )
        @test Set(keys(rand(Xoshiro(1), model))) == Set([
            @varname(cognitive_parameters_model.mixture_weights.sessions),
            @varname(cognitive_parameters_model.learner__learning_rate.sessions),
            @varname(cognitive_parameters_model.learner__inverse_temperature.sessions),
            @varname(cognitive_parameters_model.reactive__inverse_temperature.sessions),
        ])
        chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)
        @test size(chain, 1) == 20
        @test all(
            sampled -> all(
                weights -> length(weights) == 2 && sum(weights) ≈ 1,
                sampled.cognitive_parameters.mixture_weights,
            ),
            returned(model, chain),
        )
        parameters = sampled_session_parameters(model, chain)
        @test @varname(S1.mixture_weights) in Turing.FlexiChains.parameters(parameters)

        #The log-likelihood of each choice is that of the mixture
        pointwise = pointwise_loglikelihoods(model, chain; factorize=true)
        whole = pointwise_loglikelihoods(model, chain)
        name = @varname(sessions[1].session_info.actions_to_condition_on)
        @test length(pointwise[name][1, 1].choice) == 3
        @test sum(pointwise[name][1, 1].choice) ≈ whole[name][1, 1]
    end

    @testset "A full model samples the selected model of a ModelSelection without gradients, and the parameters of its models with them" begin
        #Every choice is recorded, since PG throws on a session with a choice that isn't
        table = (; FULL_TABLE..., choice=coalesce.(FULL_TABLE.choice, true))
        sessions_info = sessions_for_test(ModelSelection(learner_and_reactive), table)
        priors_of_models = (;
            learner__learning_rate=Beta(2, 2),
            learner__inverse_temperature=LogNormal(0, 0.5),
            reactive__inverse_temperature=LogNormal(0, 0.5),
        )
        selected = @varname(cognitive_parameters_model.selected_model.sessions)
        of_models = (
            @varname(cognitive_parameters_model.learner__learning_rate.sessions),
            @varname(cognitive_parameters_model.learner__inverse_temperature.sessions),
            @varname(cognitive_parameters_model.reactive__inverse_temperature.sessions),
        )

        #The number of the model from a categorical prior, and false or true from a Bernoulli prior
        for (prior, values_of_sessions, possible_values) in (
            (Categorical([0.4, 0.6]), [1, 2, 2], (1, 2)),
            (Bernoulli(0.6), [false, true, true], (false, true)),
        )
            model = full_model(
                TuringBackend(),
                sessions_info,
                IndependentParameters(merge((; selected_model=prior), priors_of_models)),
            )
            @test Set(keys(rand(Xoshiro(1), model))) == Set([selected, of_models...])

            #The first session is the learner's, and the other two the reactive model's
            given = Dict(
                selected => values_of_sessions,
                of_models[1] => [0.3, 0.3, 0.3],
                of_models[2] => [2.0, 2.0, 2.0],
                of_models[3] => [1.5, 1.5, 1.5],
            )
            log_prior =
                sum(logpdf.(prior, values_of_sessions)) +
                3 * (
                    logpdf(Beta(2, 2), 0.3) +
                    logpdf(LogNormal(0, 0.5), 2.0) +
                    logpdf(LogNormal(0, 0.5), 1.5)
                )
            log_likelihood = sum(enumerate(unique(table.id))) do (session, id)
                rows = findall(==(id), table.id)
                rewards = table.reward[rows]
                choices = table.choice[rows]
                likelihoods = if session == 1
                    likelihoods_of_learner(0.3, 2.0; rewards, choices)
                else
                    likelihoods_of_reactive(1.5; rewards, choices)
                end
                return sum(log.(likelihoods))
            end
            @test logjoint(model, given) ≈ log_prior + log_likelihood

            #The selected model with MH and with PG, and the parameters of the models with NUTS, which only adapts inside Gibbs when sample is given the number of adaptation steps
            for discrete_sampler in (MH(), PG(10))
                chain = sample(
                    Xoshiro(1),
                    model,
                    Gibbs(of_models => NUTS(), selected => discrete_sampler),
                    10;
                    nadapts=10,
                    discard_initial=10,
                    progress=false,
                )
                @test size(chain, 1) == 10
                @test all(
                    sampled -> all(
                        in(possible_values), sampled.cognitive_parameters.selected_model
                    ),
                    returned(model, chain),
                )
            end
        end
    end
end
