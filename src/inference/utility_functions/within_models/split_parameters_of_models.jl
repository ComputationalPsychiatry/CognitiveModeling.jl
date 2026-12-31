### THE PARAMETERS OF THE COGNITIVE MODEL AND OF THE ENVIRONMENT, FROM ONE PARAMETER MODEL ###

"""
    ENVIRONMENT_PARAMETER_PREFIX

The start of the name of every parameter of the environment model that the parameter model
of a full model gives, as in `environment__reward_probability`, which the full model gives
the environment model as `reward_probability`. A downstream model names a state or a
parameter of the environment model that it reads with it too, as
[`kind_of_session_name`](@ref) finds them. Used by
[`is_environment_parameter_name`](@ref), [`environment_parameter_name`](@ref) and
[`name_without_environment_prefix`](@ref).
"""
const ENVIRONMENT_PARAMETER_PREFIX = "environment__"

"""
    is_environment_parameter_name(name::Symbol)

Return whether `name`, the name of a parameter that the parameter model of a full model
gives, or a name that a downstream model reads, is that of a parameter or a state of the
environment model: whether it starts with [`ENVIRONMENT_PARAMETER_PREFIX`](@ref). Used by
[`split_parameters_of_models`](@ref), by the checks of [`prepare_full_model`](@ref) and by
[`kind_of_session_name`](@ref).
"""
function is_environment_parameter_name(name::Symbol)
    return startswith(string(name), ENVIRONMENT_PARAMETER_PREFIX)
end

"""
    environment_parameter_name(name::Symbol)

Return the name that the parameter `name` of the environment model has in the parameter
model of a full model, and that a parameter or a state of it has for a downstream model:
`name` after [`ENVIRONMENT_PARAMETER_PREFIX`](@ref), as `environment__reward_probability`
for `reward_probability`. Used by the checks of [`prepare_full_model`](@ref) and by its
errors, which list the names of the environment's parameters in this form, and by
[`name_as_read`](@ref).
"""
environment_parameter_name(name::Symbol) = Symbol(ENVIRONMENT_PARAMETER_PREFIX, name)

"""
    name_without_environment_prefix(name::Symbol)

Return the name of a parameter of the environment model, `name` as the parameter model of a
full model gives it, or of a parameter or a state of it as a downstream model reads it,
without [`ENVIRONMENT_PARAMETER_PREFIX`](@ref): `reward_probability` for
`environment__reward_probability`. Used by [`split_parameters_of_models`](@ref),
[`kind_of_session_name`](@ref) and [`name_in_model`](@ref).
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
Used by [`ParametersModelOutput`](@ref).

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
