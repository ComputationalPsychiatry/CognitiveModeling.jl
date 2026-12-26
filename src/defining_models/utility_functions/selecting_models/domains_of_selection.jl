### THE DOMAINS OF THE INPUTS AND THE OUTPUTS OF THE MODELS ###

"""
    input_name_in_selection(name, input_map)
    output_name_in_selection(name, output_map)

Return the name that a [`ModelSelection`](@ref) has for the input or the output `name` of
one of its models: `name` without a map, the name that `input_map` takes for the input it
gives as `name`, and the name that `output_map` gives the output it takes as `name`, or
`nothing` when the map doesn't have it. Used by [`domains_of_selection`](@ref).
"""
input_name_in_selection(name::Symbol, ::Nothing) = name
function input_name_in_selection(
    name::Symbol, ::NameMap{Tgiven,Treceived}
) where {Tgiven,Treceived}
    index = findfirst(==(name), Treceived)
    return index === nothing ? nothing : Tgiven[index]
end
output_name_in_selection(name::Symbol, ::Nothing) = name
function output_name_in_selection(
    name::Symbol, ::NameMap{Tgiven,Treceived}
) where {Tgiven,Treceived}
    index = findfirst(==(name), Tgiven)
    return index === nothing ? nothing : Treceived[index]
end

"""
    domains_of_selection(model, read_domains, maps, combined_name, kind)

Return the [`Domain`](@ref)s of the inputs or of the outputs of `model`, a
[`ModelSelection`](@ref), in a `NamedTuple` under its names: those that `read_domains`,
[`input_domains`](@ref) or [`output_domains`](@ref), gives for each of its models, under the
name that `combined_name` gives them with the model's map in `maps`. An input or an output,
as `kind` names it, that two models give different domains is an informative error, and so
is a domain under a name that the map of its model doesn't have. Used by the methods of
`input_domains` and `output_domains` of `ModelSelection`.
"""
function domains_of_selection(
    model, read_domains::F, maps::NamedTuple, combined_name::G, kind::String
) where {F,G}
    names = Symbol[]
    domains = Any[]
    models_that_gave_them = Symbol[]
    for (model_name, submodel) in pairs(submodels(model))
        domains_of_model = read_domains(submodel)
        if !(domains_of_model isa NamedTuple)
            throw(
                ArgumentError(
                    "The $(kind) domains of the model $model_name of $(describe_model(model)) are a $(typeof(domains_of_model)), but they must be a NamedTuple with a Domain under the name of each $kind that has one.",
                ),
            )
        end
        for (own_name, domain) in pairs(domains_of_model)

            #The name that the selection has for the input or the output
            name = combined_name(own_name, get(maps, model_name, nothing))
            if name === nothing
                throw(
                    ArgumentError(
                        "The model $model_name of $(describe_model(model)) gives a domain for the $kind $own_name, which the map of its $(kind)s doesn't have.",
                    ),
                )
            end

            #The first domain given for it is kept, and every other one must be the same
            index = findfirst(==(name), names)
            if index === nothing
                push!(names, name)
                push!(domains, domain)
                push!(models_that_gave_them, model_name)
            elseif domains[index] != domain
                throw(
                    ArgumentError(
                        "The models $(models_that_gave_them[index]) and $model_name of $(describe_model(model)) give the $kind $name different domains, $(domains[index]) and $domain, but each $kind has the same domain in every model.",
                    ),
                )
            end
        end
    end
    return NamedTuple{Tuple(names)}(Tuple(domains))
end

"""
    check_no_selection_summed_out_per_session(models, timing)

Throw an informative error if one of `models`, the models of a [`ModelSelection`](@ref)
which selects its model when `timing` says, is itself a selection per session whose
selected model a fit sums out, and `timing` is [`SelectedPerTimestep`](@ref). Such a
selection updates the probabilities of its models with the outputs of every timestep, which
on the timesteps of a selection per timestep come from any of its models. In a selection per
session, the outputs of every timestep come from the selected model. Used by the
constructor of `ModelSelection`.
"""
function check_no_selection_summed_out_per_session(models::NamedTuple, ::SelectedPerSession)
    return nothing
end
function check_no_selection_summed_out_per_session(
    models::NamedTuple, ::SelectedPerTimestep
)
    for (name, model) in pairs(models)
        if model isa SelectionWith{SelectedPerSession,MarginalizedFitting}
            throw(
                ArgumentError(
                    "The model $name of a ModelSelection per timestep is a ModelSelection per session whose selected model a fit sums out, which updates the probabilities of its models with the outputs of every timestep, but the outputs of each timestep of a selection per timestep can come from any of its models. Give it SampledFitting(), make the outer ModelSelection one per session, or give its models to the outer ModelSelection.",
                ),
            )
        end
    end
    return nothing
end

"""
    check_domains_of_models_agree(model)

Throw an informative error if two of the models of `model`, a [`ModelSelection`](@ref),
give an input or an output different domains, as [`domains_of_selection`](@ref) finds.
Used by the constructor of `ModelSelection`.
"""
function check_domains_of_models_agree(model)
    input_domains(model)
    output_domains(model)
    return nothing
end
