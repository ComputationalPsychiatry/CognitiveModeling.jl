### THE OUTPUTS OF THE MODELS COMBINED FOR EACH OUTPUT ###
"""
    combine_each_output(combine, outputs_of_models)

Return what a [`ModelSelection`](@ref) gives for each of its outputs on a timestep, in a
`NamedTuple`: `combine` of what each of its models gave for the output, in a tuple in the
order of the models. `outputs_of_models` is a tuple with the outputs of each model, each a
`NamedTuple` with the names and the order of the outputs of the selection. It goes through
the outputs one at a time, with [`combine_first_of_each`](@ref), so that the compiler knows
the type of what each model gave for each output, also when the outputs are of different
types. Used by [`mix_outputs_unless_left_out`](@ref) and by the methods of
[`turing_timestep_model`](@ref) of a selection which a fit samples.
"""
function combine_each_output(
    combine::F, outputs_of_models::Tuple{NamedTuple{names},Vararg{NamedTuple{names}}}
) where {F,names}
    return NamedTuple{names}(combine_first_of_each(combine, map(Tuple, outputs_of_models)))
end

"""
    combine_first_of_each(combine, outputs_of_models)

Return a tuple with `combine` of what each model gave for each output: of the first element
of every tuple in `outputs_of_models`, a tuple with the outputs of each model in a tuple,
followed by the same of the elements after the first, until none are left. Used by
[`combine_each_output`](@ref).
"""
function combine_first_of_each(
    combine::F, outputs_of_models::Tuple{Tuple{},Vararg{Tuple{}}}
) where {F}
    return ()
end
function combine_first_of_each(combine::F, outputs_of_models::Tuple) where {F}
    return (
        combine(map(first, outputs_of_models)),
        combine_first_of_each(combine, map(Base.tail, outputs_of_models))...,
    )
end

"""
    mix_each_output(log_weights, outputs_of_models, no_output)

Return what a [`ModelSelection`](@ref) whose selected model a fit sums out gives for each of
its outputs on a timestep, in a `NamedTuple`, from `outputs_of_models`, a tuple with the
outputs of each model, as [`combine_each_output`](@ref) takes them, `log_weights`, a tuple
with the logarithm of the weight of each model, and `no_output`, which outputs the models
leave out, from [`agreed_no_output`](@ref). The output of a selection with one output is its
[`mixture_output`](@ref), a distribution which is scored as any other. The outputs of a
selection with more are each a [`jointly_mixed_output`](@ref), which are scored together, so
that every output of a timestep is from the same model. How many outputs there are is in the
type of `outputs_of_models`, so that the compiler knows which of the two it is. An output
that is left out is [`NoValue`](@ref) when what the models gave in its place can't be mixed,
as [`can_be_mixed`](@ref) says, and otherwise mixed like any other, so that its type is the
same on every timestep. Used by the methods of [`turing_timestep_model`](@ref) of a
selection which a fit sums out.
"""
function mix_each_output(
    log_weights::Tuple,
    outputs_of_models::Tuple{NamedTuple{<:Any,<:Tuple{Any}},Vararg{NamedTuple}},
    no_output,
)
    return mix_outputs_unless_left_out(
        mixture_output, log_weights, outputs_of_models, no_output
    )
end
function mix_each_output(log_weights::Tuple, outputs_of_models::Tuple, no_output)
    return mix_outputs_unless_left_out(
        jointly_mixed_output, log_weights, outputs_of_models, no_output
    )
end

"""
    agreed_no_output(log_weights, no_outputs, names)

Return what a [`ModelSelection`](@ref) whose selected model a fit sums out gives for
`no_output` in its [`ModelOutput`](@ref) on a timestep, from `no_outputs`, a tuple with what
each of its models gave for it, `log_weights`, a tuple with the logarithm of the weight of
each model on the timestep, and `names`, the names of its outputs in a `Val`: what the
models agree on for each output, as [`agreed_flag`](@ref) gives it, in the form that
[`combine_no_output`](@ref) gives. Used by the methods of [`turing_timestep_model`](@ref) of
a selection which a fit sums out.
"""
function agreed_no_output(log_weights::Tuple, no_outputs::Tuple, names::Val)
    return combine_no_output(flags -> agreed_flag(log_weights, flags), names, no_outputs)
end

"""
    agreed_flag(log_weights, flags)

Return whether the models of a [`ModelSelection`](@ref) whose selected model a fit sums out
leave an output out on a timestep, from `flags`, a tuple with whether each of them does, and
`log_weights`, a tuple with the logarithm of the weight of each. Every model with a weight
must agree, or an informative error is thrown. A model without weight, such as one that is
ruled out, can't give the outputs, so its flag doesn't count, unless no model has a weight,
when it is the flag of the first. Used by [`agreed_no_output`](@ref).
"""
function agreed_flag(log_weights::Tuple, flags::Tuple)

    #Whether any model with a weight leaves the output out, and whether any gives it
    left_out = any(
        map((log_weight, flag) -> flag & !is_minus_infinity(log_weight), log_weights, flags)
    )
    given = any(
        map(
            (log_weight, flag) -> !flag & !is_minus_infinity(log_weight), log_weights, flags
        ),
    )
    left_out && given && throw_models_do_not_agree_on_no_output()
    return left_out || (!given && first(flags))
end

"""
    throw_models_do_not_agree_on_no_output()

Throw the `ArgumentError` of [`agreed_flag`](@ref) for models of a [`ModelSelection`](@ref)
which don't agree on whether an output is left out on a timestep.
"""
@noinline function throw_models_do_not_agree_on_no_output()
    return throw(
        ArgumentError(
            "On a timestep, some models of a ModelSelection left an output out, with no_output in their ModelOutput, and others gave it, but a fit which sums the selected model out mixes the output from what every model gives for it, or leaves it out when all of them do.",
        ),
    )
end

"""
    mix_outputs_unless_left_out(mix, log_weights, outputs_of_models, no_output)

Return `mix` of `log_weights` and what the models gave for an output, for each output of
`outputs_of_models`, as [`mix_each_output`](@ref) describes, in a `NamedTuple`: `mix` is
[`mixture_output`](@ref) or [`jointly_mixed_output`](@ref). An output that is left out, as
`no_output` says, and can't be mixed from what the models gave in its place, as
[`can_be_mixed`](@ref) says, is [`NoValue`](@ref). Used by `mix_each_output`.
"""
function mix_outputs_unless_left_out(
    mix::F,
    log_weights::Tuple,
    outputs_of_models::Tuple{NamedTuple{names},Vararg{NamedTuple{names}}},
    no_output,
) where {F,names}

    #Whether each output is left out is put after what the models gave for it, so that the outputs are gone through one at a time with it
    is_left_out = NamedTuple{names}(map(name -> leaves_out(no_output, name), names))
    return combine_each_output((outputs_of_models..., is_left_out)) do given_for_output
        given_by_models = Base.front(given_for_output)
        if last(given_for_output) && !can_be_mixed(given_by_models)
            return NoValue()
        else
            return mix(log_weights, given_by_models)
        end
    end
end

"""
    can_be_mixed(given_by_models)

Return whether every element of `given_by_models`, a tuple with what each model of a
[`ModelSelection`](@ref) gave for an output on a timestep, is a distribution, or a
[`Deterministic`](@ref) with a [`PointMassValue`](@ref), as a mixture takes them. Decided by
their types. Used by [`mix_outputs_unless_left_out`](@ref).
"""
can_be_mixed(::Tuple{Vararg{Union{Distribution,Deterministic{<:PointMassValue}}}}) = true
can_be_mixed(::Tuple) = false
