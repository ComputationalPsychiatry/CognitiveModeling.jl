### RUNNING THE MODELS OF A SELECTION ###

"""
    map_of_model(maps, ::Val{name})

Return the [`NameMap`](@ref) that `maps`, the `input_maps` or the `output_maps` of a
[`ModelSelection`](@ref), has for the model `name`, or `nothing` when it has none. Used by
[`context_of_model`](@ref) and [`outputs_in_names_of_selection`](@ref), and by an inference
backend.
"""
function map_of_model(maps::NamedTuple, ::Val{name}) where {name}
    return hasfield(typeof(maps), name) ? getfield(maps, name) : nothing
end

"""
    state_of_model(state, ::Val{name})

Return the state of the model `name` of a [`ModelSelection`](@ref), which `state`, the state
of the selection, keeps under the model's name, or an empty `NamedTuple` for a model without
a state, which has no entry. Used by [`context_of_model`](@ref), by the functions that rule
models out and keep their states, and by the stopping criteria of a selection.
"""
function state_of_model(state::NamedTuple, ::Val{name}) where {name}
    return hasfield(typeof(state), name) ? getfield(state, name) : (;)
end

"""
    named_state(::Val{name}, state)

Return `state`, the state of the model `name` of a [`ModelSelection`](@ref), in a
`NamedTuple` under the model's name, as the state of the selection keeps it, or an empty
`NamedTuple` for a model without a state. Used by [`initial_state_of_each_model`](@ref) and
[`timestep_of_each_model`](@ref), and by an inference backend.
"""
named_state(::Val, ::NamedTuple{()}) = (;)
named_state(::Val{name}, state) where {name} = NamedTuple{(name,)}((state,))

"""
    initial_state_of_each_model(::Val{names}, models, context)

Return the states that the models of a [`ModelSelection`](@ref) start from: the initial
state of each of `models`, a tuple of its models, named in `names`, from
[`initial_state`](@ref) with the model's own context, which
[`InitializationContext`](@ref) makes from `context`, the context of the selection, and the
model's name, under which [`named_state`](@ref) keeps the state. The models are
taken one at a time off the front of the tuple. Used by the methods of `initialize_state` of
a selection.
"""
initial_state_of_each_model(::Val{()}, ::Tuple{}, context) = (;)
function initial_state_of_each_model(::Val{names}, models::Tuple, context) where {names}
    name = first(names)
    state = initial_state(first(models), InitializationContext(context, name))
    return merge(
        named_state(Val(name), state),
        initial_state_of_each_model(Val(Base.tail(names)), Base.tail(models), context),
    )
end

"""
    context_of_model(model, ::Val{name}, context)

Return the [`ModelContext`](@ref) of the model `name` of `model`, a
[`ModelSelection`](@ref), on a timestep with the `context` of the selection: the inputs as
the model's map of its inputs passes them on, the model's own state, the previous output of
the selection under the model's own names, the model's own parameters, and the rest as it
is. Used by [`timestep_of_each_model`](@ref), and by the models of an inference backend
which run the models of a selection.
"""
function context_of_model(model, ::Val{name}, context::ModelContext) where {name}
    return ModelContext(
        map_names(context.input, map_of_model(model.input_maps, Val(name))),
        state_of_model(context.previous_state, Val(name)),
        map_names_back(context.previous_output, map_of_model(model.output_maps, Val(name))),
        getfield(context.parameters, name),
        context.timestep_size,
        context.rng,
        context.who_starts,
    )
end

"""
    outputs_in_names_of_selection(model, ::Val{name}, output_distribution)

Return `output_distribution`, what the model `name` of `model`, a [`ModelSelection`](@ref),
gave for its outputs on a timestep, under the names and in the order of the outputs of the
selection, as the model's map of its outputs gives them. Outputs with other names than the
attributes of the model say are an informative error. Used by
[`timestep_of_each_model`](@ref) and [`no_output_in_names_of_selection`](@ref), and by the
models of an inference backend which run the models of a selection.
"""
function outputs_in_names_of_selection(
    model, ::Val{name}, output_distribution::NamedTuple
) where {name}
    output_names = attribute_names(model).outputs
    outputs = map_names(output_distribution, map_of_model(model.output_maps, Val(name)))
    if !same_names(keys(outputs), output_names)
        throw(
            ArgumentError(
                "The model $name of $(describe_model(model)) gave the outputs $(keys(output_distribution)) on a timestep, which aren't the outputs in its attributes.",
            ),
        )
    end
    return NamedTuple{output_names}(outputs)
end

"""
    no_output_in_names_of_selection(model, ::Val{name}, no_output, output_distribution)

Return `no_output`, what the model `name` of `model`, a [`ModelSelection`](@ref), gave in
its [`ModelOutput`](@ref) to say which outputs it leaves out on a timestep, under the names
of the outputs of the selection: as it is when it is [`EveryOutputGiven`](@ref) or one
`Bool`, and for a `NamedTuple` one with an entry for every output, in the order of the
selection, which is `EveryOutputGiven()` for an output without a flag.
`output_distribution` is what the model gave for its outputs, under its own names. Used by
[`timestep_of_each_model`](@ref), and by the models of an inference backend which run the
models of a selection.
"""
function no_output_in_names_of_selection(
    model, ::Val, no_output::Union{EveryOutputGiven,Bool}, output_distribution::NamedTuple
)
    return no_output
end
function no_output_in_names_of_selection(
    model, name::Val, no_output::NamedTuple, output_distribution::NamedTuple
)
    no_flags = map(_ -> EveryOutputGiven(), output_distribution)
    return outputs_in_names_of_selection(model, name, merge(no_flags, no_output))
end

"""
    is_first_timestep(previous_output)

Return whether a timestep is the first of a session, from `previous_output`, the previous
output in the context of the timestep, whose outputs are all [`NoInitialValue`](@ref)
before the first timestep, unless a simulation is given others. The empty previous output of
a model without outputs counts as that of a later timestep. Decided by the type of
`previous_output`. Used by [`runs_invalid_timestep`](@ref).
"""
function is_first_timestep(
    ::NamedTuple{names,<:Tuple{Vararg{NoInitialValue}}}
) where {names}
    return true
end
#A model without outputs has an empty previous output on every timestep, which tells nothing of the first, so it counts as later, and a selection that rules the model out calls its invalid_timestep
is_first_timestep(::NamedTuple{(),Tuple{}}) = false
is_first_timestep(previous_output) = false

"""
    runs_invalid_timestep(context, ruled_out)

Return whether a model of a [`ModelSelection`](@ref) runs [`invalid_timestep`](@ref) on a
timestep instead of [`timestep_model`](@ref), from `context`, the model's own context on the
timestep, and `ruled_out`, whether the selection has ruled the model out before the
timestep: when it has, from the second timestep on, as [`is_first_timestep`](@ref) reads it
from the previous output. On the first timestep every model runs `timestep_model`, so that
the state the selection keeps for it has the types that its update gives. A flag that a
compiler traces, such as a traced Bool of Reactant.jl, can't be branched on, so a model runs
`timestep_model` then, whose outputs a simulation doesn't count once the model is ruled out.
Decided by the types where they can decide it, so that the timestep that is left out isn't
compiled. Used by [`timestep_of_each_model`](@ref), and by an inference backend.
"""
function runs_invalid_timestep(context::ModelContext, ruled_out)
    return is_first_timestep(context.previous_output) ? false : flag_to_branch_on(ruled_out)
end

"""
    flag_to_branch_on(ruled_out)

Return whether a [`ModelSelection`](@ref) has ruled out one of its models, from `ruled_out`,
its flag, 1 when it has and 0 when it hasn't, and `false` for a flag that a compiler traces,
which can't be branched on. Used by [`runs_invalid_timestep`](@ref).
"""
flag_to_branch_on(ruled_out::Integer) = !iszero(ruled_out)
flag_to_branch_on(ruled_out) = false

"""
    timestep_of_each_model(::Val{names}, models, model, context, ruled_out)

Run a timestep of each of `models`, a tuple of the models of `model`, a
[`ModelSelection`](@ref), named in `names`, on the context that [`context_of_model`](@ref)
makes of `context`: with [`invalid_timestep`](@ref) for a model that `ruled_out`, a tuple
with whether the selection has ruled out each model before the timestep, says is ruled out,
from the second timestep on, as [`runs_invalid_timestep`](@ref) says, and with
[`timestep_model`](@ref) otherwise. Return a `NamedTuple` with `outputs`, a tuple with what
each model gave for the outputs, under the names of the selection, `no_outputs`, a tuple
with which of them each leaves out, as [`no_output_in_names_of_selection`](@ref) gives it,
`new_state`, the state of each model under its name, as [`named_state`](@ref) keeps it, and
`parameters_valid`, a tuple with whether the parameters of each model are valid, as the
model gave it. The models are taken one at a time off the front of the tuple. Used by the
methods of `timestep_model` of a selection.
"""
function timestep_of_each_model(
    ::Val{()}, ::Tuple{}, model, context::ModelContext, ::Tuple{}
)
    return (; outputs=(), no_outputs=(), new_state=(;), parameters_valid=())
end
function timestep_of_each_model(
    ::Val{names}, models::Tuple, model, context::ModelContext, ruled_out::Tuple
) where {names}
    name = first(names)
    submodel = first(models)
    context_of_submodel = context_of_model(model, Val(name), context)

    #Run the model on its own context, with invalid_timestep when the selection has ruled it out, and check that it returned a ModelOutput
    output = if runs_invalid_timestep(context_of_submodel, first(ruled_out))
        invalid_timestep(submodel, context_of_submodel)
    else
        timestep_model(submodel, context_of_submodel)
    end
    output = check_model_output(output, submodel)

    #Run the other models, and put what this one gave before theirs
    others = timestep_of_each_model(
        Val(Base.tail(names)), Base.tail(models), model, context, Base.tail(ruled_out)
    )
    return (;
        outputs=(
            outputs_in_names_of_selection(model, Val(name), output.output_distribution),
            others.outputs...,
        ),
        no_outputs=(
            no_output_in_names_of_selection(
                model, Val(name), output.no_output, output.output_distribution
            ),
            others.no_outputs...,
        ),
        new_state=merge(named_state(Val(name), output.new_state), others.new_state),
        parameters_valid=(output.parameters_valid, others.parameters_valid...),
    )
end

"""
    select_by_index(values, index)

Return the element of the tuple `values` at `index`, going through the tuple one element at
a time, so that the compiler knows the types it can have. An `index` that isn't an integer,
such as a number that a compiler like Reactant.jl traces, selects without branching, with
[`select_values`](@ref), so the elements must then be numbers, or `NamedTuple`s, tuples and
arrays of numbers, of one layout. Used for what the selected model of a
[`ModelSelection`](@ref) gave.
"""
select_by_index(values::Tuple{Any}, index::Integer) = first(values)
function select_by_index(values::Tuple, index::Integer)
    return index == 1 ? first(values) : select_by_index(Base.tail(values), index - 1)
end

#A traced index can't be branched on, so the first element is selected with ifelse against the one selected from the others
select_by_index(values::Tuple{Any}, index) = first(values)
function select_by_index(values::Tuple, index)
    return select_values(
        index == 1, first(values), select_by_index(Base.tail(values), index - 1)
    )
end

"""
    outputs_of_selected_model(outputs, index)

Return what a [`ModelSelection`](@ref) gives for its outputs on a timestep, from `outputs`,
a tuple with what each of its models gave, under the names of the selection, and `index`,
the number of its selected model: those of that model when `index` is an integer, and
otherwise, as when a compiler like Reactant.jl traces it, an
[`SelectedModelOutput`](@ref) for each output, with what each model gave for it. Used by
the methods of [`timestep_model`](@ref) of a selection.
"""
outputs_of_selected_model(outputs::Tuple, index::Integer) = select_by_index(outputs, index)
function outputs_of_selected_model(outputs::Tuple, index)

    #Every model gives the outputs under the names of the selection and in their order, so each output gets what each model gave at its place
    output_names = keys(first(outputs))
    return NamedTuple{output_names}(
        map(
            (output_of_each_model...) -> SelectedModelOutput(index, output_of_each_model),
            map(values, outputs)...,
        ),
    )
end

"""
    no_output_of_selected_model(no_outputs, index, names)

Return what a [`ModelSelection`](@ref) gives for `no_output` in its [`ModelOutput`](@ref) on
a timestep, from `no_outputs`, a tuple with what each of its models gave for it, as
[`no_output_in_names_of_selection`](@ref) gives it, `index`, the number of the selected model,
and `names`, the names of the outputs of the selection in a `Val`: that of the selected
model, in the form that [`combine_no_output`](@ref) gives, so that its type is the same
whichever model is selected. Used by the methods of [`timestep_model`](@ref) of a selection,
and by those of an inference backend which sample the selected model.
"""
function no_output_of_selected_model(no_outputs::Tuple, index, names::Val)
    return combine_no_output(
        flags -> flag_of_selected_model(flags, index), names, no_outputs
    )
end

"""
    flag_of_selected_model(flags, index)

Return the flag at `index` in `flags`, a tuple with whether each model of a
[`ModelSelection`](@ref) leaves an output out on a timestep. Nothing can branch on an
`index` that a compiler traces, so the models must then agree, and it is an informative
error when they don't. Used by [`no_output_of_selected_model`](@ref).
"""
flag_of_selected_model(flags::Tuple, index::Integer) = select_by_index(flags, index)
function flag_of_selected_model(flags::Tuple, index)
    all(flag -> flag === first(flags), flags) || throw_traced_selection_leaves_output_out()
    return first(flags)
end

"""
    throw_traced_selection_leaves_output_out()

Throw the `ArgumentError` of [`flag_of_selected_model`](@ref) for models which don't agree
on whether an output is left out.
"""
@noinline function throw_traced_selection_leaves_output_out()
    return throw(
        ArgumentError(
            "On a timestep, some models of a ModelSelection left an output out, with no_output in their ModelOutput, and others gave it. Under a compiler like Reactant.jl, which traces the number of the selected model, every model must leave it out on the same timesteps, since an output that is left out is another type of value than one that is given.",
        ),
    )
end

"""
    combine_no_output(combine, names, no_outputs)

Return what a [`ModelSelection`](@ref) gives for `no_output` in its [`ModelOutput`](@ref) on
a timestep, from `no_outputs`, a tuple with what each of its models gave for it, as
[`no_output_in_names_of_selection`](@ref) gives it, and `names`, the names of the outputs of the
selection in a `Val`. `combine` takes a tuple with whether each model leaves an output out,
and returns whether the selection does. The result is [`EveryOutputGiven`](@ref) when no
model gave a flag, one `Bool` for every output when none gave a flag for single outputs, and
otherwise a `NamedTuple` with a `Bool` for each output that some model gave a flag for. A
model without a flag for an output gives it. Used by
[`no_output_of_selected_model`](@ref), and by an inference backend for a selection whose
selected model it sums out.
"""
function combine_no_output(
    combine::F, ::Val, no_outputs::Tuple{Vararg{EveryOutputGiven}}
) where {F}
    return EveryOutputGiven()
end
function combine_no_output(
    combine::F, ::Val, no_outputs::Tuple{Vararg{Union{EveryOutputGiven,Bool}}}
) where {F}
    return combine(map(no_output_as_flag, no_outputs))
end
function combine_no_output(
    combine::F, names::Val{output_names}, no_outputs::Tuple
) where {F,output_names}

    #The flag of each model for each output, in the order of the outputs
    flags_of_models = map(no_output -> flags_of_each_output(no_output, names), no_outputs)

    #Combine the flags of the models for each output on its own, and leave out the outputs that no model gave a flag for
    combined = map(
        (flags_of_output...) -> combine_no_output(combine, names, flags_of_output),
        flags_of_models...,
    )
    return without_outputs_always_given(NamedTuple{output_names}(combined))
end

"""
    no_output_as_flag(no_output)

Return whether a model leaves an output out on a timestep as a `Bool`, from `no_output`, its
flag, or [`EveryOutputGiven`](@ref) for one without a flag. Used by
[`combine_no_output`](@ref).
"""
no_output_as_flag(no_output::Bool) = no_output
no_output_as_flag(::EveryOutputGiven) = false

"""
    flags_of_each_output(no_output, ::Val{names})

Return a tuple with the flag of a model of a [`ModelSelection`](@ref) for each of the
outputs `names` of the selection on a timestep, or [`EveryOutputGiven`](@ref) for one
without a flag, from `no_output`, what the model gave for all of them, or for each. Used by
[`combine_no_output`](@ref).
"""
function flags_of_each_output(
    no_output::Union{EveryOutputGiven,Bool}, ::Val{names}
) where {names}
    return map(_ -> no_output, names)
end
function flags_of_each_output(no_output::NamedTuple{names}, ::Val{names}) where {names}
    return Tuple(no_output)
end
