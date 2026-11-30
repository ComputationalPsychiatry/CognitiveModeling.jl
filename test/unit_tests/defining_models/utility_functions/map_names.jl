@testset "Passing values on under other names" begin
    @testset "map_names selects the outputs the map takes, and gives them their new names" begin
        outputs = (; payoff=1.0, cue=2, block=3)
        @test CognitiveModeling.map_names(outputs, nothing) === outputs
        @test CognitiveModeling.map_names(outputs, NameMap(:payoff => :reward)) ===
            (; reward=1.0)
        @test CognitiveModeling.map_names(outputs, NameMap(:cue, :payoff => :reward)) ===
            (; cue=2, reward=1.0)
        @test CognitiveModeling.map_names(outputs, NameMap()) === (;)
        #Markers are passed on like any value
        @test CognitiveModeling.map_names(
            (; payoff=NoValue()), NameMap(:payoff => :reward)
        ) === (; reward=NoValue())
        @test_throws FieldError CognitiveModeling.map_names(
            outputs, NameMap(:nope => :reward)
        )
        @test @inferred(
            CognitiveModeling.map_names(outputs, NameMap(:cue, :payoff => :reward))
        ) isa NamedTuple
    end

    @testset "map_names_back gives the values under the names the map takes" begin
        received = (; reward=1.0, cue=2)
        @test CognitiveModeling.map_names_back(received, nothing) === received
        @test CognitiveModeling.map_names_back(
            received, NameMap(:payoff => :reward, :cue)
        ) === (; payoff=1.0, cue=2)
        #It undoes map_names for the names that the map takes
        outputs = (; payoff=1.0, cue=2, block=3)
        name_map = NameMap(:cue, :payoff => :reward)
        @test CognitiveModeling.map_names_back(
            CognitiveModeling.map_names(outputs, name_map), name_map
        ) === (; cue=2, payoff=1.0)
        @test CognitiveModeling.map_names_back((;), NameMap()) === (;)
        #Markers are passed on like any value
        @test CognitiveModeling.map_names_back(
            (; reward=BeforeFirstTimestep()), NameMap(:payoff => :reward)
        ) === (; payoff=BeforeFirstTimestep())
        @test_throws FieldError CognitiveModeling.map_names_back(
            received, NameMap(:payoff => :nope)
        )
        @test @inferred(
            CognitiveModeling.map_names_back(received, NameMap(:payoff => :reward, :cue))
        ) isa NamedTuple
    end
end
