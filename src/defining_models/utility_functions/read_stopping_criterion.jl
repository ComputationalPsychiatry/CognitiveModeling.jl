### WHETHER A STOPPING CRITERION IS MET ###

"""
    stopping_criterion_is_met(criterion)

Return whether `criterion`, what [`stopping_criterion`](@ref) returned, says that a model
has signaled for a session to stop: `false` for [`NoStoppingCriterion`](@ref), and the
criterion itself otherwise. Used by the loops of simulations and of fitted sessions, which
read a criterion only through this function, so that the check compiles away when no model
has a criterion.
"""
stopping_criterion_is_met(::NoStoppingCriterion) = false
stopping_criterion_is_met(criterion) = criterion

"""
    stopping_criterion_of_either(first_criterion, second_criterion)

Return whether the stopping criterion of either of two models is met, from what
[`stopping_criterion`](@ref) returned for each: [`NoStoppingCriterion`](@ref) when neither
has a criterion, the other one when one of them has none, and both combined with `|`
otherwise, which also works for a criterion that a compiler traces. Used for a cognitive
model and its environment by [`stopping_criterion_of_either_model`](@ref).
"""
function stopping_criterion_of_either(::NoStoppingCriterion, ::NoStoppingCriterion)
    return NoStoppingCriterion()
end
stopping_criterion_of_either(::NoStoppingCriterion, second_criterion) = second_criterion
stopping_criterion_of_either(first_criterion, ::NoStoppingCriterion) = first_criterion
function stopping_criterion_of_either(first_criterion, second_criterion)
    return first_criterion | second_criterion
end

"""
    stopping_criterion_of_both(first_criterion, second_criterion)

Return whether the stopping criteria of two models are both met, from what
[`stopping_criterion`](@ref) returned for each: [`NoStoppingCriterion`](@ref) when either of
them has none, and both combined with `&` otherwise, which also works for a criterion that a
compiler traces. Used for the models of a [`ModelSelection`](@ref) by
[`stopping_criterion_of_every_model`](@ref).
"""
function stopping_criterion_of_both(::NoStoppingCriterion, ::NoStoppingCriterion)
    return NoStoppingCriterion()
end
stopping_criterion_of_both(::NoStoppingCriterion, second_criterion) = NoStoppingCriterion()
stopping_criterion_of_both(first_criterion, ::NoStoppingCriterion) = NoStoppingCriterion()
function stopping_criterion_of_both(first_criterion, second_criterion)
    return first_criterion & second_criterion
end
