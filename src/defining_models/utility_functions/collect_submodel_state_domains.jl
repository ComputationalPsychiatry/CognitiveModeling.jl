### THE DOMAINS OF THE STATES OF A MODEL WITH SUBMODELS ###

"""
    collected_state_domains(model::AbstractSubmodel)

Return the [`Domain`](@ref)s of the states of `model` and of its submodels, from
[`state_domains`](@ref) of each, laid out as the state of the model is: those of the
model's own states under their names, and those of each submodel that has any under the
submodel's name, in the same way down through its submodels, without checking them. Used by
[`get_state_domains`](@ref), which checks them first.
"""
function collected_state_domains(model::AbstractSubmodel)
    return merge(state_domains(model), state_domains_of_submodels(submodels(model)))
end

"""
    state_domains_of_submodels(submodels_of_model::NamedTuple)

Return what [`collected_state_domains`](@ref) gives for each submodel in
`submodels_of_model`, in a `NamedTuple` under the names of the submodels, without those
that have no domain for a state of their own or of their submodels.
"""
function state_domains_of_submodels(submodels_of_model::NamedTuple)
    domains_of_each = map(collected_state_domains, submodels_of_model)
    names_with_domains = filter(
        name -> !isempty(getproperty(domains_of_each, name)), keys(submodels_of_model)
    )
    return NamedTuple{names_with_domains}(domains_of_each)
end
