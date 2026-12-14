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

    @testset "A vector with elements that stand for a missing value is kept by its elements, with every other vector of its column, and is marked as a whole when every element is missing" begin
        ratings = Vector{Union{Missing,Float64}}[
            [0.3, missing, 0.8], [0.1, 0.2, 0.3], [missing, missing, missing]
        ]
        marked = CognitiveModeling.mark_missing_values(ratings, (missing,), true)
        Tvector = CognitiveModeling.VectorWithMissingElements{ImputedMissingValue,Float64}
        @test marked == [
            Tvector([1, 3], [0.3, 0.8], [2]),
            Tvector([1, 2, 3], [0.1, 0.2, 0.3], Int[]),
            ImputedMissingValue(),
        ]
        @test marked isa Vector{Union{ImputedMissingValue,Tvector}}

        #Every vector of the column is kept by its elements, an empty one too, so that the column has one type, and a column that is marked already is kept as it is
        partly = CognitiveModeling.mark_missing_values(
            Vector{Union{Missing,Float64}}[[0.3, missing], Union{Missing,Float64}[], [0.2]],
            (missing,),
            true,
        )
        @test partly isa Vector{Tvector}
        @test CognitiveModeling.mark_missing_values(partly, (missing,), true) === partly

        #The vectors of a column without a missing element are kept as vectors, narrowed to the types they hold, whatever their type allows
        plain = [[0.1, 0.2], [0.3, 0.4]]
        @test CognitiveModeling.mark_missing_values(plain, (missing,), true) === plain
        @test CognitiveModeling.mark_missing_values(
            Vector{Union{Missing,Float64}}[[0.3, 0.5], [0.1, 0.2]], (missing,), true
        ) isa Vector{Vector{Float64}}
        @test !CognitiveModeling.has_missing_element([0.1, 0.2], (missing,)) &&
            !CognitiveModeling.has_missing_element(missing, (missing,)) &&
            CognitiveModeling.has_missing_element([0.1, missing], (missing,))

        #An element is missing when it is the marker itself, or equal to any value that stands for a missing one and isn't a function, of any type
        @test CognitiveModeling.mark_missing_values(
            [[0.1, -1.0], [0.3, 0.4]], (-1,), true
        ) == [Tvector([1], [0.1], [2]), Tvector([1, 2], [0.3, 0.4], Int[])]
        @test CognitiveModeling.mark_missing_values(
            [Any[0.1, ImputedMissingValue()]], (), true
        ) == [Tvector([1], [0.1], [2])]

        #Without imputation, the vectors are kept for the marker of a value that isn't imputed, those kept for imputation already too
        Tunimputed = CognitiveModeling.VectorWithMissingElements{
            UnimputedMissingValue,Float64
        }
        @test CognitiveModeling.mark_missing_values(ratings, (missing,), false) == [
            Tunimputed([1, 3], [0.3, 0.8], [2]),
            Tunimputed([1, 2, 3], [0.1, 0.2, 0.3], Int[]),
            UnimputedMissingValue(),
        ]
        unimputed = CognitiveModeling.mark_missing_values(marked, (missing,), false)
        @test unimputed isa Vector{Union{UnimputedMissingValue,Tunimputed}}
        @test CognitiveModeling.mark_missing_values(unimputed, (missing,), true) ===
            unimputed

        #A function is called on whole values first, which keeps a vector with a missing element missing as a whole, and without values that stand for a missing one every vector is kept as it is
        whole = CognitiveModeling.mark_missing_values(
            [[0.1, missing], [0.3, 0.4]],
            (value -> value isa AbstractVector && any(ismissing, value),),
            true,
        )
        @test whole[1] === ImputedMissingValue() && whole[2] == [0.3, 0.4]
        kept = CognitiveModeling.mark_missing_values([[0.1, missing], [0.3, 0.4]], (), true)
        @test isequal(kept, [[0.1, missing], [0.3, 0.4]])

        #A matrix, and a vector within a NamedTuple, are kept as they are
        matrices = [[0.1 missing; 0.2 0.3]]
        @test isequal(
            CognitiveModeling.mark_missing_values(matrices, (missing,), true), matrices
        )
        nested = [(; cues=[0.1, missing], choice=1)]
        @test isequal(
            CognitiveModeling.mark_missing_values(nested, (missing,), true), nested
        )
    end
end
