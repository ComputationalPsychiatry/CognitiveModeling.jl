@testset "The components of a value in the data" begin
    partly_missing = (; choice=1, rt=ImputedMissingValue())
    left_out = (; choice=UnimputedMissingValue(), rt=0.5)

    @testset "A NamedTuple or a tuple has a component to sample when one is ImputedMissingValue or SimulatedMissingValue, and one that isn't in the data when one is any marker" begin
        @test CognitiveModeling.has_latent_component(partly_missing)
        @test CognitiveModeling.has_latent_component((1, SimulatedMissingValue()))
        @test !CognitiveModeling.has_latent_component(left_out)
        @test !CognitiveModeling.has_latent_component(ImputedMissingValue())
        @test !CognitiveModeling.has_latent_component((;))
        @test CognitiveModeling.has_component_not_in_data(partly_missing) &&
            CognitiveModeling.has_component_not_in_data(left_out) &&
            CognitiveModeling.has_component_not_in_data((NoValue(), 1))
        @test !CognitiveModeling.has_component_not_in_data((; choice=1, rt=0.5)) &&
            !CognitiveModeling.has_component_not_in_data(0.5)
    end

    @testset "The components in the data are read from the type of the value, with their names or their numbers" begin
        @test CognitiveModeling.components_in_data(partly_missing) === (; choice=1)
        @test CognitiveModeling.components_in_data(left_out) === (; rt=0.5)
        @test CognitiveModeling.components_in_data((; choice=1, rt=0.5)) ===
            (; choice=1, rt=0.5)
        @test CognitiveModeling.components_in_data((true, ImputedMissingValue(), 0.5)) ===
            ((1, 3) => (true, 0.5))
        @test @inferred(CognitiveModeling.components_in_data(partly_missing)) ===
            (; choice=1)
        @test @inferred(
            CognitiveModeling.components_in_data((ImputedMissingValue(), 2))
        ) === ((2,) => (2,))
    end

    @testset "A value is conditioned on as it is, or by its components in the data when some are missing" begin
        @test CognitiveModeling.value_to_condition_on(0.5) === 0.5
        @test CognitiveModeling.value_to_condition_on((; choice=1, rt=0.5)) ===
            (; choice=1, rt=0.5)
        @test @inferred(CognitiveModeling.value_to_condition_on(partly_missing)) ===
            CognitiveModeling.ComponentsToConditionOn{(:choice,)}((; choice=1))
        @test @inferred(
            CognitiveModeling.value_to_condition_on((ImputedMissingValue(), 2))
        ) === CognitiveModeling.ComponentsToConditionOn{(2,)}((2,))
        #Which components it has is said to the marginal distribution by their names in a Val, or by their numbers
        @test CognitiveModeling.components_argument(
            CognitiveModeling.ComponentsToConditionOn{(:choice,)}((; choice=1))
        ) === Val((:choice,))
        @test CognitiveModeling.components_argument(
            CognitiveModeling.ComponentsToConditionOn{(1, 3)}((true, 0.5))
        ) === (1, 3)
    end

    @testset "A value with components is to condition on when any of them is in the data, and is missing when any of them is to be sampled" begin
        @test CognitiveModeling.is_value_to_condition_on(partly_missing)
        @test CognitiveModeling.is_value_to_condition_on(left_out)
        @test !CognitiveModeling.is_value_to_condition_on((
            UnimputedMissingValue(), NoValue()
        ))
        @test CognitiveModeling.is_value_to_condition_on((;))
        @test CognitiveModeling.has_missing_value((; response=partly_missing, cue=0.5))
        @test !CognitiveModeling.has_missing_value((; response=left_out, cue=0.5))
        #Decided at compile time from the types of the values
        @test @inferred(
            CognitiveModeling.has_missing_value((; response=partly_missing, cue=0.5))
        )
    end
end
