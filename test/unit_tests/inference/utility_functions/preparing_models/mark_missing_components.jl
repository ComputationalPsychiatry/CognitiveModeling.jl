@testset "Marking the components of values that are missing" begin
    @testset "A NamedTuple or a tuple with components that stand for a missing value has those components marked, and is marked as a whole when every one is" begin
        responses = [
            (; choice=1, rt=0.5),
            (; choice=2, rt=missing),
            (; choice=missing, rt=0.7),
            (; choice=missing, rt=missing),
        ]
        marked = CognitiveModeling.mark_missing_values(responses, (missing,), true)
        @test marked == [
            (; choice=1, rt=0.5),
            (; choice=2, rt=ImputedMissingValue()),
            (; choice=ImputedMissingValue(), rt=0.7),
            ImputedMissingValue(),
        ]
        @test marked isa Vector{
            Union{
                ImputedMissingValue,
                @NamedTuple{choice::Int,rt::Float64},
                @NamedTuple{choice::Int,rt::ImputedMissingValue},
                @NamedTuple{choice::ImputedMissingValue,rt::Float64},
            },
        }
        #Without imputation, the components are the marker for a value that isn't imputed, those marked in the data already too
        @test CognitiveModeling.mark_missing_values(
            [(1, missing), (2, ImputedMissingValue()), (3, 0.5)], (missing,), false
        ) == [(1, UnimputedMissingValue()), (2, UnimputedMissingValue()), (3, 0.5)]
        #Any value that stands for a missing one marks a component, but a function is called on whole values only
        @test CognitiveModeling.mark_missing_values(
            [(; choice=1, rt=-1.0)], (-1, value -> value isa Int && value > 1), true
        ) == [(; choice=1, rt=ImputedMissingValue())]
        @test CognitiveModeling.mark_missing_values(
            [(; choice=2, rt=0.5)], (value -> value isa Int && value > 1,), true
        ) == [(; choice=2, rt=0.5)]
        #A column without a missing component is kept as it is, with its element type, as a column of a table that is marked already is in each session
        column = Vector{
            Union{
                @NamedTuple{choice::Int,rt::Float64},
                @NamedTuple{choice::Int,rt::ImputedMissingValue},
            },
        }([(; choice=1, rt=0.5)])
        @test CognitiveModeling.mark_missing_values(column, (), true) === column
        @test CognitiveModeling.mark_missing_components(
            [(; choice=1, rt=ImputedMissingValue())], (), ImputedMissingValue()
        ) == [(; choice=1, rt=ImputedMissingValue())]
        #A component is missing when it is the marker itself, or equal to one of the values that stand for a missing one which aren't functions
        @test CognitiveModeling.is_missing_component(ImputedMissingValue(), ()) &&
            CognitiveModeling.is_missing_component(missing, (missing,)) &&
            !CognitiveModeling.is_missing_component(2, (value -> value == 2,)) &&
            !CognitiveModeling.is_missing_component(UnimputedMissingValue(), (missing,))
        @test CognitiveModeling.with_missing_components_marked(
            0.5, (missing,), ImputedMissingValue()
        ) === 0.5
        @test CognitiveModeling.with_missing_components_marked(
            (;), (missing,), ImputedMissingValue()
        ) === (;)
    end
end
