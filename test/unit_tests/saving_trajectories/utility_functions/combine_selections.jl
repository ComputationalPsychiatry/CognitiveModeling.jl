@testset "Combining what two SaveTrajectories select" begin
    @testset "The names of a kind are those of the first and then those that only the second has, or everything when one saves everything" begin
        @test CognitiveModeling.combine_selections((:reward,), (:cue, :reward)) ===
            (:reward, :cue)
        @test CognitiveModeling.combine_selections((), (:choice,)) === (:choice,)
        @test CognitiveModeling.combine_selections((:choice,), ()) === (:choice,)
        @test CognitiveModeling.combine_selections(SaveEverything(), (:choice,)) ===
            SaveEverything()
        @test CognitiveModeling.combine_selections((:choice,), SaveEverything()) ===
            SaveEverything()
        @test CognitiveModeling.combine_selections(SaveEverything(), SaveEverything()) ===
            SaveEverything()
    end

    @testset "The states of a submodel are combined within the submodel, and a state that one saves whole is saved whole" begin
        #States of the model itself
        @test CognitiveModeling.combine_state_selections(
            (:surprise,), (:expected_reward, :surprise)
        ) === (:surprise, :expected_reward)
        #Some states of a submodel from each
        @test CognitiveModeling.combine_state_selections(
            (:surprise, (:perception, (:expected_reward,))),
            ((:perception, (:prediction_error, :expected_reward)),),
        ) === (:surprise, (:perception, (:expected_reward, :prediction_error)))
        #A submodel that one of them saves whole
        @test CognitiveModeling.combine_state_selections(
            (:perception,), ((:perception, (:expected_reward,)),)
        ) === (:perception,)
        @test CognitiveModeling.combine_state_selections(
            ((:perception, (:expected_reward,)),), (:perception, :surprise)
        ) === (:perception, :surprise)
        #The states of a submodel of a submodel
        @test CognitiveModeling.combine_state_selections(
            ((:perception, ((:learning, (:expected_reward,)),)),),
            ((:perception, ((:learning, (:prediction_error,)), :attention)),),
        ) === ((
            :perception, ((:learning, (:expected_reward, :prediction_error)), :attention)
        ),)
        @test CognitiveModeling.combine_state_selections(SaveEverything(), (:surprise,)) ===
            SaveEverything()
        @test CognitiveModeling.combine_state_selections((:surprise,), SaveEverything()) ===
            SaveEverything()
        @test CognitiveModeling.combine_state_selections(
            SaveEverything(), SaveEverything()
        ) === SaveEverything()
    end

    @testset "Two entries of one name are combined, and a state that one of them saves whole is saved whole" begin
        @test CognitiveModeling.combine_state_entries(
            :perception, (:perception, (:expected_reward,))
        ) === :perception
        @test CognitiveModeling.combine_state_entries(
            (:perception, (:expected_reward,)), :perception
        ) === :perception
        @test CognitiveModeling.combine_state_entries(
            (:perception, (:expected_reward,)), (:perception, (:prediction_error,))
        ) === (:perception, (:expected_reward, :prediction_error))
    end

    @testset "Two SaveTrajectories are combined kind by kind, and save the initial timestep when one of them does" begin
        first_selection = SaveTrajectories(;
            states=(:surprise, :perception => :expected_reward),
            outputs=:choice,
            save_initial_timestep=false,
        )
        second_selection = SaveTrajectories(;
            states=:perception => :prediction_error,
            inputs=SaveEverything(),
            outputs=(:rating, :choice),
            output_distributions=:choice,
            save_initial_timestep=false,
        )
        @test CognitiveModeling.combine_save_trajectories(
            first_selection, second_selection
        ) === SaveTrajectories(;
            states=(:surprise, :perception => (:expected_reward, :prediction_error)),
            inputs=SaveEverything(),
            outputs=(:choice, :rating),
            output_distributions=:choice,
            save_initial_timestep=false,
        )
        #What the second has already changes nothing in the first, and nothing combined with a selection is that selection
        @test CognitiveModeling.combine_save_trajectories(
            first_selection,
            SaveTrajectories(; outputs=:choice, save_initial_timestep=false),
        ) === first_selection
        @test CognitiveModeling.combine_save_trajectories(
            SaveTrajectories(; save_initial_timestep=false), first_selection
        ) === first_selection
        #One that saves nothing leaves the other as it is, whether or not it would save the initial timestep
        @test CognitiveModeling.combine_save_trajectories(
            first_selection, SaveTrajectories()
        ) === first_selection
        @test CognitiveModeling.combine_save_trajectories(
            SaveTrajectories(), first_selection
        ) === first_selection
        @test CognitiveModeling.combine_save_trajectories(
            SaveTrajectories(), SaveTrajectories(; save_initial_timestep=false)
        ) === SaveTrajectories()
        #The initial timestep is saved when one of two that save something saves it
        @test CognitiveModeling.combine_save_trajectories(
            first_selection, SaveTrajectories(; inputs=:reward)
        ) === SaveTrajectories(;
            states=(:surprise, :perception => :expected_reward),
            inputs=:reward,
            outputs=:choice,
        )
        @test CognitiveModeling.combine_save_trajectories(
            SaveTrajectories(SaveEverything()), first_selection
        ) === SaveTrajectories(SaveEverything())
        @test CognitiveModeling.combine_selected_kinds(
            SaveTrajectories(; outputs=:choice), SaveTrajectories(; outputs=:rating)
        ) === SaveTrajectories(; outputs=(:choice, :rating))
    end
end
