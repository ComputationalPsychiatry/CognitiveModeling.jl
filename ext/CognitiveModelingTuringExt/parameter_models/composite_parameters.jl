### SEVERAL PARAMETER MODELS, EACH GIVING SOME OF THE PARAMETERS ###

#Each part gives some of the parameters, under its name if it has one, and they are merged
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::CompositeParameters, sessions_info::MultipleSessionsInfo
)
    parameters ~ to_submodel(
        turing_composite_parameters(part_submodels(parameters_model, sessions_info)), false
    )
    return parameters
end

"""
    part_submodels(parameters_model, sessions_info)

Return a tuple with the submodel of each part of `parameters_model`, a
[`CompositeParameters`](@ref), in the order of its parts: the Turing.jl model of the part,
as [`turing_part_parameters_model`](@ref) gives it, with its variables under the name of the
part when it has one. Used by `CompositeParameters`, whose
[`turing_composite_parameters`](@ref) runs them.
"""
function part_submodels(
    parameters_model::CompositeParameters, sessions_info::MultipleSessionsInfo
)
    return map(
        (part, name) ->
            to_submodel(turing_part_parameters_model(part, name, sessions_info), false),
        parameters_model.parts,
        map(Val, part_names(parameters_model)),
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_composite_parameters(part_submodels)

Turing.jl model which runs the parameter models of the parts of a
[`CompositeParameters`](@ref) one at a time: it runs the first of `part_submodels`, a tuple
with the submodel of each part, as [`part_submodels`](@ref) makes them, and calls itself for
those after it. It returns the parameters they give merged into one `NamedTuple`, which is
an error when two give the same parameter. Used by `CompositeParameters`.
"""
Turing.@model function turing_composite_parameters(part_submodels::Tuple)

    #The parameters that the first part gives
    returned_parameters ~ first(part_submodels)
    parameters_of_first = returned_parameters

    #Those of the parts after the first, from this model again
    returned_parameters ~
    to_submodel(turing_composite_parameters(Base.tail(part_submodels)), false)
    return merge_parameters_of_parts(parameters_of_first, returned_parameters)
end

Turing.@model function turing_composite_parameters(part_submodels::Tuple{})
    return (;)
end

"""
    turing_part_parameters_model(part, Val(name), sessions_info)

Return the Turing.jl model of `part`, a part of a [`CompositeParameters`](@ref), with its
variables under `name`, or as the part names them itself when `name` is `nothing`. Used by
[`part_submodels`](@ref).
"""
function turing_part_parameters_model(
    part, ::Val{nothing}, sessions_info::MultipleSessionsInfo
)
    return CognitiveModeling.turing_parameters_model(part, sessions_info)
end
function turing_part_parameters_model(
    part, ::Val{name}, sessions_info::MultipleSessionsInfo
) where {name}
    return prefix(
        CognitiveModeling.turing_parameters_model(part, sessions_info), VarName{name}()
    )
end
