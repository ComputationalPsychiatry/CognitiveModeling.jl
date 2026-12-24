### THE PARAMETER MODEL, WHICH RUNS THE REGRESSIONS OF EVERY PARAMETER ###

#Each parameter of every session given by its regression, with the design of every regression and the correlated varying effects built when the full model was prepared, and the distribution of each correlation matrix made from its prior
function CognitiveModeling.turing_parameters_model(
    parameters_model::HierarchicalRegressionParameters{
        <:NamedTuple,<:NamedTuple,<:Any,<:Any,<:Any,<:NamedTuple
    },
    sessions_info::MultipleSessionsInfo,
)
    correlations = parameters_model.correlations
    correlation_blocks = NamedTuple{keys(correlations)}(
        map(turing_correlation_block, keys(correlations), values(correlations))
    )
    return turing_regression_parameters_model(
        parameters_model.parameters,
        parameters_model.designs,
        correlation_blocks,
        n_sessions(sessions_info),
    )
end

#One that wasn't prepared is an error when its model is made, since it would build the design of every regression on each evaluation
function CognitiveModeling.turing_parameters_model(
    ::HierarchicalRegressionParameters{<:NamedTuple,Nothing}, ::MultipleSessionsInfo
)
    return throw(
        ArgumentError(
            "A HierarchicalRegressionParameters must be prepared for the sessions with prepare_parameters_model(parameters_model, sessions_info) before turing_parameters_model makes its Turing.jl model, as full_model does.",
        ),
    )
end

"""
    turing_regression_parameters_model(parameters, designs, correlation_blocks, n_sessions)

Turing.jl model of a [`HierarchicalRegressionParameters`](@ref): it samples the correlated
varying effects first, with [`turing_correlated_varying_effects`](@ref), since the
regressions of several parameters can share them, and then gives one parameter at a time
from `parameters`, the [`Regression`](@ref) or the [`CombinedRegressions`](@ref)
of each parameter, with [`turing_hierarchical_regression_parameters`](@ref). It returns the
parameters in a [`ParametersModelOutput`](@ref), each as a vector with a value for each of
`n_sessions` sessions. `designs` has the design of each regression, and
`correlation_blocks` the correlated varying effects of each name, as
[`turing_correlation_block`](@ref) makes them.
Used by `HierarchicalRegressionParameters`.
"""
Turing.@model function turing_regression_parameters_model(
    parameters::NamedTuple, designs::NamedTuple, correlation_blocks::NamedTuple, n_sessions
)
    correlated ~ to_submodel(turing_correlated_varying_effects(correlation_blocks), false)
    values ~ to_submodel(
        turing_hierarchical_regression_parameters(
            parameter_regression_submodels(parameters, designs, correlated, n_sessions),
            names_as_types(parameters),
        ),
        false,
    )
    return ParametersModelOutput(values)
end

"""
    parameter_regression_submodels(parameters, designs, correlated, n_sessions)

Return a tuple with the submodel of each parameter in `parameters`, the
[`Regression`](@ref) or the [`CombinedRegressions`](@ref) of each parameter of a
[`HierarchicalRegressionParameters`](@ref), in their order, as
[`submodel_of_parameter`](@ref) makes it with the design of its regression, or of each of
its regressions, in `designs`. `correlated` has the correlated standard normal values of
the correlated varying effects of each name, and each parameter is given for each of
`n_sessions` sessions. Used by [`turing_regression_parameters_model`](@ref), whose
[`turing_hierarchical_regression_parameters`](@ref) runs them.
"""
function parameter_regression_submodels(
    parameters::NamedTuple, designs::NamedTuple, correlated::NamedTuple, n_sessions
)
    return map(
        (regression, design, name) ->
            submodel_of_parameter(regression, design, correlated, n_sessions, name),
        values(parameters),
        values(designs),
        names_as_types(parameters),
    )
end

"""
    submodel_of_parameter(regression, design, correlated, n_sessions, Val(name))

Return the submodel of the parameter `name`, which gives it to each of `n_sessions`
sessions: for a [`Regression`](@ref),
[`turing_hierarchical_regression_parameter`](@ref) with its design `design`, with its
variables under the parameter's name, and for a [`CombinedRegressions`](@ref),
[`turing_combined_regressions`](@ref) with such a submodel of each of its regressions, whose
designs are in `design`, with its variables under its place among the parameters.
`correlated` has the correlated standard normal values of the correlated varying effects of
each name. Used by [`parameter_regression_submodels`](@ref).
"""
function submodel_of_parameter(
    parameter_regression::Regression, design, correlated, n_sessions, name::Val
)
    return submodel_under_place(
        turing_hierarchical_regression_parameter(
            parameter_regression, design, correlated, n_sessions
        ),
        (name,),
    )
end
function submodel_of_parameter(
    combined_regressions::CombinedRegressions, designs, correlated, n_sessions, name::Val
)
    regression_submodels = map(
        (parameter_regression, design, place) -> submodel_under_place(
            turing_hierarchical_regression_parameter(
                parameter_regression, design, correlated, n_sessions
            ),
            place,
        ),
        values(combined_regressions.regressions),
        values(designs),
        values(places_of_regressions(name, combined_regressions)),
    )
    return to_submodel(
        turing_combined_regressions(combined_regressions, regression_submodels, name), false
    )
end

"""
    submodel_under_place(model, place)
    variable_name_of_place(place)

Return `model`, the Turing.jl model of a regression, as a submodel whose variables are
named under its place among the parameters, `place`, as
[`CognitiveModeling.places_of_regressions`](@ref) gives it, and return that name, a
`VarName` such as `bias`, `bias.mean`, `expected_rewards.regressions[2]` or
`transition_probabilities.regressions[2, 1]`. Used by [`submodel_of_parameter`](@ref) and
[`turing_correlation_block`](@ref).
"""
function submodel_under_place(model, place::Tuple)
    return to_submodel(prefix(model, variable_name_of_place(place)), false)
end
variable_name_of_place(::Tuple{Val{name}}) where {name} = VarName{name}()
function variable_name_of_place(::Tuple{Val{name},Val{part}}) where {name,part}
    return VarName{name}(Property{part}(Iden()))
end
function variable_name_of_place(
    place::Tuple{Val{name},Val{group},Tuple{Vararg{Int}}}
) where {name,group}
    return VarName{name}(Property{group}(Index(last(place), (;), Iden())))
end

"""
    turing_combined_regressions(combined_regressions, regression_submodels, Val(name))

Turing.jl model which gives the parameter `name` to every session from several regressions,
as `combined_regressions`, a [`CombinedRegressions`](@ref), says. It runs
`regression_submodels`, a tuple with the submodel of each regression, with
[`turing_values_of_regressions`](@ref), puts their values for each session together with
[`values_of_every_session`](@ref), and gives the values of the sessions from them with
[`turing_regression_transformation`](@ref), whose variables are named under the parameter's
name. Used by [`submodel_of_parameter`](@ref).
"""
Turing.@model function turing_combined_regressions(
    combined_regressions, regression_submodels::Tuple, name::Val
)

    #The values that each regression gives the sessions, with the transformation of its own
    values_of_regressions ~
    to_submodel(turing_values_of_regressions(regression_submodels), false)

    #The values of each session together are its outcome, which the transformation gives the value of the session from
    outcomes = values_of_every_session(combined_regressions, values_of_regressions)
    parameter_values ~ submodel_under_place(
        turing_regression_transformation(combined_regressions.transformation, outcomes),
        (name,),
    )
    return parameter_values
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_values_of_regressions(regression_submodels)

Turing.jl model which runs the regressions of a [`CombinedRegressions`](@ref) one at a
time: the first of `regression_submodels`, a tuple with the submodel of each regression, as
[`submodel_of_parameter`](@ref) makes them, and itself for those after it. It returns the
values of each, a vector with one for every session, in a tuple in their order. Used by
[`turing_combined_regressions`](@ref).
"""
Turing.@model function turing_values_of_regressions(regression_submodels::Tuple)

    #The values of the first regression
    returned_values ~ first(regression_submodels)
    values_of_first = returned_values

    #Those of the regressions after the first, from this model again
    returned_values ~
    to_submodel(turing_values_of_regressions(Base.tail(regression_submodels)), false)
    return (values_of_first, returned_values...)
end

Turing.@model function turing_values_of_regressions(regression_submodels::Tuple{})
    return ()
end

"""
    values_of_every_session(combined_regressions, values_of_regressions)

Return the values that the regressions of `combined_regressions`, a
[`CombinedRegressions`](@ref), gave each session, in a vector: for every session, those in
`values_of_regressions`, a tuple with a vector of each regression, in the form that
[`CognitiveModeling.collect_values`](@ref) puts them together in. Used by
[`turing_combined_regressions`](@ref).
"""
function values_of_every_session(combined_regressions, values_of_regressions::Tuple)
    return map(
        (values_of_session...) -> collect_values(combined_regressions, values_of_session),
        values_of_regressions...,
    )
end
