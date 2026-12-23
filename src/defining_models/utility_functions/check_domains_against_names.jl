## Checking the domains against a model's names ##
"""
    check_data_domains_fit_model(model, domains, attribute)

Throw an `ArgumentError` if `domains`, what [`input_domains`](@ref),
[`output_domains`](@ref) or [`state_domains`](@ref) returns for `model`, as `attribute`,
`:inputs`, `:outputs` or `:states`, says, isn't a `NamedTuple` of [`Domain`](@ref)s, or
names an input, an output or a state that isn't in the model's attributes, from
[`attribute_names`](@ref). Used by [`check_data_in_domains`](@ref),
[`check_domain_names`](@ref) and [`check_input_and_output_domain_names`](@ref).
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

## Checking the domains of a model and of its submodels ##

#The names of the domains are compared with those in the model's attributes when the code is compiled, since both are in the types, so the check costs nothing when a model runs
"""
    check_domain_names(model)

Throw an `ArgumentError` if the domains of `model`, a cognitive model, an environment model
or a submodel, aren't a `NamedTuple` of [`Domain`](@ref)s, or are under a name that isn't in
the model's attributes, from [`attribute_names`](@ref): those of its parameters, from
[`parameter_domains`](@ref), as [`check_domains_fit_model`](@ref) checks them, those of its
states, from [`state_domains`](@ref), as [`check_data_domains_fit_model`](@ref) checks them,
and those of the inputs and the outputs of a cognitive model or an environment model, with
[`check_input_and_output_domain_names`](@ref). The domains of each of its submodels are
checked in the same way, against the submodel's own names. Used by
[`check_timestep_model`](@ref) and [`get_state_domains`](@ref).
"""
function check_domain_names(model::AbstractSubmodel)
    check_input_and_output_domain_names(model)
    check_domains_fit_model(model, parameter_domains(model))
    check_data_domains_fit_model(model, state_domains(model), :states)
    foreach(check_domain_names, values(submodels(model)))
    return nothing
end

"""
    check_input_and_output_domain_names(model)

Throw an `ArgumentError` if the domains of the inputs or of the outputs of `model`, a
cognitive model or an environment model, from [`input_domains`](@ref) and
[`output_domains`](@ref), aren't a `NamedTuple` of [`Domain`](@ref)s, or are under a name
that isn't an input or an output in the model's attributes, as
[`check_data_domains_fit_model`](@ref) checks them. A submodel has no domains of inputs and
outputs, so nothing is checked for it, and neither for a [`ModelSelection`](@ref), whose
constructor checks those that it works out from its models. Used by
[`check_domain_names`](@ref).
"""
check_input_and_output_domain_names(::AbstractSubmodel) = nothing
function check_input_and_output_domain_names(model::AbstractTimestepModel)
    check_data_domains_fit_model(model, input_domains(model), :inputs)
    check_data_domains_fit_model(model, output_domains(model), :outputs)
    return nothing
end
