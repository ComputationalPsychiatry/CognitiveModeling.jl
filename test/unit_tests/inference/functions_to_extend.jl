#A distribution of one's own whose values have components which are independent, each with a probability of being true:
#with names, in a NamedTuple, or with numbers, in a vector. It has a method of each function for both ways of saying which
#components are meant. Since the components are independent, the others are left out, and known ones change nothing
struct IndependentCoins{Tprobabilities}
    probabilities::Tprobabilities
end
function CognitiveModeling.marginal_distribution(
    coins::IndependentCoins{<:NamedTuple}, ::Val{names}
) where {names}
    return IndependentCoins(NamedTuple{names}(coins.probabilities))
end
function CognitiveModeling.marginal_distribution(
    coins::IndependentCoins{<:AbstractVector}, components::AbstractVector{<:Integer}
)
    return IndependentCoins(coins.probabilities[components])
end
function CognitiveModeling.conditional_distribution(
    coins::IndependentCoins{<:NamedTuple}, ::Val{name}, known_components::NamedTuple
) where {name}
    return (; probability=coins.probabilities[name], given=keys(known_components))
end
function CognitiveModeling.conditional_distribution(
    coins::IndependentCoins{<:AbstractVector}, component::Integer, known_components::Pair
)
    return (; probability=coins.probabilities[component], given=first(known_components))
end

@testset "Functions that the distribution of an output can implement" begin
    @testset "A distribution without a method of marginal_distribution or conditional_distribution is an informative error" begin
        @test_throws "There is no marginal_distribution method for a distribution of type Float64 with the components Val{(:choice,)}(). Add a method CognitiveModeling.marginal_distribution(distribution::Float64, components) which returns the distribution of the components that are kept, with the others marginalized: named in a Val, as in Val((:choice, :response_time)), or by their numbers, as in [1, 3]." CognitiveModeling.marginal_distribution(
            0.5, Val((:choice,))
        )
        @test_throws "There is no conditional_distribution method for a distribution of type Float64 with the component 2 and the known components [1, 3] => [0.3, 0.8]. Add a method CognitiveModeling.conditional_distribution(distribution::Float64, component, known_components) which returns the distribution of the component given the known ones, with the others marginalized: with the component named in a Val, as in Val(:response_time), and the known ones in a NamedTuple, as in (; choice = true), or with the number of the component, as in 2, and a Pair of the numbers of the known ones and their values, as in [1, 3] => [0.3, 0.8]." CognitiveModeling.conditional_distribution(
            0.5, 2, [1, 3] => [0.3, 0.8]
        )

        #A distribution with methods for names has none for numbers
        named = IndependentCoins((; left=0.2, middle=0.5, right=0.9))
        @test_throws "There is no marginal_distribution method for a distribution of type IndependentCoins{@NamedTuple{left::Float64, middle::Float64, right::Float64}} with the components [1, 3]." CognitiveModeling.marginal_distribution(
            named, [1, 3]
        )
        @test_throws "There is no conditional_distribution method for a distribution of type IndependentCoins{@NamedTuple{left::Float64, middle::Float64, right::Float64}} with the component 2 and the known components [1] => Bool[1]." CognitiveModeling.conditional_distribution(
            named, 2, [1] => [true]
        )

        #Either error says how to do without a method: by treating a value as missing as a whole where any of its components is
        whole_value_missing = "Or treat a value as missing as a whole where any of its components is, which needs no method: give missing in every column of the value on those rows, or build the value from its columns with a function, as in (:choice, :response_time) => ((choice, response_time) -> (; choice, response_time)), which makes the whole value missing when any of its columns is. A vector is missing as a whole where any of its elements is with a function among the values that stand for a missing one, as in value -> value isa AbstractVector && any(ismissing, value)."
        @test_throws whole_value_missing CognitiveModeling.marginal_distribution(
            0.5, Val((:choice,))
        )
        @test_throws whole_value_missing CognitiveModeling.conditional_distribution(
            0.5, Val(:rt), (; choice=true)
        )
        #The default methods throw through the fallbacks, which extensions add methods to for the distributions of other packages
        @test_throws "There is no marginal_distribution method for a distribution of type Float64" CognitiveModeling.fallback_marginal_distribution(
            0.5, Val((:choice,))
        )
        @test_throws "There is no conditional_distribution method for a distribution of type Float64" CognitiveModeling.fallback_conditional_distribution(
            0.5, Val(:rt), (; choice=true)
        )

        #An extension which also looks in another package adds a sentence on what can be added there, before the way without a method
        @test_throws "[1, 3]. An extension's other way. Or treat a value as missing as a whole" CognitiveModeling.throw_no_method_for_components(
            :marginal, 0.5, (Val((:choice,)),), "An extension's other way."
        )
        @test_throws "[1, 3] => [0.3, 0.8]. An extension's other way. Or treat a value" CognitiveModeling.throw_no_method_for_components(
            :conditional, 0.5, (2, [1] => [0.3]), "An extension's other way."
        )
    end

    @testset "A distribution of one's own has methods for the components it has: by name, in a Val, or by number" begin
        named = IndependentCoins((; left=0.2, middle=0.5, right=0.9))
        @test CognitiveModeling.marginal_distribution(named, Val((:right, :left))) ===
            IndependentCoins((; right=0.9, left=0.2))
        @test CognitiveModeling.conditional_distribution(
            named, Val(:middle), (; left=true)
        ) === (; probability=0.5, given=(:left,))

        numbered = IndependentCoins([0.2, 0.5, 0.9])
        @test CognitiveModeling.marginal_distribution(numbered, [1, 3]).probabilities ==
            [0.2, 0.9]
        @test CognitiveModeling.conditional_distribution(
            numbered, 2, [1, 3] => [true, false]
        ) == (; probability=0.5, given=[1, 3])
    end

    @testset "The functions that the distribution of an output can implement are public, but not exported" begin
        for name in (:marginal_distribution, :conditional_distribution)
            @test Base.ispublic(CognitiveModeling, name)
            @test !Base.isexported(CognitiveModeling, name)
        end
        #What they fall back on, and their error, stay internal
        for name in (
            :fallback_marginal_distribution,
            :fallback_conditional_distribution,
            :throw_no_method_for_components,
        )
            @test !Base.ispublic(CognitiveModeling, name)
        end
    end
end
