### EACH PARAMETER SAMPLED ONCE, FOR EVERY SESSION ###

#Each parameter sampled once, and given to every session
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::IdenticalParameters, sessions_info::MultipleSessionsInfo
)
    priors = parameters_model.priors
    parameters ~ to_submodel(
        turing_identical_parameters(
            identical_parameter_submodels(priors),
            names_as_types(priors),
            n_sessions(sessions_info),
        ),
        false,
    )
    return ParametersModelOutput(parameters)
end

"""
    identical_parameter_submodels(priors)

Return a tuple with the submodel of each parameter in `priors`, in their order:
[`turing_identical_parameter`](@ref) with the prior of the parameter, with its variable
under the parameter's name. Used by [`IdenticalParameters`](@ref), whose
[`turing_identical_parameters`](@ref) runs them.
"""
function identical_parameter_submodels(priors::NamedTuple)
    return map(
        (prior, name) -> submodel_under_name(turing_identical_parameter(prior), name),
        values(priors),
        names_as_types(priors),
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_identical_parameters(parameter_submodels, names, n_sessions)

Turing.jl model which samples one parameter at a time, each once: it runs the first of
`parameter_submodels`, a tuple with the submodel of each parameter, as
[`identical_parameter_submodels`](@ref) makes them, and calls itself for those after it. It
returns the parameters in a `NamedTuple`, each as a vector with its value for each of
`n_sessions` sessions, under its name in `names`, a tuple with the name of each parameter as
a `Val`, as [`names_as_types`](@ref) gives them. Used by [`IdenticalParameters`](@ref).
"""
Turing.@model function turing_identical_parameters(
    parameter_submodels::Tuple, names::Tuple{Val{name},Vararg}, n_sessions
) where {name}

    #The value of the first parameter, for every session, under its name
    returned_values ~ first(parameter_submodels)
    first_parameter = NamedTuple{(name,)}((fill(returned_values, n_sessions),))

    #The parameters after the first, from this model again
    returned_values ~ to_submodel(
        turing_identical_parameters(
            Base.tail(parameter_submodels), Base.tail(names), n_sessions
        ),
        false,
    )
    return merge(first_parameter, returned_values)
end

Turing.@model function turing_identical_parameters(
    parameter_submodels::Tuple{}, names::Tuple{}, n_sessions
)
    return (;)
end

"""
    turing_identical_parameter(prior)

Turing.jl model which samples the value of one parameter from `prior`, as the variable
`shared`, so that under the parameter's prefix it is named like `learning_rate.shared`. Used
by [`identical_parameter_submodels`](@ref).
"""
Turing.@model function turing_identical_parameter(prior)
    shared ~ prior
    return shared
end
