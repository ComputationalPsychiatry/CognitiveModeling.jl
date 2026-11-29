#An environment whose parameter has a default value
struct GivesRewardByDefault <: AbstractEnvironmentModel end
function CognitiveModeling.attribute_names(::GivesRewardByDefault)
    return ModelAttributes(; parameters=:scale, states=(), inputs=:choice, outputs=:reward)
end
CognitiveModeling.default_parameters(::GivesRewardByDefault) = (; scale=1.0)

#The sessions of the grouped table, with an environment or without one
function sessions_to_prepare(; keywords...)
    return MultipleSessionsInfo(
        SessionCounter(),
        GROUPS_TABLE;
        observation_columns=:outcome,
        action_columns=:choice,
        session_columns=:id,
        who_starts=EnvironmentStarts(),
        keywords...,
    )
end

@testset "prepare_full_model" begin
    sampled = IndependentParameters((; probability=1))

    @testset "It returns the parts of a full model, with each parameter model prepared for the sessions" begin
        sessions_info = sessions_to_prepare()
        by_session = SessionwiseFixedParameters((;
            S1=(; probability=0.1),
            S2=(; probability=0.2),
            S3=(; probability=0.3),
            S4=(; probability=0.4),
        ))
        prepared = CognitiveModeling.prepare_full_model(sessions_info, by_session)
        @test keys(prepared) == (
            :sessions_info,
            :cognitive_parameters_model,
            :environment_parameters_model,
            :downstream_model,
        )
        @test prepared.cognitive_parameters_model.parameters_by_session ==
            (; probability=[0.1, 0.2, 0.3, 0.4])
        @test prepared.environment_parameters_model === NoParameters()
        @test prepared.downstream_model === NoDownstreamModel()
        @test prepared.sessions_info === sessions_info
    end

    @testset "With sampled environment parameters, every session runs its environment, and keeps the table" begin
        sessions_info = sessions_to_prepare(; environment=GivesReward())
        @test !any(session -> session.includes_environment, sessions_info.sessions)
        prepared = CognitiveModeling.prepare_full_model(
            sessions_info,
            sampled;
            environment_parameters_model=IdenticalParameters((; scale=1)),
        )
        @test all(session -> session.includes_environment, prepared.sessions_info.sessions)
        @test prepared.sessions_info.table === sessions_info.table
        @test prepared.sessions_info.session_rows == sessions_info.session_rows
    end

    @testset "The parameters that a parameter model gives are checked against those of the model" begin
        sessions_info = sessions_to_prepare()
        @test_throws "The parameter model, a IndependentParameters, gives the parameters (:bias,), which aren't in the attributes of a cognitive model of type SessionCounter. Its attributes have the parameters (:probability,)." CognitiveModeling.prepare_full_model(
            sessions_info, IndependentParameters((; probability=1, bias=2))
        )
        @test_throws "The parameter model, a NoParameters, doesn't give the parameters (:probability,) of a cognitive model of type SessionCounter, which have no default values." CognitiveModeling.prepare_full_model(
            sessions_info, NoParameters()
        )
        #One of one's own doesn't tell its parameters, so nothing is checked
        @test CognitiveModeling.prepare_full_model(
            sessions_info, ParametersModelOfOwn()
        ).cognitive_parameters_model === ParametersModelOfOwn()
        #Sessions without an environment take no environment parameters
        @test_throws "The sessions have no environment model, but the parameter model of the environment, a FixedParameters, gives the parameters (:scale,)." CognitiveModeling.prepare_full_model(
            sessions_info,
            sampled;
            environment_parameters_model=FixedParameters((; scale=2.0)),
        )
    end

    @testset "An environment needs its parameters only when a session runs it, and a default value is enough" begin
        #No session runs the environment, since nothing is missing, so its parameter isn't needed
        not_running = sessions_to_prepare(; environment=GivesReward())
        @test CognitiveModeling.prepare_full_model(not_running, sampled).environment_parameters_model ===
            NoParameters()
        #A session with something missing runs it, and then the parameter must be given
        running = sessions_to_prepare(;
            environment=GivesReward(),
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )
        @test_throws "The parameter model, a NoParameters, doesn't give the parameters (:scale,) of an environment model of type GivesReward, which have no default values." CognitiveModeling.prepare_full_model(
            running, sampled
        )
        with_default = sessions_to_prepare(;
            environment=GivesRewardByDefault(),
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )
        #These sessions save, so preparing them warns that nothing uses what they save
        prepared = @test_logs (:warn, r"^The sessions save trajectories") CognitiveModeling.prepare_full_model(
            with_default, sampled
        )
        @test prepared.environment_parameters_model === NoParameters()
    end

    @testset "Sessions that save anything without a downstream model to use it give a warning" begin
        saving = sessions_to_prepare(;
            environment=GivesRewardByDefault(),
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )
        @test_logs (
            :warn,
            "The sessions save trajectories, which adds a cost to each gradient, but there is no downstream model to use them. A fit is fastest with sessions that save nothing, and sampled_session_trajectories(model, chain; save_cognitive_trajectories, save_environment_trajectories) then gives the trajectories of every sample afterwards.",
        ) CognitiveModeling.prepare_full_model(saving, sampled)
        #Sessions that save nothing give none
        @test_logs CognitiveModeling.prepare_full_model(
            sessions_to_prepare(; environment=GivesReward()), sampled
        )
    end

    @testset "A tuple or a NamedTuple of parameter models is made into a composite of them" begin
        sessions_info = sessions_to_prepare()
        from_tuple = CognitiveModeling.prepare_full_model(
            sessions_info, (sampled, NoParameters())
        )
        @test from_tuple.cognitive_parameters_model ===
            CompositeParameters(sampled, NoParameters())
        from_named_tuple = CognitiveModeling.prepare_full_model(
            sessions_info, (; learning=sampled)
        )
        @test CognitiveModeling.part_names(from_named_tuple.cognitive_parameters_model) ===
            (:learning,)
        #The parameter model of the environment can be given the same way
        @test CognitiveModeling.prepare_full_model(
            sessions_info, sampled; environment_parameters_model=(NoParameters(),)
        ).environment_parameters_model === CompositeParameters(NoParameters())
    end

    @testset "The parts must be of the right kind" begin
        sessions_info = sessions_to_prepare()
        @test_throws "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it has type Float64." CognitiveModeling.prepare_full_model(
            sessions_info, 2.0
        )
        #Priors given on their own are a NamedTuple, which would be made into a composite of the parameter models in it
        @test_throws "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it was given a NamedTuple whose probability has type Int64. A NamedTuple of parameter models is made into a CompositeParameters of them, each under its name." CognitiveModeling.prepare_full_model(
            sessions_info, (; probability=1)
        )
        @test_throws "A parameter model must be a subtype of AbstractParametersModel" CognitiveModeling.prepare_full_model(
            sessions_info, sampled; environment_parameters_model=(; scale=2.0)
        )
        @test_throws "The downstream model must be a subtype of AbstractDownstreamModel, or NoDownstreamModel() for none, but it has type Symbol." CognitiveModeling.prepare_full_model(
            sessions_info, sampled; downstream_model=:none
        )
    end
    @testset "Fixed values join the parameter model in a composite, and are checked against the model" begin
        sessions_info = sessions_to_prepare()
        own = ParametersModelOfOwn()
        fixed = FixedParameters((; probability=0.3))
        #Without parameters of its own, the fixed values are all there is
        prepared = CognitiveModeling.prepare_full_model(
            sessions_info, NoParameters(); fixed_cognitive_parameters=(; probability=0.3)
        )
        @test prepared.cognitive_parameters_model === fixed
        #A model of one's own keeps its place next to the fixed values, and the parts of a composite stay side by side
        prepared = CognitiveModeling.prepare_full_model(
            sessions_info, own; fixed_cognitive_parameters=(; probability=0.3)
        )
        @test prepared.cognitive_parameters_model.parts === (own, fixed)
        @test CognitiveModeling.with_fixed_parameters(
            CompositeParameters(own, own),
            (; probability=0.3),
            SessionCounter(),
            "fixed_cognitive_parameters",
        ).parts === (own, own, fixed)
        #The parts of a composite keep their names, and the fixed values join without one
        @test CognitiveModeling.part_names(
            CognitiveModeling.with_fixed_parameters(
                CompositeParameters(own; other=own),
                (; probability=0.3),
                SessionCounter(),
                "fixed_cognitive_parameters",
            ),
        ) === (nothing, :other, nothing)
        #Nothing fixed leaves the model as it is
        @test CognitiveModeling.with_fixed_parameters(
            own, (;), SessionCounter(), "fixed_cognitive_parameters"
        ) === own
        #The environment's parameters are fixed in the same way, which doesn't make the sessions include it
        with_environment = sessions_to_prepare(; environment=GivesReward())
        prepared = CognitiveModeling.prepare_full_model(
            with_environment, sampled; fixed_environment_parameters=(; scale=2.0)
        )
        @test prepared.environment_parameters_model === FixedParameters((; scale=2.0))
        @test !any(session -> session.includes_environment, prepared.sessions_info.sessions)
        #A parameter is either fixed or given, a fixed one must be in the model's attributes, and sessions without an environment take none for it
        @test_throws "fixed_cognitive_parameters fixes the parameters (:probability,), which the parameter model, a IndependentParameters, gives too. A parameter is either fixed or given by the parameter model." CognitiveModeling.prepare_full_model(
            sessions_info, sampled; fixed_cognitive_parameters=(; probability=0.3)
        )
        @test_throws "fixed_cognitive_parameters fixes the parameters (:bias,), which aren't in the attributes of a cognitive model of type SessionCounter. Its attributes have the parameters (:probability,)." CognitiveModeling.prepare_full_model(
            sessions_info, own; fixed_cognitive_parameters=(; bias=1.0)
        )
        @test_throws "fixed_environment_parameters fixes the parameters (:scale,), but the sessions have no environment model." CognitiveModeling.prepare_full_model(
            sessions_info, sampled; fixed_environment_parameters=(; scale=1.0)
        )
    end
end
