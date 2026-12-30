### SEVERAL DOWNSTREAM MODELS, ONE AFTER THE OTHER ###

#Each part runs after the sessions, with what a downstream model that isn't a part gets and with its variables under its name, and what the parts return is returned under their names
Turing.@model function CognitiveModeling.turing_downstream_model(
    downstream_model::CompositeDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    returned_values ~ to_submodel(
        turing_composite_downstream_model(
            downstream_part_submodels(
                downstream_model, sessions_info, parameters_model_output, saved_trajectories
            ),
        ),
        false,
    )
    return NamedTuple{keys(downstream_model.parts)}(returned_values)
end

"""
    downstream_part_submodels(downstream_model, sessions_info, parameters_model_output,
                              saved_trajectories)

Return a tuple with the submodel of each part of `downstream_model`, a
[`CompositeDownstreamModel`](@ref), in the order of its parts: the Turing.jl model of the
part, as [`turing_part_downstream_model`](@ref) gives it, with its variables under the name
of the part. Used by `CompositeDownstreamModel`, whose
[`turing_composite_downstream_model`](@ref) runs them.
"""
function downstream_part_submodels(
    downstream_model::CompositeDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    return map(
        (part, name) -> to_submodel(
            turing_part_downstream_model(
                part, name, sessions_info, parameters_model_output, saved_trajectories
            ),
            false,
        ),
        values(downstream_model.parts),
        map(Val, keys(downstream_model.parts)),
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_composite_downstream_model(part_submodels)

Turing.jl model which runs the downstream models of the parts of a
[`CompositeDownstreamModel`](@ref) one after the other: it runs the first of
`part_submodels`, a tuple with the submodel of each part, as
[`downstream_part_submodels`](@ref) makes them, and calls itself for those after it. It
returns what they return, in a tuple in their order. Used by `CompositeDownstreamModel`.
"""
Turing.@model function turing_composite_downstream_model(part_submodels::Tuple)

    #What the first part returns
    returned_values ~ first(part_submodels)
    returned_by_first = returned_values

    #What the parts after the first return, from this model again
    returned_values ~
    to_submodel(turing_composite_downstream_model(Base.tail(part_submodels)), false)
    return (returned_by_first, returned_values...)
end

Turing.@model function turing_composite_downstream_model(part_submodels::Tuple{})
    return ()
end

"""
    turing_part_downstream_model(part, Val(name), sessions_info, parameters_model_output,
                                 saved_trajectories)

Return the Turing.jl model of `part`, a part of a [`CompositeDownstreamModel`](@ref), with
its variables under `name`. Used by [`downstream_part_submodels`](@ref).
"""
function turing_part_downstream_model(
    part,
    ::Val{name},
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
) where {name}
    return prefix(
        CognitiveModeling.turing_downstream_model(
            part, sessions_info, parameters_model_output, saved_trajectories
        ),
        VarName{name}(),
    )
end
