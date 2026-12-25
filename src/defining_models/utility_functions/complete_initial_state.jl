### THE INITIAL STATE OF A MODEL, WITH THE STATES THAT initialize_state LEAVES OUT ###

"""
    initial_state(model::AbstractSubmodel, context::InitializationContext)

Return the state that `model` starts from: what [`initialize_state`](@ref) gives for it,
completed by [`complete_initial_state`](@ref). Used wherever a simulation, an instantiated
model or a [`ModelSelection`](@ref) starts a model.
"""
function initial_state(model::AbstractSubmodel, context::InitializationContext)
    return complete_initial_state(model, context, initialize_state(model, context))
end

#The names are compared when the code is compiled, so that completing a state costs nothing when the model starts
"""
    complete_initial_state(model::AbstractSubmodel, context::InitializationContext, state,
                           left_out_submodel_states=nothing)

Return `state`, what [`initialize_state`](@ref) of `model` gave, with every state in the
attributes of `model`, as [`get_attribute_names`](@ref) gives them, in their order: the
states in `state` as they are, the state of a submodel that it leaves out from the
submodel's own `initialize_state`, with the context of the submodel, which
[`InitializationContext`](@ref) makes from `context`, and every other state as
[`NoInitialValue`](@ref). The state of a submodel, given or from its own
`initialize_state`, is completed in the same way, by [`complete_submodel_state`](@ref).
`left_out_submodel_states`, when it is given, has the states of the submodels that `state`
leaves out, as an inference backend gives them, which then aren't started here. A name in
`state` that isn't a state of `model` is an error. Anything other than a `NamedTuple` is
returned as it is, for the checks of the names to report. Used by
[`initial_state`](@ref) and by the models of an inference backend that start a model.
"""
function complete_initial_state(
    model::AbstractSubmodel,
    context::InitializationContext,
    state::NamedTuple,
    left_out_submodel_states=nothing,
)
    state_names = get_attribute_names(model).states

    #A name that isn't a state of the model is an error
    unknown_names = names_not_among(state, Val(state_names))
    isempty(unknown_names) || throw_unknown_state_names(model, unknown_names, state_names)

    #The state of each submodel with a state, given or left out
    submodels_of_model = submodels(model)
    submodel_states = completed_states_of_submodels(
        Val(keys(submodels_of_model)),
        values(submodels_of_model),
        context,
        state,
        left_out_submodel_states,
    )

    #Every state of the model, in the order of its attributes
    return states_in_order(Val(state_names), submodel_states, state)
end
function complete_initial_state(
    model::AbstractSubmodel,
    context::InitializationContext,
    state,
    left_out_submodel_states=nothing,
)
    return state
end

#The same steps as complete_initial_state, in a function of its own so that they are inferred. Julia stops inferring a function that is called from inside itself with an argument whose type it can't tell is simpler, and the state that a submodel's initialize_state gives is such an argument. If complete_initial_state completed the states of the submodels too, it would receive one inside itself for every submodel whose state is left out. This function only does when a submodel whose state is left out has a submodel whose state is left out too
"""
    complete_submodel_state(submodel::AbstractSubmodel, context::InitializationContext,
                            state)

Return `state`, the state of `submodel`, a submodel of a model, which the model gave or the
submodel's own [`initialize_state`](@ref) gave, completed as
[`complete_initial_state`](@ref) completes the state of a model, with the submodel's
`context`. Used by [`completed_state_of_submodel`](@ref).
"""
function complete_submodel_state(
    submodel::AbstractSubmodel, context::InitializationContext, state::NamedTuple
)
    state_names = get_attribute_names(submodel).states

    #A name that isn't a state of the submodel is an error
    unknown_names = names_not_among(state, Val(state_names))
    isempty(unknown_names) ||
        throw_unknown_state_names(submodel, unknown_names, state_names)

    #The state of each of its own submodels with a state, given or left out
    submodels_of_submodel = submodels(submodel)
    submodel_states = completed_states_of_submodels(
        Val(keys(submodels_of_submodel)),
        values(submodels_of_submodel),
        context,
        state,
        nothing,
    )

    #Every state of the submodel, in the order of its attributes
    return states_in_order(Val(state_names), submodel_states, state)
end
function complete_submodel_state(
    submodel::AbstractSubmodel, context::InitializationContext, state
)
    return state
end

"""
    completed_states_of_submodels(Val(names), submodels_of_model::Tuple, context, state,
                                  left_out_submodel_states)

Return the state of each submodel with a state in `submodels_of_model`, the submodels of a
model, named in `names`, in a `NamedTuple` under their names, as
[`completed_state_of_submodel`](@ref) gives it, from `state`, the initial state of the
model, and `context`, its context, taking one submodel at a time off the front of the
tuple. Used by [`complete_initial_state`](@ref) and [`complete_submodel_state`](@ref).
"""
completed_states_of_submodels(::Val{()}, ::Tuple{}, context, state, left_out) = (;)
function completed_states_of_submodels(
    ::Val{names}, submodels_of_model::Tuple, context, state, left_out_submodel_states
) where {names}
    name = first(names)
    others = completed_states_of_submodels(
        Val(Base.tail(names)),
        Base.tail(submodels_of_model),
        context,
        state,
        left_out_submodel_states,
    )

    #A submodel without a state has none in the state of the model
    submodel = first(submodels_of_model)
    isempty(get_attribute_names(submodel).states) && return others
    completed = completed_state_of_submodel(
        submodel,
        InitializationContext(context, name),
        Val(hasfield(typeof(state), name)),
        state,
        Val(name),
        left_out_submodel_states,
    )
    return merge(NamedTuple{(name,)}((completed,)), others)
end

"""
    completed_state_of_submodel(submodel, context, Val(given), state, Val(name),
                                left_out_submodel_states)

Return the state of `submodel`, named `name`, with its own `context`: the state that
`state`, the initial state of the model that holds it, has for it when `given` is `true`,
and otherwise its state in `left_out_submodel_states`, or, when that is `nothing`, what the
submodel's own [`initialize_state`](@ref) gives, completed by
[`complete_submodel_state`](@ref). Used by [`completed_states_of_submodels`](@ref).
"""
function completed_state_of_submodel(
    submodel, context, ::Val{true}, state, ::Val{name}, left_out_submodel_states
) where {name}
    return complete_submodel_state(submodel, context, getfield(state, name))
end
function completed_state_of_submodel(
    submodel, context, ::Val{false}, state, ::Val{name}, ::Nothing
) where {name}
    return complete_submodel_state(submodel, context, initialize_state(submodel, context))
end
function completed_state_of_submodel(
    submodel, context, ::Val{false}, state, ::Val{name}, left_out_submodel_states
) where {name}
    return getfield(left_out_submodel_states, name)
end

"""
    names_not_among(values::NamedTuple, Val(names))

Return the names of `values` that aren't in `names`, in a tuple, in the order of `values`.
Used by [`complete_initial_state`](@ref) and [`complete_submodel_state`](@ref).
"""
@generated function names_not_among(
    ::NamedTuple{given_names}, ::Val{names}
) where {given_names,names}
    unknown_names = filter(name -> !(name in names), given_names)
    return Expr(:tuple, map(QuoteNode, unknown_names)...)
end

#A function of its own, which isn't inlined, so that completing a state holds no strings where every name is a state
"""
    throw_unknown_state_names(model, unknown_names, state_names)

Throw an `ArgumentError` which says that the initial state of `model` has the names
`unknown_names`, which aren't among its states, `state_names`. Used by
[`complete_initial_state`](@ref) and [`complete_submodel_state`](@ref).
"""
@noinline function throw_unknown_state_names(model, unknown_names, state_names)
    return throw(
        ArgumentError(
            "The initial state of $(describe_model(model)) has $unknown_names, which aren't among its states, $state_names. initialize_state gives the states that have a value before the first timestep, under the names in the model's attributes, and every other state starts as NoInitialValue().",
        ),
    )
end

"""
    states_in_order(Val(names), submodel_states::NamedTuple, state::NamedTuple)

Return the states of a model named in `names`, in that order, in a `NamedTuple`: those in
`submodel_states`, then those in `state`, and [`NoInitialValue`](@ref) for every other. Used
by [`complete_initial_state`](@ref) and [`complete_submodel_state`](@ref).
"""
@generated function states_in_order(
    ::Val{names},
    submodel_states::NamedTuple{submodel_names},
    state::NamedTuple{given_names},
) where {names,submodel_names,given_names}
    entries = map(names) do name
        if name in submodel_names
            :(getfield(submodel_states, $(QuoteNode(name))))
        elseif name in given_names
            :(getfield(state, $(QuoteNode(name))))
        else
            :(NoInitialValue())
        end
    end
    return :(NamedTuple{$names}(($(entries...),)))
end
