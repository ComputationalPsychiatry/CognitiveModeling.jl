@testset "Reading and combining stopping criteria" begin
    #A model without a criterion never signals a stop, and a criterion is read as it is otherwise
    @test CognitiveModeling.stopping_criterion_is_met(NoStoppingCriterion()) === false
    @test CognitiveModeling.stopping_criterion_is_met(true) === true
    @test CognitiveModeling.stopping_criterion_is_met(false) === false

    #Either of two models: without a criterion in either, the combination has none, and with one, it is that one
    either = CognitiveModeling.stopping_criterion_of_either
    @test either(NoStoppingCriterion(), NoStoppingCriterion()) === NoStoppingCriterion()
    @test either(NoStoppingCriterion(), true) === true
    @test either(false, NoStoppingCriterion()) === false
    @test either(true, false) === true
    @test either(false, false) === false

    #Both of two models: a model without a criterion never stops, so neither do both
    both = CognitiveModeling.stopping_criterion_of_both
    @test both(NoStoppingCriterion(), NoStoppingCriterion()) === NoStoppingCriterion()
    @test both(NoStoppingCriterion(), true) === NoStoppingCriterion()
    @test both(true, NoStoppingCriterion()) === NoStoppingCriterion()
    @test both(true, false) === false
    @test both(true, true) === true

    #Whether a model of a selection is ruled out before a timestep: a flag with no criterion is the flag
    ruled_out_or_stopped = CognitiveModeling.ruled_out_or_stopped
    @test ruled_out_or_stopped(true, NoStoppingCriterion()) === true
    @test ruled_out_or_stopped(false, NoStoppingCriterion()) === false
    @test ruled_out_or_stopped(false, true) === true

    #The types are known from those of the criteria
    @test @inferred(either(NoStoppingCriterion(), NoStoppingCriterion())) ===
        NoStoppingCriterion()
    @test @inferred(both(NoStoppingCriterion(), false)) === NoStoppingCriterion()
end
