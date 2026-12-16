#The checks of the models and of their domains are tested through the constructor, in model_selection.jl
using Random: Xoshiro

#Gives two outputs, with the names in its type
struct GivesOutputsNamed{names} <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::GivesOutputsNamed{names}) where {names}
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=names)
end
function CognitiveModeling.initialize_state(
    model::GivesOutputsNamed, context::InitializationContext
)
    return (;)
end
function CognitiveModeling.timestep_model(
    model::GivesOutputsNamed{names}, context::ModelContext
) where {names}
    return ModelOutput(NamedTuple{names}((Deterministic(1), Deterministic(2))))
end

@testset "Selecting between models" begin
    @testset "The names that a model receives and gives are its own, or those of its map" begin
        @test CognitiveModeling.names_received_by_model(
            :learner, (:reward, :cue), nothing, "ModelSelection"
        ) === (:reward, :cue)
        @test CognitiveModeling.names_received_by_model(
            :learner, (:outcome,), NameMap(:reward => :outcome), "ModelSelection"
        ) === (:reward,)
        @test CognitiveModeling.names_received_by_model(
            :learner, (), NameMap(), "ModelSelection"
        ) === ()
        @test CognitiveModeling.names_given_by_model(
            :learner, (:choice,), nothing, "ModelSelection"
        ) === (:choice,)
        @test CognitiveModeling.names_given_by_model(
            :learner,
            (:response, :time),
            NameMap(:time, :response => :choice),
            "ModelSelection",
        ) === (:time, :choice)
        @test CognitiveModeling.check_maps_of_models(
            (; learner=NameMap()), (:learner, :guesser), "input_maps", "ModelSelection"
        ) === nothing
    end

    @testset "The name of the selection for an input or an output of one of its models" begin
        @test CognitiveModeling.combined_input_name(:reward, nothing) === :reward
        @test CognitiveModeling.combined_input_name(
            :outcome, NameMap(:reward => :outcome, :cue)
        ) === :reward
        @test CognitiveModeling.combined_input_name(
            :cue, NameMap(:reward => :outcome, :cue)
        ) === :cue
        @test CognitiveModeling.combined_input_name(
            :reward, NameMap(:reward => :outcome)
        ) === nothing
        @test CognitiveModeling.combined_output_name(:choice, nothing) === :choice
        @test CognitiveModeling.combined_output_name(
            :response, NameMap(:response => :choice)
        ) === :choice
        @test CognitiveModeling.combined_output_name(
            :choice, NameMap(:response => :choice)
        ) === nothing
    end

    @testset "ProbabilityOfEachModel says whether there is a probability for each model, which sum to 1" begin
        constraint = CognitiveModeling.ProbabilityOfEachModel{3}()
        @test constraint([0.2, 0.3, 0.5])
        @test constraint([1, 0, 0])
        @test constraint((0.25, 0.25, 0.5))
        @test !constraint([0.5, 0.5])
        @test !constraint([0.2, 0.3, 0.6])
        @test repr(constraint) == "a probability for each of the 3 models, which sum to 1"
        @test CognitiveModeling.name_of_constraint(constraint) ==
            "a probability for each of the 3 models, which sum to 1"
    end

    @testset "The markers of a selection are read in any order, with defaults" begin
        @test CognitiveModeling.selection_markers(()) ===
            (SelectedPerSession(), MarginalizedFitting())
        @test CognitiveModeling.selection_markers((SampledFitting(),)) ===
            (SelectedPerSession(), SampledFitting())
        @test CognitiveModeling.selection_markers((
            SampledFitting(), SelectedPerTimestep()
        )) === (SelectedPerTimestep(), SampledFitting())
        @test CognitiveModeling.selection_markers((
            SelectedPerTimestep(), MarginalizedFitting()
        )) === (SelectedPerTimestep(), MarginalizedFitting())
        @test_throws ArgumentError CognitiveModeling.selection_markers((
            SelectedPerTimestep(), SelectedPerTimestep()
        ))
        @test_throws ArgumentError CognitiveModeling.selection_markers((1,))
    end

    @testset "The selected model in the state is the number of a model" begin
        @test CognitiveModeling.model_index(1, Val(2)) === 1
        @test CognitiveModeling.model_index(2, Val(2)) === 2
        @test CognitiveModeling.model_index(3, Val(3)) === 3
        @test CognitiveModeling.model_index(0x02, Val(3)) === 2
        @test CognitiveModeling.model_index(2.0, Val(3)) === 2
        @test @inferred(CognitiveModeling.model_index(2, Val(3))) === 2
        for (selected, n_models) in
            ((0, 2), (3, 2), (-1, 3), (1.5, 2), (:first, 2), (NoValue(), 2))
            @test_throws ArgumentError CognitiveModeling.model_index(
                selected, Val(n_models)
            )
        end
        @test_throws "The state selected_model of a ModelSelection is 0, but it must be the number of one of its 3 models, in their order, from 1 to 3." CognitiveModeling.model_index(
            0, Val(3)
        )
        #A number that a compiler traces isn't a real number, and is returned unchecked
        @test CognitiveModeling.model_index(TracedIndexStandIn(2), Val(3)) ===
            TracedIndexStandIn(2)
    end

    @testset "A selection has a probability for each model, and draws a model with them" begin
        @test CognitiveModeling.check_probability_for_each_model([0.5, 0.5], Val(2)) ==
            [0.5, 0.5]
        @test_throws "The parameter selection_probabilities of a ModelSelection has 2 probabilities, but it has a probability for each of its 3 models, in their order." CognitiveModeling.check_probability_for_each_model(
            [0.5, 0.5], Val(3)
        )
        #The first model whose cumulative probability passes a uniform number, as by hand with the same generator
        probabilities = [0.2, 0.5, 0.3]
        rng = Xoshiro(5)
        drawn = [CognitiveModeling.draw_model_index(rng, probabilities) for _ in 1:300]
        by_hand = Xoshiro(5)
        expected = map(1:300) do _
            threshold = rand(by_hand)
            return threshold < 0.2 ? 1 : (threshold < 0.7 ? 2 : 3)
        end
        @test drawn == expected
        @test Set(drawn) == Set(1:3)
        #A model without probability is never drawn, and the probabilities can be integers or in a tuple
        @test all(_ -> CognitiveModeling.draw_model_index(rng, [0.0, 1.0]) == 2, 1:50)
        @test all(_ -> CognitiveModeling.draw_model_index(rng, [0, 1]) == 2, 1:50)
        @test all(_ -> CognitiveModeling.draw_model_index(rng, (1.0, 0.0)) == 1, 1:50)
        @test @inferred(CognitiveModeling.draw_model_index(rng, probabilities)) isa Int
        #A uniform number at a cumulative probability draws the model after it, and rational probabilities are compared
        #with it exactly, so that the Float64 0.7, just below seven tenths, draws the first of [7 // 10, 3 // 10]
        given = GivenUniformNumbers([0.0, 0.19, 0.2, 0.69, 0.7, 0.99])
        @test [CognitiveModeling.draw_model_index(given, probabilities) for _ in 1:6] == [1, 1, 2, 2, 3, 3]
        given = GivenUniformNumbers([0.74, 0.75])
        @test [CognitiveModeling.draw_model_index(given, [3 // 4, 1 // 4]) for _ in 1:2] == [1, 2]
        @test CognitiveModeling.draw_model_index(
            GivenUniformNumbers([0.7]), [7 // 10, 3 // 10]
        ) == 1
    end

    @testset "select_by_index gives the element at an index, with the types it can have known" begin
        values = (1, "two", 3.0)
        @test CognitiveModeling.select_by_index(values, 1) === 1
        @test CognitiveModeling.select_by_index(values, 2) === "two"
        @test CognitiveModeling.select_by_index(values, 3) === 3.0
        @test CognitiveModeling.select_by_index((:only,), 1) === :only
        @test @inferred(CognitiveModeling.select_by_index((1.0, 2.0), 2)) === 2.0
        @test Base.return_types(
            CognitiveModeling.select_by_index, (Tuple{Int,Float64}, Int)
        ) == [Union{Float64,Int}]
        #An index that a compiler traces selects each element with ifelse, through NamedTuples, and keeps a marker that
        #is the same in every element
        numbers = (1.0, 2.0, 3.0)
        @test [
            CognitiveModeling.select_by_index(numbers, TracedIndexStandIn(k)) for k in 1:3
        ] == [1.0, 2.0, 3.0]
        samples = ((; choice=true, rating=NoValue()), (; choice=false, rating=NoValue()))
        @test CognitiveModeling.select_by_index(samples, TracedIndexStandIn(2)) ===
            (; choice=false, rating=NoValue())
        @test CognitiveModeling.select_by_index((:only,), TracedIndexStandIn(1)) === :only
    end

    @testset "The outputs of a selection are those of its selected model, or with a traced selected model, those of every model with its number" begin
        outputs = ((; choice=Deterministic(true)), (; choice=Deterministic(false)))
        @test CognitiveModeling.outputs_of_selected_model(outputs, 2) ===
            (; choice=Deterministic(false))
        #With a traced number, each output holds what each model gave for it, in their order
        outputs = (
            (; choice=Deterministic(true), rating=Deterministic(0.5)),
            (; choice=Deterministic(false), rating=Deterministic(0.25)),
        )
        traced = CognitiveModeling.outputs_of_selected_model(outputs, TracedIndexStandIn(2))
        @test traced === (;
            choice=CognitiveModeling.SelectedModelOutput(
                TracedIndexStandIn(2), (Deterministic(true), Deterministic(false))
            ),
            rating=CognitiveModeling.SelectedModelOutput(
                TracedIndexStandIn(2), (Deterministic(0.5), Deterministic(0.25))
            ),
        )
        @test @inferred(
            CognitiveModeling.outputs_of_selected_model(outputs, TracedIndexStandIn(1))
        ) isa NamedTuple{(:choice, :rating)}
    end

    @testset "What the models of a selection leave out is read under the names of the selection, and is that of its selected model" begin
        no_output_of(model, name, no_output, outputs) =
            CognitiveModeling.no_output_in_combined_names(
                model, Val(name), no_output, outputs
            )
        selected(no_outputs, index) = CognitiveModeling.no_output_of_selected_model(
            no_outputs, index, Val((:choice, :rating))
        )

        #One flag for every output and no flag are as the model gave them, and a flag for an output is under the name and at the place that the output has in the selection, with EveryOutputGiven for one without a flag
        selection = ModelSelection(
            (;
                learner=GivesOutputsNamed{(:choice, :rating)}(),
                other=GivesOutputsNamed{(:grade, :response)}(),
            );
            output_maps=(; other=NameMap(:grade => :rating, :response => :choice)),
        )
        for no_output in (EveryOutputGiven(), true, false)
            @test no_output_of(
                selection, :other, no_output, (; grade=0.2, response=0.1)
            ) === no_output
        end
        @test no_output_of(
            selection, :other, (; grade=true), (; grade=0.2, response=0.1)
        ) === (; choice=EveryOutputGiven(), rating=true)
        @test no_output_of(
            selection, :learner, (; choice=false), (; choice=0.1, rating=0.2)
        ) === (; choice=false, rating=EveryOutputGiven())

        #The flag of the selected model, in one form whichever is selected: none when no model has one, one for every output, or one for each output that some model has one for
        @test selected((EveryOutputGiven(), EveryOutputGiven()), 2) === EveryOutputGiven()
        @test selected((EveryOutputGiven(), true), 1) === false
        @test selected((EveryOutputGiven(), true), 2) === true
        no_outputs = (
            (; choice=EveryOutputGiven(), rating=true),
            EveryOutputGiven(),
            (; choice=EveryOutputGiven(), rating=false),
        )
        @test [selected(no_outputs, index) for index in 1:3] == [(; rating=true), (; rating=false), (; rating=false)]
        @test @inferred(selected(no_outputs, 1)) === (; rating=true)
        with_one_flag = ((; choice=false, rating=EveryOutputGiven()), true)
        @test [selected(with_one_flag, index) for index in 1:2] == [(; choice=false, rating=false), (; choice=true, rating=true)]

        #With a traced number, the models must agree
        @test selected((true, true), TracedIndexStandIn(2)) === true
        @test_throws "Under a compiler like Reactant.jl, which traces the number of the selected model, every model must leave it out on the same timesteps" selected(
            (true, EveryOutputGiven()), TracedIndexStandIn(2)
        )
    end

    @testset "The map and the state of a model are read by its name, and a model without one has none" begin
        maps = (; other=NameMap(:reward => :outcome))
        @test CognitiveModeling.map_of_model(maps, Val(:other)) ===
            NameMap(:reward => :outcome)
        @test CognitiveModeling.map_of_model(maps, Val(:learner)) === nothing
        state = (; learner=(; expected_reward=0.5))
        @test CognitiveModeling.state_of_model(state, Val(:learner)) ===
            (; expected_reward=0.5)
        @test CognitiveModeling.state_of_model(state, Val(:guesser)) === (;)
        @test CognitiveModeling.named_state(Val(:learner), (; expected_reward=0.5)) ===
            state
        @test CognitiveModeling.named_state(Val(:guesser), (;)) === (;)
        @test @inferred(CognitiveModeling.state_of_model(state, Val(:guesser))) === (;)
        @test @inferred(CognitiveModeling.map_of_model(maps, Val(:learner))) === nothing
    end

    @testset "A model is run with invalid_timestep when its flag is 1, and never on a flag that a compiler traces" begin
        @test CognitiveModeling.flag_to_branch_on(1)
        @test !CognitiveModeling.flag_to_branch_on(0)
        @test CognitiveModeling.flag_to_branch_on(true)
        #A flag of a type that isn't an integer, as the traced Bools of a compiler, isn't branched on
        @test !CognitiveModeling.flag_to_branch_on(Ref(true))
    end

    @testset "A timestep is the first when every previous output is NoInitialValue, which a model without outputs never has" begin
        @test CognitiveModeling.is_first_timestep((; choice=NoInitialValue()))
        @test CognitiveModeling.is_first_timestep((;
            choice=NoInitialValue(), rating=NoInitialValue()
        ))
        @test !CognitiveModeling.is_first_timestep((; choice=true))
        @test !CognitiveModeling.is_first_timestep((; choice=NoInitialValue(), rating=0.5))
        @test !CognitiveModeling.is_first_timestep((;))
    end
end
