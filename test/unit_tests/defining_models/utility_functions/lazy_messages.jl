@testset "Error messages made when they are shown" begin
    @testset "A part made lazily prints as what its function returns, and calls it only then" begin
        calls = Ref(0)
        counted_repr(value) = (calls[] += 1; repr(value))
        part = CognitiveModeling.lazily(counted_repr, :reward)
        message = lazy"The model has no state named $part."
        @test calls[] == 0
        @test string(message) == "The model has no state named :reward."
        @test calls[] == 1

        #A function of several arguments, and one of none
        @test string(CognitiveModeling.lazily(join, (:cue, :reward), ", ")) == "cue, reward"
        @test string(CognitiveModeling.lazily(() -> "nothing to add")) == "nothing to add"
    end

    @testset "The errors of the checks that run with a model have messages that are made when they are shown" begin
        #A parameter outside its domain
        outside_domain = try
            CognitiveModeling.throw_outside_bounds(
                ModelWithAttributes(),
                :learning_rate,
                1.5,
                Domain(; lower=0, upper=1),
                nothing,
            )
        catch error
            error
        end
        @test outside_domain isa ParameterDomainError
        @test outside_domain.message isa LazyString
        @test sprint(showerror, outside_domain) ==
            "ParameterDomainError: The parameter learning_rate of a cognitive model of type ModelWithAttributes is 1.5, which is outside its domain, from 0 to 1."

        #The state of a selection that isn't the number of a model, and too few selection probabilities
        not_a_model = try
            CognitiveModeling.model_index(0, Val(3))
        catch error
            error
        end
        @test not_a_model isa ArgumentError && not_a_model.msg isa LazyString
        too_few = try
            CognitiveModeling.check_probability_for_each_model([0.5, 0.5], Val(3))
        catch error
            error
        end
        @test too_few isa ArgumentError && too_few.msg isa LazyString
    end
end
