#Uses the models of CommonTestFunctionality: Baseline, WithoutStates and SamplingWithinTimestep, and the environment of
#the baseline
using Random: Xoshiro

### MODELS THAT ARE SELECTED AMONG ###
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

#A ModelSelection of models of which some, as StopsAndTurnsInvalid, have a stopping criterion and no method of invalid_timestep, which it warns of when it is made
function selection_that_warns(models, markers...)
    return @test_logs (:warn, r"no method of CognitiveModeling.invalid_timestep") match_mode =
        :any ModelSelection(models, markers...)
end

#Gives the choice 2, counts its timesteps, and has valid parameters only on a timestep with a reward
struct InvalidWithoutReward <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::InvalidWithoutReward)
    return ModelAttributes(;
        parameters=(), states=:n_timesteps, inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.initialize_state(
    model::InvalidWithoutReward, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(
    model::InvalidWithoutReward, context::ModelContext
)
    return ModelOutput(
        (; choice=Deterministic(2)),
        (; n_timesteps=context.previous_state.n_timesteps + 1);
        parameters_valid=context.input.reward > 0,
    )
end

#How many times the model below has run its update and invalid_timestep, set to (0, 0) by a test before it runs
const UPDATES_AND_INVALID_TIMESTEPS = Ref((0, 0))

#Gives the choice 2 and counts its timesteps, has valid parameters only on a timestep with a reward, and stops once it has counted as many timesteps as its parameter says. Once a selection has ruled it out, it gives the same choice from the state that the selection keeps for it, without counting
struct KeptWithoutUpdate <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::KeptWithoutUpdate)
    return ModelAttributes(;
        parameters=:n_until_stopping, states=:n_timesteps, inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.initialize_state(
    model::KeptWithoutUpdate, context::InitializationContext
)
    return (; n_timesteps=0)
end
function CognitiveModeling.timestep_model(model::KeptWithoutUpdate, context::ModelContext)
    updates, invalid_timesteps = UPDATES_AND_INVALID_TIMESTEPS[]
    UPDATES_AND_INVALID_TIMESTEPS[] = (updates + 1, invalid_timesteps)
    return ModelOutput(
        (; choice=Deterministic(2)),
        (; n_timesteps=context.previous_state.n_timesteps + 1);
        parameters_valid=context.input.reward > 0,
    )
end
function CognitiveModeling.invalid_timestep(model::KeptWithoutUpdate, context::ModelContext)
    updates, invalid_timesteps = UPDATES_AND_INVALID_TIMESTEPS[]
    UPDATES_AND_INVALID_TIMESTEPS[] = (updates, invalid_timesteps + 1)
    return ModelOutput(
        (; choice=Deterministic(2)),
        context.previous_state;
        parameters_valid=context.input.reward > 0,
    )
end
function CognitiveModeling.stopping_criterion(model::KeptWithoutUpdate, state, parameters)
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

#A context of the first timestep of a selection, with a reward and a generator, which also samples the model of a selection
#per session
function first_context(model, parameters; reward=1.0, rng=Xoshiro(1))
    bundled = CognitiveModeling.bundle_parameters(model, parameters)
    return ModelContext(
        (; reward),
        CognitiveModeling.initialize_state(model, InitializationContext(bundled, rng)),
        CognitiveModeling.output_before_first_timestep(model),
        bundled,
        1,
        rng,
        EnvironmentStarts(),
    )
end

#A simulation of a model on rewards that don't depend on its choices, saving everything, with the initial timestep in front of each vector, so that element t + 1 is timestep t. With the means of the distributions of the models, nothing in it is random but the models that a selection samples
function simulate_on_fixed_rewards(
    model, cognitive_parameters; rewards=[1.0, 0.0, 1.0, 1.0, 0.0, 1.0], rng=Xoshiro(1)
)
    return with_initial_timestep(
        simulate_session(
            model,
            FixedObservationsEnvironment((; reward=rewards));
            who_starts=EnvironmentStarts(),
            n_steps=length(rewards),
            cognitive_parameters,
            environment_parameters=(;),
            action_map=NameMap(),
            rng,
            save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
        ),
    )
end

@testset "Selections of models" begin
    learner_and_reactive = (; learner=Baseline(Means()), reactive=WithoutStates(Means()))
    parameters_of_models = (;
        learner__learning_rate=0.3,
        learner__inverse_temperature=2.0,
        reactive__inverse_temperature=1.5,
    )
    with_probabilities(probabilities, parameters=parameters_of_models) =
        merge((; selection_probabilities=probabilities), parameters)
    #A selection per session and one per timestep, made with the same keywords
    forms = (
        ("per session", (models; keywords...) -> ModelSelection(models; keywords...)),
        (
            "per timestep",
            (models; keywords...) ->
                ModelSelection(models, SelectedPerTimestep(); keywords...),
        ),
    )

    @testset "A ModelSelection $form takes at least two models, each a cognitive model or an environment model" for (
            form, select
        ) in forms

        @test select(learner_and_reactive).models === learner_and_reactive
        @test select(learner_and_reactive) isa CognitiveModeling.AbstractTimestepModel
        @test !(select(learner_and_reactive) isa AbstractCognitiveModel)
        #Environment models are selected among in the same way
        environments = (;
            steady=BaselineEnvironment(Means()), other=BaselineEnvironment(ByHand())
        )
        @test select(environments).models === environments
        @test_throws "A ModelSelection takes at least two models, each under a name, as in ModelSelection((; learner = Learner(), guesser = Guesser())), but it was given 1." select((;
            learner=Baseline(Means())
        ),)
        @test_throws "A ModelSelection takes at least two models, each under a name, as in ModelSelection((; learner = Learner(), guesser = Guesser())), but it was given 0." select((;))
        @test_throws "The model guesser of a ModelSelection is a Float64, but each of its models must be a cognitive model or an environment model." select((;
            learner=Baseline(Means()), guesser=0.5
        ),)
        #The models are given under names
        @test_throws MethodError select((Baseline(Means()), WithoutStates(Means())))
    end

    @testset "The markers of a ModelSelection say when it selects its model and how a fit treats it, in any order" begin
        selection = ModelSelection(learner_and_reactive)
        @test selection.timing === SelectedPerSession()
        @test selection.fitting === MarginalizedFitting()
        for markers in (
            (SelectedPerTimestep(), SampledFitting()),
            (SampledFitting(), SelectedPerTimestep()),
        )
            selected = ModelSelection(learner_and_reactive, markers...)
            @test (selected.timing, selected.fitting) ===
                (SelectedPerTimestep(), SampledFitting())
        end
        @test ModelSelection(learner_and_reactive, SampledFitting()).timing ===
            SelectedPerSession()
        @test ModelSelection(learner_and_reactive, SelectedPerTimestep()).fitting ===
            MarginalizedFitting()
        #The defaults can be written out
        @test typeof(
            ModelSelection(
                learner_and_reactive, SelectedPerSession(), MarginalizedFitting()
            ),
        ) === typeof(selection)
        @test selection isa CognitiveModeling.SelectionWith{SelectedPerSession}
        @test selection isa
            CognitiveModeling.SelectionWith{SelectedPerSession,MarginalizedFitting}
        @test !(selection isa CognitiveModeling.SelectionWith{SelectedPerTimestep})
        @test_throws "A ModelSelection was given both SelectedPerSession() and SelectedPerTimestep(), but it takes at most one marker of when it selects its model, SelectedPerSession() or SelectedPerTimestep(), and one of how a fit treats the selected model, MarginalizedFitting() or SampledFitting()." ModelSelection(
            learner_and_reactive, SelectedPerSession(), SelectedPerTimestep()
        )
        @test_throws "A ModelSelection was given both SampledFitting() and SampledFitting()" ModelSelection(
            learner_and_reactive, SampledFitting(), SampledFitting()
        )
        @test_throws "A ModelSelection takes its models, in a NamedTuple, and then markers: SelectedPerSession() or SelectedPerTimestep() for when it selects its model, and MarginalizedFitting() or SampledFitting() for how a fit treats the selected model. It was given :per_timestep, of type Symbol." ModelSelection(
            learner_and_reactive, :per_timestep
        )
    end

    @testset "The models of a ModelSelection $form receive the same inputs and give the same outputs, or have a map" for (
            form, select
        ) in forms

        @test_throws "The models of a ModelSelection give the same outputs, but the model learner gives (:choice,) and the model other gives (:response,). Give one of them a map of its outputs, as in output_maps = (; other = NameMap(...)), which gives them the names of the other's." select(
            (; learner=RemembersWhatItReceived(), other=NamesThingsDifferently());
            input_maps=(; other=NameMap(:reward => :outcome)),
        )
        @test_throws "The models of a ModelSelection receive the same inputs, which are (:reward, :outcome) here, but the attributes of the model learner have (:reward,) as inputs. Give it a map of the inputs it receives, as in input_maps = (; learner = NameMap(...)), which selects them and gives them the model's names." select(
            (; learner=RemembersWhatItReceived(), other=NamesThingsDifferently());
            output_maps=(; other=NameMap(:response => :choice)),
        )
        @test_throws "The models of a ModelSelection receive the same inputs, which are (:reward,) here, but the attributes of the model guesser have () as inputs." select((;
            learner=RemembersWhatItReceived(), guesser=ChoosesWithoutInputs()
        ),)
        #With maps, the names of the selection are those of the models without one
        selected = select(
            (; learner=RemembersWhatItReceived(), other=NamesThingsDifferently());
            input_maps=(; other=NameMap(:reward => :outcome)),
            output_maps=(; other=NameMap(:response => :choice)),
        )
        @test CognitiveModeling.attribute_names(selected).inputs === (:reward,)
        @test CognitiveModeling.attribute_names(selected).outputs === (:choice,)
        @test selected.input_maps === (; other=NameMap(:reward => :outcome))
        @test selected.output_maps === (; other=NameMap(:response => :choice))
        #A model without inputs takes none of them, with a map that passes nothing on
        without_inputs = select(
            (; learner=RemembersWhatItReceived(), guesser=ChoosesWithoutInputs());
            input_maps=(; guesser=NameMap()),
        )
        @test CognitiveModeling.attribute_names(without_inputs).inputs === (:reward,)
    end

    @testset "The maps of a ModelSelection $form are NameMaps under the names of its models, which fit the names of their models" for (
            form, select
        ) in forms

        models = (; learner=RemembersWhatItReceived(), other=NamesThingsDifferently())
        @test_throws "The input_maps of a ModelSelection have a map under another, but its models are named (:learner, :other). A map is given under the name of the model whose names it maps." select(
            models; input_maps=(; another=NameMap(:reward => :outcome))
        )
        @test_throws "The output_maps of a ModelSelection have :response => :choice, of type Pair{Symbol, Symbol}, under other, but each of them must be a NameMap." select(
            models;
            input_maps=(; other=NameMap(:reward => :outcome)),
            output_maps=(; other=(:response => :choice)),
        )
        @test_throws "The map of the inputs of the model other of a ModelSelection gives the inputs (:result,), but the attributes of the model have (:outcome,) as inputs. A map must give exactly the inputs in the model's attributes." select(
            models;
            input_maps=(; other=NameMap(:reward => :result)),
            output_maps=(; other=NameMap(:response => :choice)),
        )
        @test_throws "The map of the outputs of the model first of a ModelSelection takes the outputs (:choice,), but the model gives (:choice, :confidence). A map must take every output of its model, since each is an output of the ModelSelection." select(
            (; first=GivesTwoOutputs(1), second=GivesTheSame(2));
            output_maps=(; first=NameMap(:choice)),
        )
    end

    @testset "The models of a ModelSelection $form are checked as submodels are" for (
            form, select
        ) in forms
        #The name of a model is the name of its parameters and its state, so it differs from the names of the selection
        @test_throws "A ModelSelection of the models reward and other has a submodel named :reward, which is also one of its own names in attribute_names." select((;
            reward=Baseline(Means()), other=WithoutStates(Means())
        ),)
        @test_throws "A ModelSelection of the models selected_model and other has a submodel named :selected_model, which is also one of its own names in attribute_names." select((;
            selected_model=Baseline(Means()), other=WithoutStates(Means())
        ),)
        @test_throws "A ModelSelection of the models invalid_models and other has a submodel named :invalid_models, which is also one of its own names in attribute_names." select((;
            invalid_models=Baseline(Means()), other=WithoutStates(Means())
        ),)
        #A selection can be one of the models, with its parameters under both names
        nested = select((;
            both=ModelSelection(learner_and_reactive, SelectedPerTimestep()),
            same=GivesTheSame(1),
        ))
        @test CognitiveModeling.get_parameter_names(nested) === (
            :selection_probabilities,
            :both__selection_probabilities,
            :both__learner__learning_rate,
            :both__learner__inverse_temperature,
            :both__reactive__inverse_temperature,
            :same__bonus,
        )
        #A selection per session which a fit sums out can be a model of a selection per session, whose outputs on every timestep come from it when it is selected, but not of a selection per timestep
        with_summed_out_per_session() =
            select((; both=ModelSelection(learner_and_reactive), same=GivesTheSame(1)))
        if form == "per session"
            @test with_summed_out_per_session() isa ModelSelection
        else
            @test_throws "The model both of a ModelSelection per timestep is a ModelSelection per session whose selected model a fit sums out, which updates the probabilities of its models with the outputs of every timestep, but the outputs of each timestep of a selection per timestep can come from any of its models. Give it SampledFitting(), make the outer ModelSelection one per session, or give its models to the outer ModelSelection." with_summed_out_per_session()
        end
        @test select((;
            both=ModelSelection(learner_and_reactive, SampledFitting()),
            same=GivesTheSame(1),
        )) isa ModelSelection
    end

    @testset "The inputs and the outputs of a ModelSelection $form have the domains that its models give them, which agree" for (
            form, select
        ) in forms

        rewards = Domain(; lower=0, upper=1)
        choices = Domain(; possible_values=(1, 2))
        #A model that gives no domain leaves it to the others
        selected = select((;
            first=HasDomainsOfData((; reward=rewards), (; choice=choices)),
            second=HasDomainsOfData((;), (; choice=choices)),
            third=HasDomainsOfData((;), (;)),
        ))
        @test CognitiveModeling.input_domains(selected) === (; reward=rewards)
        @test CognitiveModeling.output_domains(selected) === (; choice=choices)
        @test CognitiveModeling.input_domains(select(learner_and_reactive)) === (;)
        @test CognitiveModeling.output_domains(select(learner_and_reactive)) === (;)
        #The selected model is the number of one of the models
        @test CognitiveModeling.state_domains(select(learner_and_reactive)) ===
            (; selected_model=Domain(; possible_values=1:2))
        #Read with those of its models, which have none
        @test CognitiveModeling.get_state_domains(select(learner_and_reactive)) ===
            (; selected_model=Domain(; possible_values=1:2))
        @test_throws "The models first and second of a ModelSelection of the models first and second give the output choice different domains, Domain(; possible_values = (1, 2)) and Domain(; possible_values = (0, 1)), but each output has the same domain in every model." select((;
            first=HasDomainsOfData((;), (; choice=choices)),
            second=HasDomainsOfData((;), (; choice=Domain(; possible_values=(0, 1)))),
        ),)
        @test_throws "The models first and second of a ModelSelection of the models first and second give the input reward different domains, Domain(; lower = 0, upper = 1) and Domain(; lower = 0), but each input has the same domain in every model." select((;
            first=HasDomainsOfData((; reward=rewards), (;)),
            second=HasDomainsOfData((; reward=Domain(; lower=0)), (;)),
        ),)
        @test_throws "The output domains of the model second of a ModelSelection of the models first and second are a Vector{Int64}, but they must be a NamedTuple with a Domain under the name of each output that has one." select((;
            first=HasDomainsOfData((;), (;)), second=HasDomainsOfData((;), [1, 2])
        ),)
    end

    @testset "A ModelSelection $form is checked as any model when it is made and when it is first used, with its models, each against its own names" for (
            form, select
        ) in forms

        #A domain of one of its models under a name that the model doesn't have is an error when the selection is made
        with_misnamed_domain() = select((;
            first=HasDomainsOfData((; cue=Domain()), (;)),
            second=HasDomainsOfData((;), (;)),
        ))
        @test_throws "input_domains of a cognitive model of type HasDomainsOfData" with_misnamed_domain()
        @test_throws "has domains for (:cue,), but the inputs in its attributes are (:reward,)." with_misnamed_domain()

        #The domains of the inputs and the outputs of the selection itself are those that it works out from its models when it is made, so the check of a model that is first used leaves them out
        selected = select((;
            first=HasDomainsOfData((; reward=Domain(; lower=0, upper=1)), (;)),
            second=HasDomainsOfData((;), (;)),
        ))
        @test CognitiveModeling.check_input_and_output_domain_names(selected) === nothing
        @test CognitiveModeling.check_model(selected) === nothing

        #The check is decided when the code is compiled, as for any model, and allocates nothing itself: at most the vector of the default probabilities of the selection, when the compiler keeps it, as it does when the tests run with coverage
        CognitiveModeling.check_model(selected)
        CognitiveModeling.default_parameters(selected)
        allocated_by_defaults = @allocated CognitiveModeling.default_parameters(selected)
        @test (@allocated CognitiveModeling.check_model(selected)) <= allocated_by_defaults
        @test @inferred(CognitiveModeling.check_model(selected)) === nothing
    end

    @testset "A ModelSelection $form has the selection probabilities as its own parameter, equal by default, and the selected model, the posterior and the invalid models as its own states" for (
            form, select
        ) in forms

        selection = select(learner_and_reactive)
        @test @inferred(CognitiveModeling.attribute_names(selection)) === ModelAttributes(;
            parameters=:selection_probabilities,
            states=(:selected_model, :log_model_selection_posterior, :invalid_models),
            inputs=:reward,
            outputs=:choice,
        )
        attributes = @inferred CognitiveModeling.get_attribute_names(selection)
        @test attributes.parameters === (
            :selection_probabilities,
            :learner__learning_rate,
            :learner__inverse_temperature,
            :reactive__inverse_temperature,
        )
        #The state has the state of each model that has one, under the model's name
        @test attributes.states ===
            (:selected_model, :log_model_selection_posterior, :invalid_models, :learner)
        @test attributes.inputs === (:reward,) && attributes.outputs === (:choice,)
        @test CognitiveModeling.submodels(selection) === learner_and_reactive
        @test CognitiveModeling.uses_submodel_prefixes(selection)
        @test CognitiveModeling.continuous_parameter_names(selection) ===
            attributes.parameters
        @test CognitiveModeling.discrete_parameter_names(selection) === ()
        #Every model is as probable as every other by default
        @test CognitiveModeling.get_default_parameters(selection) ==
            (; selection_probabilities=[0.5, 0.5])
        three_models = select((;
            first=GivesTheSame(1), second=GivesTheSame(2), third=GivesTheSame(3)
        ))
        @test CognitiveModeling.get_default_parameters(three_models).selection_probabilities ≈
            fill(1 / 3, 3)
        @test CognitiveModeling.get_parameter_names(
            three_models; with_default_parameters=false
        ) === ()
        parameters = with_probabilities([0.7, 0.3])
        bundled = @inferred CognitiveModeling.bundle_parameters(selection, parameters)
        @test bundled == (;
            selection_probabilities=[0.7, 0.3],
            learner=(; learning_rate=0.3, inverse_temperature=2.0),
            reactive=(; inverse_temperature=1.5),
        )
        #The defaults of the models are read under their names
        with_defaults = select((; first=GivesTheSame(1), second=GivesTheSame(2)))
        @test CognitiveModeling.get_default_parameters(with_defaults) ==
            (; selection_probabilities=[0.5, 0.5], first__bonus=0.0, second__bonus=0.0)
    end

    @testset "The selection probabilities of a ModelSelection $form are a probability for each model, which sum to 1, of which some can be 0" for (
            form, select
        ) in forms

        selection = select(learner_and_reactive)
        domain = CognitiveModeling.get_parameter_domains(selection).selection_probabilities
        @test domain.type === AbstractVector{Real}
        @test (domain.lower, domain.upper) === (0, 1)
        for probabilities in ([0.7, 0.3], [1, 0], [0.0, 1.0])
            @test CognitiveModeling.check_parameters_in_domains(
                selection, with_probabilities(probabilities)
            ) === nothing
        end
        @test_throws "The parameter selection_probabilities of a ModelSelection of the models learner and reactive is [0.7, 0.4], which doesn't satisfy the constraint a probability for each of the 2 models, which sum to 1 of its domain." CognitiveModeling.check_parameters_in_domains(
            selection, with_probabilities([0.7, 0.4])
        )
        for probabilities in ([0.2, 0.3, 0.5], [1.2, -0.2], 0.5)
            @test_throws ParameterDomainError CognitiveModeling.check_parameters_in_domains(
                selection, with_probabilities(probabilities)
            )
        end
        #Without the check of the domains, the probabilities still need one for each model, when a selection per session samples its model and when a selection per timestep does
        @test_throws "The parameter selection_probabilities of a ModelSelection has 3 probabilities, but it has a probability for each of its 2 models, in their order." CognitiveModeling.timestep_model(
            selection, first_context(selection, with_probabilities([0.2, 0.3, 0.5]))
        )
    end

    @testset "A ModelSelection $form with all the probability on one model simulates as that model alone" for (
            form, select
        ) in forms

        selection = select(learner_and_reactive)
        learner_alone = simulate_on_fixed_rewards(
            Baseline(Means()), (; learning_rate=0.3, inverse_temperature=2.0)
        )
        reactive_alone = simulate_on_fixed_rewards(
            WithoutStates(Means()), (; inverse_temperature=1.5)
        )
        @test learner_alone.actions != reactive_alone.actions
        for (probabilities, index, alone) in (
            ([1.0, 0.0], 1, learner_alone),
            ([0.0, 1.0], 2, reactive_alone),
            ([1, 0], 1, learner_alone),
            ([0, 1], 2, reactive_alone),
        )
            simulation = simulate_on_fixed_rewards(
                selection, with_probabilities(probabilities)
            )
            @test simulation.actions == alone.actions

            #Every model runs on every timestep, so the learner learns also when its choices aren't used, and the state has the number of the sampled model, and no posterior, which only a fit has
            @test [state.learner for state in simulation.states[2:end]] == learner_alone.states[2:end]
            @test all(state -> state.selected_model === index, simulation.states[2:end])
            @test all(
                state -> state.log_model_selection_posterior === NoValue(),
                simulation.states,
            )
        end
        @test simulate_on_fixed_rewards(selection, with_probabilities([1.0, 0.0])).submodel_states.cognitive_model ===
            (; learner=(;))
    end

    @testset "A ModelSelection per session samples its model when it initializes, from the generator of its context" begin
        selection = ModelSelection(learner_and_reactive)
        @test CognitiveModeling.is_stochastic_at_initialization(selection)
        @test CognitiveModeling.is_stochastic_at_initialization(
            ModelSelection(learner_and_reactive, SampledFitting())
        )
        @test !CognitiveModeling.is_stochastic(selection)
        @test CognitiveModeling.is_stochastic(
            ModelSelection((;
                learner=Baseline(ByHand()), noisy=SamplingWithinTimestep(ByHand())
            )),
        )
        bundled = CognitiveModeling.bundle_parameters(
            selection, with_probabilities([0.3, 0.7])
        )
        one_sample(rng) = CognitiveModeling.initialize_state(
            selection, InitializationContext(bundled, rng)
        )
        @test one_sample(Xoshiro(1)) === merge(
            (;
                selected_model=one_sample(Xoshiro(1)).selected_model,
                log_model_selection_posterior=NoValue(),
                invalid_models=(; learner=0, reactive=0),
            ),
            (; learner=(; expected_reward=0.5)),
        )
        #The same samples by hand: the first model when a uniform number is below its probability
        sampled = [one_sample(Xoshiro(seed)).selected_model for seed in 1:200]
        @test sampled == [rand(Xoshiro(seed)) < 0.3 ? 1 : 2 for seed in 1:200]
        @test 40 < count(==(1), sampled) < 80
        #A simulation is the same with the same generator, and keeps the model for the whole session
        simulation(seed) = simulate_on_fixed_rewards(
            selection, with_probabilities([0.5, 0.5]); rng=Xoshiro(seed)
        )
        @test simulation(4).actions == simulation(4).actions
        @test length(unique(state.selected_model for state in simulation(4).states)) == 1
        @test length(
            unique(first(simulation(seed).states).selected_model for seed in 1:20)
        ) == 2
        #An instantiated selection samples it from the generator it is given, and from its default probabilities when it isn't given them
        agent(seed) = InstantiatedModel(selection, parameters_of_models; rng=Xoshiro(seed))
        with_equal_probabilities = CognitiveModeling.bundle_parameters(
            selection, with_probabilities([0.5, 0.5])
        )
        for seed in 1:10
            @test agent(seed).state === CognitiveModeling.initialize_state(
                selection, InitializationContext(with_equal_probabilities, Xoshiro(seed))
            )
        end
    end

    @testset "A simulated ModelSelection per timestep samples the model of each timestep with the probabilities, and gives every output of the timestep from it" begin
        selection = ModelSelection(
            (; first=GivesTwoOutputs(1), second=GivesTwoOutputs(2)), SelectedPerTimestep()
        )
        @test CognitiveModeling.is_stochastic(selection)
        @test !CognitiveModeling.is_stochastic_at_initialization(selection)
        #unless one of its models is, such as a selection per session
        @test CognitiveModeling.is_stochastic_at_initialization(
            ModelSelection(
                (;
                    learner=Baseline(ByHand()),
                    started=ModelSelection(learner_and_reactive, SampledFitting()),
                ),
                SelectedPerTimestep(),
            ),
        )
        parameters = (; selection_probabilities=[0.3, 0.7])
        rng = Xoshiro(3)
        outputs = map(1:200) do _
            output = CognitiveModeling.timestep_model(
                selection, first_context(selection, parameters; rng)
            )
            return (;
                values=map(distribution -> distribution.value, output.output_distribution),
                selected_model=output.new_state.selected_model,
            )
        end
        #The same samples by hand: the first model when a uniform number is below its probability
        by_hand = Xoshiro(3)
        sampled = [rand(by_hand) < 0.3 ? 1 : 2 for _ in 1:200]
        @test [output.values.choice for output in outputs] == sampled
        @test [output.selected_model for output in outputs] == sampled
        @test 40 < count(==(1), sampled) < 80
        #The choice and the confidence of a timestep are those of the same model
        @test all(output -> output.values.confidence == output.values.choice / 10, outputs)
        #A simulation runs it with several outputs, and no model is selected before the first timestep
        simulation = simulate_on_fixed_rewards(
            selection, parameters; rewards=zeros(20), rng=Xoshiro(3)
        )
        @test all(
            action -> action.confidence == action.choice / 10, simulation.actions[2:end]
        )
        @test Set(action.choice for action in simulation.actions[2:end]) == Set((1, 2))
        @test first(simulation.states) === (;
            selected_model=NoInitialValue(),
            log_model_selection_posterior=NoValue(),
            invalid_models=(; first=0, second=0),
        )
        @test [state.selected_model for state in simulation.states[2:end]] == [action.choice for action in simulation.actions[2:end]]
    end

    @testset "A simulated ModelSelection $form leaves out the outputs that its selected model leaves out, as a selection of models which give NoValue for them" for (
        form, timing
    ) in (
        ("per session", SelectedPerSession()), ("per timestep", SelectedPerTimestep())
    )

        #A model which leaves out both its choice and its other outputs with one flag, one with a flag for two of its outputs, and one that always gives them
        many_attributes = ManyAttributes(ByHand())
        models = (;
            together=LeavesOutputsOut(many_attributes, 2),
            separately=LeavesOutputsOut(many_attributes, (; choice=3, confidence=2)),
            never=many_attributes,
        )
        parameters = merge(
            (; selection_probabilities=[0.4, 0.4, 0.2]),
            NamedTuple(
                Symbol(name, :__, parameter) => value for name in keys(models) for
                (parameter, value) in
                pairs((; learning_rate=0.3, inverse_temperature=2.0, noise=0.2))
            ),
        )
        simulate_selection(models; keywords...) = simulate_session(
            ModelSelection(models, timing),
            ManyAttributesEnvironment(ByHand());
            n_steps=12,
            cognitive_parameters=parameters,
            environment_parameters=(; reward_probability=0.8, noise=0.2, bonus_size=0.5),
            who_starts=EnvironmentStarts(),
            save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
            keywords...,
        )
        selected_models = Set{Int}()
        for seed in 1:10
            simulation = simulate_selection(models; rng=Xoshiro(seed))
            with_no_value = simulate_selection(
                map(GivesNoValueInstead, models); rng=Xoshiro(seed)
            )
            for trajectory in (:observations, :actions, :action_distributions)
                @test isequal(
                    collect(getproperty(simulation, trajectory)),
                    collect(getproperty(with_no_value, trajectory)),
                )
            end

            #What the model that was selected leaves out is NoValue, and everything else is given
            for (t, state) in enumerate(simulation.states)
                push!(selected_models, state.selected_model)
                left_out = (
                    iseven(t) ? (:choice, :confidence, :report) : (),
                    (
                        (iszero(t % 3) ? (:choice,) : ())...,
                        (iseven(t) ? (:confidence,) : ())...,
                    ),
                    (),
                )[state.selected_model]
                @test all(
                    ((name, value),) -> (value === NoValue()) == (name in left_out),
                    pairs(simulation.actions[t]),
                )
            end
        end
        @test selected_models == Set(1:3)

        #A timestep gives flags of one type whichever model is selected
        selection = ModelSelection(models, timing)
        context = first_context(selection, parameters)
        with_every_input = ModelContext(
            (; reward=1.0, cue=0.2, bonus=0.0),
            context.previous_state,
            context.previous_output,
            context.parameters,
            context.timestep_size,
            context.rng,
            context.who_starts,
        )
        @test CognitiveModeling.timestep_model(selection, with_every_input).no_output ===
            (; choice=false, confidence=false, report=false)
    end

    @testset "A ModelSelection per session gives the outputs of the model in its state" begin
        three_models = ModelSelection((;
            first=GivesTheSame(1), second=GivesTheSame(2), third=GivesTheSame(3)
        ))
        parameters = (;
            selection_probabilities=[0.0, 0.0, 1.0],
            first__bonus=0.0,
            second__bonus=0.0,
            third__bonus=0.0,
        )
        context = first_context(three_models, parameters)
        @test context.previous_state.selected_model === 3
        output = CognitiveModeling.timestep_model(three_models, context)
        @test output.output_distribution === (; choice=Deterministic(3))
        @test output.new_state === (;
            selected_model=3,
            log_model_selection_posterior=NoValue(),
            invalid_models=(; first=0, second=0, third=0),
            first=(; n_timesteps=1),
            second=(; n_timesteps=1),
            third=(; n_timesteps=1),
        )
        #A state that doesn't have the number of a model, as the state of a fit which sums the selected model out, is an informative error
        with_state(selected_model) = ModelContext(
            context.input,
            merge(context.previous_state, (; selected_model)),
            context.previous_output,
            context.parameters,
            1,
            Xoshiro(1),
            EnvironmentStarts(),
        )
        @test CognitiveModeling.timestep_model(three_models, with_state(2.0)).output_distribution ===
            (; choice=Deterministic(2))
        for selected_model in (4, 1.5, :first, NoValue())
            @test_throws "The state selected_model of a ModelSelection is $(repr(selected_model)), but it must be the number of one of its 3 models, in their order, from 1 to 3. A simulation samples it when the session starts, and the state of a fit which sums the selected model out has none." CognitiveModeling.timestep_model(
                three_models, with_state(selected_model)
            )
        end
    end

    @testset "A timestep of a ModelSelection $form is inferred when its models give outputs of one type" for (
            form, select
        ) in forms

        selection = select(learner_and_reactive)
        context = first_context(selection, with_probabilities([0.3, 0.7]))
        @test @inferred(CognitiveModeling.timestep_model(selection, context)) isa
            ModelOutput
    end

    @testset "Each model of a ModelSelection $form receives the inputs and the previous output of the selection, under its own names" for (
            form, select
        ) in forms

        selection = select(
            (;
                remembers=RemembersWhatItReceived(),
                same=GivesTheSame(7),
                other=NamesThingsDifferently(),
            );
            input_maps=(; other=NameMap(:reward => :outcome)),
            output_maps=(; other=NameMap(:response => :choice)),
        )
        simulation = simulate_on_fixed_rewards(
            selection,
            (; selection_probabilities=[0.0, 1.0, 0.0], same__bonus=0.0);
            rewards=[1.0, 0.0],
        )
        #The second model gives the choice, which every model receives as the previous choice on the next timestep
        @test simulation.actions[2:3] == [(; choice=7), (; choice=7)]
        @test simulation.states[2].remembers ===
            (; last_reward=1.0, previous_choice=NoInitialValue())
        @test simulation.states[3].remembers === (; last_reward=0.0, previous_choice=7)
        @test simulation.states[2].other ===
            (; last_outcome=1.0, previous_response=NoInitialValue())
        @test simulation.states[3].other === (; last_outcome=0.0, previous_response=7)
        @test simulation.states[3].same === (; n_timesteps=2)

        #A model without inputs receives none
        without_inputs = select(
            (; same=GivesTheSame(7), guesser=ChoosesWithoutInputs());
            input_maps=(; guesser=NameMap()),
        )
        output = CognitiveModeling.timestep_model(
            without_inputs,
            first_context(
                without_inputs, (; selection_probabilities=[1.0, 0.0], same__bonus=0.0)
            ),
        )
        @test output.new_state.guesser === (; n_inputs=0)
    end

    @testset "A model of a ModelSelection $form that gives other outputs than its attributes say is an informative error" for (
            form, select
        ) in forms
        #The model with other names gives a response, where the map says that it gives a choice
        selection = select(
            (; same=GivesTheSame(7), other=NamesThingsDifferently());
            input_maps=(; other=NameMap(:reward => :outcome)),
            output_maps=(; other=NameMap(:response => :choice)),
        )
        @test CognitiveModeling.outputs_in_names_of_selection(
            selection, Val(:other), (; response=Deterministic(5))
        ) === (; choice=Deterministic(5))
        @test_throws "The model same of a ModelSelection of the models same and other gave the outputs (:choice, :extra) on a timestep, which aren't the outputs in its attributes." CognitiveModeling.outputs_in_names_of_selection(
            selection, Val(:same), (; choice=Deterministic(7), extra=Deterministic(1))
        )
    end

    @testset "The parameters of a ModelSelection are valid when those of the selected model are, for a whole session or on a timestep" begin
        models = (; same=GivesTheSame(1), other=StopsAndTurnsInvalid())
        parameters_of_these = (;
            same__bonus=0.0, other__n_until_stopping=3, other__n_while_valid=0
        )
        function output_of(selection, probabilities, parameters=parameters_of_these)
            return CognitiveModeling.timestep_model(
                selection,
                first_context(selection, with_probabilities(probabilities, parameters)),
            )
        end
        #The second model's parameters are invalid from the first timestep on, which matters only when it is selected. Since only one of the models gives ValidByDefault, the selection gives a Bool whichever is selected
        @test output_of(selection_that_warns(models), [1.0, 0.0]).parameters_valid === true
        @test output_of(selection_that_warns(models), [0.0, 1.0]).parameters_valid === false
        @test output_of(selection_that_warns(models, SelectedPerTimestep()), [1.0, 0.0]).parameters_valid ===
            true
        @test output_of(selection_that_warns(models, SelectedPerTimestep()), [0.0, 1.0]).parameters_valid ===
            false
        #Models whose parameters are always valid and which have no stopping criterion are never ruled out, and a selection of them leaves it at that, in both timings
        always_valid = (; same=GivesTheSame(1), another=GivesTheSame(2))
        parameters_of_always_valid = (; same__bonus=0.0, another__bonus=0.0)
        for timing in (SelectedPerSession(), SelectedPerTimestep())
            @test output_of(
                ModelSelection(always_valid, timing), [0.5, 0.5], parameters_of_always_valid
            ).parameters_valid === ValidByDefault()
        end
        #Each model's flag, from whether its parameters are valid, whether it was ruled out and its criterion
        valid_unless_ruled_out = CognitiveModeling.valid_unless_ruled_out
        @test valid_unless_ruled_out(ValidByDefault(), true, NoStoppingCriterion()) ===
            ValidByDefault()
        @test valid_unless_ruled_out(ValidByDefault(), true, false) === false
        @test valid_unless_ruled_out(ValidByDefault(), false, false) === true
        @test valid_unless_ruled_out(true, true, NoStoppingCriterion()) === false
        #The flag of the selected model has one type whichever is selected
        selected_flag = CognitiveModeling.parameters_valid_of_selected_model
        @test selected_flag((ValidByDefault(), ValidByDefault()), 2) === ValidByDefault()
        @test selected_flag((ValidByDefault(), false), 1) === true
        @test selected_flag((ValidByDefault(), false), 2) === false
        @test @inferred(selected_flag((ValidByDefault(), false), 1)) === true
        #With a selected model that a compiler traces, the flag of each model is selected with ifelse
        @test selected_flag((ValidByDefault(), ValidByDefault()), TracedIndexStandIn(2)) ===
            ValidByDefault()
        @test selected_flag((ValidByDefault(), false), TracedIndexStandIn(1)) === true
        @test selected_flag((ValidByDefault(), false), TracedIndexStandIn(2)) === false
        #And so is the stopping criterion of the selected model
        selected_criterion = CognitiveModeling.stopping_criterion_of_selected_model
        @test selected_criterion(
            (NoStoppingCriterion(), NoStoppingCriterion()), TracedIndexStandIn(2)
        ) === NoStoppingCriterion()
        @test selected_criterion((NoStoppingCriterion(), true), TracedIndexStandIn(1)) ===
            false
        @test selected_criterion((NoStoppingCriterion(), true), TracedIndexStandIn(2)) ===
            true
    end

    @testset "A model of a ModelSelection whose parameters turn invalid is ruled out for the rest of the session, and keeps the state it had before they did" begin
        models = (; same=GivesTheSame(1), invalid=InvalidWithoutReward())
        parameters = (; selection_probabilities=[1.0, 0.0], same__bonus=0.0)
        rewards = [1.0, 1.0, 0.0, 1.0, 1.0, 1.0]

        #Per session, the model that isn't selected turns invalid on the third timestep, which has no reward, and keeps the count of timesteps from before it, while the simulation goes on
        per_session = simulate_on_fixed_rewards(ModelSelection(models), parameters; rewards)
        @test per_session.n_timesteps == 6
        @test [state.invalid.n_timesteps for state in per_session.states] == [0, 1, 2, 2, 2, 2, 2]
        @test [state.same.n_timesteps for state in per_session.states] == 0:6
        @test [state.invalid_models for state in per_session.states] == [
            fill((; same=0, invalid=0), 3)
            fill((; same=0, invalid=1), 4)
        ]

        #Per timestep, the simulation stops on the first timestep after the third where the model is sampled, although its parameters are valid on that timestep on their own. The samples by hand: the first model when a uniform number is below its probability
        per_timestep = ModelSelection(models, SelectedPerTimestep())
        samples = let rng = Xoshiro(5)
            [rand(rng) < 0.5 ? 1 : 2 for _ in 1:4]
        end
        @test samples == [2, 2, 1, 2]
        simulation = @test_logs (
            :warn, r"on timestep 4, so the simulation stopped after timestep 3"
        ) simulate_on_fixed_rewards(
            per_timestep,
            merge(parameters, (; selection_probabilities=[0.5, 0.5]));
            rewards,
            rng=Xoshiro(5),
        )
        @test simulation.n_timesteps == 3
        @test [state.selected_model for state in simulation.states[2:end]] == samples[1:3]
        @test last(simulation.states).invalid_models === (; same=0, invalid=1)
        @test last(simulation.states).invalid === (; n_timesteps=2)

        #The rule is read from the state: the model's parameters are valid on a timestep with a reward, unless they turned invalid before, and the state keeps its type
        context = first_context(
            per_timestep, merge(parameters, (; selection_probabilities=[0.0, 1.0]))
        )
        ruled_out = ModelContext(
            context.input,
            merge(context.previous_state, (; invalid_models=(; same=0, invalid=1))),
            context.previous_output,
            context.parameters,
            1,
            Xoshiro(1),
            EnvironmentStarts(),
        )
        valid_output = CognitiveModeling.timestep_model(per_timestep, context)
        ruled_out_output = CognitiveModeling.timestep_model(per_timestep, ruled_out)
        @test valid_output.parameters_valid === true
        @test ruled_out_output.parameters_valid === false
        @test ruled_out_output.new_state.invalid === (; n_timesteps=0)
        @test typeof(ruled_out_output.new_state) === typeof(valid_output.new_state)
    end

    @testset "A model of a ModelSelection gives what invalid_timestep gives from the timestep after the selection has ruled it out, and runs its update on the timesteps before and on the first" begin
        models = (; same=GivesTheSame(1), kept=KeptWithoutUpdate())
        #The selection only selects the model that gives the same
        parameters = (;
            selection_probabilities=[1.0, 0.0], same__bonus=0.0, kept__n_until_stopping=10
        )
        #How many updates and timesteps with invalid_timestep a simulation runs, and the counts of timesteps of the kept model in its states
        function counted(selection, parameters; rewards)
            UPDATES_AND_INVALID_TIMESTEPS[] = (0, 0)
            simulation = simulate_on_fixed_rewards(selection, parameters; rewards)
            return (;
                counts=UPDATES_AND_INVALID_TIMESTEPS[],
                n_timesteps=simulation.n_timesteps,
                kept=[state.kept.n_timesteps for state in simulation.states],
            )
        end
        @testset "$form" for (form, selection) in (
            ("per session", ModelSelection(models)),
            ("per timestep", ModelSelection(models, SelectedPerTimestep())),
        )
            #Parameters that turn invalid on the third of six timesteps, which has no reward: the update runs on the first three, and invalid_timestep on the three after
            @test counted(selection, parameters; rewards=[1.0, 1.0, 0.0, 1.0, 1.0, 1.0]) ==
                (; counts=(3, 3), n_timesteps=6, kept=[0, 1, 2, 2, 2, 2, 2])

            #A stopping criterion met after the second timestep: the update runs on the first two, and invalid_timestep on the four after
            @test counted(
                selection, merge(parameters, (; kept__n_until_stopping=2)); rewards=ones(6)
            ) == (; counts=(2, 4), n_timesteps=6, kept=[0, 1, 2, 2, 2, 2, 2])

            #A stopping criterion met before the first timestep: the update runs on the first, whose state the selection doesn't keep, and invalid_timestep on the five after
            @test counted(
                selection, merge(parameters, (; kept__n_until_stopping=0)); rewards=ones(6)
            ) == (; counts=(1, 5), n_timesteps=6, kept=[0, 0, 0, 0, 0, 0, 0])

            #The timestep of the selection has one inferred type when the model gives what invalid_timestep gives, which has the types of its update, and the selection keeps its state
            context = first_context(selection, parameters)
            later = ModelContext(
                context.input,
                merge(
                    context.previous_state,
                    (; invalid_models=(; same=0, kept=1), kept=(; n_timesteps=2)),
                ),
                (; choice=1),
                context.parameters,
                1,
                Xoshiro(1),
                EnvironmentStarts(),
            )
            UPDATES_AND_INVALID_TIMESTEPS[] = (0, 0)
            output = @inferred CognitiveModeling.timestep_model(selection, later)
            @test UPDATES_AND_INVALID_TIMESTEPS[] == (0, 1)
            @test output.new_state.kept === (; n_timesteps=2)
        end
    end

    @testset "A selection per timestep that is a model of another is ruled out only when every one of its models is, so that its sample of a model that is ruled out, on a timestep where the other selection doesn't select it, leaves it to be selected later" begin
        #The inner selection's second model has valid parameters only on a timestep with a reward, so it is ruled out from the second timestep on
        inner = ModelSelection(
            (; valid=GivesTheSame(1), without_reward=InvalidWithoutReward()),
            SelectedPerTimestep(),
        )
        outer = ModelSelection((; inner, other=GivesTheSame(3)), SelectedPerTimestep())
        parameters = (;
            selection_probabilities=[0.5, 0.5],
            inner__selection_probabilities=[0.5, 0.5],
            inner__valid__bonus=0.0,
            other__bonus=0.0,
        )

        #The samples by hand, the inner selection's and then the outer one's on each timestep, each the first model when a uniform number is below its probability: on the third timestep the inner selection samples the model that is ruled out while the outer one selects the other model, and on the fourth the outer one selects the inner one, which samples the valid model
        samples = let rng = Xoshiro(26)
            [(rand(rng) < 0.5 ? 1 : 2, rand(rng) < 0.5 ? 1 : 2) for _ in 1:8]
        end
        @test samples == [(2, 2), (1, 2), (2, 2), (1, 1), (1, 2), (2, 2), (1, 2), (1, 2)]
        simulation = @test_nowarn simulate_on_fixed_rewards(
            outer,
            parameters;
            rewards=[1.0, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0],
            rng=Xoshiro(26),
        )
        @test simulation.n_timesteps == 8
        @test [state.selected_model for state in simulation.states[2:end]] == last.(samples)
        @test [state.inner.selected_model for state in simulation.states[2:end]] == first.(samples)
        #The actions start with timestep 0, so the fourth timestep's is the fifth
        @test simulation.actions[5].choice == 1
        @test all(state -> state.invalid_models.inner == 0, simulation.states)
        @test [state.inner.invalid_models.without_reward for state in simulation.states] == [0, 0, 1, 1, 1, 1, 1, 1, 1]

        #Once every one of its models is ruled out, so is the inner selection, and the outer one keeps the state that the inner one gives, in which it keeps the states of its own models
        all_invalid = ModelSelection(
            (; one=InvalidWithoutReward(), two=InvalidWithoutReward()),
            SelectedPerTimestep(),
        )
        never_selected = ModelSelection(
            (; inner=all_invalid, other=GivesTheSame(3)), SelectedPerTimestep()
        )
        simulation = simulate_on_fixed_rewards(
            never_selected,
            (;
                selection_probabilities=[0.0, 1.0],
                inner__selection_probabilities=[0.5, 0.5],
                other__bonus=0.0,
            );
            rewards=[1.0, 0.0, 1.0, 1.0],
        )
        @test simulation.n_timesteps == 4
        @test [state.invalid_models.inner for state in simulation.states] == [0, 0, 1, 1, 1]
        @test all(
            state -> state.inner.invalid_models === (; one=1, two=1),
            simulation.states[3:end],
        )
        @test [state.inner.one.n_timesteps for state in simulation.states] == [0, 1, 1, 1, 1]
    end

    @testset "The state that a ModelSelection keeps for a model that is ruled out has the types of the state the model gave, through NamedTuples, tuples and arrays" begin
        keep(invalid, previous, new) =
            CognitiveModeling.state_value_kept(invalid, previous, new)
        previous = (; count=1, values=[0.5, 0.25], pair=(1.0, :a), marker=nothing)
        new = (; count=2, values=[0.75, 0.5], pair=(2.0, :b), marker=7)
        @test keep(false, previous, new) === new
        @test keep(true, previous, new) ==
            (; count=1, values=[0.5, 0.25], pair=(1.0, :a), marker=7)
        #A number before the first timestep takes the type of the new one, and a value of another kind keeps the new one
        @test keep(true, (; value=1), (; value=2.5)) === (; value=1.0)
        @test keep(true, (; value=[1, 2]), (; value=[2.5, 3.5])).value == [1.0, 2.0]
        @test keep(true, (; value=[1, 2]), (; value=[2.5, 3.5])).value isa Vector{Float64}
        @test keep(true, (; value=2.5), (; value=1)) === (; value=1)
        @test keep(true, (; value=NoInitialValue()), (; value=3)) === (; value=3)
        @test keep(true, (; a=1), (; b=2)) === (; b=2)
        @test @inferred(keep(true, (; value=1), (; value=2.5))) === (; value=1.0)
    end

    @testset "A ModelSelection per session stops when the selected model does, or when every one of its models does when none is selected, and one per timestep when every one of them does" begin
        models = (; same=GivesTheSame(1), other=StopsAndTurnsInvalid())
        parameters_of_these = (;
            same__bonus=0.0, other__n_until_stopping=3, other__n_while_valid=10
        )
        per_session = selection_that_warns(models)
        per_timestep = selection_that_warns(models, SelectedPerTimestep())
        bundled = CognitiveModeling.bundle_parameters(
            per_session, with_probabilities([1.0, 0.0], parameters_of_these)
        )
        state_after(n_timesteps, selected_model) = (;
            selected_model,
            log_model_selection_posterior=NoValue(),
            invalid_models=(; same=0, other=0),
            same=(; n_timesteps),
            other=(; n_timesteps),
        )
        #With a selected model, the criterion is whether that of the selected model is met, a Bool also for the model without one, and also when a compiler traces the number of the selected model. The model that gives the same choice never stops, so a selection without a selected model has no criterion
        for (selected_model, after_two, after_three) in (
            (1, false, false),
            (2, false, true),
            (TracedIndexStandIn(1), false, false),
            (TracedIndexStandIn(2), false, true),
            (NoValue(), NoStoppingCriterion(), NoStoppingCriterion()),
        )
            @test CognitiveModeling.stopping_criterion(
                per_session, state_after(2, selected_model), bundled
            ) === after_two
            @test CognitiveModeling.stopping_criterion(
                per_session, state_after(3, selected_model), bundled
            ) === after_three
        end
        for n_timesteps in (2, 3)
            @test CognitiveModeling.stopping_criterion(
                per_timestep, state_after(n_timesteps, 1), bundled
            ) === NoStoppingCriterion()
        end

        #A selection of models without a criterion has none either, whichever model is selected
        without_criteria = ModelSelection((; same=GivesTheSame(1), another=GivesTheSame(2)))
        bundled_without = CognitiveModeling.bundle_parameters(
            without_criteria,
            (; selection_probabilities=[0.5, 0.5], same__bonus=0.0, another__bonus=0.0),
        )
        state_without(selected_model) = (;
            selected_model,
            log_model_selection_posterior=NoValue(),
            invalid_models=(; same=0, another=0),
            same=(; n_timesteps=3),
            another=(; n_timesteps=3),
        )
        for selected_model in (1, 2, NoValue())
            @test CognitiveModeling.stopping_criterion(
                without_criteria, state_without(selected_model), bundled_without
            ) === NoStoppingCriterion()
        end

        #Of two models that stop after three and five timesteps, a selection without a selected model stops when both have
        both_stop = (; early=StopsAndTurnsInvalid(), late=StopsAndTurnsInvalid())
        bundled_both = CognitiveModeling.bundle_parameters(
            selection_that_warns(both_stop),
            (;
                selection_probabilities=[0.5, 0.5],
                early__n_until_stopping=3,
                early__n_while_valid=10,
                late__n_until_stopping=5,
                late__n_while_valid=10,
            ),
        )
        state_of_both(n_early, n_late) = (;
            selected_model=NoValue(),
            log_model_selection_posterior=NoValue(),
            invalid_models=(; early=0, late=0),
            early=(; n_timesteps=n_early),
            late=(; n_timesteps=n_late),
        )
        for selection in (
            selection_that_warns(both_stop),
            selection_that_warns(both_stop, SelectedPerTimestep()),
        )
            @test !CognitiveModeling.stopping_criterion(
                selection, state_of_both(3, 4), bundled_both
            )
            @test CognitiveModeling.stopping_criterion(
                selection, state_of_both(3, 5), bundled_both
            )
        end

        #A simulation of the selection per timestep goes on after the second model stops, with the first giving the choices, and keeps the second at the state in which it stopped
        simulation = simulate_on_fixed_rewards(
            per_timestep,
            with_probabilities([1.0, 0.0], parameters_of_these);
            rewards=ones(10),
        )
        @test simulation.n_timesteps == 10
        @test [state.other.n_timesteps for state in simulation.states] == [0, 1, 2, 3, 3, 3, 3, 3, 3, 3, 3]
        @test [state.invalid_models.other for state in simulation.states] == [0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1]

        #An instantiated selection shows that its criterion is met, with the parameters of its models bundled
        agent = InstantiatedModel(
            per_session,
            with_probabilities([0.0, 1.0], parameters_of_these),
            state_after(3, 2),
            (; choice=1),
        )
        @test endswith(
            repr("text/plain", agent), "Stopping criterion met: reset! to simulate it again"
        )
    end

    @testset "A ModelSelection warns, when it is made, of each model with its own stopping criterion and no method of invalid_timestep" begin
        #A model with a stopping criterion and no method of invalid_timestep is warned of by its name, each one of them
        @test_logs (
            :warn,
            r"The model stops of the ModelSelection has a stopping criterion but no method of CognitiveModeling.invalid_timestep",
        ) ModelSelection((; stops=StopsAndTurnsInvalid(), same=GivesTheSame(1)))
        @test_logs (:warn, r"The model early") (:warn, r"The model late") ModelSelection((;
            early=StopsAndTurnsInvalid(), late=StopsAndTurnsInvalid()
        ))

        #A model with a method of invalid_timestep, or without a stopping criterion, isn't
        @test_logs ModelSelection((; kept=KeptWithoutUpdate(), same=GivesTheSame(1)))
        @test_logs ModelSelection((; same=GivesTheSame(1), other=GivesTheSame(2)))

        #A selection that is a model of another isn't either, since its own models were checked when it was made
        inner = selection_that_warns((; stops=StopsAndTurnsInvalid(), same=GivesTheSame(1)))
        @test_logs ModelSelection((; inner, other=GivesTheSame(2)))

        #Which methods a model has of its own
        @test CognitiveModeling.has_own_stopping_criterion(StopsAndTurnsInvalid())
        @test !CognitiveModeling.has_own_stopping_criterion(GivesTheSame(1))
        @test CognitiveModeling.has_own_invalid_timestep(KeptWithoutUpdate())
        @test !CognitiveModeling.has_own_invalid_timestep(StopsAndTurnsInvalid())
    end

    @testset "A model of a ModelSelection whose stopping criterion is met is ruled out from the next timestep on, and keeps the state in which it was met" begin
        models = (; stops=StopsAndTurnsInvalid(), same=GivesTheSame(2))
        parameters = (;
            selection_probabilities=[0.0, 1.0],
            stops__n_until_stopping=3,
            stops__n_while_valid=10,
            same__bonus=0.0,
        )

        #Per session, the model that isn't selected stops after the third timestep and keeps its count of timesteps, while the simulation goes on
        per_session = simulate_on_fixed_rewards(selection_that_warns(models), parameters)
        @test per_session.n_timesteps == 6
        @test [state.stops.n_timesteps for state in per_session.states] == [0, 1, 2, 3, 3, 3, 3]
        @test [state.invalid_models for state in per_session.states] == [
            fill((; stops=0, same=0), 4)
            fill((; stops=1, same=0), 3)
        ]

        #Per timestep, sampling the model after it stopped ends the simulation before that timestep, as when a stopping criterion is met, without a warning. The samples by hand: the first model when a uniform number is below its probability
        per_timestep = selection_that_warns(models, SelectedPerTimestep())
        samples = let rng = Xoshiro(5)
            [rand(rng) < 0.5 ? 1 : 2 for _ in 1:3]
        end
        @test samples == [2, 2, 1]
        simulation = @test_nowarn simulate_on_fixed_rewards(
            per_timestep,
            merge(
                parameters,
                (; selection_probabilities=[0.5, 0.5], stops__n_until_stopping=1),
            );
            rng=Xoshiro(5),
        )
        @test simulation.n_timesteps == 2
        @test simulation.parameters_valid
        @test [state.selected_model for state in simulation.states[2:end]] == samples[1:2]
        @test last(simulation.states).invalid_models === (; stops=1, same=0)
        @test last(simulation.states).stops === (; n_timesteps=1)

        #When every model has stopped, the simulation ends before the next timestep, also without a warning
        both_stop = selection_that_warns(
            (; early=StopsAndTurnsInvalid(), late=StopsAndTurnsInvalid()),
            SelectedPerTimestep(),
        )
        parameters_of_both = (;
            selection_probabilities=[0.0, 1.0],
            early__n_until_stopping=2,
            early__n_while_valid=10,
            late__n_until_stopping=4,
            late__n_while_valid=10,
        )
        simulation = @test_nowarn simulate_on_fixed_rewards(both_stop, parameters_of_both)
        @test simulation.n_timesteps == 4
        @test simulation.parameters_valid
        @test [state.early.n_timesteps for state in simulation.states] == [0, 1, 2, 2, 2]

        #A model whose criterion is met before the first timestep is ruled out from the first timestep on, and a simulation which samples it then has no timesteps. When the criterion of every model is met, no timestep can run
        stopped_at_start = merge(parameters_of_both, (; early__n_until_stopping=0))
        simulation = @test_nowarn simulate_on_fixed_rewards(both_stop, stopped_at_start)
        @test simulation.n_timesteps == 4
        @test [state.invalid_models.early for state in simulation.states] == [0, 1, 1, 1, 1]
        @test [state.early.n_timesteps for state in simulation.states] == [0, 0, 0, 0, 0]
        simulation = @test_nowarn simulate_on_fixed_rewards(
            both_stop, merge(stopped_at_start, (; selection_probabilities=[1.0, 0.0]))
        )
        @test simulation.n_timesteps == 0
        @test simulation.parameters_valid
        @test_throws "already met before the first timestep" simulate_on_fixed_rewards(
            both_stop, merge(stopped_at_start, (; late__n_until_stopping=0))
        )

        #A selection per timestep that is a model of another, and samples a model that had stopped, ends the simulation the same way
        nested = ModelSelection(
            (; inner=both_stop, same=GivesTheSame(2)), SelectedPerTimestep()
        )
        parameters_of_nested = (;
            selection_probabilities=[1.0, 0.0],
            inner__selection_probabilities=[1.0, 0.0],
            inner__early__n_until_stopping=2,
            inner__early__n_while_valid=10,
            inner__late__n_until_stopping=4,
            inner__late__n_while_valid=10,
            same__bonus=0.0,
        )
        simulation = @test_nowarn simulate_on_fixed_rewards(nested, parameters_of_nested)
        @test simulation.n_timesteps == 2
        @test simulation.parameters_valid
        #The model that the inner selection samples has stopped after the second timestep, not after the first
        bundled_nested = CognitiveModeling.bundle_parameters(nested, parameters_of_nested)
        had_stopped(state) = CognitiveModeling.selected_model_had_stopped(
            nested, state, state, bundled_nested
        )
        @test had_stopped(simulation.states[2]) === false
        @test had_stopped(simulation.states[3]) === true
        #The same, with selected models that a compiler traces, whose flags are selected with ifelse
        traced(state) = merge(
            state,
            (;
                selected_model=TracedIndexStandIn(state.selected_model),
                inner=merge(
                    state.inner,
                    (; selected_model=TracedIndexStandIn(state.inner.selected_model)),
                ),
            ),
        )
        @test had_stopped(traced(simulation.states[2])) === false
        @test had_stopped(traced(simulation.states[3])) === true
    end

    @testset "A simulation of a ModelSelection of models whose parameters are always valid and which have no stopping criterion checks neither, and its type is inferred" begin
        always_valid = (; same=GivesTheSame(1), another=GivesTheSame(2))
        parameters = (;
            selection_probabilities=[0.5, 0.5], same__bonus=0.0, another__bonus=0.0
        )
        for timing in (SelectedPerSession(), SelectedPerTimestep())
            selection = ModelSelection(always_valid, timing)
            @test CognitiveModeling.stopping_criterion(
                selection,
                first_context(selection, parameters).previous_state,
                CognitiveModeling.bundle_parameters(selection, parameters),
            ) === NoStoppingCriterion()
            simulation = @inferred simulate_on_fixed_rewards(selection, parameters)
            @test simulation.n_timesteps == 6
            @test simulation.last_timestep === nothing
        end
    end

    @testset "The REPL shows a ModelSelection $form with its models, its markers and the names of them all, and errors name its models" for (
            form, select
        ) in forms

        selection = select(learner_and_reactive)
        timing = form == "per session" ? "SelectedPerSession()" : "SelectedPerTimestep()"
        @test repr("text/plain", selection) == """
            -- Selection of models --
            Type: ModelSelection
            Fields: models = (learner = Baseline (cognitive model), reactive = WithoutStates (cognitive model)), input_maps = NamedTuple(), output_maps = NamedTuple(), timing = $timing, fitting = MarginalizedFitting()
            Submodels: learner (Baseline), reactive (WithoutStates)
            Parameters:
              selection_probabilities ∈ [0, 1] for each element of a vector, with the constraint a probability for each of the 2 models, which sum to 1 (default [0.5, 0.5])
              learner__learning_rate
              learner__inverse_temperature
              reactive__inverse_temperature
            States:
              selected_model ∈ {1, 2}
              log_model_selection_posterior
              invalid_models
              learner
            Inputs: reward
            Outputs: choice"""
        @test repr(selection) == "ModelSelection (selection of models)"
        @test CognitiveModeling.describe_model(selection) ==
            "a ModelSelection of the models learner and reactive"
        @test CognitiveModeling.describe_model(
            select((; first=GivesTheSame(1), second=GivesTheSame(2), third=GivesTheSame(3)))
        ) == "a ModelSelection of the models first, second and third"
        @test CognitiveModeling.n_models(selection) === 2
    end
end
