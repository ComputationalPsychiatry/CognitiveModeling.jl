using CognitiveModeling:
    check_no_output, map_given_outputs, given_distributions, select_distributions_to_save

@testset "Outputs that a model leaves out on a timestep" begin
    outputs = (; choice=0.7, rating=0.2, bet=0.4)

    @testset "The flag is a Bool for every output, or a Bool for outputs that the model gives" begin
        for no_output in (EveryOutputGiven(), true, false, (;), (; bet=true, choice=false))
            @test check_no_output(no_output, outputs) === no_output
            @test ModelOutput(outputs; no_output).no_output === no_output
        end

        #A name that isn't an output is an error which says both
        message = try
            ModelOutput(outputs; no_output=(; confidence=true))
        catch error
            sprint(showerror, error)
        end
        @test occursin("(:confidence,)", message) &&
            occursin("(:choice, :rating, :bet)", message)

        #So is anything that isn't a Bool, such as a number, which says the type that it has
        for no_output in (1, nothing, (; choice=1), (true, false), [true])
            message = try
                ModelOutput(outputs; no_output)
            catch error
                sprint(showerror, error)
            end
            @test occursin("no_output of a ModelOutput must be a Bool", message)
            @test occursin(string(typeof(no_output)), message)
        end
    end

    @testset "What an output is made into is only made for those that are given" begin
        made = Symbol[]
        function make_and_record(value)
            push!(made, value)
            return value
        end
        names = (; choice=:choice, rating=:rating, bet=:bet)
        for (no_output, left_out) in (
            EveryOutputGiven() => (),
            false => (),
            true => (:choice, :rating, :bet),
            (;) => (),
            (; rating=false) => (),
            (; rating=true) => (:rating,),
            (; bet=true, choice=true) => (:choice, :bet),
            (; bet=true, choice=false) => (:bet,),
            (; choice=true, rating=true, bet=true) => (:choice, :rating, :bet),
        )
            empty!(made)
            given = map_given_outputs(make_and_record, names, no_output)
            @test keys(given) === keys(names)
            for name in keys(names)
                @test given[name] === (name in left_out ? NoValue() : name)
            end
            #In the order of the outputs, so that a simulation samples them in it
            @test made == [name for name in keys(names) if !(name in left_out)]
        end
    end

    @testset "The compiler knows the types it can have, up to one flag for each of two outputs" begin
        types_of(no_output) = Base.uniontypes(
            only(
                Base.return_types(
                    given_distributions, (typeof(outputs), typeof(no_output))
                ),
            ),
        )
        @test types_of(EveryOutputGiven()) == [typeof(outputs)]
        @test length(types_of(true)) == 2
        @test all(isconcretetype, types_of(true))
        @test length(types_of((; bet=true))) == 2
        @test all(isconcretetype, types_of((; bet=true)))
        #And it costs nothing when no output is left out
        @test @inferred(given_distributions(outputs, EveryOutputGiven())) === outputs
    end

    @testset "More flags than have a branch for each combination give the same" begin
        many = NamedTuple{Tuple(Symbol.(:output_, 1:7))}(ntuple(identity, 7))
        flags = NamedTuple{keys(many)[2:7]}((true, false, true, false, false, true))
        @test length(flags) > CognitiveModeling.MOST_OUTPUTS_BRANCHED_OVER
        given = given_distributions(many, flags)
        @test Tuple(given) === (1, NoValue(), 3, NoValue(), 5, 6, NoValue())
        @test keys(given) === keys(many)
    end

    @testset "A model without outputs can give the flag too" begin
        for no_output in (EveryOutputGiven(), true, false, (;))
            @test given_distributions((;), no_output) === (;)
        end
    end

    @testset "What is saved of the distributions has NoValue for an output that is left out" begin
        @test select_distributions_to_save(outputs, true, Val(())) === (;)
        @test select_distributions_to_save(outputs, true, Val((:bet,))) ===
            (; bet=NoValue())
        @test select_distributions_to_save(
            outputs, (; choice=true), Val(SaveEverything())
        ) === (; choice=NoValue(), rating=0.2, bet=0.4)
    end

    @testset "The distributions that a simulation saves have NoValue where the outputs that were sampled do, with one type for each type of the outputs" begin
        distributions_of_outputs = CognitiveModeling.distributions_of_outputs
        sampled(model_output) = map_given_outputs(
            x -> 10x, model_output.output_distribution, model_output.no_output
        )
        for no_output in
            (EveryOutputGiven(), true, false, (; bet=true), (; choice=false, bet=true))
            model_output = ModelOutput(outputs; no_output)
            @test distributions_of_outputs(model_output, sampled(model_output)) ===
                given_distributions(outputs, no_output)
        end

        #Both together have one of two types when every output is left out with one flag
        save_both(model_output, output) =
            (; output, distributions=distributions_of_outputs(model_output, output))
        sample_and_save(model_output) = save_both(model_output, sampled(model_output))
        types = Base.uniontypes(
            only(
                Base.return_types(
                    sample_and_save, (typeof(ModelOutput(outputs; no_output=true)),)
                ),
            ),
        )
        @test length(types) == 2 && all(isconcretetype, types)

        #What a model without the flag gives is kept as it is, also where the output is NoValue
        @test distributions_of_outputs(
            ModelOutput((; choice=Deterministic(NoValue()))), (; choice=NoValue())
        ) === (; choice=Deterministic(NoValue()))
    end

    @testset "Whether a single output is left out, and what a missing value of one that is left out becomes" begin
        leaves_out = CognitiveModeling.leaves_out
        @test !leaves_out(EveryOutputGiven(), :choice)
        @test leaves_out(true, :choice) && !leaves_out(false, :choice)
        @test leaves_out((; choice=true, bet=false), :choice)
        @test !leaves_out((; choice=true, bet=false), :bet)
        @test !leaves_out((; choice=true, bet=false), :rating)

        #One flag for every output is read first, and then no single output is left out
        @test CognitiveModeling.leaves_out_every_output(true)
        for no_output in (false, EveryOutputGiven(), (; choice=true))
            @test !CognitiveModeling.leaves_out_every_output(no_output)
        end
        @test CognitiveModeling.flags_of_single_outputs(false) === EveryOutputGiven()
        for no_output in (EveryOutputGiven(), (; choice=true))
            @test CognitiveModeling.flags_of_single_outputs(no_output) === no_output
        end

        #A value that would be sampled becomes NoValue, and a marker that a model receives stays
        value_left_out = CognitiveModeling.value_left_out
        for value in (0.5, ImputedMissingValue(), SimulatedMissingValue(), NoValue())
            @test value_left_out(value) === NoValue()
        end
        @test value_left_out(UnimputedMissingValue()) === UnimputedMissingValue()
    end
end
