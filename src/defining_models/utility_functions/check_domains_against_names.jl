## Checking the domains of the inputs, the outputs and the states against a model's names ##
"""
    check_data_domains_fit_model(model, domains, attribute)

Throw an `ArgumentError` if `domains`, what [`input_domains`](@ref),
[`output_domains`](@ref) or [`state_domains`](@ref) returns for `model`, as `attribute`,
`:inputs`, `:outputs` or `:states`, says, isn't a `NamedTuple` of [`Domain`](@ref)s, or
names an input, an output or a state that isn't in the model's attributes, from
[`attribute_names`](@ref). Used by [`check_data_in_domains`](@ref) and
[`check_state_domains_fit_model`](@ref).
"""
function check_data_domains_fit_model(
    ::AbstractSubmodel, ::NamedTuple{()}, attribute::Symbol
)
    return nothing
end
function check_data_domains_fit_model(
    model::AbstractSubmodel, ::NamedTuple{names,<:Tuple{Vararg{Domain}}}, attribute::Symbol
) where {names}
    attributes = check_type_attribute_names(attribute_names(model), model)
    names_in_attributes = getproperty(attributes, attribute)
    if !has_every_name(names, names_in_attributes)
        throw(
            ArgumentError(
                "$(domains_function_name(attribute)) of $(describe_model(model)) has domains for $names, but the $attribute in its attributes are $names_in_attributes.",
            ),
        )
    end
    return nothing
end
function check_data_domains_fit_model(model::AbstractSubmodel, domains, attribute::Symbol)
    return throw(
        ArgumentError(
            "$(domains_function_name(attribute)) of $(describe_model(model)) returns $(repr(domains)), but it must return a NamedTuple with a Domain under the name of each of its $attribute that has a domain, such as (; choice = Domain(; possible_values = (1, 2))).",
        ),
    )
end

"""
    domains_function_name(attribute)

Return the name of the function that gives the domains of `attribute`, `:inputs`,
`:outputs` or `:states`, as errors write it. Used by [`check_data_domains_fit_model`](@ref).
"""
function domains_function_name(attribute::Symbol)
    attribute === :inputs && return "input_domains"
    attribute === :outputs && return "output_domains"
    return "state_domains"
end

## Checking the domains of the states of a model and of its submodels ##

#The names of the domains are compared with those in the model's attributes when the code is compiled, since both are in the types, so the check costs nothing when a model runs
"""
    check_state_domains_fit_model(model)

Throw an `ArgumentError` if the domains of the states of `model`, a cognitive model, an
environment model or a submodel, from [`state_domains`](@ref), aren't a `NamedTuple` of
[`Domain`](@ref)s, or name a state that isn't in the model's attributes, from
[`attribute_names`](@ref), as [`check_data_domains_fit_model`](@ref) checks them. The
domains of the states of each of its submodels are checked in the same way, against the
submodel's own states. Used by [`InstantiatedModel`](@ref), [`simulate_session`](@ref),
[`simulate_timestep`](@ref) and [`SessionInfo`](@ref), before anything runs, and by
[`get_state_domains`](@ref).
"""
function check_state_domains_fit_model(model::AbstractSubmodel)
    check_data_domains_fit_model(model, state_domains(model), :states)
    foreach(check_state_domains_fit_model, values(submodels(model)))
    return nothing
end
