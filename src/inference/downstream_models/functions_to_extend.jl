### FUNCTIONS THAT A DOWNSTREAM MODEL CAN EXTEND ###

#The defaults take the sessions without their type, so that a method of one's own is the more specific one whether it is written with the type of the sessions or without it
"""
    prepare_downstream_model(downstream_model, sessions_info)

Return `downstream_model` prepared for the sessions in `sessions_info`, with what doesn't
change between the evaluations of an inference backend's model worked out once, before the
model is made, such as the columns that it reads from the table of the sessions, with
[`CognitiveModeling.session_column_values`](@ref). A [`RegressionDownstreamModel`](@ref) has
the measurement of every regression read and its design built. Used by
[`prepare_full_model`](@ref), and when the sessions of a full model get a new table, by
[`prepare_downstream_model_again`](@ref).

With a third argument,
`prepare_downstream_model(downstream_model, sessions_info, previous_model)` prepares the
model for the sessions of a new table, where `previous_model` is the model as it was
prepared for the sessions that it was made with. A [`RegressionDownstreamModel`](@ref) then
keeps the levels and the groups of `previous_model`, so that the rows get what was estimated
for their levels, whichever of them the new table has and in whichever order.

# Implementation
A downstream model of one's own can add a method of this function, which returns a
downstream model that the inference backends have methods for. A full model runs its
sessions without their table, so a downstream model that reads a column reads it here, and
keeps its values. The default returns `downstream_model` as it is. The default with a third
argument prepares the model as for any sessions, and the names that it takes from the table
must then be those that it took before. A method can take `sessions_info` with its type,
[`MultipleSessionsInfo`](@ref), or without it.
"""
function prepare_downstream_model(downstream_model::AbstractDownstreamModel, sessions_info)
    return downstream_model
end

#A downstream model without a method for the sessions of a new table is prepared for them as for any sessions
function prepare_downstream_model(downstream_model, sessions_info, previous_model)
    return prepare_downstream_model(downstream_model, sessions_info)
end

"""
    trajectories_to_save(downstream_model, sessions_info)

Return the trajectories of the sessions in `sessions_info` that `downstream_model` reads, as
a `NamedTuple` with a [`SaveTrajectories`](@ref) for the cognitive model,
`save_cognitive_trajectories`, and one for the environment model,
`save_environment_trajectories`. A full model makes its sessions save them, beside what they
save already, and warns when they then save more than they were made to. Used by
[`prepare_full_model`](@ref).

# Implementation
A downstream model of one's own can add a method of this function. The default selects
nothing, so that the sessions save what they were made to save. A method can take
`sessions_info` with its type, [`MultipleSessionsInfo`](@ref), or without it.

# Examples
```jldoctest
julia> struct ReadsExpectedReward <: AbstractDownstreamModel end

julia> function CognitiveModeling.trajectories_to_save(::ReadsExpectedReward, sessions_info)
           return (;
               save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward),
               save_environment_trajectories = SaveTrajectories(),
           )
       end;
```
"""
function trajectories_to_save(downstream_model::AbstractDownstreamModel, sessions_info)
    return (;
        save_cognitive_trajectories=SaveTrajectories(),
        save_environment_trajectories=SaveTrajectories(),
    )
end

#A downstream model of one's own can add a method of supports_new_tables too, whose docstring is with the functions of a parameter model. Without a downstream model, nothing takes the values of the sessions by their place
supports_new_tables(::NoDownstreamModel) = true
