## The parameters of the cognitive model and of the environment, from one parameter model ##

"""
    ENVIRONMENT_PARAMETER_PREFIX

The start of the name of every parameter of the environment model that the parameter model
of a full model gives, as in `environment__reward_probability`, which the full model gives
the environment model as `reward_probability`. Used by
[`is_environment_parameter_name`](@ref), [`environment_parameter_name`](@ref) and
[`name_without_environment_prefix`](@ref).
"""
const ENVIRONMENT_PARAMETER_PREFIX = "environment__"

"""
    is_environment_parameter_name(name::Symbol)

Return whether `name`, the name of a parameter that the parameter model of a full model
gives, is that of a parameter of the environment model: whether it starts with
[`ENVIRONMENT_PARAMETER_PREFIX`](@ref). Used by [`split_parameters_of_models`](@ref) and by
the checks of [`prepare_full_model`](@ref).
"""
function is_environment_parameter_name(name::Symbol)
    return startswith(string(name), ENVIRONMENT_PARAMETER_PREFIX)
end

"""
    environment_parameter_name(name::Symbol)

Return the name that the parameter `name` of the environment model has in the parameter
model of a full model: `name` after [`ENVIRONMENT_PARAMETER_PREFIX`](@ref), as
`environment__reward_probability` for `reward_probability`. Used by the checks of
[`prepare_full_model`](@ref) and by its errors, which list the names of the environment's
parameters in this form.
"""
environment_parameter_name(name::Symbol) = Symbol(ENVIRONMENT_PARAMETER_PREFIX, name)

"""
    name_without_environment_prefix(name::Symbol)

Return the name of a parameter of the environment model, `name` as the parameter model of a
full model gives it, without [`ENVIRONMENT_PARAMETER_PREFIX`](@ref): `reward_probability`
for `environment__reward_probability`. Used by [`split_parameters_of_models`](@ref) and by
the checks of [`prepare_full_model`](@ref).
"""
function name_without_environment_prefix(name::Symbol)
    return Symbol(chopprefix(string(name), ENVIRONMENT_PARAMETER_PREFIX))
end

#Generated, so that which parameter belongs to which model is decided when the code is compiled, and the split costs nothing when the model runs
"""
    split_parameters_of_models(parameters::NamedTuple)

Return `parameters`, what the parameter model of a full model gives, with one entry for each
parameter, split into those of the cognitive model and those of the environment model, in a
`NamedTuple` with `cognitive_parameters` and `environment_parameters`. A parameter whose
name starts with [`ENVIRONMENT_PARAMETER_PREFIX`](@ref) is the environment's, under its name
without it, and every other is the cognitive model's, under its name. Each keeps its order.
Used by the full models of the inference backends.

# Examples
```jldoctest
julia> CognitiveModeling.split_parameters_of_models((;
           learning_rate = [0.1, 0.2],
           environment__reward_probability = [0.7, 0.8],
       ))
(cognitive_parameters = (learning_rate = [0.1, 0.2],), environment_parameters = (reward_probability = [0.7, 0.8],))
```
"""
@generated function split_parameters_of_models(parameters::NamedTuple{names}) where {names}
    cognitive_names = Tuple(name for name in names if !is_environment_parameter_name(name))
    environment_names = Tuple(name for name in names if is_environment_parameter_name(name))
    cognitive_values = [
        :(getfield(parameters, $(QuoteNode(name)))) for name in cognitive_names
    ]
    environment_values = [
        :(getfield(parameters, $(QuoteNode(name)))) for name in environment_names
    ]
    environment_names_of_model = map(name_without_environment_prefix, environment_names)
    return :((;
        cognitive_parameters=NamedTuple{$cognitive_names}(($(cognitive_values...),)),
        environment_parameters=NamedTuple{$environment_names_of_model}((
            $(environment_values...),
        )),
    ))
end
