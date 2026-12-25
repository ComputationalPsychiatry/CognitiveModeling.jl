### THE POSTERIOR PROBABILITY OF EACH MODEL ONCE THE OUTPUTS OF A TIMESTEP ARE KNOWN ###

"""
    state_after_outputs(model, state, output_distributions, outputs)

Return `state`, the new state that `model` gave on a timestep of a fitted session, once the
outputs of the timestep are known: `outputs`, a `NamedTuple` with the values in the data and
those imputed, for which `model` gave `output_distributions`. It is `state` as it is for
every model but a [`ModelSelection`](@ref). The state `log_model_selection_posterior` of a
selection whose selected model the fit sums out is updated by the outputs, as
[`log_posterior_given_outputs`](@ref) gives it, and the state of each of its models which is
itself a selection is updated in the same way, with the distributions that the model gave
and the outputs under its own names, as [`states_of_models_after_outputs`](@ref) does, on
the hypothesis that the outputs came from that model. Used by
[`turing_run_timestep_one_model`](@ref).
"""
state_after_outputs(model, state, output_distributions, outputs) = state
function state_after_outputs(
    model::ModelSelection,
    state::NamedTuple,
    output_distributions::NamedTuple,
    outputs::NamedTuple,
)
    return states_of_models_after_outputs(
        Val(keys(model.models)),
        Val(1),
        model,
        own_posterior_after_outputs(model, state, output_distributions, outputs),
        output_distributions,
        outputs,
    )
end

"""
    own_posterior_after_outputs(model, state, output_distributions, outputs)

Return `state`, the state of `model`, a [`ModelSelection`](@ref), after a timestep, with its
state `log_model_selection_posterior` given the outputs of the timestep, as
[`log_posterior_given_outputs`](@ref) gives it, when a fit sums out the selected model, and
as it is when the fit samples it. Used by [`state_after_outputs`](@ref).
"""
function own_posterior_after_outputs(
    model::SelectionWith{<:AbstractSelectionTiming,SampledFitting},
    state,
    output_distributions,
    outputs,
)
    return state
end
function own_posterior_after_outputs(
    model::SelectionWith{<:AbstractSelectionTiming,MarginalizedFitting},
    state::NamedTuple,
    output_distributions::NamedTuple{names},
    outputs::NamedTuple,
) where {names}
    log_posterior = log_posterior_given_outputs(
        Tuple(state.log_model_selection_posterior),
        Tuple(output_distributions),
        Tuple(NamedTuple{names}(outputs)),
    )
    return merge(
        state,
        (; log_model_selection_posterior=NamedTuple{keys(model.models)}(log_posterior)),
    )
end

"""
    states_of_models_after_outputs(::Val{names}, ::Val{index}, model, state,
                                   output_distributions, outputs)

Return `state`, the state of `model`, a [`ModelSelection`](@ref), after a timestep, with the
state of each of its models which is itself a selection after the outputs of the timestep,
from [`state_after_outputs`](@ref) of that model with the distributions that the model gave
for the outputs, which `output_distributions`, what the selection gave for them, keeps, as
[`distribution_of_model`](@ref) reads them, and with `outputs`, both under the model's own
names, as the model's map of its outputs gives them. A model whose distributions aren't
kept, such as one that isn't the selected model of a fit which samples it, when the models
give distributions of different forms, keeps its state as it is. The models are named in
`names`, from the one at `index` in the selection on, and taken one at a time. Used by
`state_after_outputs`.
"""
function states_of_models_after_outputs(
    ::Val{()}, ::Val, model, state, output_distributions, outputs
)
    return state
end
function states_of_models_after_outputs(
    ::Val{names}, ::Val{index}, model, state, output_distributions, outputs
) where {names,index}
    name = first(names)
    state = state_of_model_after_outputs(
        getfield(model.models, name),
        Val(name),
        Val(index),
        model,
        state,
        output_distributions,
        outputs,
    )
    return states_of_models_after_outputs(
        Val(Base.tail(names)), Val(index + 1), model, state, output_distributions, outputs
    )
end

#A model which isn't a selection keeps its state, and one which is has it updated with the distributions it gave and the outputs, under its own names
function state_of_model_after_outputs(
    submodel, ::Val, ::Val, model, state, output_distributions, outputs
)
    return state
end
function state_of_model_after_outputs(
    submodel::ModelSelection,
    ::Val{name},
    ::Val{index},
    model,
    state::NamedTuple,
    output_distributions::NamedTuple,
    outputs::NamedTuple,
) where {name,index}
    distributions_of_submodel = map(
        output_distribution -> distribution_of_model(output_distribution, Val(index)),
        output_distributions,
    )
    any(isnothing, values(distributions_of_submodel)) && return state
    output_map = map_of_model(model.output_maps, Val(name))
    state_of_submodel = getfield(state, name)
    new_state_of_submodel = state_after_outputs(
        submodel,
        state_of_submodel,
        map_names_back(distributions_of_submodel, output_map),
        map_names_back(outputs, output_map),
    )

    #A selection that is ruled out keeps the state it had before
    kept = state_value_kept(
        !iszero(getfield(state.invalid_models, name)),
        state_of_submodel,
        new_state_of_submodel,
    )
    return merge(state, NamedTuple{(name,)}((kept,)))
end

"""
    distribution_of_model(output_distribution, ::Val{index})

Return the distribution that the model at `index` of a [`ModelSelection`](@ref) gave for an
output on a timestep, from `output_distribution`, what the selection gave for it: a
[`MixtureOfOutputs`](@ref), a [`JointlyMixedOutput`](@ref) and a [`SelectedOutput`](@ref)
keep the distribution of each model, and the marker of an output that no model gave is the
marker for each. What else a selection gives, such as what the selected model gave when the
models give distributions of different forms, gives `nothing`. Used by
[`states_of_models_after_outputs`](@ref).
"""
function distribution_of_model(
    output_distribution::Union{MixtureOfOutputs,JointlyMixedOutput,SelectedOutput},
    ::Val{index},
) where {index}
    return output_distribution.distributions_of_models[index]
end
distribution_of_model(output_distribution::AbstractNoValue, ::Val) = output_distribution
distribution_of_model(output_distribution, ::Val) = nothing

"""
    log_posterior_given_outputs(log_weights, output_distributions, values)

Return the logarithm of the posterior probability of each model of a
[`ModelSelection`](@ref) whose selected model a fit sums out, in a tuple, given the values
of the outputs of a timestep: `log_weights`, the logarithm of the probability of each model
before them, with the log density of each value in the tuple `values` under the distribution
that each model gave for its output added, from the tuple `output_distributions`, as
[`add_log_densities_of_outputs`](@ref) adds them, and then made to sum to 1 in the
logarithm. When no model gives the values a density, the sum is `-Inf`, and they are kept as
they are. Used by [`state_after_outputs`](@ref).
"""
function log_posterior_given_outputs(
    log_weights::Tuple, output_distributions::Tuple, values::Tuple
)
    log_weights_with_values = add_log_densities_of_outputs(
        log_weights, output_distributions, values
    )
    log_density_of_values = logsumexp(log_weights_with_values)
    is_minus_infinity(log_density_of_values) && return log_weights_with_values
    return map(log_weight -> log_weight - log_density_of_values, log_weights_with_values)
end

"""
    add_log_densities_of_outputs(log_weights, output_distributions, values)

Return `log_weights`, a tuple with a number for each model of a [`ModelSelection`](@ref),
with the log density of each value in the tuple `values` under the distribution that each
model gave for its output added, from what the selection gave for the output in the tuple
`output_distributions`: a [`MixtureOfOutputs`](@ref) or a [`JointlyMixedOutput`](@ref),
whose distributions of the models are used, as [`add_log_densities`](@ref) adds them. A
marker isn't a value, and an output that no model gave on the timestep leaves them as they
are. It goes through the outputs one at a time. Used by
[`log_posterior_given_outputs`](@ref).
"""
function add_log_densities_of_outputs(
    log_weights::Tuple, output_distributions::Tuple{}, values::Tuple{}
)
    return log_weights
end
function add_log_densities_of_outputs(
    log_weights::Tuple, output_distributions::Tuple, values::Tuple
)
    return add_log_densities_of_outputs(
        add_log_densities_of_output(
            log_weights, first(output_distributions), first(values)
        ),
        Base.tail(output_distributions),
        Base.tail(values),
    )
end

"""
    add_log_densities_of_output(log_weights, output_distribution, value)

Return `log_weights` with the log density of `value` under the distribution that each model
gave for one output added, from `output_distribution`, what a [`ModelSelection`](@ref) whose
selected model a fit sums out gave for the output, as [`add_log_densities_of_outputs`](@ref)
describes. Used by `add_log_densities_of_outputs`.
"""
add_log_densities_of_output(log_weights::Tuple, output_distribution, value) = log_weights
function add_log_densities_of_output(
    log_weights::Tuple,
    output_distribution::Union{MixtureOfOutputs,JointlyMixedOutput},
    value,
)
    is_value_to_condition_on(value) || return log_weights
    return add_log_densities(
        log_weights, output_distribution.distributions_of_models, value
    )
end
