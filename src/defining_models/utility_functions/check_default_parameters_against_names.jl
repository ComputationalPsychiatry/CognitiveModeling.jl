## Checking the default values of the parameters against a model's names ##

#The names of the default values are compared with those in the model's attributes when the code is compiled, since both are in the types, so the check costs nothing when a model runs
"""
    check_default_parameter_names(model)

Throw an `ArgumentError` if the default values of the parameters of `model`, a cognitive
model, an environment model or a submodel, from [`default_parameters`](@ref), aren't a
`NamedTuple`, or are under a name that isn't a parameter in the model's attributes, from
[`attribute_names`](@ref), as [`check_defaults_fit_model`](@ref) checks them. The default
values of each of its submodels are checked in the same way, against the submodel's own
parameters. Used by [`check_timestep_model`](@ref) and [`get_default_parameters`](@ref).
"""
function check_default_parameter_names(model::AbstractSubmodel)
    check_defaults_fit_model(model, default_parameters(model))
    foreach(check_default_parameter_names, values(submodels(model)))
    return nothing
end

"""
    check_defaults_fit_model(model, defaults)

Throw an `ArgumentError` if `defaults`, what [`default_parameters`](@ref) returns for
`model`, isn't a `NamedTuple`, or names a parameter that isn't in the model's attributes,
from [`attribute_names`](@ref). Used by [`check_default_parameter_names`](@ref).
"""
check_defaults_fit_model(::AbstractSubmodel, ::NamedTuple{()}) = nothing
function check_defaults_fit_model(
    model::AbstractSubmodel, ::NamedTuple{names}
) where {names}
    names_in_attributes =
        check_type_attribute_names(attribute_names(model), model).parameters
    if !has_every_name(names, names_in_attributes)
        throw(
            ArgumentError(
                "default_parameters of $(describe_model(model)) has values for $names, but the parameters in its attributes are $names_in_attributes.",
            ),
        )
    end
    return nothing
end
function check_defaults_fit_model(model::AbstractSubmodel, defaults)
    return throw(
        ArgumentError(
            "default_parameters of $(describe_model(model)) returns $(repr(defaults)), but it must return a NamedTuple with the default value of each parameter that has one, such as (; learning_rate = 0.1).",
        ),
    )
end
