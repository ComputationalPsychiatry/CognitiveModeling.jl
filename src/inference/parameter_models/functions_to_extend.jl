### FUNCTIONS THAT A PARAMETER MODEL CAN IMPLEMENT ###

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

#A model that samples a value for each of its sessions has those values in a chain under names that say which session each belongs to. When the names are the numbers of the sessions, a copy of the model for a new table finds the values of each of its sessions in a chain of the model, whichever sessions the table has. A model that takes the values by their place can only be given its own sessions in their order, so that is what a model of one's own is taken to do, unless it says otherwise
"""
    supports_new_tables(model)

Return whether `model`, a parameter model or a downstream model, can be given the sessions
of a new table which aren't its own sessions in their order: fewer of them, the same in
another order, or sessions that it doesn't have. It can when the variables that it has for
its sessions are named after the numbers of the sessions, from
[`CognitiveModeling.session_number`](@ref), as those of the parameter models of the package
are. [`condition_sessions`](@ref) refuses such a table for a full model with a model that
can't.

# Implementation
A parameter model or a downstream model of one's own can add a method of this function. The
default returns `false`. A model returns `true` when it has no variable for a session, or
when the model that an inference backend makes of it samples the values of its sessions with
the function that the backend has for it, such as
[`CognitiveModeling.turing_variable_per_session`](@ref).

# Examples
```jldoctest
julia> CognitiveModeling.supports_new_tables(FixedParameters((; scale = 2.0)))
true
```
"""
supports_new_tables(model) = false

#The defaults take the sessions without their type, so that a method of one's own is the more specific one whether it is written with the type of the sessions or without it
"""
    prepare_parameters_model(parameters_model, sessions_info)

Return `parameters_model` prepared for the sessions in `sessions_info`, with what doesn't
change between the evaluations of an inference backend's model worked out once, before the
model is made, such as the columns that it reads from the table of the sessions, with
[`CognitiveModeling.session_column_values`](@ref). A [`SessionwiseFixedParameters`](@ref)
has the values of every session looked up, a [`HierarchicalGroupedParameters`](@ref) has the
group of every session found, a [`HierarchicalRegressionParameters`](@ref) has the design of
every regression built, and a [`CompositeParameters`](@ref) has each of its parts prepared.
Used by [`prepare_full_model`](@ref), and when the sessions of a full model get a new table,
by [`prepare_parameters_model_again`](@ref).

With a third argument,
`prepare_parameters_model(parameters_model, sessions_info, previous_model)` prepares the
model for the sessions of a new table, where `previous_model` is the model as it was
prepared for the sessions that it was made with. A
[`HierarchicalRegressionParameters`](@ref) and a [`HierarchicalGroupedParameters`](@ref)
then keep the levels and the groups of `previous_model`, so that the sessions get what was
estimated for their levels and groups, whichever of them the new table has and in whichever
order, and a [`CompositeParameters`](@ref) prepares each of its parts in this way.

# Implementation
A parameter model of one's own can add a method of this function, which returns a parameter
model that the inference backends have methods for. A full model runs its sessions without
their table, so a parameter model that reads a column reads it here, and keeps its values.
The default returns `parameters_model` as it is. The default with a third argument prepares
the model as for any sessions, and the names that it takes from the table must then be
those that it took before. A method can take `sessions_info` with its type,
[`MultipleSessionsInfo`](@ref), or without it.
"""
function prepare_parameters_model(parameters_model::AbstractParametersModel, sessions_info)
    return parameters_model
end

#A parameter model without a method for the sessions of a new table is prepared for them as for any sessions
function prepare_parameters_model(parameters_model, sessions_info, previous_model)
    return prepare_parameters_model(parameters_model, sessions_info)
end
