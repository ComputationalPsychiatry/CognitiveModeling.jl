### THE STOPPING CRITERIA OF THE MODELS ###

"""
    stopping_criteria_of_models(::Val{names}, models, state, parameters)

Return a tuple with what [`stopping_criterion`](@ref) of each of `models`, a tuple of the
models of a [`ModelSelection`](@ref), named in `names`, returns, each with its own state in
`state`, the state of the selection, and its own parameters in `parameters`. The models are
taken one at a time off the front of the tuple. Used by the methods of
[`timestep_model`](@ref) of a selection, by those of an inference backend, and by
[`stopping_criterion_of_selection`](@ref).
"""
stopping_criteria_of_models(::Val{()}, ::Tuple{}, state, parameters) = ()
function stopping_criteria_of_models(
    ::Val{names}, models::Tuple, state, parameters
) where {names}
    name = first(names)
    return (
        stopping_criterion(
            first(models), state_of_model(state, Val(name)), getfield(parameters, name)
        ),
        stopping_criteria_of_models(
            Val(Base.tail(names)), Base.tail(models), state, parameters
        )...,
    )
end

"""
    stopping_criterion_of_every_model(::Val{names}, models, state, parameters)

Return whether [`stopping_criterion`](@ref) of every one of `models`, a tuple of the models
of a [`ModelSelection`](@ref), named in `names`, is met, each with its own state in `state`
and its own parameters in `parameters`, as [`stopping_criterion_of_both`](@ref) combines
them, so that it is [`NoStoppingCriterion`](@ref) when any of them has none. The models are
taken one at a time off the front of the tuple. Used by the methods of `stopping_criterion`
of a selection when no model is selected for the whole session.
"""
function stopping_criterion_of_every_model(
    ::Val{names}, models::Tuple{Any}, state, parameters
) where {names}
    name = first(names)
    return stopping_criterion(
        only(models), state_of_model(state, Val(name)), getfield(parameters, name)
    )
end
function stopping_criterion_of_every_model(
    ::Val{names}, models::Tuple, state, parameters
) where {names}
    name = first(names)
    return stopping_criterion_of_both(
        stopping_criterion(
            first(models), state_of_model(state, Val(name)), getfield(parameters, name)
        ),
        stopping_criterion_of_every_model(
            Val(Base.tail(names)), Base.tail(models), state, parameters
        ),
    )
end

"""
    stopping_criterion_of_selected_model(criteria, index)

Return the stopping criterion of a [`ModelSelection`](@ref) per session whose selected model
is the one at `index`, which can be traced, from `criteria`, a tuple with what
[`stopping_criterion`](@ref) of each of its models returned: [`NoStoppingCriterion`](@ref)
when every model has none, and otherwise whether that of the selected model is met, as
[`stopping_criterion_is_met`](@ref) reads it, so that its type is the same whichever model
is selected. Used by [`stopping_criterion_of_selection`](@ref).
"""
function stopping_criterion_of_selected_model(::Tuple{Vararg{NoStoppingCriterion}}, index)
    return NoStoppingCriterion()
end
function stopping_criterion_of_selected_model(criteria::Tuple, index)
    return select_by_index(map(stopping_criterion_is_met, criteria), index)
end

"""
    stopping_criterion_of_selection(model, selected_model, state, parameters)

Return whether the [`stopping_criterion`](@ref) of `model`, a [`ModelSelection`](@ref) per
session, is met, with its state `state` and its parameters `parameters`: that of the model
that `selected_model`, the state of the selection, selects, and when it is no number, as in
a fit which sums the selected model out, whether that of every one of its models is. Used
by the method of `stopping_criterion` of a selection per session.
"""
function stopping_criterion_of_selection(model, selected_model::Number, state, parameters)
    return stopping_criterion_of_selected_model(
        stopping_criteria_of_models(
            Val(keys(model.models)), values(model.models), state, parameters
        ),
        model_index(selected_model, Val(n_models(model))),
    )
end
function stopping_criterion_of_selection(
    model, selected_model::AbstractNoValue, state, parameters
)
    return stopping_criterion_of_every_model(
        Val(keys(model.models)), values(model.models), state, parameters
    )
end

"""
    selected_model_had_stopped(model, previous_state, new_state, parameters)

Return whether the model that `model`, a [`ModelSelection`](@ref), selected on a timestep
had stopped before it: whether the [`stopping_criterion`](@ref) of the model that the state
`selected_model` in `new_state`, the state of the selection after the timestep, names is met
on the state that `previous_state`, the state of the selection before the timestep, keeps
for it, with its own parameters in `parameters`, or whether that model is a selection whose
own selected model had stopped. `false` for any other model. Used by the simulation loops
when the parameters turn invalid on a timestep, which ends a simulation whose selected model
had stopped as a stopping criterion that is met does, without a warning.
"""
selected_model_had_stopped(model, previous_state, new_state, parameters) = false
function selected_model_had_stopped(
    model::ModelSelection, previous_state, new_state, parameters
)
    return selected_model_had_stopped_by_index(
        Val(keys(model.models)),
        values(model.models),
        previous_state,
        new_state,
        parameters,
        model_index(new_state.selected_model, Val(n_models(model))),
    )
end

"""
    selected_model_had_stopped_by_index(::Val{names}, models, previous_state, new_state,
                                        parameters, index)

Return what [`selected_model_had_stopped`](@ref) returns for the model at `index` in
`models`, a tuple of the models of a [`ModelSelection`](@ref), named in `names`: whether its
[`stopping_criterion`](@ref) is met on its own state in `previous_state`, the state of the
selection before a timestep, with its own parameters in `parameters`, or whether it is a
selection whose own selected model had stopped, with its own state in `new_state`, the
state of the selection after the timestep. The models are taken one at a time off the front
of the tuple. An `index` that isn't an integer, such as a number that a compiler like
Reactant.jl traces, selects the flag of each model with [`select_values`](@ref) instead.
Used by `selected_model_had_stopped`.
"""
function selected_model_had_stopped_by_index(
    ::Val{names}, models::Tuple{Any}, previous_state, new_state, parameters, index
) where {names}
    name = first(names)
    previous_state_of_model = state_of_model(previous_state, Val(name))
    parameters_of_model = getfield(parameters, name)
    return stopping_criterion_is_met(
        stopping_criterion(only(models), previous_state_of_model, parameters_of_model)
    ) | selected_model_had_stopped(
        only(models),
        previous_state_of_model,
        state_of_model(new_state, Val(name)),
        parameters_of_model,
    )
end
function selected_model_had_stopped_by_index(
    ::Val{names},
    models::Tuple{Any,Any,Vararg},
    previous_state,
    new_state,
    parameters,
    index::Integer,
) where {names}
    if index == 1
        return selected_model_had_stopped_by_index(
            Val((first(names),)), (first(models),), previous_state, new_state, parameters, 1
        )
    end
    return selected_model_had_stopped_by_index(
        Val(Base.tail(names)),
        Base.tail(models),
        previous_state,
        new_state,
        parameters,
        index - 1,
    )
end

#A traced index can't be branched on, so the flag of the first model is selected with ifelse against the one selected from the others
function selected_model_had_stopped_by_index(
    ::Val{names},
    models::Tuple{Any,Any,Vararg},
    previous_state,
    new_state,
    parameters,
    index,
) where {names}
    return select_values(
        index == 1,
        selected_model_had_stopped_by_index(
            Val((first(names),)), (first(models),), previous_state, new_state, parameters, 1
        ),
        selected_model_had_stopped_by_index(
            Val(Base.tail(names)),
            Base.tail(models),
            previous_state,
            new_state,
            parameters,
            index - 1,
        ),
    )
end
