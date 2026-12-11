### THE STATE THAT A MODEL STARTS FROM IN A FIT ###

#A model starts as in a simulation, from its initial state completed with complete_initial_state, where the state of a submodel that the model leaves out comes from the submodel's own Turing.jl model, so that a submodel which samples its initial state samples it as variables of the fit
#The sessions, the models of a ModelSelection and the submodels whose state a model leaves out start from three Turing.jl models with the same steps, so that none of them runs inside itself: Julia gives up on following a Turing.jl model that runs inside itself with arguments of other types, as one model for all three would for a model of a selection, or for a submodel whose state is left out, and the compiler then doesn't know the type of the state that a session starts from
"""
    turing_initial_state(model::AbstractSubmodel, context::InitializationContext)

Turing.jl model which gives the state that `model` starts from in a fit: what
[`turing_initialize_state`](@ref) gives for it, completed by
[`CognitiveModeling.complete_initial_state`](@ref) as in a simulation, where the state of a
submodel that it leaves out comes from [`turing_initial_state_of_submodel`](@ref), run under
the submodel's name, so that a submodel which samples its initial state has its variables
under that name. The variables that `model` samples itself keep their names. Used by the
sessions.
"""
Turing.@model function turing_initial_state(
    model::AbstractSubmodel, context::InitializationContext
)

    #The state that the model gives itself, with its variables as it names them
    given_state ~ to_submodel(turing_initialize_state(model, context), false)

    #The state of each submodel with a state that it leaves out, each from its own model, under the submodel's name
    state_models, names = models_of_left_out_submodel_states(model, context, given_state)
    left_out_states ~
    to_submodel(turing_left_out_submodel_states(state_models, names), false)

    #Every state of the model, in the order of its attributes
    return complete_initial_state(model, context, given_state, left_out_states)
end

"""
    turing_initial_state_in_selection(model::AbstractSubmodel,
                                      context::InitializationContext)

Turing.jl model which gives the state that `model`, one of the models of a
[`ModelSelection`](@ref), starts from in a fit, with the steps of
[`turing_initial_state`](@ref) and the model's own `context`. Used by
[`turing_initial_state_of_each_model`](@ref).
"""
Turing.@model function turing_initial_state_in_selection(
    model::AbstractSubmodel, context::InitializationContext
)

    #The state that the model gives itself, with its variables as it names them
    given_state ~ to_submodel(turing_initialize_state(model, context), false)

    #The state of each submodel with a state that it leaves out, each from its own model, under the submodel's name
    state_models, names = models_of_left_out_submodel_states(model, context, given_state)
    left_out_states ~
    to_submodel(turing_left_out_submodel_states(state_models, names), false)

    #Every state of the model, in the order of its attributes
    return complete_initial_state(model, context, given_state, left_out_states)
end

"""
    turing_initial_state_of_submodel(submodel::AbstractSubmodel,
                                     context::InitializationContext)

Turing.jl model which gives the state that `submodel` starts from in a fit when the model
that holds it leaves its state out, with the steps of [`turing_initial_state`](@ref) and the
submodel's own `context`. Used by [`models_of_left_out_submodel_states`](@ref).
"""
Turing.@model function turing_initial_state_of_submodel(
    submodel::AbstractSubmodel, context::InitializationContext
)

    #The state that the submodel gives itself, with its variables as it names them
    given_state ~ to_submodel(turing_initialize_state(submodel, context), false)

    #The state of each of its own submodels with a state that it leaves out, each from its own model, under its name
    state_models, names = models_of_left_out_submodel_states(submodel, context, given_state)
    left_out_states ~
    to_submodel(turing_left_out_submodel_states(state_models, names), false)

    #Every state of the submodel, in the order of its attributes
    return complete_initial_state(submodel, context, given_state, left_out_states)
end

"""
    models_of_left_out_submodel_states(model, context, given_state)

Return the Turing.jl models of the states of the submodels of `model` with a state that
`given_state`, the state that `model` gave itself, leaves out: for each,
[`turing_initial_state_of_submodel`](@ref) with the submodel's context, which
[`InitializationContext`](@ref) makes from `context` and the submodel's name, as a submodel
whose variables are under that name, in a tuple, with a tuple of the names, each as a `Val`.
A state that isn't a `NamedTuple` leaves nothing out, for the checks of the names to report.
Used by [`turing_initial_state`](@ref), [`turing_initial_state_in_selection`](@ref) and
`turing_initial_state_of_submodel`.
"""
function models_of_left_out_submodel_states(
    model::AbstractSubmodel, context::InitializationContext, given_state::NamedTuple
)
    return models_of_left_out_states(
        submodels(model), Val(keys(submodel_state_names(model))), context, given_state
    )
end
function models_of_left_out_submodel_states(
    model::AbstractSubmodel, context::InitializationContext, given_state
)
    return (), ()
end

#Generated, so that which submodels are left out is decided when the code is compiled, and the tuple of their models has a type that the compiler knows
"""
    models_of_left_out_states(submodels_of_model, Val(names), context, given_state)

Return the models and the names that [`models_of_left_out_submodel_states`](@ref) gives,
from `submodels_of_model`, the submodels of a model under their names, `names`, those of
them with a state, and `given_state`, the state that the model gave itself.
"""
@generated function models_of_left_out_states(
    submodels_of_model::NamedTuple, ::Val{names}, context, ::NamedTuple{given_names}
) where {names,given_names}
    left_out_names = filter(name -> !(name in given_names), names)
    state_models = map(left_out_names) do name
        :(to_submodel(
            prefix(
                turing_initial_state_of_submodel(
                    getfield(submodels_of_model, $(QuoteNode(name))),
                    InitializationContext(context, $(QuoteNode(name))),
                ),
                VarName{$(QuoteNode(name))}(),
            ),
            false,
        ))
    end
    names_as_values = map(name -> :(Val($(QuoteNode(name)))), left_out_names)
    return :((($(state_models...),), ($(names_as_values...),)))
end

#The models come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_left_out_submodel_states(state_models, names)

Turing.jl model which runs the models of the states of the submodels that a model leaves
out one at a time: it runs the first of `state_models`, a tuple with the model of the state
of each, as [`models_of_left_out_submodel_states`](@ref) makes them, and calls itself for
those after it. It returns the states in a `NamedTuple`, each under its name in `names`, a
tuple with the name of each submodel as a `Val`. Used by [`turing_initial_state`](@ref),
[`turing_initial_state_in_selection`](@ref) and [`turing_initial_state_of_submodel`](@ref).
"""
Turing.@model function turing_left_out_submodel_states(
    state_models::Tuple, names::Tuple{Val{name},Vararg}
) where {name}

    #The state of the first submodel, under its name
    returned_state ~ first(state_models)
    first_state = NamedTuple{(name,)}((returned_state,))

    #The states of the submodels after the first, from this model again
    returned_state ~ to_submodel(
        turing_left_out_submodel_states(Base.tail(state_models), Base.tail(names)), false
    )
    return merge(first_state, returned_state)
end

Turing.@model function turing_left_out_submodel_states(
    state_models::Tuple{}, names::Tuple{}
)
    return (;)
end
