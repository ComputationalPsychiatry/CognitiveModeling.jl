### THE MODELS THAT ARE RULED OUT ###

"""
    no_model_invalid(model)

Return the state `invalid_models` of `model`, a [`ModelSelection`](@ref), before its first
timestep: 0 under the name of each of its models. Used by the methods of
[`initialize_state`](@ref) of a selection, and by those of an inference backend.
"""
function no_model_invalid(model::ModelSelection)
    return NamedTuple{keys(model.models)}(ntuple(_ -> 0, Val(n_models(model))))
end

"""
    models_ruled_out_before_timestep(invalid_models, criteria)

Return which models of a [`ModelSelection`](@ref) are ruled out before a timestep, under the
name of each: those that `invalid_models`, the state of the selection before the timestep,
has as ruled out, and those whose stopping criterion is met, as `criteria`, a tuple with
what [`stopping_criterion`](@ref) of each model returned on the state that the selection
keeps for it, from [`stopping_criteria_of_models`](@ref), says. Each model's flag and
criterion are combined by [`ruled_out_or_stopped`](@ref). Used by the methods of
[`timestep_model`](@ref) of a selection, and by those of an inference backend.
"""
function models_ruled_out_before_timestep(
    invalid_models::NamedTuple{names}, criteria::Tuple
) where {names}
    return NamedTuple{names}(map(ruled_out_or_stopped, values(invalid_models), criteria))
end

"""
    ruled_out_or_stopped(ruled_out, criterion)

Return the flag of a model of a [`ModelSelection`](@ref) before a timestep, 1 when the model
is ruled out and 0 when it isn't, from `ruled_out`, its flag from the timestep before, and
`criterion`, what its [`stopping_criterion`](@ref) returned on the state that the selection
keeps for it: `ruled_out` as it is for [`NoStoppingCriterion`](@ref), and both combined with
`|` otherwise, which gives an integer from the `Bool` of a criterion and also works for a
criterion that a compiler traces. Used by [`models_ruled_out_before_timestep`](@ref).
"""
ruled_out_or_stopped(ruled_out, ::NoStoppingCriterion) = ruled_out
ruled_out_or_stopped(ruled_out, criterion) = ruled_out | criterion

"""
    models_invalid_after_timestep(model, ruled_out, parameters_valid, new_states)

Return the state `invalid_models` of `model`, a [`ModelSelection`](@ref), after a timestep:
1 for each of its models that is ruled out on the timestep, because it was ruled out before
it, as `ruled_out` from [`models_ruled_out_before_timestep`](@ref) says, or because what it
gave on the timestep rules it out for the rest of the session, as
[`model_ruled_out_by_timestep`](@ref) says from `parameters_valid`, a tuple with what each
model gave for it, and `new_states`, the state of each model under its name, and 0 for the
others. They are combined with `|`, which gives an integer, also from a `Bool`, and combines
a flag that a compiler traces too. Used by the methods of [`timestep_model`](@ref) of a
selection, and by those of an inference backend.
"""
function models_invalid_after_timestep(
    model::ModelSelection,
    ruled_out::NamedTuple{names},
    parameters_valid::Tuple,
    new_states::NamedTuple,
) where {names}
    return NamedTuple{names}(
        map(
            |,
            values(ruled_out),
            models_ruled_out_by_timestep(
                Val(names), values(model.models), parameters_valid, new_states
            ),
        ),
    )
end

"""
    models_ruled_out_by_timestep(::Val{names}, models, parameters_valid, new_states)

Return a tuple with whether what each of `models`, a tuple of the models of a
[`ModelSelection`](@ref), named in `names`, gave on a timestep rules it out for the rest of
the session, as [`model_ruled_out_by_timestep`](@ref) says from its entry in
`parameters_valid` and its state in `new_states`. The models are taken one at a time off the
front of the tuple. Used by [`models_invalid_after_timestep`](@ref).
"""
models_ruled_out_by_timestep(::Val{()}, ::Tuple{}, ::Tuple{}, new_states) = ()
function models_ruled_out_by_timestep(
    ::Val{names}, models::Tuple, parameters_valid::Tuple, new_states
) where {names}
    return (
        model_ruled_out_by_timestep(
            first(models),
            first(parameters_valid),
            state_of_model(new_states, Val(first(names))),
        ),
        models_ruled_out_by_timestep(
            Val(Base.tail(names)),
            Base.tail(models),
            Base.tail(parameters_valid),
            new_states,
        )...,
    )
end

"""
    model_ruled_out_by_timestep(model, parameters_valid, new_state)

Return whether what `model`, a model of a [`ModelSelection`](@ref), gave on a timestep rules
it out for the rest of the session: whether its parameters are invalid on the timestep, as
`parameters_valid`, what it gave for it, says when [`parameters_are_valid`](@ref) reads it.
For a selection per timestep, which samples its model on every timestep, it is whether every
one of its own models is ruled out, as the state `invalid_models` in its `new_state` says,
combined with `&`, so that flags that a compiler traces are combined too, while a timestep
on which it samples a model that is ruled out is one whose outputs it can't give, as its
`parameters_valid` says. Used by [`models_ruled_out_by_timestep`](@ref).
"""
function model_ruled_out_by_timestep(model, parameters_valid, new_state)
    return !parameters_are_valid(parameters_valid)
end
function model_ruled_out_by_timestep(
    model::SelectionWith{SelectedPerTimestep}, parameters_valid, new_state
)
    return reduce(&, values(new_state.invalid_models))
end

"""
    valid_unless_ruled_out(parameters_valid, ruled_out, criterion)

Return whether a model of a [`ModelSelection`](@ref) can give the outputs of a timestep,
from `parameters_valid`, what the model gave for it on the timestep, `ruled_out`, whether
the model was ruled out before the timestep, and `criterion`, what its
[`stopping_criterion`](@ref) returned before the timestep: [`ValidByDefault`](@ref) for a
model that gives it and has [`NoStoppingCriterion`](@ref), which is never ruled out, and the
first two combined with [`combine_parameters_valid`](@ref) otherwise, which gives a `Bool`
also when the model gives `ValidByDefault`. Used for each model of a selection by the
methods of [`timestep_model`](@ref) of a selection per timestep, and by those of an
inference backend.
"""
function valid_unless_ruled_out(::ValidByDefault, ruled_out, ::NoStoppingCriterion)
    return ValidByDefault()
end
function valid_unless_ruled_out(parameters_valid, ruled_out, criterion)
    return combine_parameters_valid(parameters_valid, iszero(ruled_out))
end

"""
    parameters_valid_of_selected_model(parameters_valid, index)

Return what a [`ModelSelection`](@ref) gives for `parameters_valid` on a timestep, from
`parameters_valid`, a tuple with what each of its models gave for it, or with whether each
can give the outputs, and `index`, the number of the selected model, which can be traced:
[`ValidByDefault`](@ref) when every model gives it, and otherwise what the selected model
gave, with `true` in place of `ValidByDefault`, as [`parameters_valid_as_flag`](@ref) gives
it, so that its type is the same whichever model is selected. Used by the methods of
[`timestep_model`](@ref) of a selection, and by those of an inference backend which sample
the selected model.
"""
function parameters_valid_of_selected_model(::Tuple{Vararg{ValidByDefault}}, index)
    return ValidByDefault()
end
function parameters_valid_of_selected_model(parameters_valid::Tuple, index)
    return select_by_index(map(parameters_valid_as_flag, parameters_valid), index)
end

"""
    parameters_valid_as_flag(parameters_valid)

Return `parameters_valid`, what a model gave for it in its [`ModelOutput`](@ref), with
`true` for [`ValidByDefault`](@ref), and as it is otherwise. Used by
[`parameters_valid_of_selected_model`](@ref).
"""
parameters_valid_as_flag(::ValidByDefault) = true
parameters_valid_as_flag(parameters_valid) = parameters_valid

"""
    states_kept_for_models(model, ::Val{names}, invalid_models, previous_state, new_states)

Return the states that `model`, a [`ModelSelection`](@ref), keeps for its models after a
timestep, under `names`, the names of the models that have a state:
[`state_kept_for_model`](@ref) of each model, whether its flag in `invalid_models`, the
state `invalid_models` of the selection after the timestep, is 1, its state in
`previous_state`, the
state of the selection before the timestep, and its state in `new_states`, what the models
gave. The models are taken one at a time. Used by the methods of [`timestep_model`](@ref) of
a selection, and by those of an inference backend.
"""
function states_kept_for_models(
    model, ::Val{()}, invalid_models, previous_state, new_states
)
    return (;)
end
function states_kept_for_models(
    model, ::Val{names}, invalid_models, previous_state, new_states
) where {names}
    name = first(names)
    kept = state_kept_for_model(
        getfield(model.models, name),
        !iszero(getfield(invalid_models, name)),
        state_of_model(previous_state, Val(name)),
        getfield(new_states, name),
    )
    return merge(
        NamedTuple{(name,)}((kept,)),
        states_kept_for_models(
            model, Val(Base.tail(names)), invalid_models, previous_state, new_states
        ),
    )
end

"""
    state_kept_for_model(model, invalid, previous_state, new_state)

Return the state that a [`ModelSelection`](@ref) keeps for `model`, one of its models, after
a timestep: what [`state_value_kept`](@ref) keeps of `previous_state` and `new_state`
for `invalid`, whether the model is ruled out on the timestep, and `new_state` for a model
that is itself a selection, in which that selection keeps the states of its own models that
are ruled out, and says in its `invalid_models` which they are. Used by
[`states_kept_for_models`](@ref).
"""
function state_kept_for_model(model, invalid, previous_state, new_state)
    return state_value_kept(invalid, previous_state, new_state)
end
function state_kept_for_model(model::ModelSelection, invalid, previous_state, new_state)
    return new_state
end

"""
    state_value_kept(invalid, previous_state, new_state)

Return the state that a [`ModelSelection`](@ref) keeps for one of its models after a
timestep: `new_state`, what the model gave, unless `invalid` says that the model is ruled
out on the timestep, when it is `previous_state`, the state the model started the timestep
from, so that the model stays at the last state it had before it was ruled out. The state
kept has the types of `new_state`, so that the state of the selection keeps its type from
one timestep to the next: it goes through `NamedTuple`s, tuples and arrays, and a number of
`previous_state` is converted to the type of the number of `new_state`, as a number before
the first timestep to one that automatic differentiation tracks. Where the two hold values
of different kinds, such as a marker before the first timestep and a number after it, the
value of `new_state` is kept. Used by [`state_kept_for_model`](@ref), and by an inference
backend for a selection that is a model of another.
"""
function state_value_kept(
    invalid, previous_state::NamedTuple{names}, new_state::NamedTuple{names}
) where {names}
    return NamedTuple{names}(
        state_value_kept(invalid, values(previous_state), values(new_state))
    )
end
function state_value_kept(
    invalid, previous_state::NTuple{n,Any}, new_state::NTuple{n,Any}
) where {n}
    return map(
        (previous_value, new_value) -> state_value_kept(invalid, previous_value, new_value),
        previous_state,
        new_state,
    )
end
function state_value_kept(invalid, previous_state::Number, new_state::Number)
    #A number of another type, such as one that automatic differentiation doesn't track, is converted to the type of the new one when it can be
    if promote_type(typeof(previous_state), typeof(new_state)) !== typeof(new_state)
        return new_state
    end
    return ifelse(invalid, convert(typeof(new_state), previous_state), new_state)
end
function state_value_kept(invalid, previous_state::AbstractArray, new_state::AbstractArray)
    #An array of another type is converted to an Array of the type of the new one when it can be
    if typeof(previous_state) !== typeof(new_state) && !(
        new_state isa Array &&
        promote_type(eltype(previous_state), eltype(new_state)) === eltype(new_state) &&
        ndims(previous_state) == ndims(new_state)
    )
        return new_state
    end
    previous_in_type_of_new = convert(typeof(new_state), previous_state)

    #A traced condition selects one element at a time
    if invalid isa Bool
        return ifelse(invalid, previous_in_type_of_new, new_state)
    end
    return select_values(invalid, previous_in_type_of_new, new_state)
end
function state_value_kept(invalid, previous_state, new_state)
    #Values of different kinds, and a value with one possible value, keep the new one, and others of the same type are selected as numbers are, unless the condition is traced
    if typeof(previous_state) !== typeof(new_state) ||
        Base.issingletontype(typeof(new_state)) ||
        !(invalid isa Bool)
        return new_state
    end
    return ifelse(invalid, previous_state, new_state)
end
