#Uses the models of CommonTestFunctionality: Baseline, WithoutStates and SamplingWithinTimestep, and the environment of
#the baseline
using Random: Xoshiro

## Models that are mixed and selected among ##
#Gives the same choice on every timestep, and counts its timesteps. Its bonus has a default
struct GivesTheSame{T} <: AbstractCognitiveModel
    choice::T
end
function CognitiveModeling.attribute_names(model::GivesTheSame)
    return ModelAttributes(;
        parameters=:bonus, states=:n_timesteps, inputs=:reward, outputs=:choice
    )
end
CognitiveModeling.default_parameters(model::GivesTheSame) = (; bonus=0.0)
function CognitiveModeling.initialize_state(
    model::GivesTheSame, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(model::GivesTheSame, context::ModelContext)
    return ModelOutput(
        (; choice=Deterministic(model.choice)),
        (; n_timesteps=context.previous_state.n_timesteps + 1),
    )
end

#Keeps what it received on the last timestep: the reward, and the choice that was given before it
struct RemembersWhatItReceived <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::RemembersWhatItReceived)
    return ModelAttributes(;
        parameters=(),
        states=(:last_reward, :previous_choice),
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.initialize_state(
    model::RemembersWhatItReceived, context::InitializationContext
)
    return (; last_reward=nothing, previous_choice=nothing)
end
function CognitiveModeling.timestep_model(
    model::RemembersWhatItReceived, context::ModelContext
)
    return ModelOutput(
        (; choice=Deterministic(0)),
        (;
            last_reward=context.input.reward, previous_choice=context.previous_output.choice
        ),
    )
end

#The same with other names: it receives an outcome and gives a response
struct NamesThingsDifferently <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::NamesThingsDifferently)
    return ModelAttributes(;
        parameters=(),
        states=(:last_outcome, :previous_response),
        inputs=:outcome,
        outputs=:response,
    )
end
function CognitiveModeling.initialize_state(
    model::NamesThingsDifferently, context::InitializationContext
)
    return (; last_outcome=nothing, previous_response=nothing)
end
function CognitiveModeling.timestep_model(
    model::NamesThingsDifferently, context::ModelContext
)
    return ModelOutput(
        (; response=Deterministic(5)),
        (;
            last_outcome=context.input.outcome,
            previous_response=context.previous_output.response,
        ),
    )
end

#Has no inputs, and keeps how many it received
struct ChoosesWithoutInputs <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::ChoosesWithoutInputs)
    return ModelAttributes(; parameters=(), states=:n_inputs, inputs=(), outputs=:choice)
end
function CognitiveModeling.initialize_state(
    model::ChoosesWithoutInputs, context::InitializationContext
)
    return (; n_inputs=-1)
end
function CognitiveModeling.timestep_model(
    model::ChoosesWithoutInputs, context::ModelContext
)
    return ModelOutput((; choice=Deterministic(9)), (; n_inputs=length(context.input)))
end

#Gives two outputs which belong together: a choice, and a confidence of a tenth of it
struct GivesTwoOutputs{T} <: AbstractCognitiveModel
    choice::T
end
function CognitiveModeling.attribute_names(model::GivesTwoOutputs)
    return ModelAttributes(;
        parameters=(), states=(), inputs=:reward, outputs=(:choice, :confidence)
    )
end
function CognitiveModeling.initialize_state(
    model::GivesTwoOutputs, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(model::GivesTwoOutputs, context::ModelContext)
    return ModelOutput((;
        choice=Deterministic(model.choice), confidence=Deterministic(model.choice / 10)
    ))
end

#Stops after a number of timesteps, and has valid parameters for another number of them
struct StopsAndTurnsInvalid <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::StopsAndTurnsInvalid)
    return ModelAttributes(;
        parameters=(:n_until_stopping, :n_while_valid),
        states=:n_timesteps,
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.initialize_state(
    model::StopsAndTurnsInvalid, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(
    model::StopsAndTurnsInvalid, context::ModelContext
)
    n_timesteps = context.previous_state.n_timesteps + 1
    return ModelOutput(
        (; choice=Deterministic(1)),
        (; n_timesteps);
        parameters_valid=n_timesteps <= context.parameters.n_while_valid,
    )
end
function CognitiveModeling.stopping_criterion(
    model::StopsAndTurnsInvalid, state, parameters
)
    return state.n_timesteps >= parameters.n_until_stopping
end

#Has the domains it is given for its reward and its choice
struct HasDomainsOfData{Tinput_domains,Toutput_domains} <: AbstractCognitiveModel
    input_domains::Tinput_domains
    output_domains::Toutput_domains
end
function CognitiveModeling.attribute_names(model::HasDomainsOfData)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end
CognitiveModeling.input_domains(model::HasDomainsOfData) = model.input_domains
CognitiveModeling.output_domains(model::HasDomainsOfData) = model.output_domains

#A context of the first timestep of a combined model, with a reward and a generator
function first_context(model, parameters; reward=1.0, rng=Xoshiro(1))
    bundled = CognitiveModeling.bundle_parameters(model, parameters)
    return ModelContext(
        (; reward),
        CognitiveModeling.initialize_state(model, InitializationContext(bundled)),
        CognitiveModeling.output_before_first_timestep(model),
        bundled,
        1,
        rng,
        EnvironmentStarts(),
    )
end

#A simulation of a model on rewards that don't depend on its choices, saving everything. With the means of the distributions of the models, nothing in it is random but the model that a mixture draws
function simulate_on_fixed_rewards(
    model, cognitive_parameters; rewards=[1.0, 0.0, 1.0, 1.0, 0.0, 1.0], rng=Xoshiro(1)
)
    return simulate_session(
        model,
        FixedObservationsEnvironment((; reward=rewards));
        who_starts=EnvironmentStarts(),
        n_steps=length(rewards),
        cognitive_parameters,
        environment_parameters=(;),
        action_map=NameMap(),
        rng,
        save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
    )
end

@testset "Mixtures and selections of models" begin
    learner_and_reactive = (; learner=Baseline(Means()), reactive=WithoutStates(Means()))
    parameters_of_models = (;
        learner__learning_rate=0.3,
        learner__inverse_temperature=2.0,
        reactive__inverse_temperature=1.5,
    )
    combinations = (("ModelMixture", ModelMixture), ("ModelSelection", ModelSelection))

    @testset "$type_name takes at least two models, each a cognitive model or an environment model" for (
            type_name, combine
        ) in combinations

        @test combine(learner_and_reactive).models === learner_and_reactive
        @test combine(learner_and_reactive) isa CognitiveModeling.AbstractTimestepModel
        @test !(combine(learner_and_reactive) isa AbstractCognitiveModel)
        #Environment models are combined in the same way
        environments = (;
            steady=BaselineEnvironment(Means()), other=BaselineEnvironment(ByHand())
        )
        @test combine(environments).models === environments
        @test_throws "A $type_name takes at least two models, each under a name, as in $type_name((; learner = Learner(), guesser = Guesser())), but it was given 1." combine((;
            learner=Baseline(Means())
        ),)
        @test_throws "A $type_name takes at least two models, each under a name, as in $type_name((; learner = Learner(), guesser = Guesser())), but it was given 0." combine((;))
        @test_throws "The model guesser of a $type_name is a Float64, but each of its models must be a cognitive model or an environment model." combine((;
            learner=Baseline(Means()), guesser=0.5
        ),)
        #The models are given under names
        @test_throws MethodError combine((Baseline(Means()), WithoutStates(Means())))
    end

    @testset "The models of a $type_name receive the same inputs and give the same outputs, or have a map" for (
            type_name, combine
        ) in combinations

        @test_throws "The models of a $type_name give the same outputs, but the model learner gives (:choice,) and the model other gives (:response,). Give one of them a map of its outputs, as in output_maps = (; other = NameMap(...)), which gives them the names of the other's." combine(
            (; learner=RemembersWhatItReceived(), other=NamesThingsDifferently());
            input_maps=(; other=NameMap(:reward => :outcome)),
        )
        @test_throws "The models of a $type_name receive the same inputs, which are (:reward, :outcome) here, but the attributes of the model learner have (:reward,) as inputs. Give it a map of the inputs it receives, as in input_maps = (; learner = NameMap(...)), which selects them and gives them the model's names." combine(
            (; learner=RemembersWhatItReceived(), other=NamesThingsDifferently());
            output_maps=(; other=NameMap(:response => :choice)),
        )
        @test_throws "The models of a $type_name receive the same inputs, which are (:reward,) here, but the attributes of the model guesser have () as inputs." combine((;
            learner=RemembersWhatItReceived(), guesser=ChoosesWithoutInputs()
        ),)
        #With maps, the names of the combined model are those of the models without one
        combined = combine(
            (; learner=RemembersWhatItReceived(), other=NamesThingsDifferently());
            input_maps=(; other=NameMap(:reward => :outcome)),
            output_maps=(; other=NameMap(:response => :choice)),
        )
        @test CognitiveModeling.attribute_names(combined).inputs === (:reward,)
        @test CognitiveModeling.attribute_names(combined).outputs === (:choice,)
        @test combined.input_maps === (; other=NameMap(:reward => :outcome))
        @test combined.output_maps === (; other=NameMap(:response => :choice))
        #A model without inputs takes none of them, with a map that passes nothing on
        without_inputs = combine(
            (; learner=RemembersWhatItReceived(), guesser=ChoosesWithoutInputs());
            input_maps=(; guesser=NameMap()),
        )
        @test CognitiveModeling.attribute_names(without_inputs).inputs === (:reward,)
    end

    @testset "The maps of a $type_name are NameMaps under the names of its models, which fit the names of their models" for (
            type_name, combine
        ) in combinations

        models = (; learner=RemembersWhatItReceived(), other=NamesThingsDifferently())
        @test_throws "The input_maps of a $type_name have a map under another, but its models are named (:learner, :other). A map is given under the name of the model whose names it maps." combine(
            models; input_maps=(; another=NameMap(:reward => :outcome))
        )
        @test_throws "The output_maps of a $type_name have :response => :choice, of type Pair{Symbol, Symbol}, under other, but each of them must be a NameMap." combine(
            models;
            input_maps=(; other=NameMap(:reward => :outcome)),
            output_maps=(; other=(:response => :choice)),
        )
        @test_throws "The map of the inputs of the model other of a $type_name gives the inputs (:result,), but the attributes of the model have (:outcome,) as inputs. A map must give exactly the inputs in the model's attributes." combine(
            models;
            input_maps=(; other=NameMap(:reward => :result)),
            output_maps=(; other=NameMap(:response => :choice)),
        )
        @test_throws "The map of the outputs of the model first of a $type_name takes the outputs (:choice,), but the model gives (:choice, :confidence). A map must take every output of its model, since each is an output of the $type_name." combine(
            (; first=GivesTwoOutputs(1), second=GivesTheSame(2));
            output_maps=(; first=NameMap(:choice)),
        )
    end

    @testset "The models of a $type_name are checked as submodels are" for (
            type_name, combine
        ) in combinations
        #The name of a model is the name of its parameters and its state, so it differs from the names of the combined model
        @test_throws "A $type_name of the models reward and other has a submodel named :reward, which is also one of its own names in attribute_names." combine((;
            reward=Baseline(Means()), other=WithoutStates(Means())
        ),)
        #A combined model can be one of the models, with its parameters under both names
        nested = combine((; both=ModelMixture(learner_and_reactive), same=GivesTheSame(1)))
        @test CognitiveModeling.get_parameter_names(nested)[2:end] === (
            :both__mixture_weights,
            :both__learner__learning_rate,
            :both__learner__inverse_temperature,
            :both__reactive__inverse_temperature,
            :same__bonus,
        )
    end

    @testset "The inputs and the outputs of a $type_name have the domains that its models give them, which agree" for (
            type_name, combine
        ) in combinations

        rewards = Domain(; lower=0, upper=1)
        choices = Domain(; possible_values=(1, 2))
        #A model that gives no domain leaves it to the others
        combined = combine((;
            first=HasDomainsOfData((; reward=rewards), (; choice=choices)),
            second=HasDomainsOfData((;), (; choice=choices)),
            third=HasDomainsOfData((;), (;)),
        ))
        @test CognitiveModeling.input_domains(combined) === (; reward=rewards)
        @test CognitiveModeling.output_domains(combined) === (; choice=choices)
        @test CognitiveModeling.input_domains(combine(learner_and_reactive)) === (;)
        @test CognitiveModeling.output_domains(combine(learner_and_reactive)) === (;)
        @test_throws "The models first and second of a $type_name of the models first and second give the output choice different domains, Domain(; possible_values = (1, 2)) and Domain(; possible_values = (0, 1)), but each output has the same domain in every model." combine((;
            first=HasDomainsOfData((;), (; choice=choices)),
            second=HasDomainsOfData((;), (; choice=Domain(; possible_values=(0, 1)))),
        ),)
        @test_throws "The models first and second of a $type_name of the models first and second give the input reward different domains, Domain(; lower = 0, upper = 1) and Domain(; lower = 0), but each input has the same domain in every model." combine((;
            first=HasDomainsOfData((; reward=rewards), (;)),
            second=HasDomainsOfData((; reward=Domain(; lower=0)), (;)),
        ),)
        @test_throws "The output domains of the model second of a $type_name of the models first and second are a Vector{Int64}, but they must be a NamedTuple with a Domain under the name of each output that has one." combine((;
            first=HasDomainsOfData((;), (;)), second=HasDomainsOfData((;), [1, 2])
        ),)
    end

    @testset "A ModelMixture has the weights as its own parameter, and the parameters of its models under their names" begin
        mixture = ModelMixture(learner_and_reactive)
        @test @inferred(CognitiveModeling.attribute_names(mixture)) === ModelAttributes(;
            parameters=:mixture_weights, states=(), inputs=:reward, outputs=:choice
        )
        attributes = @inferred CognitiveModeling.get_attribute_names(mixture)
        @test attributes.parameters === (
            :mixture_weights,
            :learner__learning_rate,
            :learner__inverse_temperature,
            :reactive__inverse_temperature,
        )
        #The state has the state of each model that has one, under the model's name
        @test attributes.states === (:learner,)
        @test attributes.inputs === (:reward,) && attributes.outputs === (:choice,)
        @test CognitiveModeling.submodels(mixture) === learner_and_reactive
        @test CognitiveModeling.uses_submodel_prefixes(mixture)
        @test CognitiveModeling.continuous_parameter_names(mixture) ===
            attributes.parameters
        @test CognitiveModeling.discrete_parameter_names(mixture) === ()
        parameters = merge((; mixture_weights=[0.7, 0.3]), parameters_of_models)
        bundled = @inferred CognitiveModeling.bundle_parameters(mixture, parameters)
        @test bundled == (;
            mixture_weights=[0.7, 0.3],
            learner=(; learning_rate=0.3, inverse_temperature=2.0),
            reactive=(; inverse_temperature=1.5),
        )
        @test @inferred(
            CognitiveModeling.initialize_state(mixture, InitializationContext(bundled))
        ) === (; learner=(; expected_reward=0.5))
        #The defaults of the models are read under their names
        with_defaults = ModelMixture((; first=GivesTheSame(1), second=GivesTheSame(2)))
        @test CognitiveModeling.get_default_parameters(with_defaults) ===
            (; first__bonus=0.0, second__bonus=0.0)
        @test CognitiveModeling.get_parameter_names(
            with_defaults; with_default_parameters=false
        ) === (:mixture_weights,)
    end

    @testset "The weights of a ModelMixture are a probability for each model, which sum to 1" begin
        mixture = ModelMixture(learner_and_reactive)
        domain = CognitiveModeling.get_parameter_domains(mixture).mixture_weights
        @test domain.type === AbstractVector{Real}
        @test (domain.lower, domain.upper) === (0, 1)
        with_weights(weights) = merge((; mixture_weights=weights), parameters_of_models)
        @test CognitiveModeling.check_parameters_in_domains(
            mixture, with_weights([0.7, 0.3])
        ) === nothing
        @test CognitiveModeling.check_parameters_in_domains(
            mixture, with_weights([1, 0])
        ) === nothing
        @test_throws "The parameter mixture_weights of a ModelMixture of the models learner and reactive is [0.7, 0.4], which doesn't satisfy the constraint a weight for each of the 2 models, which sum to 1 of its domain." CognitiveModeling.check_parameters_in_domains(
            mixture, with_weights([0.7, 0.4])
        )
        @test_throws ParameterDomainError CognitiveModeling.check_parameters_in_domains(
            mixture, with_weights([0.2, 0.3, 0.5])
        )
        @test_throws ParameterDomainError CognitiveModeling.check_parameters_in_domains(
            mixture, with_weights([1.2, -0.2])
        )
        @test_throws ParameterDomainError CognitiveModeling.check_parameters_in_domains(
            mixture, with_weights(0.5)
        )
        #Without the check of the domains, a timestep still needs a weight for each model
        @test_throws "The parameter mixture_weights of a ModelMixture has 3 weights, but it has a weight for each of its 2 models, in their order." CognitiveModeling.timestep_model(
            mixture, first_context(mixture, with_weights([0.2, 0.3, 0.5]))
        )
    end

    @testset "A ModelSelection has the selected model as its own parameter, which is discrete" begin
        selection = ModelSelection(learner_and_reactive)
        @test @inferred(CognitiveModeling.attribute_names(selection)) === ModelAttributes(;
            parameters=:selected_model, states=(), inputs=:reward, outputs=:choice
        )
        @test CognitiveModeling.get_parameter_names(selection) === (
            :selected_model,
            :learner__learning_rate,
            :learner__inverse_temperature,
            :reactive__inverse_temperature,
        )
        @test CognitiveModeling.get_attribute_names(selection).states === (:learner,)
        @test CognitiveModeling.discrete_parameter_names(selection) === (:selected_model,)
        @test CognitiveModeling.continuous_parameter_names(selection) ===
            keys(parameters_of_models)
        #The numbers of the models, and with two models also false and true
        @test CognitiveModeling.get_parameter_domains(selection).selected_model ==
            Domain(; possible_values=(false, true, 1, 2))
        three_models = ModelSelection((;
            first=GivesTheSame(1), second=GivesTheSame(2), third=GivesTheSame(3)
        ))
        @test CognitiveModeling.get_parameter_domains(three_models).selected_model ==
            Domain(; possible_values=1:3)
        selecting(selected) = merge((; selected_model=selected), parameters_of_models)
        for selected in (1, 2, false, true, 2.0)
            @test CognitiveModeling.check_parameters_in_domains(
                selection, selecting(selected)
            ) === nothing
        end
        for selected in (3, 1.5, :learner)
            @test_throws ParameterDomainError CognitiveModeling.check_parameters_in_domains(
                selection, selecting(selected)
            )
        end
        #Without the check of the domains, a timestep still needs the number of a model
        @test_throws "The parameter selected_model of a ModelSelection is 3, but it is the number of one of its 2 models, in their order, from 1 to 2, or false for the first and true for the second." CognitiveModeling.timestep_model(
            selection, first_context(selection, selecting(3))
        )
        @test_throws "The parameter selected_model of a ModelSelection is :learner, but it is the number of one of its 2 models, in their order, from 1 to 2, or false for the first and true for the second." CognitiveModeling.timestep_model(
            selection, first_context(selection, selecting(:learner))
        )
        @test_throws "The parameter selected_model of a ModelSelection is true, but false and true select between two models, and it has 3. Give the number of the model, from 1 to 3." CognitiveModeling.timestep_model(
            three_models,
            first_context(
                three_models,
                (;
                    selected_model=true,
                    first__bonus=0.0,
                    second__bonus=0.0,
                    third__bonus=0.0,
                ),
            ),
        )
    end

    @testset "A ModelMixture with all the weight on one model simulates as that model alone" begin
        mixture = ModelMixture(learner_and_reactive)
        learner_alone = simulate_on_fixed_rewards(
            Baseline(Means()), (; learning_rate=0.3, inverse_temperature=2.0)
        )
        reactive_alone = simulate_on_fixed_rewards(
            WithoutStates(Means()), (; inverse_temperature=1.5)
        )
        on_the_learner = simulate_on_fixed_rewards(
            mixture, merge((; mixture_weights=[1.0, 0.0]), parameters_of_models)
        )
        on_the_reactive = simulate_on_fixed_rewards(
            mixture, merge((; mixture_weights=[0.0, 1.0]), parameters_of_models)
        )
        @test on_the_learner.actions == learner_alone.actions
        @test on_the_reactive.actions == reactive_alone.actions
        @test learner_alone.actions != reactive_alone.actions
        #Every model runs on every timestep, so the learner learns also when its choices aren't used
        @test on_the_reactive.states ==
            [(; learner=state) for state in learner_alone.states]
        @test on_the_learner.states == on_the_reactive.states
        @test learner_alone.states[1:3] ==
            [(; expected_reward=0.5), (; expected_reward=0.65), (; expected_reward=0.455)]
        @test on_the_reactive.submodel_states.cognitive_model === (; learner=(;))
    end

    @testset "A simulated ModelMixture draws the model of each timestep with the weights, and gives every output of the timestep from it" begin
        mixture = ModelMixture((; first=GivesTwoOutputs(1), second=GivesTwoOutputs(2)))
        @test CognitiveModeling.is_stochastic(mixture)
        parameters = (; mixture_weights=[0.3, 0.7])
        rng = Xoshiro(3)
        outputs = map(1:200) do _
            output = CognitiveModeling.timestep_model(
                mixture, first_context(mixture, parameters; rng)
            )
            return map(distribution -> distribution.value, output.output_distribution)
        end
        #The same draws by hand: the first model when a uniform number is below its weight
        by_hand = Xoshiro(3)
        drawn = [rand(by_hand) < 0.3 ? 1 : 2 for _ in 1:200]
        @test [output.choice for output in outputs] == drawn
        @test 40 < count(==(1), drawn) < 80
        #The choice and the confidence of a timestep are those of the same model
        @test all(output -> output.confidence == output.choice / 10, outputs)
        #A simulation runs it with several outputs
        simulation = simulate_on_fixed_rewards(
            mixture, parameters; rewards=zeros(20), rng=Xoshiro(3)
        )
        @test all(
            action -> action.confidence == action.choice / 10, simulation.actions[2:end]
        )
        @test Set(action.choice for action in simulation.actions[2:end]) == Set((1, 2))
    end

    @testset "A ModelSelection gives the outputs of the selected model, by its number, or by false and true with two models" begin
        selection = ModelSelection(learner_and_reactive)
        learner_alone = simulate_on_fixed_rewards(
            Baseline(Means()), (; learning_rate=0.3, inverse_temperature=2.0)
        )
        reactive_alone = simulate_on_fixed_rewards(
            WithoutStates(Means()), (; inverse_temperature=1.5)
        )
        for (selected, alone) in (
            (1, learner_alone),
            (2, reactive_alone),
            (false, learner_alone),
            (true, reactive_alone),
            (2.0, reactive_alone),
        )
            simulation = simulate_on_fixed_rewards(
                selection, merge((; selected_model=selected), parameters_of_models)
            )
            @test simulation.actions == alone.actions

            #Every model runs on every timestep, also the one that isn't selected
            @test simulation.states == [(; learner=state) for state in learner_alone.states]
        end
        #It samples within its timesteps only when one of its models does
        @test !CognitiveModeling.is_stochastic(selection)
        @test CognitiveModeling.is_stochastic(
            ModelSelection((;
                learner=Baseline(ByHand()), noisy=SamplingWithinTimestep(ByHand())
            )),
        )
        #The third of three models
        three_models = ModelSelection((;
            first=GivesTheSame(1), second=GivesTheSame(2), third=GivesTheSame(3)
        ))
        output = CognitiveModeling.timestep_model(
            three_models,
            first_context(
                three_models,
                (; selected_model=3, first__bonus=0.0, second__bonus=0.0, third__bonus=0.0),
            ),
        )
        @test output.output_distribution === (; choice=Deterministic(3))
        @test output.new_state ===
            (; first=(; n_timesteps=1), second=(; n_timesteps=1), third=(; n_timesteps=1))
    end

    @testset "A timestep of a $type_name is inferred when its models give outputs of one type" for (
        type_name, combine, own_parameters
    ) in (
        ("ModelMixture", ModelMixture, (; mixture_weights=[0.7, 0.3])),
        ("ModelSelection", ModelSelection, (; selected_model=2)),
    )
        combined = combine(learner_and_reactive)
        context = first_context(combined, merge(own_parameters, parameters_of_models))
        @test @inferred(CognitiveModeling.timestep_model(combined, context)) isa ModelOutput
    end

    @testset "Each model of a $type_name receives the inputs and the previous output of the combined model, under its own names" for (
        type_name, combine, own_parameters
    ) in (
        ("ModelMixture", ModelMixture, (; mixture_weights=[0.0, 1.0, 0.0])),
        ("ModelSelection", ModelSelection, (; selected_model=2)),
    )
        combined = combine(
            (;
                remembers=RemembersWhatItReceived(),
                same=GivesTheSame(7),
                other=NamesThingsDifferently(),
            );
            input_maps=(; other=NameMap(:reward => :outcome)),
            output_maps=(; other=NameMap(:response => :choice)),
        )
        simulation = simulate_on_fixed_rewards(
            combined, merge(own_parameters, (; same__bonus=0.0)); rewards=[1.0, 0.0]
        )
        #The second model gives the choice, which every model receives as the previous choice on the next timestep
        @test simulation.actions[2:3] == [(; choice=7), (; choice=7)]
        @test simulation.states[2].remembers ===
            (; last_reward=1.0, previous_choice=BeforeFirstTimestep())
        @test simulation.states[3].remembers === (; last_reward=0.0, previous_choice=7)
        @test simulation.states[2].other ===
            (; last_outcome=1.0, previous_response=BeforeFirstTimestep())
        @test simulation.states[3].other === (; last_outcome=0.0, previous_response=7)
        @test simulation.states[3].same === (; n_timesteps=2)

        #A model without inputs receives none
        without_inputs = combine(
            (; same=GivesTheSame(7), guesser=ChoosesWithoutInputs());
            input_maps=(; guesser=NameMap()),
        )
        own = if combine === ModelMixture
            (; mixture_weights=[1.0, 0.0])
        else
            (; selected_model=1)
        end
        output = CognitiveModeling.timestep_model(
            without_inputs, first_context(without_inputs, merge(own, (; same__bonus=0.0)))
        )
        @test output.new_state.guesser === (; n_inputs=0)
    end

    @testset "A model of a $type_name that gives other outputs than its attributes say is an informative error" for (
        type_name, combine, own_parameters
    ) in (
        ("ModelMixture", ModelMixture, (; mixture_weights=[0.5, 0.5])),
        ("ModelSelection", ModelSelection, (; selected_model=1)),
    )
        #The model with other names gives a response, where the map says that it gives a choice
        combined = combine(
            (; same=GivesTheSame(7), other=NamesThingsDifferently());
            input_maps=(; other=NameMap(:reward => :outcome)),
            output_maps=(; other=NameMap(:response => :choice)),
        )
        @test CognitiveModeling.outputs_in_combined_names(
            combined, Val(:other), (; response=Deterministic(5))
        ) === (; choice=Deterministic(5))
        @test_throws "The model same of a $type_name of the models same and other gave the outputs (:choice, :extra) on a timestep, which aren't the outputs in its attributes." CognitiveModeling.outputs_in_combined_names(
            combined, Val(:same), (; choice=Deterministic(7), extra=Deterministic(1))
        )
    end

    @testset "The parameters of a ModelMixture are valid when those of every model are, and those of a ModelSelection when those of the selected model are" begin
        models = (; same=GivesTheSame(1), other=StopsAndTurnsInvalid())
        parameters_of_these = (;
            same__bonus=0.0, other__n_until_stopping=3, other__n_while_valid=0
        )
        output_of(combined, own_parameters) = CognitiveModeling.timestep_model(
            combined,
            first_context(combined, merge(own_parameters, parameters_of_these)),
        )
        #The second model's parameters are invalid from the first timestep on
        @test output_of(ModelMixture(models), (; mixture_weights=[1.0, 0.0])).parameters_valid ===
            false
        @test output_of(ModelSelection(models), (; selected_model=1)).parameters_valid ===
            ValidByDefault()
        @test output_of(ModelSelection(models), (; selected_model=2)).parameters_valid ===
            false
        #Models whose parameters are always valid leave it at that
        @test output_of(
            ModelMixture((; same=GivesTheSame(1), another=GivesTheSame(2))),
            (; mixture_weights=[0.5, 0.5], another__bonus=0.0),
        ).parameters_valid === ValidByDefault()
    end

    @testset "A ModelMixture stops when any of its models does, and a ModelSelection when the selected model does" begin
        models = (; same=GivesTheSame(1), other=StopsAndTurnsInvalid())
        parameters_of_these = (;
            same__bonus=0.0, other__n_until_stopping=3, other__n_while_valid=10
        )
        mixture = ModelMixture(models)
        selection = ModelSelection(models)
        bundled_mixture = CognitiveModeling.bundle_parameters(
            mixture, merge((; mixture_weights=[1.0, 0.0]), parameters_of_these)
        )
        state_after(n_timesteps) = (; same=(; n_timesteps), other=(; n_timesteps))
        @test !CognitiveModeling.stopping_criterion(
            mixture, state_after(2), bundled_mixture
        )
        @test CognitiveModeling.stopping_criterion(mixture, state_after(3), bundled_mixture)
        for (selected, stops) in ((1, false), (2, true), (false, false), (true, true))
            bundled_selection = CognitiveModeling.bundle_parameters(
                selection, merge((; selected_model=selected), parameters_of_these)
            )
            @test CognitiveModeling.stopping_criterion(
                selection, state_after(3), bundled_selection
            ) === stops
        end
        #A simulation of the mixture ends after the three timesteps, whichever model gives the choices
        simulation = simulate_on_fixed_rewards(
            mixture,
            merge((; mixture_weights=[1.0, 0.0]), parameters_of_these);
            rewards=ones(10),
        )
        @test simulation.n_timesteps == 3

        #An instantiated selection shows that its criterion is met, with the parameters of its models bundled
        agent = InstantiatedModel(
            selection,
            merge((; selected_model=2), parameters_of_these),
            state_after(3),
            (; choice=1),
        )
        @test endswith(
            repr("text/plain", agent), "Stopping criterion met: reset! to simulate it again"
        )
    end

    @testset "The REPL shows a $type_name with its models and the names of them all, and errors name its models" for (
        type_name, combine, kind, own_parameter
    ) in (
        (
            "ModelMixture",
            ModelMixture,
            "Mixture of models",
            "mixture_weights ∈ [0, 1] for each element of a vector, with the constraint a weight for each of the 2 models, which sum to 1",
        ),
        (
            "ModelSelection",
            ModelSelection,
            "Selection of models",
            "selected_model ∈ {false, true, 1, 2}",
        ),
    )
        combined = combine(learner_and_reactive)
        @test repr("text/plain", combined) == """
            -- $kind --
            Type: $type_name
            Fields: models = (learner = Baseline (cognitive model), reactive = WithoutStates (cognitive model)), input_maps = NamedTuple(), output_maps = NamedTuple()
            Submodels: learner (Baseline), reactive (WithoutStates)
            Parameters:
              $own_parameter
              learner__learning_rate
              learner__inverse_temperature
              reactive__inverse_temperature
            States: learner
            Inputs: reward
            Outputs: choice"""
        @test repr(combined) == "$type_name ($(lowercase(kind)))"
        @test CognitiveModeling.describe_model(combined) ==
            "a $type_name of the models learner and reactive"
        @test CognitiveModeling.describe_model(
            combine((;
                first=GivesTheSame(1), second=GivesTheSame(2), third=GivesTheSame(3)
            )),
        ) == "a $type_name of the models first, second and third"
        @test CognitiveModeling.n_models(combined) === 2
    end
end
