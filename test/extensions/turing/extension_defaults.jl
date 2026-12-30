### MODELS FOR THE TESTS ###
#Only has the normal functions, so it gets the defaults in Turing
struct OnlyNormalFunction <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::OnlyNormalFunction, context::InitializationContext
)
    return (; total=0.0)
end
function CognitiveModeling.timestep_model(model::OnlyNormalFunction, context::ModelContext)
    return ModelOutput(
        (; choice=Bernoulli(0.5)),
        (; total=context.previous_state.total + context.input.reward),
    )
end
function CognitiveModeling.attribute_names(model::OnlyNormalFunction)
    return ModelAttributes(; parameters=(), states=:total, inputs=:reward, outputs=:choice)
end

#Has its own Turing version, which samples within the timestep
struct SamplesWithinTimestep <: AbstractCognitiveModel end
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::SamplesWithinTimestep, context::ModelContext
)
    noise ~ Normal(0, 1)
    return ModelOutput(
        (; choice=Bernoulli(0.5)),
        (; total=context.previous_state.total + context.input.reward + noise),
    )
end

#Runs several timesteps as submodels, each with its own prefix
Turing.@model function timestep_models_as_submodels(model, rewards)
    state = (; total=0.0)
    for t in eachindex(rewards)
        context = ModelContext((; reward=rewards[t]), state, (; choice=NoValue()), (;))
        output ~ to_submodel(
            prefix(turing_timestep_model(model, context), @varname(timesteps[t])), false
        )
        state = output.new_state
    end
    return state
end

#Samples when it initializes, in Turing
struct SamplesWhenInitializing <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::SamplesWhenInitializing, context::InitializationContext
)
    return (; total=context.parameters.start)
end
Turing.@model function CognitiveModeling.turing_initialize_state(
    model::SamplesWhenInitializing, context::InitializationContext
)
    offset ~ Normal(0, 1)
    return (; total=context.parameters.start + offset)
end
CognitiveModeling.is_stochastic_at_initialization(model::SamplesWhenInitializing) = true

#Says that it samples when it initializes, without a Turing version of its initialization
struct DrawsItsStartWithoutTuringVersion <: AbstractCognitiveModel end
function CognitiveModeling.is_stochastic_at_initialization(
    model::DrawsItsStartWithoutTuringVersion
)
    return true
end
function CognitiveModeling.initialize_state(
    model::DrawsItsStartWithoutTuringVersion, context::InitializationContext
)
    return (; total=rand(context.rng))
end
function CognitiveModeling.timestep_model(
    model::DrawsItsStartWithoutTuringVersion, context::ModelContext
)
    return ModelOutput(
        (; choice=Bernoulli(0.5)),
        (; total=context.previous_state.total + context.input.reward),
    )
end
function CognitiveModeling.attribute_names(model::DrawsItsStartWithoutTuringVersion)
    return ModelAttributes(; parameters=(), states=:total, inputs=:reward, outputs=:choice)
end

#An environment with only the normal functions
struct OnlyNormalEnvironment <: AbstractEnvironmentModel end
function CognitiveModeling.initialize_state(
    environment::OnlyNormalEnvironment, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(
    environment::OnlyNormalEnvironment, context::ModelContext
)
    return ModelOutput(
        (; reward=Deterministic(1.0)),
        (; n_timesteps=context.previous_state.n_timesteps + 1),
    )
end

#Samples noise from the random number generator within its timesteps, and says so, but has no Turing version
struct SamplesWithoutTuringVersion <: AbstractCognitiveModel end
CognitiveModeling.is_stochastic(model::SamplesWithoutTuringVersion) = true
function CognitiveModeling.initialize_state(
    model::SamplesWithoutTuringVersion, context::InitializationContext
)
    return (; total=0.0)
end
function CognitiveModeling.timestep_model(
    model::SamplesWithoutTuringVersion, context::ModelContext
)
    noise = randn(context.rng)
    return ModelOutput(
        (; choice=Bernoulli(0.5)),
        (; total=context.previous_state.total + context.input.reward + noise),
    )
end
function CognitiveModeling.attribute_names(model::SamplesWithoutTuringVersion)
    return ModelAttributes(; parameters=(), states=:total, inputs=:reward, outputs=:choice)
end

#The same with its Turing version, which samples the noise with ~
struct SamplesWithTuringVersion <: AbstractCognitiveModel end
CognitiveModeling.is_stochastic(model::SamplesWithTuringVersion) = true
function CognitiveModeling.initialize_state(
    model::SamplesWithTuringVersion, context::InitializationContext
)
    return (; total=0.0)
end
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::SamplesWithTuringVersion, context::ModelContext
)
    noise ~ Normal(0, 1)
    return ModelOutput(
        (; choice=Bernoulli(0.5)),
        (; total=context.previous_state.total + context.input.reward + noise),
    )
end
function CognitiveModeling.attribute_names(model::SamplesWithTuringVersion)
    return ModelAttributes(; parameters=(), states=:total, inputs=:reward, outputs=:choice)
end

#An environment which says it samples within its timesteps, without a Turing version
struct EnvironmentSamplesWithoutTuringVersion <: AbstractEnvironmentModel end
CognitiveModeling.is_stochastic(environment::EnvironmentSamplesWithoutTuringVersion) = true
function CognitiveModeling.initialize_state(
    environment::EnvironmentSamplesWithoutTuringVersion, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    environment::EnvironmentSamplesWithoutTuringVersion, context::ModelContext
)
    return ModelOutput((; reward=Bernoulli(rand(context.rng))))
end
function CognitiveModeling.attribute_names(
    environment::EnvironmentSamplesWithoutTuringVersion
)
    return ModelAttributes(; parameters=(), states=(), inputs=:choice, outputs=:reward)
end

#A model without methods of its own
struct ModelWithoutMethods <: AbstractCognitiveModel end

#A parameter model and a downstream model without methods of their own
struct ParametersModelWithoutMethod <: AbstractParametersModel end
struct DownstreamModelWithoutMethod <: AbstractDownstreamModel end

#A parameter model and a downstream model of one's own whose Turing.jl models take the sessions without their type
struct ParametersModelOfUntypedSessions <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    ::ParametersModelOfUntypedSessions, sessions_info
)
    return ParametersModelOutput((;))
end
struct DownstreamModelOfUntypedSessions <: AbstractDownstreamModel end
Turing.@model function CognitiveModeling.turing_downstream_model(
    ::DownstreamModelOfUntypedSessions,
    sessions_info,
    parameters_model_output,
    saved_trajectories,
)
    return CognitiveModeling.n_sessions(sessions_info)
end

@testset "turing_initialize_state" begin
    @testset "The default gives what initialize_state returns, for both kinds of model, and has no variables" begin
        empty_context = InitializationContext((;))
        @test turing_initialize_state(OnlyNormalFunction(), empty_context)() ===
            initialize_state(OnlyNormalFunction(), empty_context)
        @test turing_initialize_state(OnlyNormalEnvironment(), empty_context)() ===
            (; n_timesteps=0)
        @test isempty(
            keys(
                rand(
                    Xoshiro(1),
                    turing_initialize_state(OnlyNormalEnvironment(), empty_context),
                ),
            ),
        )
    end

    @testset "A model's own method is used instead of the default, with its variable" begin
        model = turing_initialize_state(
            SamplesWhenInitializing(), InitializationContext((; start=0.5))
        )
        @test collect(keys(rand(Xoshiro(1), model))) == [@varname(offset)]
        @test returned(model, (; offset=0.25)) === (; total=0.75)
        @test logjoint(model, (; offset=0.25)) ≈ logpdf(Normal(0, 1), 0.25)
    end

    @testset "A model without an initialize_state method gives the informative error" begin
        @test_throws "Each model must define" turing_initialize_state(
            ModelWithoutMethods(), InitializationContext((;))
        )()
    end

    @testset "A model which says it samples when it initializes needs a Turing version of its initialization, or the default throws" begin
        @test_throws "A cognitive model of type DrawsItsStartWithoutTuringVersion samples when it initializes, as its method of CognitiveModeling.is_stochastic_at_initialization says, but it has no method of CognitiveModeling.turing_initialize_state. Give it one which samples with ~" turing_initialize_state(
            DrawsItsStartWithoutTuringVersion(), InitializationContext((;))
        )()
        #So does a fitted session of it, when it is evaluated
        session_info = SessionInfo(
            DrawsItsStartWithoutTuringVersion(),
            (; reward=[1.0, 0.0]),
            (; choice=[true, false]);
            who_starts=EnvironmentStarts(),
        )
        @test_throws "samples when it initializes" logjoint(
            session_model(TuringBackend(), session_info, (;)), (;)
        )
        #With its Turing version, which a model that says so has, its start is a variable
        @test CognitiveModeling.is_stochastic_at_initialization(SamplesWhenInitializing())
        @test collect(
            keys(
                rand(
                    Xoshiro(1),
                    turing_initialize_state(
                        SamplesWhenInitializing(), InitializationContext((; start=0.5))
                    ),
                ),
            ),
        ) == [@varname(offset)]
    end
end

@testset "The parts of a full model without methods give informative errors" begin
    sessions_info = MultipleSessionsInfo(
        OnlyNormalFunction(),
        (; id=[1, 1], reward=[1.0, 0.0], choice=[true, false]);
        observation_columns=:reward,
        action_columns=:choice,
        session_columns=:id,
        who_starts=EnvironmentStarts(),
    )
    @test_throws "There is no turing_parameters_model method for a parameter model of type ParametersModelWithoutMethod. Each parameter model must define Turing.@model function CognitiveModeling.turing_parameters_model(parameters_model::ParametersModelWithoutMethod, sessions_info::MultipleSessionsInfo), which returns a ParametersModelOutput with one vector for each parameter." CognitiveModeling.turing_parameters_model(
        ParametersModelWithoutMethod(), sessions_info
    )
    @test_throws "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it has type @NamedTuple{learning_rate::Beta{Float64}}." CognitiveModeling.turing_parameters_model(
        (; learning_rate=Beta(2, 2)), sessions_info
    )
    @test_throws "There is no turing_downstream_model method for a downstream model of type DownstreamModelWithoutMethod. Each downstream model must define Turing.@model function CognitiveModeling.turing_downstream_model(downstream_model::DownstreamModelWithoutMethod, sessions_info::MultipleSessionsInfo, parameters_model_output, saved_trajectories)." CognitiveModeling.turing_downstream_model(
        DownstreamModelWithoutMethod(), sessions_info, ParametersModelOutput((;)), []
    )
    @test_throws "The downstream model must be a subtype of AbstractDownstreamModel, or NoDownstreamModel() for none, but it has type Nothing." CognitiveModeling.turing_downstream_model(
        nothing, sessions_info, ParametersModelOutput((;)), []
    )
    #The default downstream model samples nothing and returns nothing
    @test CognitiveModeling.turing_downstream_model(
        NoDownstreamModel(), sessions_info, ParametersModelOutput((;)), []
    )() === nothing
    @test isempty(
        keys(
            rand(
                Xoshiro(1),
                CognitiveModeling.turing_downstream_model(
                    NoDownstreamModel(), sessions_info, ParametersModelOutput((;)), []
                ),
            ),
        ),
    )
end

@testset "The Turing.jl models of the parts of a full model can take the sessions without their type" begin
    sessions_info = MultipleSessionsInfo(
        OnlyNormalFunction(),
        (; id=[1, 1, 2], reward=[1.0, 0.0, 1.0], choice=[true, false, true]);
        observation_columns=:reward,
        action_columns=:choice,
        session_columns=:id,
        who_starts=EnvironmentStarts(),
    )
    @test CognitiveModeling.turing_parameters_model(
        ParametersModelOfUntypedSessions(), sessions_info
    )() isa ParametersModelOutput
    @test CognitiveModeling.turing_downstream_model(
        DownstreamModelOfUntypedSessions(), sessions_info, ParametersModelOutput((;)), []
    )() == 2

    #A full model runs with both, and scores the three choices
    model = full_model(
        TuringBackend(),
        sessions_info,
        ParametersModelOfUntypedSessions();
        downstream_model=DownstreamModelOfUntypedSessions(),
    )
    @test returned(model, (;)).downstream_values == 2
    @test logjoint(model, (;)) ≈ 3 * log(0.5)
end

@testset "turing_timestep_model" begin
    context = ModelContext((; reward=1.0), (; total=0.5), (; choice=NoValue()), (;))

    @testset "The default gives what timestep_model returns" begin
        output = turing_timestep_model(OnlyNormalFunction(), context)()
        @test output isa ModelOutput
        @test output.new_state == timestep_model(OnlyNormalFunction(), context).new_state
        @test output.output_distribution ==
            timestep_model(OnlyNormalFunction(), context).output_distribution
    end

    @testset "The default works as a submodel, and has no variables" begin
        model = timestep_models_as_submodels(OnlyNormalFunction(), [1.0, 2.0])
        @test isempty(keys(rand(Xoshiro(1), model)))
        @test model() == (; total=3.0)
    end

    @testset "A model without a timestep_model method gives the informative error" begin
        @test_throws "Each model must define" turing_timestep_model(
            ModelWithoutMethods(), context
        )()
    end

    @testset "The default works for an environment model too" begin
        environment_context = ModelContext(
            (; choice=true), (; n_timesteps=2), (; reward=0.0), (;), 1
        )
        output = turing_timestep_model(OnlyNormalEnvironment(), environment_context)()
        @test output isa ModelOutput && output.new_state === (; n_timesteps=3)
    end

    @testset "A model's own method is used instead of the default" begin
        @test @varname(noise) in keys(
            rand(Xoshiro(1), turing_timestep_model(SamplesWithinTimestep(), context))
        )
    end

    @testset "A model which says it samples within its timesteps needs a Turing version of its timestep, or the default throws" begin
        @test_throws "A cognitive model of type SamplesWithoutTuringVersion samples within its timesteps, as its method of CognitiveModeling.is_stochastic says, but it has no method of CognitiveModeling.turing_timestep_model. Give it one which samples with ~" turing_timestep_model(
            SamplesWithoutTuringVersion(), context
        )()
        #So does a fitted session of it, when it is evaluated
        rewards = (; reward=[1.0, 0.0])
        choices = (; choice=[true, false])
        session_info = SessionInfo(
            SamplesWithoutTuringVersion(), rewards, choices; who_starts=EnvironmentStarts()
        )
        @test_throws "samples within its timesteps" logjoint(
            session_model(TuringBackend(), session_info, (;)), (;)
        )
        #With its Turing version, the noise of each timestep is a variable
        with_turing_version = session_model(
            TuringBackend(),
            SessionInfo(
                SamplesWithTuringVersion(), rewards, choices; who_starts=EnvironmentStarts()
            ),
            (;),
        )
        @test Set(keys(rand(Xoshiro(1), with_turing_version))) ==
            Set([@varname(timesteps[1].noise), @varname(timesteps[2].noise)])
        #An environment that says it samples throws in a session that runs it, and not in one that doesn't
        with_environment(include_environment) = SessionInfo(
            OnlyNormalFunction(),
            rewards,
            choices;
            who_starts=EnvironmentStarts(),
            environment=EnvironmentSamplesWithoutTuringVersion(),
            include_environment,
        )
        @test_throws "An environment model of type EnvironmentSamplesWithoutTuringVersion samples within its timesteps" logjoint(
            session_model(TuringBackend(), with_environment(true), (;)), (;)
        )
        @test isfinite(
            logjoint(session_model(TuringBackend(), with_environment(false), (;)), (;))
        )
    end

    @testset "Each timestep has its own variable, and they count in the log density" begin
        model = timestep_models_as_submodels(SamplesWithinTimestep(), [1.0, 2.0])
        #Turing warns about the array of timesteps when it handles the values, which @test_logs hides
        values = @test_logs match_mode = :any rand(Xoshiro(1), model)
        @test Set(keys(values)) ==
            Set([@varname(timesteps[1].noise), @varname(timesteps[2].noise)])
        noises = Dict(
            @varname(timesteps[1].noise) => 0.25, @varname(timesteps[2].noise) => -0.5
        )
        log_density = @test_logs match_mode = :any logjoint(model, noises)
        @test log_density ≈ logpdf(Normal(0, 1), 0.25) + logpdf(Normal(0, 1), -0.5)
        @test (@test_logs match_mode = :any returned(model, noises)) == (; total=2.75)
    end
end
