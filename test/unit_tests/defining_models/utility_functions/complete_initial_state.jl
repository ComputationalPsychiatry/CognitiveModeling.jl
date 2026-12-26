### MODELS WHOSE initialize_state LEAVES STATES OUT ###
#A learner whose prediction error has no value before the first timestep, which its initialize_state leaves out
struct LeavesOutPredictionError <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::LeavesOutPredictionError)
    return ModelAttributes(;
        parameters=:learning_rate,
        states=(:expected_reward, :prediction_error),
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.initialize_state(
    model::LeavesOutPredictionError, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(
    model::LeavesOutPredictionError, context::ModelContext
)
    expected_reward = context.previous_state.expected_reward
    reward = context.input.reward
    prediction_error = reward isa AbstractNoValue ? 0.0 : reward - expected_reward
    expected_reward += context.parameters.learning_rate * prediction_error
    return ModelOutput(
        (; choice=Deterministic(expected_reward > 0.5)),
        (; expected_reward, prediction_error),
    )
end

#A submodel which counts from a start that is a parameter, and keeps the last step it took, which has no value before
#the first timestep, and one whose start is sampled
struct StartsCounting <: AbstractSubmodel end
function CognitiveModeling.attribute_names(model::StartsCounting)
    return ModelAttributes(;
        parameters=:start, states=(:count, :last_step), inputs=(), outputs=()
    )
end
function CognitiveModeling.initialize_state(
    model::StartsCounting, context::InitializationContext
)
    return (; count=context.parameters.start)
end
struct DrawsItsCount <: AbstractSubmodel end
CognitiveModeling.is_stochastic_at_initialization(model::DrawsItsCount) = true
function CognitiveModeling.attribute_names(model::DrawsItsCount)
    return ModelAttributes(; parameters=(), states=:count, inputs=(), outputs=())
end
function CognitiveModeling.initialize_state(
    model::DrawsItsCount, context::InitializationContext
)
    return (; count=rand(context.rng, 1:100))
end

#A model with two counters as submodels, and a state of its own, whose initialize_state gives what it is told to
struct HoldsTwoCounters{Tstate,Tfirst,Tsecond} <: AbstractCognitiveModel
    given_state::Tstate
    first::Tfirst
    second::Tsecond
end
function HoldsTwoCounters(given_state)
    return HoldsTwoCounters(given_state, StartsCounting(), StartsCounting())
end
CognitiveModeling.submodel_fields(model::HoldsTwoCounters) = (:first, :second)
CognitiveModeling.uses_submodel_prefixes(model::HoldsTwoCounters) = true
function CognitiveModeling.attribute_names(model::HoldsTwoCounters)
    return ModelAttributes(; parameters=(), states=:total, inputs=:reward, outputs=:choice)
end
function CognitiveModeling.initialize_state(
    model::HoldsTwoCounters, context::InitializationContext
)
    return model.given_state
end
function CognitiveModeling.timestep_model(model::HoldsTwoCounters, context::ModelContext)
    return ModelOutput((; choice=Deterministic(true)), context.previous_state)
end

#A model whose initialize_state gives a name that isn't one of its states
struct MisnamesItsState <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::MisnamesItsState)
    return ModelAttributes(;
        parameters=(), states=:expected_reward, inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.initialize_state(
    model::MisnamesItsState, context::InitializationContext
)
    return (; expected_rewrd=0.5)
end

@testset "The initial state, with the states that initialize_state leaves out" begin
    @testset "A state that initialize_state leaves out starts as NoInitialValue, in the order of the attributes" begin
        context = InitializationContext((; learning_rate=0.3))
        @test CognitiveModeling.initial_state(LeavesOutPredictionError(), context) ===
            (; expected_reward=0.5, prediction_error=NoInitialValue())
        #Given in another order, the states are put in the order of the attributes
        @test CognitiveModeling.complete_initial_state(
            LeavesOutPredictionError(),
            context,
            (; prediction_error=0.0, expected_reward=0.5),
        ) === (; expected_reward=0.5, prediction_error=0.0)
        #A state that is given, also as the marker, is kept
        @test CognitiveModeling.complete_initial_state(
            LeavesOutPredictionError(),
            context,
            (; expected_reward=0.5, prediction_error=NoInitialValue()),
        ) === (; expected_reward=0.5, prediction_error=NoInitialValue())
        #The names are compared when the code is compiled
        @test @inferred(
            CognitiveModeling.initial_state(LeavesOutPredictionError(), context)
        ) === (; expected_reward=0.5, prediction_error=NoInitialValue())
        CognitiveModeling.initial_state(LeavesOutPredictionError(), context)
        @test @allocated(
            CognitiveModeling.initial_state(LeavesOutPredictionError(), context)
        ) == 0
    end

    @testset "The state of a submodel that it leaves out comes from the submodel's own initialize_state, completed in the same way" begin
        parameters = (; first__start=1, second__start=10)
        model = HoldsTwoCounters((; total=0))
        context = InitializationContext(
            CognitiveModeling.bundle_parameters(model, parameters)
        )
        @test CognitiveModeling.initial_state(model, context) === (;
            total=0,
            first=(; count=1, last_step=NoInitialValue()),
            second=(; count=10, last_step=NoInitialValue()),
        )
        #The state of a submodel that it gives is completed, and kept as it is given otherwise
        given_first = HoldsTwoCounters((; total=0, first=(; count=5)))
        @test CognitiveModeling.initial_state(given_first, context) === (;
            total=0,
            first=(; count=5, last_step=NoInitialValue()),
            second=(; count=10, last_step=NoInitialValue()),
        )
        #Leaving out its own state too
        @test CognitiveModeling.initial_state(HoldsTwoCounters((;)), context).total ===
            NoInitialValue()
        @test @inferred(CognitiveModeling.initial_state(model, context)) isa NamedTuple
        #The states of the submodels that an inference backend gives, completed already, are used for those it leaves out
        @test CognitiveModeling.complete_initial_state(
            given_first,
            context,
            (; total=0, first=(; count=5)),
            (; second=(; count=7, last_step=NoInitialValue())),
        ) === (;
            total=0,
            first=(; count=5, last_step=NoInitialValue()),
            second=(; count=7, last_step=NoInitialValue()),
        )
    end

    @testset "A submodel whose start is sampled samples it from the generator of the model's context" begin
        model = HoldsTwoCounters((; total=0), DrawsItsCount(), StartsCounting())
        parameters = (; second__start=10)
        context(seed) = InitializationContext(
            CognitiveModeling.bundle_parameters(model, parameters), Xoshiro(seed)
        )
        @test CognitiveModeling.initial_state(model, context(1)).first ===
            CognitiveModeling.initial_state(model, context(1)).first
        @test CognitiveModeling.initial_state(model, context(1)).first.count ==
            rand(Xoshiro(1), 1:100)
    end

    @testset "A name that isn't a state is an error, and anything that isn't a NamedTuple is left to the checks of the names" begin
        @test_throws "The initial state of a cognitive model of type MisnamesItsState has (:expected_rewrd,), which aren't among its states, (:expected_reward,). initialize_state gives the states that have a value before the first timestep, under the names in the model's attributes, and every other state starts as NoInitialValue()." CognitiveModeling.initial_state(
            MisnamesItsState(), InitializationContext((;))
        )
        @test_throws "has (:expected_rewrd,), which aren't among its states" InstantiatedModel(
            MisnamesItsState(), (;)
        )
        @test CognitiveModeling.complete_initial_state(
            MisnamesItsState(), InitializationContext((;)), 0.5
        ) === 0.5
    end

    @testset "Instantiated models, simulations and timesteps start from the completed state" begin
        agent = InstantiatedModel(LeavesOutPredictionError(), (; learning_rate=0.3))
        @test agent.state === (; expected_reward=0.5, prediction_error=NoInitialValue())
        simulate_timestep!(agent, (; reward=1.0))
        @test agent.state.prediction_error == 0.5
        reset!(agent)
        @test agent.state === (; expected_reward=0.5, prediction_error=NoInitialValue())
        trajectories = simulate_session(
            LeavesOutPredictionError(),
            FixedObservationsEnvironment((; reward=[1.0, 0.0]));
            who_starts=EnvironmentStarts(),
            n_steps=2,
            cognitive_parameters=(; learning_rate=0.3),
            environment_parameters=(;),
            action_map=NameMap(),
            save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
        )
        @test trajectories.initial_timestep.states ===
            (; expected_reward=0.5, prediction_error=NoInitialValue())
        @test [state.prediction_error for state in trajectories.states] ≈ [0.5, -0.65]
        output, new_state, parameters_valid = simulate_timestep(
            LeavesOutPredictionError(), (; reward=1.0); parameters=(; learning_rate=0.3)
        )
        @test new_state.prediction_error == 0.5
    end

    @testset "A model of a ModelSelection starts from its completed state too" begin
        selection = ModelSelection((;
            learner=LeavesOutPredictionError(), other=LeavesOutPredictionError()
        ))
        agent = InstantiatedModel(
            selection,
            (;
                selection_probabilities=[0.5, 0.5],
                learner__learning_rate=0.3,
                other__learning_rate=0.1,
            );
            rng=Xoshiro(1),
        )
        @test agent.state.learner ===
            (; expected_reward=0.5, prediction_error=NoInitialValue())
        @test agent.state.other ===
            (; expected_reward=0.5, prediction_error=NoInitialValue())
    end
end
