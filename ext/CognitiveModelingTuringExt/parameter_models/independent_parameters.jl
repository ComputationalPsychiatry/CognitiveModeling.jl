### EACH PARAMETER SAMPLED FOR EACH SESSION ###

#Each parameter sampled for every session from the same prior
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::IndependentParameters, sessions_info::MultipleSessionsInfo
)
    priors = parameters_model.priors
    parameters ~ to_submodel(
        turing_independent_parameters(
            independent_parameter_submodels(
                priors, n_sessions(sessions_info), sessions_info.session_numbers
            ),
            names_as_types(priors),
        ),
        false,
    )
    return ParametersModelOutput(parameters)
end

"""
    independent_parameter_submodels(priors, n_sessions, session_numbers)

Return a tuple with the submodel of each parameter in `priors`, in their order, with its
variables under the parameter's name: [`turing_independent_parameter`](@ref) with the prior
of the parameter for each of `n_sessions` sessions, or, for the sessions of another table
than the model was made with, whose `session_numbers` are a
[`CognitiveModeling.PreviousModelSessionNumbers`](@ref),
[`turing_variable_per_numbered_session`](@ref), which has the value of each session in a
variable of its own under the number that the session has in the model. Used by
`turing_parameters_model` of an `IndependentParameters`, whose
[`turing_independent_parameters`](@ref) runs them.
"""
function independent_parameter_submodels(priors::NamedTuple, n_sessions, session_numbers)
    return map(
        (prior, name) -> submodel_under_name(
            independent_parameter_model(prior, n_sessions, session_numbers), name
        ),
        values(priors),
        names_as_types(priors),
    )
end

"""
    independent_parameter_model(prior, n_sessions, session_numbers)

Return the Turing.jl model which samples one parameter for each of `n_sessions` sessions
from `prior`: [`turing_independent_parameter`](@ref) with one variable for the sessions that
a model was made with, and [`turing_variable_per_numbered_session`](@ref) for sessions with
the numbers of a model. Used by [`independent_parameter_submodels`](@ref).
"""
function independent_parameter_model(prior, n_sessions, ::OwnSessionNumbers)
    return turing_independent_parameter(filldist(prior, n_sessions))
end
function independent_parameter_model(
    prior, n_sessions, session_numbers::PreviousModelSessionNumbers
)
    return turing_variable_per_numbered_session(
        fill(prior, n_sessions), session_numbers.numbers
    )
end

#The compiler follows a Turing.jl model which calls itself for the parameters after the first, so that the model which uses the parameters knows their types, only when two things hold, which the models of this kind in the extension keep to, apart from those of the correlated varying effects and of a ModelSelection, which have a method written out for each number of what they go through. The submodels are made before the model runs and come in a tuple, of which the call to itself takes those after the first: a submodel made inside the model from the rest of a NamedTuple has a type that the compiler takes for one that could grow without end. And both statements have the same name on their left: the name is part of the type of the statement, and with two names the compiler stops following the model from the second parameter on
"""
    turing_independent_parameters(parameter_submodels, names)

Turing.jl model which samples one parameter at a time: it runs the first of
`parameter_submodels`, a tuple with the submodel of each parameter, as
[`independent_parameter_submodels`](@ref) makes them, and calls itself for those after it.
It returns the parameters in a `NamedTuple`, each under its name in `names`, a tuple with
the name of each parameter as a `Val`, as [`names_as_types`](@ref) gives them. Used by
`turing_parameters_model` of an `IndependentParameters`.
"""
Turing.@model function turing_independent_parameters(
    parameter_submodels::Tuple, names::Tuple{Val{name},Vararg}
) where {name}

    #The value of the first parameter for every session, under its name
    returned_values ~ first(parameter_submodels)
    first_parameter = NamedTuple{(name,)}((returned_values,))

    #The parameters after the first, from this model again
    returned_values ~ to_submodel(
        turing_independent_parameters(Base.tail(parameter_submodels), Base.tail(names)),
        false,
    )
    return merge(first_parameter, returned_values)
end

Turing.@model function turing_independent_parameters(
    parameter_submodels::Tuple{}, names::Tuple{}
)
    return (;)
end

"""
    turing_independent_parameter(distribution)

Turing.jl model which samples the values of one parameter for every session from
`distribution`, a distribution over an array with the value of each session along its last
dimension, as the variable `sessions`, so that under the parameter's prefix it is named like
`learning_rate.sessions`, and returns the value of each session with
[`values_of_sessions`](@ref). Used by [`independent_parameter_model`](@ref).
"""
Turing.@model function turing_independent_parameter(distribution)
    sessions ~ distribution
    return values_of_sessions(sessions)
end
