### SEVERAL REGRESSIONS THAT GIVE ONE PARAMETER TOGETHER ###

"""
    turing_combined_regressions(combined_regressions, regression_submodels, Val(name))

Turing.jl model which gives the parameter `name` to every session from several regressions,
as `combined_regressions`, a [`CombinedRegressions`](@ref), says. It runs
`regression_submodels`, a tuple with the submodel of each regression, with
[`turing_values_of_regressions`](@ref), puts their values for each session together with
[`outcomes_of_every_session`](@ref), and gives the values of the sessions from them with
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
    outcomes = outcomes_of_every_session(combined_regressions, values_of_regressions)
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
    outcomes_of_every_session(combined_regressions, values_of_regressions)

Return the outcome of each session that the transformation of `combined_regressions`, a
[`CombinedRegressions`](@ref), gives its value from, in a vector: for every session, the
values that the regressions gave it, from `values_of_regressions`, a tuple with a vector of
each regression, in the form that [`CognitiveModeling.collect_values`](@ref) puts them
together in. Used by [`turing_combined_regressions`](@ref).
"""
function outcomes_of_every_session(combined_regressions, values_of_regressions::Tuple)
    return map(
        (values_of_session...) -> collect_values(combined_regressions, values_of_session),
        values_of_regressions...,
    )
end
