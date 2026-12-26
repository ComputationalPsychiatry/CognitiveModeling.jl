### SEVERAL PARAMETER MODELS, EACH GIVING SOME OF THE PARAMETERS ###

#Each part gives some of the parameters, with its variables under its name if it has one, and what the parts give is merged
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::CompositeParameters, sessions_info::MultipleSessionsInfo
)
    output ~ to_submodel(
        turing_composite_parameters(
            part_submodels(parameters_model, sessions_info), parameters_model.parts
        ),
        false,
    )
    return output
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
    turing_composite_parameters(part_submodels, parts)

Turing.jl model which runs the parameter models of the parts of a
[`CompositeParameters`](@ref) one at a time: it runs the first of `part_submodels`, a tuple
with the submodel of each part, as [`part_submodels`](@ref) makes them, and calls itself for
those after it. It returns what they give merged into one [`ParametersModelOutput`](@ref),
with [`CognitiveModeling.merge_outputs_of_parts`](@ref), which is an error when two give the
same parameter or the same entry of the additional output. `parts` has the parts
themselves, in the same order, for the error when the model of one doesn't return a
`ParametersModelOutput`. Used by `CompositeParameters`.
"""
Turing.@model function turing_composite_parameters(part_submodels::Tuple, parts::Tuple)

    #What the first part gives, checked to be a ParametersModelOutput, as the full model checks what a parameter model that isn't a part gives
    returned_output ~ first(part_submodels)
    check_is_parameters_model_output(returned_output, first(parts))
    output_of_first = returned_output

    #What the parts after the first give, from this model again
    returned_output ~ to_submodel(
        turing_composite_parameters(Base.tail(part_submodels), Base.tail(parts)), false
    )
    return merge_outputs_of_parts(output_of_first, returned_output)
end

Turing.@model function turing_composite_parameters(part_submodels::Tuple{}, parts::Tuple{})
    return ParametersModelOutput((;))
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
