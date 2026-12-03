#Uses AbstractRNG and randexp from outputs_of_any_type.jl. PartitionedDistributions.jl is loaded with Turing.jl, and the
#extension has it
const TURING_EXTENSION = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
const PartitionedDistributions = TURING_EXTENSION.PartitionedDistributions

## Distributions for the tests ##
#A choice and a response time which depend on each other: the choice is true with a probability, and the time is
#exponential with a rate for each choice. It has the distribution of each component on its own, and of each given the
#other
struct DependentResponse{T<:Real} <: Turing.Distributions.Distribution{
    Turing.Distributions.Multivariate,Turing.Distributions.ValueSupport
}
    probability::T
    rate_if_true::T
    rate_if_false::T
end
function time_given_choice(response::DependentResponse, choice)
    return Exponential(1 / (choice ? response.rate_if_true : response.rate_if_false))
end
function Turing.Distributions.logpdf(response::DependentResponse, value::NamedTuple)
    return logpdf(Bernoulli(response.probability), value.choice) +
           logpdf(time_given_choice(response, value.choice), value.rt)
end
function Base.rand(rng::AbstractRNG, response::DependentResponse)
    choice = rand(rng) < response.probability
    return (; choice, rt=rand(rng, time_given_choice(response, choice)))
end
function CognitiveModeling.marginal_distribution(
    response::DependentResponse, ::Val{(:choice,)}
)
    return product_distribution((; choice=Bernoulli(response.probability)))
end
function CognitiveModeling.marginal_distribution(response::DependentResponse, ::Val{(:rt,)})
    return product_distribution((;
        rt=MixtureModel(
            [time_given_choice(response, true), time_given_choice(response, false)],
            [response.probability, 1 - response.probability],
        ),
    ))
end
function CognitiveModeling.conditional_distribution(
    response::DependentResponse, ::Val{:rt}, known_components::NamedTuple{(:choice,)}
)
    return time_given_choice(response, known_components.choice)
end
function CognitiveModeling.conditional_distribution(
    response::DependentResponse, ::Val{:choice}, known_components::NamedTuple{(:rt,)}
)
    density_if_true =
        response.probability * pdf(time_given_choice(response, true), known_components.rt)
    density_if_false =
        (1 - response.probability) *
        pdf(time_given_choice(response, false), known_components.rt)
    return Bernoulli(density_if_true / (density_if_true + density_if_false))
end

#A cognitive model which responds with a choice and a time that depend on each other, with the parameters of their
#distribution
struct RespondsDependently <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::RespondsDependently, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(model::RespondsDependently, context::ModelContext)
    (; probability, rate_if_true, rate_if_false) = context.parameters
    return ModelOutput((;
        response=DependentResponse(promote(probability, rate_if_true, rate_if_false)...)
    ))
end
function CognitiveModeling.attribute_names(model::RespondsDependently)
    return ModelAttributes(;
        parameters=(:probability, :rate_if_true, :rate_if_false),
        states=(),
        inputs=:trial,
        outputs=:response,
    )
end
const DEPENDENT_PARAMETERS = (; probability=0.7, rate_if_true=2.0, rate_if_false=0.5)

#A cognitive model which responds with a choice and a time from Distributions.jl's product of named components
struct RespondsWithProduct <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::RespondsWithProduct, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(model::RespondsWithProduct, context::ModelContext)
    return ModelOutput((;
        response=product_distribution((;
            choice=Bernoulli(context.parameters.probability),
            rt=Exponential(1 / context.parameters.rate),
        ))
    ))
end
function CognitiveModeling.attribute_names(model::RespondsWithProduct)
    return ModelAttributes(;
        parameters=(:probability, :rate), states=(), inputs=:trial, outputs=:response
    )
end

#A distribution of NamedTuples of one's own, whose components PartitionedDistributions.jl gives through methods of its own:
#a choice and a response time which depend on each other as above, whose marginal keeps the distribution and the
#components, and whose conditional of the time gives the time of the choice in the value
struct NamedResponse{T<:Real} <: Turing.Distributions.Distribution{
    Turing.Distributions.NamedTupleVariate{(:choice, :rt)},Turing.Distributions.Continuous
}
    response::DependentResponse{T}
end
struct MarginalOfNamedResponse{names,T<:Real} <: Turing.Distributions.Distribution{
    Turing.Distributions.NamedTupleVariate{names},Turing.Distributions.Continuous
}
    response::DependentResponse{T}
end
function PartitionedDistributions.marginal(
    distribution::NamedResponse, names::Tuple{Vararg{Symbol}}
)
    return MarginalOfNamedResponse{names,typeof(distribution.response.probability)}(
        distribution.response
    )
end
function PartitionedDistributions.conditional(
    marginal::MarginalOfNamedResponse{(:rt, :choice)}, value::NamedTuple, name::Symbol
)
    #The value of the component itself isn't read, and is missing
    @assert name === :rt && ismissing(value.rt)
    return time_given_choice(marginal.response, value.choice)
end

#A distribution of NamedTuples of one's own without methods for its components anywhere, which scores a whole value as
#the choice and the time of DependentResponse(0.6, 2.0, 2.0), and a cognitive model which responds with it
struct WithoutComponents <: Turing.Distributions.Distribution{
    Turing.Distributions.NamedTupleVariate{(:choice, :rt)},Turing.Distributions.Continuous
} end
function Turing.Distributions.logpdf(::WithoutComponents, value::NamedTuple)
    return logpdf(DependentResponse(0.6, 2.0, 2.0), value)
end
function Base.rand(rng::AbstractRNG, ::WithoutComponents)
    return rand(rng, DependentResponse(0.6, 2.0, 2.0))
end
struct RespondsWithoutComponents <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::RespondsWithoutComponents, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    model::RespondsWithoutComponents, context::ModelContext
)
    return ModelOutput((; response=WithoutComponents()))
end
function CognitiveModeling.attribute_names(model::RespondsWithoutComponents)
    return ModelAttributes(; parameters=(), states=(), inputs=:trial, outputs=:response)
end

#A distribution over tuples of a choice and a response time, which depend on each other as above, with the components by
#their numbers: the choice first and the time second
struct TupleResponse{T<:Real} <: Turing.Distributions.Distribution{
    Turing.Distributions.Multivariate,Turing.Distributions.ValueSupport
}
    response::DependentResponse{T}
end
function Turing.Distributions.logpdf(distribution::TupleResponse, value::Tuple)
    return logpdf(distribution.response, (; choice=value[1], rt=value[2]))
end
function CognitiveModeling.marginal_distribution(
    distribution::TupleResponse, numbers::Tuple{Int}
)
    name = numbers == (1,) ? :choice : :rt
    return CognitiveModeling.marginal_distribution(distribution.response, Val((name,)))
end
function CognitiveModeling.conditional_distribution(
    distribution::TupleResponse, number::Int, (numbers, values)::Pair
)
    if number == 2
        return time_given_choice(distribution.response, only(values))
    end
    return CognitiveModeling.conditional_distribution(
        distribution.response, Val(:choice), (; rt=only(values))
    )
end

## The data of a session ##
#Five trials, where the second has no time, the third no choice and the fifth neither
const DEPENDENT_TABLE = (;
    id=fill("S1", 5),
    trial=[1, 2, 3, 4, 5],
    choice=Union{Missing,Bool}[true, false, missing, true, missing],
    rt=Union{Missing,Float64}[0.4, missing, 1.3, 0.6, missing],
)
function dependent_session(model=RespondsDependently(); keywords...)
    return only(
        MultipleSessionsInfo(
            model,
            DEPENDENT_TABLE;
            observation_columns=:trial,
            action_columns=(; choice=:choice, rt=:rt),
            session_columns=:id,
            who_starts=EnvironmentStarts(),
            keywords...,
        ).sessions,
    )
end

#The variable of a sample named as written
function variable_named(values, name)
    return only(filter(variable -> string(variable) == name, collect(keys(values))))
end

@testset "Values whose components are partly missing" begin
    response = DependentResponse(0.7, 2.0, 0.5)

    @testset "A response with a missing component has it imputed given the component in the data, which is scored on its own, so that together they score as the whole response" begin
        session = dependent_session()
        model = session_model(TuringBackend(), session, DEPENDENT_PARAMETERS)
        values = rand(Xoshiro(1), model)
        @test Set(string.(keys(values))) == Set([
            "timesteps[2].response.rt.imputed",
            "timesteps[3].response.choice.imputed",
            "timesteps[5].response.imputed",
        ])

        #At values of the imputed components, the log density is that of the whole responses, with them
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "timesteps[2].response.rt.imputed") => 0.8,
            variable_named(values, "timesteps[3].response.choice.imputed") => true,
            variable_named(values, "timesteps[5].response.imputed") =>
                (; choice=false, rt=2.5),
        )
        responses = [
            (; choice=true, rt=0.4),
            (; choice=false, rt=0.8),
            (; choice=true, rt=1.3),
            (; choice=true, rt=0.6),
            (; choice=false, rt=2.5),
        ]
        @test logjoint(model, given) ≈ sum(value -> logpdf(response, value), responses)

        #The models receive the responses with their components filled in
        saving = session_model(
            TuringBackend(),
            SessionInfo(
                session;
                save_cognitive_trajectories=SaveTrajectories(;
                    outputs=:response, save_initial_timestep_values=false
                ),
            ),
            DEPENDENT_PARAMETERS,
        )
        @test [
            action.response for action in returned(saving, given).saved_trajectories.actions
        ] == responses
    end

    @testset "Without imputation, the component in the data is scored on its own, under its marginal distribution" begin
        session = dependent_session(; impute_missing_actions=false)
        @test session.actions.response[2] === (; choice=false, rt=UnimputedMissingValue())
        model = session_model(TuringBackend(), session, DEPENDENT_PARAMETERS)
        @test isempty(keys(rand(Xoshiro(1), model)))
        @test logjoint(model, (;)) ≈
            logpdf(response, (; choice=true, rt=0.4)) +
              logpdf(Bernoulli(0.7), false) +
              logpdf(MixtureModel([Exponential(0.5), Exponential(2.0)], [0.7, 0.3]), 1.3) +
              logpdf(response, (; choice=true, rt=0.6))

        #A response built by a function is left out as a whole where any of its columns is missing
        whole = only(
            MultipleSessionsInfo(
                RespondsDependently(),
                DEPENDENT_TABLE;
                observation_columns=:trial,
                action_columns=(:choice, :rt) => ((choice, rt) -> (; choice, rt)),
                session_columns=:id,
                who_starts=EnvironmentStarts(),
                impute_missing_actions=false,
            ).sessions,
        )
        @test logjoint(session_model(TuringBackend(), whole, DEPENDENT_PARAMETERS), (;)) ≈
            logpdf(response, (; choice=true, rt=0.4)) +
              logpdf(response, (; choice=true, rt=0.6))
    end

    @testset "Distributions.jl's product of named components has the components of its values through PartitionedDistributions.jl" begin
        product = product_distribution((; choice=Bernoulli(0.3), rt=Exponential(0.5)))
        @test CognitiveModeling.marginal_distribution(product, Val((:choice,))) ==
            product_distribution((; choice=Bernoulli(0.3)))
        @test CognitiveModeling.marginal_distribution(product, Val((:rt, :choice))) ==
            product_distribution((; rt=Exponential(0.5), choice=Bernoulli(0.3)))
        #Its components are independent, so a component is the same given others or not
        @test CognitiveModeling.conditional_distribution(
            product, Val(:rt), (; choice=true)
        ) == Exponential(0.5)
        @test CognitiveModeling.conditional_distribution(product, Val(:choice), (;)) ==
            Bernoulli(0.3)
        @test @inferred(
            CognitiveModeling.marginal_distribution(product, Val((:choice,)))
        ) isa Turing.Distributions.ProductNamedTupleDistribution{(:choice,)}

        #A session of a model which gives it imputes and scores the components on their own
        session = dependent_session(RespondsWithProduct())
        model = session_model(TuringBackend(), session, (; probability=0.4, rate=1.5))
        values = rand(Xoshiro(1), model)
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "timesteps[2].response.rt.imputed") => 0.8,
            variable_named(values, "timesteps[3].response.choice.imputed") => false,
            variable_named(values, "timesteps[5].response.imputed") =>
                (; choice=true, rt=0.3),
        )
        log_density(choice, rt) =
            logpdf(Bernoulli(0.4), choice) + logpdf(Exponential(1 / 1.5), rt)
        @test logjoint(model, given) ≈
            log_density(true, 0.4) +
              log_density(false, 0.8) +
              log_density(false, 1.3) +
              log_density(true, 0.6) +
              log_density(true, 0.3)
    end

    @testset "A distribution of NamedTuples of one's own has its components through PartitionedDistributions.jl when it has methods there, and is an informative error otherwise" begin
        named = NamedResponse(response)
        @test CognitiveModeling.marginal_distribution(named, Val((:choice,))) isa
            MarginalOfNamedResponse{(:choice,)}
        #The conditional of the time given the choice is that of the marginal of the two, at a value without the time
        @test CognitiveModeling.conditional_distribution(
            named, Val(:rt), (; choice=true)
        ) == Exponential(0.5)

        whole_value_missing = "Or treat a value as missing as a whole where any of its components is"
        without = WithoutComponents()
        @test_throws "There is no marginal_distribution method for a distribution of type WithoutComponents with the components Val{(:choice,)}()." CognitiveModeling.marginal_distribution(
            without, Val((:choice,))
        )
        @test_throws whole_value_missing CognitiveModeling.marginal_distribution(
            without, Val((:choice,))
        )
        @test_throws "There is no conditional_distribution method for a distribution of type WithoutComponents with the component Val{:rt}() and the known components (choice = true,)." CognitiveModeling.conditional_distribution(
            without, Val(:rt), (; choice=true)
        )
        @test_throws "There is no conditional_distribution method for a distribution of type WithoutComponents" CognitiveModeling.conditional_distribution(
            without, Val(:rt), (;)
        )
        #With a marginal but no conditional there, the conditional is the error too
        @test_throws "There is no conditional_distribution method for a distribution of type NamedResponse" CognitiveModeling.conditional_distribution(
            named, Val(:choice), (; rt=0.5)
        )

        #The error for a distribution of NamedTuples says what a package of distributions can add to PartitionedDistributions.jl instead
        partitioned_distributions_instead = "A package of distributions can instead add methods of PartitionedDistributions.jl's marginal and conditional for it, which a fit with Turing.jl uses for a distribution of NamedTuples without a method of its own. Or treat a value"
        @test_throws partitioned_distributions_instead CognitiveModeling.marginal_distribution(
            without, Val((:choice,))
        )
        @test_throws partitioned_distributions_instead CognitiveModeling.conditional_distribution(
            without, Val(:rt), (; choice=true)
        )
        @test_throws partitioned_distributions_instead CognitiveModeling.conditional_distribution(
            without, Val(:rt), (;)
        )
        @test_throws partitioned_distributions_instead CognitiveModeling.conditional_distribution(
            named, Val(:choice), (; rt=0.5)
        )
        #and that for a distribution of other values doesn't, since it isn't looked for there
        error_of_other_values = try
            CognitiveModeling.marginal_distribution(Exponential(1.0), Val((:choice,)))
        catch error
            error
        end
        @test error_of_other_values isa ArgumentError
        @test !occursin("PartitionedDistributions", error_of_other_values.msg)
    end

    @testset "A session whose distribution has no components is an informative error when it imputes or scores a component, which says how to do without" begin
        whole_value_missing = "Or treat a value as missing as a whole where any of its components is"

        #Imputing a component needs its conditional distribution, which a draw of the imputed component already asks for
        imputing = session_model(
            TuringBackend(), dependent_session(RespondsWithoutComponents()), (;)
        )
        @test_throws "There is no conditional_distribution method for a distribution of type WithoutComponents" rand(
            Xoshiro(1), imputing
        )
        @test_throws whole_value_missing rand(Xoshiro(1), imputing)

        #Scoring a component needs its marginal distribution, which the log density asks for
        scoring = session_model(
            TuringBackend(),
            dependent_session(RespondsWithoutComponents(); impute_missing_actions=false),
            (;),
        )
        @test_throws "There is no marginal_distribution method for a distribution of type WithoutComponents" logjoint(
            scoring, (;)
        )
        @test_throws whole_value_missing logjoint(scoring, (;))
    end

    @testset "The output of a selection which a fit sums out has the components of each model's distribution, weighted by the known components, and the output of one which a fit samples those of the selected model" begin
        other = DependentResponse(0.2, 1.0, 3.0)
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        mixture = extension.MixtureOfOutputs(log.((0.4, 0.6)), (response, other))
        marginal = CognitiveModeling.marginal_distribution(mixture, Val((:choice,)))
        @test logpdf(marginal, (; choice=true)) ≈ log(0.4 * 0.7 + 0.6 * 0.2)
        conditional = CognitiveModeling.conditional_distribution(
            mixture, Val(:rt), (; choice=true)
        )
        #The weight of each model given the choice, and the time of the choice under each model
        weights = (0.4 * 0.7, 0.6 * 0.2) ./ (0.4 * 0.7 + 0.6 * 0.2)
        @test logpdf(conditional, 0.9) ≈ log(
            weights[1] * pdf(Exponential(0.5), 0.9) +
            weights[2] * pdf(Exponential(1.0), 0.9),
        )
        #Together they are the mixture of the whole response
        @test logpdf(marginal, (; choice=true)) + logpdf(conditional, 0.9) ≈
            logpdf(mixture, (; choice=true, rt=0.9))

        selected = extension.SelectedOutput(2, (response, other))
        @test logpdf(
            CognitiveModeling.marginal_distribution(selected, Val((:rt,))), (; rt=0.9)
        ) ≈ logpdf(
            CognitiveModeling.marginal_distribution(other, Val((:rt,))), (; rt=0.9)
        )
        @test logpdf(
            CognitiveModeling.conditional_distribution(selected, Val(:choice), (; rt=0.9)),
            true,
        ) ≈ logpdf(
            CognitiveModeling.conditional_distribution(other, Val(:choice), (; rt=0.9)),
            true,
        )

        #A session of a selection per timestep of two such models imputes and scores the components with the mixture
        mixed = ModelSelection(
            (; careful=RespondsDependently(), hasty=RespondsDependently()),
            SelectedPerTimestep(),
        )
        parameters = (;
            selection_probabilities=[0.4, 0.6],
            careful__probability=0.7,
            careful__rate_if_true=2.0,
            careful__rate_if_false=0.5,
            hasty__probability=0.2,
            hasty__rate_if_true=1.0,
            hasty__rate_if_false=3.0,
        )
        session = dependent_session(mixed)
        model = session_model(TuringBackend(), session, parameters)
        values = rand(Xoshiro(1), model)
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "timesteps[2].response.rt.imputed") => 0.8,
            variable_named(values, "timesteps[3].response.choice.imputed") => true,
            variable_named(values, "timesteps[5].response.imputed") =>
                (; choice=false, rt=2.5),
        )
        responses = [
            (; choice=true, rt=0.4),
            (; choice=false, rt=0.8),
            (; choice=true, rt=1.3),
            (; choice=true, rt=0.6),
            (; choice=false, rt=2.5),
        ]
        @test logjoint(model, given) ≈ sum(value -> logpdf(mixture, value), responses)
    end

    @testset "The missing components of an output of a ModelSelection which a fit sums out, and whose models give more than one output, are imputed given the other outputs of the timestep" begin
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        other = DependentResponse(0.2, 1.0, 3.0)
        weights = (0.4, 0.6)
        outputs = (;
            response=extension.JointlyMixedOutput(log.(weights), (response, other)),
            rating=extension.JointlyMixedOutput(
                log.(weights), (Normal(1.0, 1.0), Normal(-1.0, 2.0))
            ),
        )

        #The joint density of a response and a rating, and that of the choice and the rating, which are in the data
        joint(value, rating) = log(
            sum(
                weight *
                exp(logpdf(distribution, value) + logpdf(rating_distribution, rating))
                for (weight, distribution, rating_distribution) in
                zip(weights, (response, other), (Normal(1.0, 1.0), Normal(-1.0, 2.0)))
            ),
        )
        of_choice(choice, rating) = log(
            sum(
                weight * exp(
                    logpdf(Bernoulli(distribution.probability), choice) +
                    logpdf(rating_distribution, rating),
                ) for (weight, distribution, rating_distribution) in
                zip(weights, (response, other), (Normal(1.0, 1.0), Normal(-1.0, 2.0)))
            ),
        )

        #The time of a response is imputed given its choice and the rating, so that its log density is that of the whole timestep less that of what is in the data
        data = (; response=(; choice=true, rt=ImputedMissingValue()), rating=0.3)
        model = extension.turing_impute_missing_values(data, outputs)
        values = rand(Xoshiro(1), model)
        @test string.(keys(values)) == ["response.rt.imputed"]
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "response.rt.imputed") => 0.9
        )
        @test logjoint(model, given) ≈
            joint((; choice=true, rt=0.9), 0.3) - of_choice(true, 0.3)
        @test returned(model, given) == (; response=(; choice=true, rt=0.9), rating=0.3)

        #With the rating missing too, it is imputed given the response with its time
        data = (;
            response=(; choice=true, rt=ImputedMissingValue()), rating=ImputedMissingValue()
        )
        model = extension.turing_impute_missing_values(data, outputs)
        values = rand(Xoshiro(1), model)
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "response.rt.imputed") => 0.9,
            variable_named(values, "rating.imputed") => -0.5,
        )
        choice_alone = log(
            sum(
                weight * pdf(Bernoulli(distribution.probability), true) for
                (weight, distribution) in zip(weights, (response, other))
            ),
        )
        @test logjoint(model, given) ≈ joint((; choice=true, rt=0.9), -0.5) - choice_alone

        #The values to condition on of a session, where the response has only its choice, are scored together
        product = extension.ProductOfJointlyMixedOutputs((;
            response=[extension.JointlyMixedOutputForConditioning(outputs.response, true)],
            rating=[extension.JointlyMixedOutputForConditioning(outputs.rating, true)],
        ))
        values_to_condition_on = (;
            response=[
                CognitiveModeling.ComponentsToConditionOn{(:choice,)}((; choice=true))
            ],
            rating=[0.3],
        )
        @test logpdf(product, values_to_condition_on) ≈ of_choice(true, 0.3)
    end

    @testset "The components of a tuple are imputed by their numbers, and more components than have a method with a statement for each one after another" begin
        tuple_response = TupleResponse(response)
        model = TURING_EXTENSION.turing_impute_value(
            (true, ImputedMissingValue()), tuple_response
        )
        values = rand(Xoshiro(1), model)
        @test string.(keys(values)) == ["component_2.imputed"]
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "component_2.imputed") => 0.8
        )
        @test logjoint(model, given) ≈ logpdf(time_given_choice(response, true), 0.8)
        @test returned(model, given) === (true, 0.8)

        #Nine components from Distributions.jl's product, of which the second and the last are missing
        names = ntuple(index -> Symbol(:component_, index), 9)
        product = product_distribution(
            NamedTuple{names}(ntuple(index -> Normal(index, 1.0), 9))
        )
        data_value = NamedTuple{names}(
            ntuple(index -> index in (2, 9) ? ImputedMissingValue() : index / 2, 9)
        )
        @test length(names) == TURING_EXTENSION.MOST_COMPONENTS_WRITTEN_OUT + 1
        model = TURING_EXTENSION.turing_impute_value(data_value, product)
        values = rand(Xoshiro(1), model)
        @test Set(string.(keys(values))) ==
            Set(["component_2.imputed", "component_9.imputed"])
        given = Dict{Turing.DynamicPPL.VarName,Any}(
            variable_named(values, "component_2.imputed") => -0.4,
            variable_named(values, "component_9.imputed") => 1.3,
        )
        @test logjoint(model, given) ≈
            logpdf(Normal(2, 1.0), -0.4) + logpdf(Normal(9, 1.0), 1.3)
        completed = returned(model, given)
        @test completed.component_2 == -0.4 &&
            completed.component_9 == 1.3 &&
            completed.component_1 == 0.5
    end

    @testset "A session with a missing component calls nothing whose type the compiler doesn't know" begin
        extension = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)
        #Times missing on two trials, so that a response has one of two types
        table = (;
            DEPENDENT_TABLE...,
            choice=Union{Missing,Bool}[true, false, true, true, false],
            rt=Union{Missing,Float64}[0.4, missing, 1.3, missing, 0.9],
        )
        session = only(
            MultipleSessionsInfo(
                RespondsDependently(),
                table;
                observation_columns=:trial,
                action_columns=(; choice=:choice, rt=:rt),
                session_columns=:id,
                who_starts=EnvironmentStarts(),
            ).sessions,
        )
        model = session_model(TuringBackend(), session, DEPENDENT_PARAMETERS)
        reports = JET.get_reports(
            JET.report_opt(
                rand,
                (Xoshiro, typeof(model));
                target_modules=(CognitiveModeling, extension),
            ),
        )
        @test isempty(reports)
        isempty(reports) || foreach(report -> show(stdout, report), reports)
    end
end
