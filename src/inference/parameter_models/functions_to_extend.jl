## Functions that a parameter model can implement ##

"""
    parameter_names(parameters_model)

Return the names of the parameters that `parameters_model` gives every session, as a tuple
of `Symbol`s, or `nothing` when they aren't known before it runs.
[`prepare_full_model`](@ref) checks them against the parameters of the cognitive model and
of the environment model, whose names start with `environment__`, and reads from them
whether the parameter model estimates parameters of the environment.
[`CompositeParameters`](@ref) checks that no two of its parts give the same one.

# Implementation
A parameter model of one's own can add a method of this function. The default returns
`nothing`, so that nothing is checked before a fit, and a full model takes the parameter
model to estimate no parameter of the environment, so a parameter model which estimates
them needs a method for the environment of every session to run.

# Examples
```jldoctest
julia> CognitiveModeling.parameter_names(FixedParameters((; scale = 2.0, offset = 0.0)))
(:scale, :offset)
```
"""
parameter_names(parameters_model::AbstractParametersModel) = nothing

"""
    estimates_parameters(parameters_model)

Return whether `parameters_model`, a parameter model, estimates the parameters it gives from
the data, instead of being given their values: `false` for [`NoParameters`](@ref),
[`FixedParameters`](@ref) and [`SessionwiseFixedParameters`](@ref), whether any part does
for a [`CompositeParameters`](@ref), and `true` for every other kind. When a parameter
model estimates a parameter of the environment, one whose name starts with `environment__`,
a full model includes the environment in every session, so that the observations in the data
inform it.

# Implementation
A parameter model of one's own can add a method of this function. The default returns
`true`, and a model which only gives values returns `false`.

# Examples
```jldoctest
julia> CognitiveModeling.estimates_parameters(FixedParameters((; scale = 2.0)))
false
```
"""
estimates_parameters(parameters_model) = true

"""
    prepare_parameters_model(parameters_model, sessions_info)

Return `parameters_model` prepared for the sessions in `sessions_info`, with what doesn't
change between the evaluations of an inference backend's model worked out once, before the
model is made, such as the columns that it reads from the table of the sessions, with
[`CognitiveModeling.session_column_values`](@ref). A [`SessionwiseFixedParameters`](@ref)
has the values of every session looked up, a [`HierarchicalGroupedParameters`](@ref) has the
group of every session found, a [`HierarchicalRegressionParameters`](@ref) has the design of
every regression built, and a [`CompositeParameters`](@ref) has each of its parts prepared.
Used by [`prepare_full_model`](@ref), and when the sessions of a full model get another
table, by [`prepare_parameters_model_again`](@ref).

With a third argument, `prepare_parameters_model(parameters_model, sessions_info,
prepared_before)` prepares the model for the sessions of another table than it was made
with, where `prepared_before` is the model as it was prepared for the sessions of that
table. A [`HierarchicalRegressionParameters`](@ref) and a
[`HierarchicalGroupedParameters`](@ref) then keep the levels and the groups of
`prepared_before`, so that the sessions get what was estimated for their levels and groups,
whichever of them the other table has and in whichever order, and a
[`CompositeParameters`](@ref) prepares each of its parts in this way.

# Implementation
A parameter model of one's own can add a method of this function, which returns a parameter
model that the inference backends have methods for. A full model runs its sessions without
their table, so a parameter model that reads a column reads it here, and keeps its values.
The default returns `parameters_model` as it is. The default with a third argument prepares
the model as for any sessions, and the names that it takes from the table must then be
those that it took before.
"""
function prepare_parameters_model(
    parameters_model::AbstractParametersModel, sessions_info::MultipleSessionsInfo
)
    return parameters_model
end

#A parameter model without a method for the sessions of another table is prepared for them as for any sessions
function prepare_parameters_model(
    parameters_model, sessions_info::MultipleSessionsInfo, prepared_before
)
    return prepare_parameters_model(parameters_model, sessions_info)
end
