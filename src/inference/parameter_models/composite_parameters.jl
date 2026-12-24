## Several parameter models, each giving some of the parameters ##

"""
    CompositeParameters(parts...; named_parts...)

The parameter model of a full model which gives some of the parameters with each of its
parts, which are parameter models, such as a [`HierarchicalGroupedParameters`](@ref) for the
learning rate, an [`IndependentParameters`](@ref) for the inverse temperature and a
[`FixedParameters`](@ref) for a bias. What the parts give is merged. The variables of a part
in `parts` are named as that part names them, and those of a part given by keyword in
`named_parts` are named under its keyword, such as `noise.learning_rate.sessions` for a part
given as `noise`. No two parts can give the same parameter: this is checked when it is made,
for the parts whose [`CognitiveModeling.parameter_names`](@ref) are known, and when it runs,
for the others. It samples when any part does. What the parts compute beside their
parameters, the `additional_output` of their [`ParametersModelOutput`](@ref), is merged in
the same way, and no two parts can give an entry of the same name there either. The parts
are kept in the field `parts`, as a tuple, with those in `named_parts` last.

# Examples
```julia
using Turing

parameters_model = CompositeParameters(
    IndependentParameters((; learning_rate = Beta(2, 2))),
    FixedParameters((; inverse_temperature = 2.0)),
)

#The variables of the part given as noise are named under noise, as noise.bias.sessions
parameters_model = CompositeParameters(
    IndependentParameters((; learning_rate = Beta(2, 2)));
    noise = IndependentParameters((; bias = Normal(0, 1))),
)
```
"""
struct CompositeParameters{Tparts<:Tuple,Tpart_names} <: AbstractParametersModel
    parts::Tparts

    #Takes the name of each part, or nothing for a part without one, in the type, and checks that no two of the parts whose parameters are known give the same parameter
    function CompositeParameters{Tparts,Tpart_names}(
        parts::Tparts
    ) where {Tparts<:Tuple,Tpart_names}
        check_parts_give_different_parameters(parts)
        return new{Tparts,Tpart_names}(parts)
    end
end

#Takes the parts without a name first, and those with a name as keyword arguments, which must be parameter models too
function CompositeParameters(parts::AbstractParametersModel...; named_parts...)
    named_parts = NamedTuple(named_parts)
    for (name, part) in pairs(named_parts)
        if !(part isa AbstractParametersModel)
            throw(
                ArgumentError(
                    "The part $name of CompositeParameters is of type $(typeof(part)), but every part must be a parameter model, a subtype of AbstractParametersModel.",
                ),
            )
        end
    end
    all_parts = (parts..., values(named_parts)...)
    part_names = (map(_ -> nothing, parts)..., keys(named_parts)...)
    return CompositeParameters{typeof(all_parts),part_names}(all_parts)
end

"""
    as_parameters_model(parameters_model)

Return `parameters_model` as one parameter model: a tuple of parameter models as a
[`CompositeParameters`](@ref) of them, and a `NamedTuple` of them as a `CompositeParameters`
with each part under its name, which its variables are then named under. Anything else is
returned as it is, for [`prepare_full_model`](@ref) to check. A tuple or a `NamedTuple` with
something other than a parameter model in it is an error. Used by `prepare_full_model` and
by the methods of `full_model` of the inference backends.
"""
as_parameters_model(parameters_model) = parameters_model
function as_parameters_model(parts::Tuple)
    for (index, part) in enumerate(parts)
        if !(part isa AbstractParametersModel)
            throw(
                ArgumentError(
                    "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it was given a tuple whose part $index has type $(typeof(part)). A tuple of parameter models is made into a CompositeParameters of them.",
                ),
            )
        end
    end
    return CompositeParameters(parts...)
end
function as_parameters_model(named_parts::NamedTuple)
    for (name, part) in pairs(named_parts)
        if !(part isa AbstractParametersModel)
            throw(
                ArgumentError(
                    "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it was given a NamedTuple whose $name has type $(typeof(part)). A NamedTuple of parameter models is made into a CompositeParameters of them, each under its name.",
                ),
            )
        end
    end
    return CompositeParameters(; named_parts...)
end

"""
    part_names(parameters_model)

Return the name of each part of `parameters_model`, a [`CompositeParameters`](@ref), in a
tuple in the order of its parts, with `nothing` for a part given without a name. Used by the
models of `CompositeParameters` in the inference backends, which name the variables of a
part under its name, and by [`prepare_parameters_model`](@ref) and
[`add_part_without_name`](@ref), which keep the names.
"""
function part_names(::CompositeParameters{Tparts,Tpart_names}) where {Tparts,Tpart_names}
    return Tpart_names
end

"""
    add_part_without_name(parameters_model, part)

Return `parameters_model` with `part` added to it as a part without a name: a
[`CompositeParameters`](@ref) with its own parts, which keep their names, and then `part`,
or a new `CompositeParameters` of `parameters_model` and `part` for any other parameter
model. Used by [`with_fixed_parameters`](@ref).
"""
function add_part_without_name(parameters_model::CompositeParameters, part)
    parts = (parameters_model.parts..., part)
    return CompositeParameters{typeof(parts),(part_names(parameters_model)..., nothing)}(
        parts
    )
end
function add_part_without_name(parameters_model, part)
    return CompositeParameters(parameters_model, part)
end

#It gives what its parts give, when every part tells what it gives, and it estimates when any part does
function parameter_names(parameters_model::CompositeParameters)
    names_of_parts = map(parameter_names, parameters_model.parts)
    any(isnothing, names_of_parts) && return nothing
    return Tuple(Iterators.flatten(names_of_parts))
end

function estimates_parameters(parameters_model::CompositeParameters)
    return any(estimates_parameters, parameters_model.parts)
end

#A composite takes other sessions when every part does
function takes_other_sessions(parameters_model::CompositeParameters)
    return all(takes_other_sessions, parameters_model.parts)
end

#A session that any of the parts can't give parameters is left out
function sessions_to_leave_out(
    parameters_model::CompositeParameters, sessions_info::MultipleSessionsInfo
)
    left_out_by_parts = map(
        part -> sessions_to_leave_out(part, sessions_info), parameters_model.parts
    )
    return sort!(unique(Iterators.flatten(left_out_by_parts)))
end

#Each part is prepared for the sessions, and keeps its name
function prepare_parameters_model(
    parameters_model::CompositeParameters, sessions_info::MultipleSessionsInfo
)
    prepared_parts = map(
        part -> prepare_parameters_model(part, sessions_info), parameters_model.parts
    )
    return CompositeParameters{typeof(prepared_parts),part_names(parameters_model)}(
        prepared_parts
    )
end

#For the sessions of another table, each part is prepared with what it was prepared with before, and keeps its name
function prepare_parameters_model(
    parameters_model::CompositeParameters,
    sessions_info::MultipleSessionsInfo,
    prepared_before::CompositeParameters,
)
    prepared_parts = map(
        (part, part_before) -> prepare_parameters_model(part, sessions_info, part_before),
        parameters_model.parts,
        prepared_before.parts,
    )
    return CompositeParameters{typeof(prepared_parts),part_names(parameters_model)}(
        prepared_parts
    )
end

"""
    check_parts_give_different_parameters(parts)

Throw an informative error if two of `parts`, the parts of a [`CompositeParameters`](@ref),
give the same parameter, for the parts whose [`parameter_names`](@ref) are known. Used by
the constructor of `CompositeParameters`.
"""
function check_parts_give_different_parameters(parts::Tuple)
    given_by = Dict{Symbol,Any}()
    for part in parts
        names = parameter_names(part)
        names === nothing && continue
        for name in names
            if haskey(given_by, name)
                throw(
                    ArgumentError(
                        "Two parts of CompositeParameters give the parameter $name, of the types $(nameof(typeof(given_by[name]))) and $(nameof(typeof(part))). Each parameter must come from one part.",
                    ),
                )
            end
            given_by[name] = part
        end
    end
    return nothing
end

"""
    merge_outputs_of_parts(output, other_output)

Return what two parts of a [`CompositeParameters`](@ref) give, each a
[`ParametersModelOutput`](@ref), merged into one: the parameters of the cognitive model,
those of the environment model, and what the parts computed beside them, each merged with
[`merge_entries_of_parts`](@ref), which is an error when both parts give an entry of the
same name. Used by the models of `CompositeParameters` in the inference backends.
"""
function merge_outputs_of_parts(
    output::ParametersModelOutput, other_output::ParametersModelOutput
)
    return ParametersModelOutput(
        merge_entries_of_parts(
            output.cognitive_parameters,
            other_output.cognitive_parameters,
            "parameters",
            "parameter",
        ),
        merge_entries_of_parts(
            output.environment_parameters,
            other_output.environment_parameters,
            "parameters of the environment",
            "parameter",
        ),
        merge_entries_of_parts(
            output.additional_output,
            other_output.additional_output,
            "additional outputs",
            "entry of the additional output",
        ),
    )
end

"""
    merge_entries_of_parts(entries, other_entries, kind, one_of_kind)

Return what two parts of a [`CompositeParameters`](@ref) give of one kind, each a
`NamedTuple`, merged into one, after checking that their entries have different names, which
matters for the parts whose names weren't known when the model was made. `kind` and
`one_of_kind` say what the entries are in the error, as `"parameters"` and `"parameter"`.
Used by [`merge_outputs_of_parts`](@ref).
"""
function merge_entries_of_parts(
    entries::NamedTuple, other_entries::NamedTuple, kind::String, one_of_kind::String
)
    shared_names = names_in_both(entries, other_entries)
    isempty(shared_names) || throw_parts_give_same_entries(shared_names, kind, one_of_kind)
    return merge(entries, other_entries)
end

#Generated, so that the names are compared when the code is compiled, and the check costs nothing when the model runs
"""
    names_in_both(entries, other_entries)

Return the names that `entries` and `other_entries`, two `NamedTuple`s, both have, in a
tuple, in the order of `entries`. Used by [`merge_entries_of_parts`](@ref).
"""
@generated function names_in_both(
    ::NamedTuple{names}, ::NamedTuple{other_names}
) where {names,other_names}
    shared_names = filter(in(other_names), names)
    return Expr(:tuple, map(QuoteNode, shared_names)...)
end

#A function of its own, which isn't inlined, so that the merge holds no strings where the parts give different entries
"""
    throw_parts_give_same_entries(shared_names, kind, one_of_kind)

Throw an `ArgumentError` which says that two parts of a [`CompositeParameters`](@ref) give
the entries `shared_names` of `kind`, each of which is `one_of_kind`. Used by
[`merge_entries_of_parts`](@ref).
"""
@noinline function throw_parts_give_same_entries(
    shared_names, kind::String, one_of_kind::String
)
    return throw(
        ArgumentError(
            "Two parts of CompositeParameters give the $kind $shared_names. Each $one_of_kind must come from one part.",
        ),
    )
end
