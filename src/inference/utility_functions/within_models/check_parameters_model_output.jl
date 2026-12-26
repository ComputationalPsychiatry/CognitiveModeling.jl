### CHECKS OF WHAT A PARAMETER MODEL RETURNS ###

"""
    check_parameters_are_vectors(parameters::NamedTuple)

Throw an informative error if an entry of `parameters`, the parameters that a parameter
model gives, isn't a vector, which has the value of every session. Used by
[`ParametersModelOutput`](@ref).
"""
function check_parameters_are_vectors(
    ::NamedTuple{names,<:Tuple{Vararg{AbstractVector}}}
) where {names}
    return nothing
end
function check_parameters_are_vectors(parameters::NamedTuple)

    #The parameters that aren't vectors, each with its type
    others = [
        "$name is a $(typeof(values))" for
        (name, values) in pairs(parameters) if !(values isa AbstractVector)
    ]
    return throw(
        ArgumentError(
            "Each parameter of a ParametersModelOutput is a vector with one value for every session, but $(join(others, ", ", " and ")).",
        ),
    )
end

"""
    check_additional_output_has_names(additional_output)

Throw an informative error if `additional_output`, what a parameter model computed beside
the parameters, isn't a `NamedTuple`, which has a name for each value. Used by
[`ParametersModelOutput`](@ref).
"""
check_additional_output_has_names(::NamedTuple) = nothing
function check_additional_output_has_names(additional_output)
    return throw(
        ArgumentError(
            "The additional output of a ParametersModelOutput is a NamedTuple with a name for each value, as in additional_output = (; predictions = predictions), but it was given a $(typeof(additional_output)).",
        ),
    )
end

"""
    check_is_parameters_model_output(output, parameters_model)

Throw an informative error if `output`, what the model of `parameters_model` returned, isn't
a [`ParametersModelOutput`](@ref). Used by the full models of the inference backends.
"""
check_is_parameters_model_output(::ParametersModelOutput, parameters_model) = nothing
function check_is_parameters_model_output(output, parameters_model)
    return throw(
        ArgumentError(
            "The model of a parameter model returns a ParametersModelOutput, as in ParametersModelOutput(parameters) with the parameters of every session in a NamedTuple, but that of the $(nameof(typeof(parameters_model))) returned a $(typeof(output)).",
        ),
    )
end

"""
    check_values_for_every_session(output::ParametersModelOutput, n_sessions)
    check_values_for_every_session(parameters::NamedTuple, n_sessions)

Throw an informative error if a parameter of `output`, what a parameter model returned, of
the cognitive model or of the environment model, doesn't have one value for each of the
`n_sessions` sessions, or if one in `parameters`, the parameters of one of the two models,
doesn't. Used by the full models of the inference backends.
"""
function check_values_for_every_session(output::ParametersModelOutput, n_sessions::Integer)
    check_values_for_every_session(output.cognitive_parameters, n_sessions)
    check_values_for_every_session(output.environment_parameters, n_sessions)
    return nothing
end
function check_values_for_every_session(parameters::NamedTuple, n_sessions::Integer)

    #The vectors are gone through as a tuple, whose types the compiler knows, since the check runs within the model
    has_value_for_every_session(values_of_parameter) =
        length(values_of_parameter) == n_sessions
    all(has_value_for_every_session, values(parameters)) && return nothing
    return throw_values_not_for_every_session(parameters, n_sessions)
end

#A function of its own, which isn't inlined, so that the check holds no strings where every parameter has its values
"""
    throw_values_not_for_every_session(parameters::NamedTuple, n_sessions)

Throw an `ArgumentError` which names each parameter in `parameters` that doesn't have
`n_sessions` values, with how many it has. Used by
[`check_values_for_every_session`](@ref).
"""
@noinline function throw_values_not_for_every_session(parameters::NamedTuple, n_sessions)
    others = [
        "$(length(values)) values of $name" for
        (name, values) in pairs(parameters) if length(values) != n_sessions
    ]
    return throw(
        ArgumentError(
            "The parameter model gave $(join(others, ", ", " and ")), but there are $n_sessions sessions. Each parameter has one value for every session, in the order of the sessions.",
        ),
    )
end
