## Checking the models of a selection ##

"""
    check_models_to_combine(models, input_maps, output_maps, type_name)

Throw an informative error if `models` can't be the models of a [`ModelSelection`](@ref),
which `type_name` names, with the maps `input_maps` and `output_maps`, and otherwise return
the names of the inputs that the selection receives and of the outputs that it gives, each
as a tuple. There must be at least two models, each a timestep model. Each map must be a
[`NameMap`](@ref) under the name of a model. After mapping, every model must receive the
same inputs and give the same outputs, as [`names_received_by_model`](@ref) and
[`names_given_by_model`](@ref) read them. Used by the constructor of `ModelSelection`.
"""
function check_models_to_combine(
    models::NamedTuple, input_maps::NamedTuple, output_maps::NamedTuple, type_name::String
)

    #At least two models, each a cognitive model or an environment model
    if length(models) < 2
        throw(
            ArgumentError(
                "A $type_name takes at least two models, each under a name, as in $type_name((; learner = Learner(), guesser = Guesser())), but it was given $(length(models)).",
            ),
        )
    end
    for (name, model) in pairs(models)
        if !(model isa AbstractTimestepModel)
            throw(
                ArgumentError(
                    "The model $name of a $type_name is a $(typeof(model)), but each of its models must be a cognitive model or an environment model.",
                ),
            )
        end
    end

    #Each map is a NameMap under the name of a model
    check_maps_of_models(input_maps, keys(models), "input_maps", type_name)
    check_maps_of_models(output_maps, keys(models), "output_maps", type_name)

    #The inputs that each model receives and the outputs that it gives, under the names of the selection
    names_of_models = map(keys(models), values(models)) do name, model
        attributes = check_type_attribute_names(attribute_names(model), model)
        return (;
            name,
            inputs=names_received_by_model(
                name, attributes.inputs, get(input_maps, name, nothing), type_name
            ),
            outputs=names_given_by_model(
                name, attributes.outputs, get(output_maps, name, nothing), type_name
            ),
            has_input_map=haskey(input_maps, name),
        )
    end

    #The selection receives every input that one of its models receives, and a model without a map receives them all
    inputs = Tuple(unique(Iterators.flatten(map(names -> names.inputs, names_of_models))))
    for names in names_of_models
        if !names.has_input_map && !same_names(names.inputs, inputs)
            throw(
                ArgumentError(
                    "The models of a $type_name receive the same inputs, which are $inputs here, but the attributes of the model $(names.name) have $(names.inputs) as inputs. Give it a map of the inputs it receives, as in input_maps = (; $(names.name) = NameMap(...)), which selects them and gives them the model's names.",
                ),
            )
        end
    end

    #Every model gives the same outputs
    outputs = first(names_of_models).outputs
    for names in names_of_models
        if !same_names(names.outputs, outputs)
            throw(
                ArgumentError(
                    "The models of a $type_name give the same outputs, but the model $(first(names_of_models).name) gives $outputs and the model $(names.name) gives $(names.outputs). Give one of them a map of its outputs, as in output_maps = (; $(names.name) = NameMap(...)), which gives them the names of the other's.",
                ),
            )
        end
    end
    return inputs, outputs
end

"""
    check_maps_of_models(maps, model_names, keyword, type_name)

Throw an informative error if `maps`, the `input_maps` or the `output_maps` of a
[`ModelSelection`](@ref), as `keyword` and `type_name` name them, has an entry that isn't a
[`NameMap`](@ref), or one under a name that isn't in `model_names`, the names of the models.
Used by [`check_models_to_combine`](@ref).
"""
function check_maps_of_models(
    maps::NamedTuple, model_names::Tuple, keyword::String, type_name::String
)
    for (name, name_map) in pairs(maps)
        if !(name in model_names)
            throw(
                ArgumentError(
                    "The $keyword of a $type_name have a map under $name, but its models are named $model_names. A map is given under the name of the model whose names it maps.",
                ),
            )
        end
        if !(name_map isa NameMap)
            throw(
                ArgumentError(
                    "The $keyword of a $type_name have $(repr(name_map)), of type $(typeof(name_map)), under $name, but each of them must be a NameMap.",
                ),
            )
        end
    end
    return nothing
end

"""
    names_received_by_model(model_name, input_names, input_map, type_name)

Return the names of the inputs that the model `model_name` of a [`ModelSelection`](@ref)
receives, as the selection names them: `input_names`, those in the model's attributes,
without a map, and the names that `input_map` takes with one, which must give exactly
`input_names`, or an informative error is thrown. Used by [`check_models_to_combine`](@ref).
"""
names_received_by_model(model_name, input_names::Tuple, ::Nothing, type_name) = input_names
function names_received_by_model(
    model_name, input_names::Tuple, ::NameMap{Tgiven,Treceived}, type_name
) where {Tgiven,Treceived}
    if !same_names(Treceived, input_names)
        throw(
            ArgumentError(
                "The map of the inputs of the model $model_name of a $type_name gives the inputs $Treceived, but the attributes of the model have $input_names as inputs. A map must give exactly the inputs in the model's attributes.",
            ),
        )
    end
    return Tgiven
end

"""
    names_given_by_model(model_name, output_names, output_map, type_name)

Return the names of the outputs that the model `model_name` of a [`ModelSelection`](@ref)
gives, as the selection names them: `output_names`, those in the model's attributes, without
a map, and the names that `output_map` gives with one, which must take exactly
`output_names`, or an informative error is thrown. Used by
[`check_models_to_combine`](@ref).
"""
names_given_by_model(model_name, output_names::Tuple, ::Nothing, type_name) = output_names
function names_given_by_model(
    model_name, output_names::Tuple, ::NameMap{Tgiven,Treceived}, type_name
) where {Tgiven,Treceived}
    if !same_names(Tgiven, output_names)
        throw(
            ArgumentError(
                "The map of the outputs of the model $model_name of a $type_name takes the outputs $Tgiven, but the model gives $output_names. A map must take every output of its model, since each is an output of the $type_name.",
            ),
        )
    end
    return Treceived
end

"""
    warn_of_stopping_criteria_without_invalid_timestep(models)

Warn of each of `models`, the models of a [`ModelSelection`](@ref) under their names, that
has its own method of [`stopping_criterion`](@ref) but none of [`invalid_timestep`](@ref):
once the criterion of such a model is met, the selection rules it out and runs its
[`timestep_model`](@ref) from the state that met the criterion on every timestep after. A
model that is a selection itself is left out, since its own models are checked when it is
made. Used by the constructor of `ModelSelection`.
"""
function warn_of_stopping_criteria_without_invalid_timestep(models::NamedTuple)
    for (name, model) in pairs(models)

        #The models of a selection were checked when it was made
        model isa ModelSelection && continue

        #A model that can stop runs its timestep_model once it has stopped, unless it has a method of invalid_timestep
        if has_own_stopping_criterion(model) && !has_own_invalid_timestep(model)
            @warn "The model $name of the ModelSelection has a stopping criterion but no method of CognitiveModeling.invalid_timestep. Once its criterion is met, the selection rules it out and runs its timestep_model from the state that met the criterion on every timestep after. A method of CognitiveModeling.invalid_timestep for $(nameof(typeof(model))) gives what it gives once it is ruled out instead, without running its update."
        end
    end
    return nothing
end

## The domains of the inputs and the outputs of the models ##

"""
    combined_input_name(name, input_map)
    combined_output_name(name, output_map)

Return the name that a [`ModelSelection`](@ref) has for the input or the output `name` of
one of its models: `name` without a map, the name that `input_map` takes for the input it
gives as `name`, and the name that `output_map` gives the output it takes as `name`, or
`nothing` when the map doesn't have it. Used by [`domains_of_combined_model`](@ref).
"""
combined_input_name(name::Symbol, ::Nothing) = name
function combined_input_name(
    name::Symbol, ::NameMap{Tgiven,Treceived}
) where {Tgiven,Treceived}
    index = findfirst(==(name), Treceived)
    return index === nothing ? nothing : Tgiven[index]
end
combined_output_name(name::Symbol, ::Nothing) = name
function combined_output_name(
    name::Symbol, ::NameMap{Tgiven,Treceived}
) where {Tgiven,Treceived}
    index = findfirst(==(name), Tgiven)
    return index === nothing ? nothing : Treceived[index]
end

"""
    domains_of_combined_model(model, read_domains, maps, combined_name, kind)

Return the [`Domain`](@ref)s of the inputs or of the outputs of `model`, a
[`ModelSelection`](@ref), in a `NamedTuple` under its names: those that `read_domains`,
[`input_domains`](@ref) or [`output_domains`](@ref), gives for each of its models, under the
name that `combined_name` gives them with the model's map in `maps`. An input or an output,
as `kind` names it, that two models give different domains is an informative error, and so
is a domain under a name that the map of its model doesn't have. Used by the methods of
`input_domains` and `output_domains` of `ModelSelection`.
"""
function domains_of_combined_model(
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
give an input or an output different domains, as [`domains_of_combined_model`](@ref) finds.
Used by the constructor of `ModelSelection`.
"""
function check_domains_of_models_agree(model)
    input_domains(model)
    output_domains(model)
    return nothing
end

## The markers and the parameters of a selection ##

"""
    selection_markers(markers)

Return the markers of a [`ModelSelection`](@ref) from `markers`, the tuple of the arguments
of its constructor after its models: of when it selects its model, a subtype of
[`AbstractSelectionTiming`](@ref), and of how a fit treats the selected model, a subtype of
[`AbstractSelectionFitting`](@ref), in either order, with [`SelectedPerSession`](@ref) and
[`MarginalizedFitting`](@ref) for those that aren't given. Two markers of one kind, and an
argument that isn't a marker, are informative errors. Used by the constructor of
`ModelSelection`.
"""
function selection_markers(markers::Tuple)
    timing = nothing
    fitting = nothing
    for marker in markers
        if marker isa AbstractSelectionTiming
            timing === nothing || throw_two_markers_of_one_kind(timing, marker)
            timing = marker
        elseif marker isa AbstractSelectionFitting
            fitting === nothing || throw_two_markers_of_one_kind(fitting, marker)
            fitting = marker
        else
            throw(
                ArgumentError(
                    "A ModelSelection takes its models, in a NamedTuple, and then markers: SelectedPerSession() or SelectedPerTimestep() for when it selects its model, and MarginalizedFitting() or SampledFitting() for how a fit treats the selected model. It was given $(repr(marker)), of type $(typeof(marker)).",
                ),
            )
        end
    end
    return something(timing, SelectedPerSession()),
    something(fitting, MarginalizedFitting())
end

"""
    throw_two_markers_of_one_kind(marker, other_marker)

Throw the `ArgumentError` of [`selection_markers`](@ref) for two markers of one kind,
`marker` and `other_marker`, given to a [`ModelSelection`](@ref).
"""
@noinline function throw_two_markers_of_one_kind(marker, other_marker)
    return throw(
        ArgumentError(
            "A ModelSelection was given both $(repr(marker)) and $(repr(other_marker)), but it takes at most one marker of when it selects its model, SelectedPerSession() or SelectedPerTimestep(), and one of how a fit treats the selected model, MarginalizedFitting() or SampledFitting().",
        ),
    )
end

"""
    ProbabilityOfEachModel{n_models}()

The constraint of the domain of `selection_probabilities`, the parameter of a
[`ModelSelection`](@ref) of `n_models` models: a function which returns whether a vector has
a probability for each model, which sum to 1. It shows as what it requires, which names it
in the display of a model and in the error for probabilities that don't satisfy it. Used by
[`parameter_domains`](@ref) of a `ModelSelection`.
"""
struct ProbabilityOfEachModel{n_models} end
function (::ProbabilityOfEachModel{n_models})(probabilities) where {n_models}
    return length(probabilities) == n_models && isapprox(sum(probabilities), 1)
end
function Base.show(io::IO, ::ProbabilityOfEachModel{n_models}) where {n_models}
    print(io, "a probability for each of the ", n_models, " models, which sum to 1")
    return nothing
end

"""
    check_probability_for_each_model(probabilities, ::Val{n_models})

Throw an informative error if `probabilities`, the parameter `selection_probabilities` of a
[`ModelSelection`](@ref) of `n_models` models, doesn't have a probability for each model,
and return `probabilities` otherwise. Used where a selection reads the parameter, since the
check of the parameters against their domains can be left out.
"""
function check_probability_for_each_model(probabilities, ::Val{n_models}) where {n_models}
    if length(probabilities) != n_models
        throw(
            ArgumentError(
                lazy"The parameter selection_probabilities of a ModelSelection has $(length(probabilities)) probabilities, but it has a probability for each of its $n_models models, in their order.",
            ),
        )
    end
    return probabilities
end

"""
    model_index(selected_model, ::Val{n_models})

Return the number of the model that `selected_model`, the state of a
[`ModelSelection`](@ref) of `n_models` models, selects, in the order of its models, as an
`Int`. Anything but the number of one of the models is an informative error, such as
[`NoValue`](@ref) in the state of a fit which sums the selected model out. A number that a
compiler like Reactant.jl traces isn't a real number, and is returned as it is, unchecked.
Used by the methods of [`timestep_model`](@ref) and [`stopping_criterion`](@ref) of a
selection per session, by [`probabilities_of_models`](@ref), and by an inference backend.
"""
function model_index(selected_model::Real, ::Val{n_models}) where {n_models}
    if !(isinteger(selected_model) && 1 <= selected_model <= n_models)
        throw_not_a_model_index(selected_model, n_models)
    end
    return Int(selected_model)
end
#The value of a traced number isn't known until the compiled code runs, so it can't be checked
model_index(selected_model::Number, ::Val{n_models}) where {n_models} = selected_model
function model_index(selected_model, ::Val{n_models}) where {n_models}
    return throw_not_a_model_index(selected_model, n_models)
end

"""
    throw_not_a_model_index(selected_model, n_models)

Throw the `ArgumentError` of [`model_index`](@ref) for a `selected_model` that isn't the
number of one of the `n_models` models of a [`ModelSelection`](@ref).
"""
@noinline function throw_not_a_model_index(selected_model, n_models)
    return throw(
        ArgumentError(
            lazy"The state selected_model of a ModelSelection is $(lazily(repr, selected_model)), but it must be the number of one of its $n_models models, in their order, from 1 to $n_models. A simulation draws it when the session starts, and the state of a fit which sums the selected model out has none.",
        ),
    )
end

"""
    draw_model_index(rng, probabilities)

Return the number of a model of a [`ModelSelection`](@ref), drawn with `rng`: each number
with the probability at its place in `probabilities`. It is counted without branching on
the number drawn, so a number that a compiler like Reactant.jl traces gives a traced number.
Used when a simulated selection draws its model, for a session or for a timestep.
"""
function draw_model_index(rng::AbstractRNG, probabilities)

    #The first model whose cumulative probability passes a uniform number, which is one more than the number of the models before the last whose cumulative probability the number reaches
    threshold = rand(rng)
    index = 1
    cumulative = zero(eltype(probabilities))
    for position in firstindex(probabilities):(lastindex(probabilities) - 1)
        cumulative += probabilities[position]

        #Each comparison is added to the number instead of being branched on, which a traced comparison can't be
        index += cumulative <= threshold
    end
    return index
end

## Running the models of a selection ##

"""
    map_of_model(maps, ::Val{name})

Return the [`NameMap`](@ref) that `maps`, the `input_maps` or the `output_maps` of a
[`ModelSelection`](@ref), has for the model `name`, or `nothing` when it has none. Used by
[`context_of_model`](@ref) and [`outputs_in_combined_names`](@ref), and by an inference
backend.
"""
function map_of_model(maps::NamedTuple, ::Val{name}) where {name}
    return hasfield(typeof(maps), name) ? getfield(maps, name) : nothing
end

"""
    state_of_model(state, ::Val{name})

Return the state of the model `name` of a [`ModelSelection`](@ref), which `state`, the state
of the selection, keeps under the model's name, or an empty `NamedTuple` for a model without
a state, which has no entry. Used by [`context_of_model`](@ref), by the functions that rule
models out and keep their states, and by the stopping criteria of a selection.
"""
function state_of_model(state::NamedTuple, ::Val{name}) where {name}
    return hasfield(typeof(state), name) ? getfield(state, name) : (;)
end

"""
    named_state(::Val{name}, state)

Return `state`, the state of the model `name` of a [`ModelSelection`](@ref), in a
`NamedTuple` under the model's name, as the state of the selection keeps it, or an empty
`NamedTuple` for a model without a state. Used by [`initial_state_of_each_model`](@ref) and
[`timestep_of_each_model`](@ref), and by an inference backend.
"""
named_state(::Val, ::NamedTuple{()}) = (;)
named_state(::Val{name}, state) where {name} = NamedTuple{(name,)}((state,))

"""
    initial_state_of_each_model(::Val{names}, models, context)

Return the states that the models of a [`ModelSelection`](@ref) start from: the initial
state of each of `models`, a tuple of its models, named in `names`, from
[`initial_state`](@ref) with the model's own context, which
[`InitializationContext`](@ref) makes from `context`, the context of the selection, and the
model's name, under which [`named_state`](@ref) keeps the state. The models are
taken one at a time off the front of the tuple. Used by the methods of `initialize_state` of
a selection.
"""
initial_state_of_each_model(::Val{()}, ::Tuple{}, context) = (;)
function initial_state_of_each_model(::Val{names}, models::Tuple, context) where {names}
    name = first(names)
    state = initial_state(first(models), InitializationContext(context, name))
    return merge(
        named_state(Val(name), state),
        initial_state_of_each_model(Val(Base.tail(names)), Base.tail(models), context),
    )
end

"""
    context_of_model(model, ::Val{name}, context)

Return the [`ModelContext`](@ref) of the model `name` of `model`, a
[`ModelSelection`](@ref), on a timestep with the `context` of the selection: the inputs as
the model's map of its inputs passes them on, the model's own state, the previous output of
the selection under the model's own names, the model's own parameters, and the rest as it
is. Used by [`timestep_of_each_model`](@ref), and by the models of an inference backend
which run the models of a selection.
"""
function context_of_model(model, ::Val{name}, context::ModelContext) where {name}
    return ModelContext(
        map_names(context.input, map_of_model(model.input_maps, Val(name))),
        state_of_model(context.previous_state, Val(name)),
        map_names_back(context.previous_output, map_of_model(model.output_maps, Val(name))),
        getfield(context.parameters, name),
        context.timestep_size,
        context.rng,
        context.who_starts,
    )
end

"""
    outputs_in_combined_names(model, ::Val{name}, output_distribution)

Return `output_distribution`, what the model `name` of `model`, a [`ModelSelection`](@ref),
gave for its outputs on a timestep, under the names and in the order of the outputs of the
selection, as the model's map of its outputs gives them. Outputs with other names than the
attributes of the model say are an informative error. Used by
[`timestep_of_each_model`](@ref) and [`no_output_in_combined_names`](@ref), and by the
models of an inference backend which run the models of a selection.
"""
function outputs_in_combined_names(
    model, ::Val{name}, output_distribution::NamedTuple
) where {name}
    output_names = attribute_names(model).outputs
    outputs = map_names(output_distribution, map_of_model(model.output_maps, Val(name)))
    if !same_names(keys(outputs), output_names)
        throw(
            ArgumentError(
                "The model $name of $(describe_model(model)) gave the outputs $(keys(output_distribution)) on a timestep, which aren't the outputs in its attributes.",
            ),
        )
    end
    return NamedTuple{output_names}(outputs)
end

"""
    no_output_in_combined_names(model, ::Val{name}, no_output, output_distribution)

Return `no_output`, what the model `name` of `model`, a [`ModelSelection`](@ref), gave in
its [`ModelOutput`](@ref) to say which outputs it leaves out on a timestep, under the names
of the outputs of the selection: as it is when it is [`EveryOutputGiven`](@ref) or one
`Bool`, and for a `NamedTuple` one with an entry for every output, in the order of the
selection, which is `EveryOutputGiven()` for an output without a flag.
`output_distribution` is what the model gave for its outputs, under its own names. Used by
[`timestep_of_each_model`](@ref), and by the models of an inference backend which run the
models of a selection.
"""
function no_output_in_combined_names(
    model, ::Val, no_output::Union{EveryOutputGiven,Bool}, output_distribution::NamedTuple
)
    return no_output
end
function no_output_in_combined_names(
    model, name::Val, no_output::NamedTuple, output_distribution::NamedTuple
)
    no_flags = map(_ -> EveryOutputGiven(), output_distribution)
    return outputs_in_combined_names(model, name, merge(no_flags, no_output))
end

"""
    is_first_timestep(previous_output)

Return whether a timestep is the first of a session, from `previous_output`, the previous
output in the context of the timestep, whose outputs are all [`NoInitialValue`](@ref)
before the first timestep, unless a simulation is given others. The empty previous output of
a model without outputs counts as that of a later timestep. Decided by the type of
`previous_output`. Used by [`runs_invalid_timestep`](@ref).
"""
function is_first_timestep(
    ::NamedTuple{names,<:Tuple{Vararg{NoInitialValue}}}
) where {names}
    return true
end
#A model without outputs has an empty previous output on every timestep, which tells nothing of the first, so it counts as later, and a selection that rules the model out calls its invalid_timestep
is_first_timestep(::NamedTuple{(),Tuple{}}) = false
is_first_timestep(previous_output) = false

"""
    runs_invalid_timestep(context, ruled_out)

Return whether a model of a [`ModelSelection`](@ref) runs [`invalid_timestep`](@ref) on a
timestep instead of [`timestep_model`](@ref), from `context`, the model's own context on the
timestep, and `ruled_out`, whether the selection has ruled the model out before the
timestep: when it has, from the second timestep on, as [`is_first_timestep`](@ref) reads it
from the previous output. On the first timestep every model runs `timestep_model`, so that
the state the selection keeps for it has the types that its update gives. A flag that a
compiler traces, such as a traced Bool of Reactant.jl, can't be branched on, so a model runs
`timestep_model` then, whose outputs a simulation doesn't count once the model is ruled out.
Decided by the types where they can decide it, so that the timestep that is left out isn't
compiled. Used by [`timestep_of_each_model`](@ref), and by an inference backend.
"""
function runs_invalid_timestep(context::ModelContext, ruled_out)
    return is_first_timestep(context.previous_output) ? false : flag_to_branch_on(ruled_out)
end

"""
    flag_to_branch_on(ruled_out)

Return whether a [`ModelSelection`](@ref) has ruled out one of its models, from `ruled_out`,
its flag, 1 when it has and 0 when it hasn't, and `false` for a flag that a compiler traces,
which can't be branched on. Used by [`runs_invalid_timestep`](@ref).
"""
flag_to_branch_on(ruled_out::Integer) = !iszero(ruled_out)
flag_to_branch_on(ruled_out) = false

"""
    timestep_of_each_model(::Val{names}, models, model, context, ruled_out)

Run a timestep of each of `models`, a tuple of the models of `model`, a
[`ModelSelection`](@ref), named in `names`, on the context that [`context_of_model`](@ref)
makes of `context`: with [`invalid_timestep`](@ref) for a model that `ruled_out`, a tuple
with whether the selection has ruled out each model before the timestep, says is ruled out,
from the second timestep on, as [`runs_invalid_timestep`](@ref) says, and with
[`timestep_model`](@ref) otherwise. Return a `NamedTuple` with `outputs`, a tuple with what
each model gave for the outputs, under the names of the selection, `no_outputs`, a tuple
with which of them each leaves out, as [`no_output_in_combined_names`](@ref) gives it,
`new_state`, the state of each model under its name, as [`named_state`](@ref) keeps it, and
`parameters_valid`, a tuple with whether the parameters of each model are valid, as the
model gave it. The models are taken one at a time off the front of the tuple. Used by the
methods of `timestep_model` of a selection.
"""
function timestep_of_each_model(
    ::Val{()}, ::Tuple{}, model, context::ModelContext, ::Tuple{}
)
    return (; outputs=(), no_outputs=(), new_state=(;), parameters_valid=())
end
function timestep_of_each_model(
    ::Val{names}, models::Tuple, model, context::ModelContext, ruled_out::Tuple
) where {names}
    name = first(names)
    submodel = first(models)
    context_of_submodel = context_of_model(model, Val(name), context)

    #Run the model on its own context, with invalid_timestep when the selection has ruled it out, and check that it returned a ModelOutput
    output = if runs_invalid_timestep(context_of_submodel, first(ruled_out))
        invalid_timestep(submodel, context_of_submodel)
    else
        timestep_model(submodel, context_of_submodel)
    end
    output = check_model_output(output, submodel)

    #Run the other models, and put what this one gave before theirs
    others = timestep_of_each_model(
        Val(Base.tail(names)), Base.tail(models), model, context, Base.tail(ruled_out)
    )
    return (;
        outputs=(
            outputs_in_combined_names(model, Val(name), output.output_distribution),
            others.outputs...,
        ),
        no_outputs=(
            no_output_in_combined_names(
                model, Val(name), output.no_output, output.output_distribution
            ),
            others.no_outputs...,
        ),
        new_state=merge(named_state(Val(name), output.new_state), others.new_state),
        parameters_valid=(output.parameters_valid, others.parameters_valid...),
    )
end

"""
    select_by_index(values, index)

Return the element of the tuple `values` at `index`, going through the tuple one element at
a time, so that the compiler knows the types it can have. An `index` that isn't an integer,
such as a number that a compiler like Reactant.jl traces, selects without branching, with
[`select_values`](@ref), so the elements must then be numbers, or `NamedTuple`s, tuples and
arrays of numbers, of one layout. Used for what the selected model of a
[`ModelSelection`](@ref) gave.
"""
select_by_index(values::Tuple{Any}, index::Integer) = first(values)
function select_by_index(values::Tuple, index::Integer)
    return index == 1 ? first(values) : select_by_index(Base.tail(values), index - 1)
end

#A traced index can't be branched on, so the first element is selected with ifelse against the one selected from the others
select_by_index(values::Tuple{Any}, index) = first(values)
function select_by_index(values::Tuple, index)
    return select_values(
        index == 1, first(values), select_by_index(Base.tail(values), index - 1)
    )
end

"""
    outputs_of_selected_model(outputs, index)

Return what a [`ModelSelection`](@ref) gives for its outputs on a timestep, from `outputs`,
a tuple with what each of its models gave, under the names of the selection, and `index`,
the number of its selected model: those of that model when `index` is an integer, and
otherwise, as when a compiler like Reactant.jl traces it, an
[`SelectedModelOutput`](@ref) for each output, with what each model gave for it. Used by
the methods of [`timestep_model`](@ref) of a selection.
"""
outputs_of_selected_model(outputs::Tuple, index::Integer) = select_by_index(outputs, index)
function outputs_of_selected_model(outputs::Tuple, index)

    #Every model gives the outputs under the names of the selection and in their order, so each output gets what each model gave at its place
    output_names = keys(first(outputs))
    return NamedTuple{output_names}(
        map(
            (output_of_each_model...) -> SelectedModelOutput(index, output_of_each_model),
            map(values, outputs)...,
        ),
    )
end

"""
    no_output_of_selected_model(no_outputs, index, names)

Return what a [`ModelSelection`](@ref) gives for `no_output` in its [`ModelOutput`](@ref) on
a timestep, from `no_outputs`, a tuple with what each of its models gave for it, as
[`no_output_in_combined_names`](@ref) gives it, `index`, the number of the selected model,
and `names`, the names of the outputs of the selection in a `Val`: that of the selected
model, in the form that [`combine_no_output`](@ref) gives, so that its type is the same
whichever model is selected. Used by the methods of [`timestep_model`](@ref) of a selection,
and by those of an inference backend which sample the selected model.
"""
function no_output_of_selected_model(no_outputs::Tuple, index, names::Val)
    return combine_no_output(
        flags -> flag_of_selected_model(flags, index), names, no_outputs
    )
end

"""
    flag_of_selected_model(flags, index)

Return the flag at `index` in `flags`, a tuple with whether each model of a
[`ModelSelection`](@ref) leaves an output out on a timestep. Nothing can branch on an
`index` that a compiler traces, so the models must then agree, and it is an informative
error when they don't. Used by [`no_output_of_selected_model`](@ref).
"""
flag_of_selected_model(flags::Tuple, index::Integer) = select_by_index(flags, index)
function flag_of_selected_model(flags::Tuple, index)
    all(flag -> flag === first(flags), flags) || throw_traced_selection_leaves_output_out()
    return first(flags)
end

"""
    throw_traced_selection_leaves_output_out()

Throw the `ArgumentError` of [`flag_of_selected_model`](@ref) for models which don't agree
on whether an output is left out.
"""
@noinline function throw_traced_selection_leaves_output_out()
    return throw(
        ArgumentError(
            "On a timestep, some models of a ModelSelection left an output out, with no_output in their ModelOutput, and others gave it. Under a compiler like Reactant.jl, which traces the number of the selected model, every model must leave it out on the same timesteps, since an output that is left out is another type of value than one that is given.",
        ),
    )
end

"""
    combine_no_output(combine, names, no_outputs)

Return what a [`ModelSelection`](@ref) gives for `no_output` in its [`ModelOutput`](@ref) on
a timestep, from `no_outputs`, a tuple with what each of its models gave for it, as
[`no_output_in_combined_names`](@ref) gives it, and `names`, the names of the outputs of the
selection in a `Val`. `combine` takes a tuple with whether each model leaves an output out,
and returns whether the selection does. The result is [`EveryOutputGiven`](@ref) when no
model gave a flag, one `Bool` for every output when none gave a flag for single outputs, and
otherwise a `NamedTuple` with a `Bool` for each output that some model gave a flag for. A
model without a flag for an output gives it. Used by
[`no_output_of_selected_model`](@ref), and by an inference backend for a selection whose
selected model it sums out.
"""
function combine_no_output(
    combine::F, ::Val, no_outputs::Tuple{Vararg{EveryOutputGiven}}
) where {F}
    return EveryOutputGiven()
end
function combine_no_output(
    combine::F, ::Val, no_outputs::Tuple{Vararg{Union{EveryOutputGiven,Bool}}}
) where {F}
    return combine(map(no_output_as_flag, no_outputs))
end
function combine_no_output(
    combine::F, names::Val{output_names}, no_outputs::Tuple
) where {F,output_names}

    #The flag of each model for each output, in the order of the outputs
    flags_of_models = map(no_output -> flags_of_each_output(no_output, names), no_outputs)

    #Combine the flags of the models for each output on its own, and leave out the outputs that no model gave a flag for
    combined = map(
        (flags_of_output...) -> combine_no_output(combine, names, flags_of_output),
        flags_of_models...,
    )
    return without_outputs_always_given(NamedTuple{output_names}(combined))
end

"""
    no_output_as_flag(no_output)

Return whether a model leaves an output out on a timestep as a `Bool`, from `no_output`, its
flag, or [`EveryOutputGiven`](@ref) for one without a flag. Used by
[`combine_no_output`](@ref).
"""
no_output_as_flag(no_output::Bool) = no_output
no_output_as_flag(::EveryOutputGiven) = false

"""
    flags_of_each_output(no_output, ::Val{names})

Return a tuple with the flag of a model of a [`ModelSelection`](@ref) for each of the
outputs `names` of the selection on a timestep, or [`EveryOutputGiven`](@ref) for one
without a flag, from `no_output`, what the model gave for all of them, or for each. Used by
[`combine_no_output`](@ref).
"""
function flags_of_each_output(
    no_output::Union{EveryOutputGiven,Bool}, ::Val{names}
) where {names}
    return map(_ -> no_output, names)
end
function flags_of_each_output(no_output::NamedTuple{names}, ::Val{names}) where {names}
    return Tuple(no_output)
end

## The models that are ruled out ##

"""
    no_model_invalid(model)

Return the state `invalid_models` of `model`, a [`ModelSelection`](@ref), before its first
timestep: 0 under the name of each of its models. Used by the methods of
[`initialize_state`](@ref) of a selection, and by those of an inference backend.
"""
function no_model_invalid(model::ModelSelection)
    return NamedTuple{keys(model.models)}(ntuple(_ -> 0, Val(n_models(model))))
end

"""
    models_ruled_out_before_timestep(invalid_models, criteria)

Return which models of a [`ModelSelection`](@ref) are ruled out before a timestep, under the
name of each: those that `invalid_models`, the state of the selection before the timestep,
has as ruled out, and those whose stopping criterion is met, as `criteria`, a tuple with
what [`stopping_criterion`](@ref) of each model returned on the state that the selection
keeps for it, from [`stopping_criteria_of_models`](@ref), says. Each model's flag and
criterion are combined by [`ruled_out_or_stopped`](@ref). Used by the methods of
[`timestep_model`](@ref) of a selection, and by those of an inference backend.
"""
function models_ruled_out_before_timestep(
    invalid_models::NamedTuple{names}, criteria::Tuple
) where {names}
    return NamedTuple{names}(map(ruled_out_or_stopped, values(invalid_models), criteria))
end

"""
    ruled_out_or_stopped(ruled_out, criterion)

Return the flag of a model of a [`ModelSelection`](@ref) before a timestep, 1 when the model
is ruled out and 0 when it isn't, from `ruled_out`, its flag from the timestep before, and
`criterion`, what its [`stopping_criterion`](@ref) returned on the state that the selection
keeps for it: `ruled_out` as it is for [`NoStoppingCriterion`](@ref), and both combined with
`|` otherwise, which gives an integer from the `Bool` of a criterion and also works for a
criterion that a compiler traces. Used by [`models_ruled_out_before_timestep`](@ref).
"""
ruled_out_or_stopped(ruled_out, ::NoStoppingCriterion) = ruled_out
ruled_out_or_stopped(ruled_out, criterion) = ruled_out | criterion

"""
    models_invalid_after_timestep(model, ruled_out, parameters_valid, new_states)

Return the state `invalid_models` of `model`, a [`ModelSelection`](@ref), after a timestep:
1 for each of its models that is ruled out on the timestep, because it was ruled out before it,
as `ruled_out` from [`models_ruled_out_before_timestep`](@ref) says, or because what it gave
on the timestep rules it out for the rest of the session, as
[`model_ruled_out_after_timestep`](@ref) says from `parameters_valid`, a tuple with what
each model gave for it, and `new_states`, the state of each model under its name, and 0 for
the others. They are combined with `|`, which gives an integer, also from a `Bool`, and
combines a flag that a compiler traces too. Used by the methods of [`timestep_model`](@ref)
of a selection, and by those of an inference backend.
"""
function models_invalid_after_timestep(
    model::ModelSelection,
    ruled_out::NamedTuple{names},
    parameters_valid::Tuple,
    new_states::NamedTuple,
) where {names}
    return NamedTuple{names}(
        map(
            |,
            values(ruled_out),
            models_ruled_out_after_timestep(
                Val(names), values(model.models), parameters_valid, new_states
            ),
        ),
    )
end

"""
    models_ruled_out_after_timestep(::Val{names}, models, parameters_valid, new_states)

Return a tuple with whether what each of `models`, a tuple of the models of a
[`ModelSelection`](@ref), named in `names`, gave on a timestep rules it out for the rest of
the session, as [`model_ruled_out_after_timestep`](@ref) says from its entry in
`parameters_valid` and its state in `new_states`. The models are taken one at a time off the
front of the tuple. Used by [`models_invalid_after_timestep`](@ref).
"""
models_ruled_out_after_timestep(::Val{()}, ::Tuple{}, ::Tuple{}, new_states) = ()
function models_ruled_out_after_timestep(
    ::Val{names}, models::Tuple, parameters_valid::Tuple, new_states
) where {names}
    return (
        model_ruled_out_after_timestep(
            first(models),
            first(parameters_valid),
            state_of_model(new_states, Val(first(names))),
        ),
        models_ruled_out_after_timestep(
            Val(Base.tail(names)),
            Base.tail(models),
            Base.tail(parameters_valid),
            new_states,
        )...,
    )
end

"""
    model_ruled_out_after_timestep(model, parameters_valid, new_state)

Return whether what `model`, a model of a [`ModelSelection`](@ref), gave on a timestep rules
it out for the rest of the session: whether its parameters are invalid on the timestep, as
`parameters_valid`, what it gave for it, says when [`parameters_are_valid`](@ref) reads it.
For a selection per timestep, which draws its model on every timestep, it is whether every
one of its own models is ruled out, as the state `invalid_models` in its `new_state` says,
combined with `&`, so that flags that a compiler traces are combined too, while a timestep
on which it draws a model that is ruled out is one whose outputs it can't give, as its
`parameters_valid` says. Used by [`models_ruled_out_after_timestep`](@ref).
"""
function model_ruled_out_after_timestep(model, parameters_valid, new_state)
    return !parameters_are_valid(parameters_valid)
end
function model_ruled_out_after_timestep(
    model::SelectionWith{SelectedPerTimestep}, parameters_valid, new_state
)
    return reduce(&, values(new_state.invalid_models))
end

"""
    valid_unless_ruled_out(parameters_valid, ruled_out, criterion)

Return whether a model of a [`ModelSelection`](@ref) can give the outputs of a timestep,
from `parameters_valid`, what the model gave for it on the timestep, `ruled_out`, whether
the model was ruled out before the timestep, and `criterion`, what its
[`stopping_criterion`](@ref) returned before the timestep: [`ValidByDefault`](@ref) for a
model that gives it and has [`NoStoppingCriterion`](@ref), which is never ruled out, and the
first two combined with [`combine_parameters_valid`](@ref) otherwise, which gives a `Bool`
also when the model gives `ValidByDefault`. Used for each model of a selection by the
methods of [`timestep_model`](@ref) of a selection per timestep, and by those of an
inference backend.
"""
function valid_unless_ruled_out(::ValidByDefault, ruled_out, ::NoStoppingCriterion)
    return ValidByDefault()
end
function valid_unless_ruled_out(parameters_valid, ruled_out, criterion)
    return combine_parameters_valid(parameters_valid, iszero(ruled_out))
end

"""
    parameters_valid_of_selected_model(parameters_valid, index)

Return what a [`ModelSelection`](@ref) gives for `parameters_valid` on a timestep, from
`parameters_valid`, a tuple with what each of its models gave for it, or with whether each
can give the outputs, and `index`, the number of the selected model, which can be traced:
[`ValidByDefault`](@ref) when every model gives it, and otherwise what the selected model
gave, with `true` in place of `ValidByDefault`, as [`parameters_valid_as_flag`](@ref) gives
it, so that its type is the same whichever model is selected. Used by the methods of
[`timestep_model`](@ref) of a selection, and by those of an inference backend which sample
the selected model.
"""
function parameters_valid_of_selected_model(::Tuple{Vararg{ValidByDefault}}, index)
    return ValidByDefault()
end
function parameters_valid_of_selected_model(parameters_valid::Tuple, index)
    return select_by_index(map(parameters_valid_as_flag, parameters_valid), index)
end

"""
    parameters_valid_as_flag(parameters_valid)

Return `parameters_valid`, what a model gave for it in its [`ModelOutput`](@ref), with
`true` for [`ValidByDefault`](@ref), and as it is otherwise. Used by
[`parameters_valid_of_selected_model`](@ref).
"""
parameters_valid_as_flag(::ValidByDefault) = true
parameters_valid_as_flag(parameters_valid) = parameters_valid

"""
    states_kept_for_models(model, ::Val{names}, invalid_models, previous_state, new_states)

Return the states that `model`, a [`ModelSelection`](@ref), keeps for its models after a
timestep, under `names`, the names of the models that have a state:
[`state_kept_for_submodel`](@ref) of each model, whether its flag in `invalid_models`, the
state `invalid_models` of the selection after the timestep, is 1, its state in
`previous_state`, the
state of the selection before the timestep, and its state in `new_states`, what the models
gave. The models are taken one at a time. Used by the methods of [`timestep_model`](@ref) of
a selection, and by those of an inference backend.
"""
function states_kept_for_models(
    model, ::Val{()}, invalid_models, previous_state, new_states
)
    return (;)
end
function states_kept_for_models(
    model, ::Val{names}, invalid_models, previous_state, new_states
) where {names}
    name = first(names)
    kept = state_kept_for_submodel(
        getfield(model.models, name),
        !iszero(getfield(invalid_models, name)),
        state_of_model(previous_state, Val(name)),
        getfield(new_states, name),
    )
    return merge(
        NamedTuple{(name,)}((kept,)),
        states_kept_for_models(
            model, Val(Base.tail(names)), invalid_models, previous_state, new_states
        ),
    )
end

"""
    state_kept_for_submodel(model, invalid, previous_state, new_state)

Return the state that a [`ModelSelection`](@ref) keeps for `model`, one of its models, after
a timestep: what [`state_kept_for_model`](@ref) keeps of `previous_state` and `new_state`
for `invalid`, whether the model is ruled out on the timestep, and `new_state` for a model
that is itself a selection, in which that selection keeps the states of its own models that
are ruled out, and says in its `invalid_models` which they are. Used by
[`states_kept_for_models`](@ref).
"""
function state_kept_for_submodel(model, invalid, previous_state, new_state)
    return state_kept_for_model(invalid, previous_state, new_state)
end
function state_kept_for_submodel(model::ModelSelection, invalid, previous_state, new_state)
    return new_state
end

"""
    state_kept_for_model(invalid, previous_state, new_state)

Return the state that a [`ModelSelection`](@ref) keeps for one of its models after a
timestep: `new_state`, what the model gave, unless `invalid` says that the model is ruled
out on the timestep, when it is `previous_state`, the state the model started the timestep
from, so that the model stays at the last state it had before it was ruled out. The state
kept has the types of `new_state`, so that the state of the selection keeps its type from
one timestep to the next: it goes through `NamedTuple`s, tuples and arrays, and a number of
`previous_state` is converted to the type of the number of `new_state`, as a number before
the first timestep to one that automatic differentiation tracks. Where the two hold values
of different kinds, such as a marker before the first timestep and a number after it, the
value of `new_state` is kept. Used by [`state_kept_for_submodel`](@ref), and by an inference
backend for a selection that is a model of another.
"""
function state_kept_for_model(
    invalid, previous_state::NamedTuple{names}, new_state::NamedTuple{names}
) where {names}
    return NamedTuple{names}(
        state_kept_for_model(invalid, values(previous_state), values(new_state))
    )
end
function state_kept_for_model(
    invalid, previous_state::NTuple{n,Any}, new_state::NTuple{n,Any}
) where {n}
    return map(
        (previous_value, new_value) ->
            state_kept_for_model(invalid, previous_value, new_value),
        previous_state,
        new_state,
    )
end
function state_kept_for_model(invalid, previous_state::Number, new_state::Number)
    #A number of another type, such as one that automatic differentiation doesn't track, is converted to the type of the new one when it can be
    if promote_type(typeof(previous_state), typeof(new_state)) !== typeof(new_state)
        return new_state
    end
    return ifelse(invalid, convert(typeof(new_state), previous_state), new_state)
end
function state_kept_for_model(
    invalid, previous_state::AbstractArray, new_state::AbstractArray
)
    #An array of another type is converted to an Array of the type of the new one when it can be
    if typeof(previous_state) !== typeof(new_state) && !(
        new_state isa Array &&
        promote_type(eltype(previous_state), eltype(new_state)) === eltype(new_state) &&
        ndims(previous_state) == ndims(new_state)
    )
        return new_state
    end
    previous_in_type_of_new = convert(typeof(new_state), previous_state)

    #A traced condition selects one element at a time
    if invalid isa Bool
        return ifelse(invalid, previous_in_type_of_new, new_state)
    end
    return select_values(invalid, previous_in_type_of_new, new_state)
end
function state_kept_for_model(invalid, previous_state, new_state)
    #Values of different kinds, and a value with one possible value, keep the new one, and others of the same type are selected as numbers are, unless the condition is traced
    if typeof(previous_state) !== typeof(new_state) ||
        Base.issingletontype(typeof(new_state)) ||
        !(invalid isa Bool)
        return new_state
    end
    return ifelse(invalid, previous_state, new_state)
end

## The stopping criteria of the models ##

"""
    stopping_criteria_of_models(::Val{names}, models, state, parameters)

Return a tuple with what [`stopping_criterion`](@ref) of each of `models`, a tuple of the
models of a [`ModelSelection`](@ref), named in `names`, returns, each with its own state in
`state`, the state of the selection, and its own parameters in `parameters`. The models are
taken one at a time off the front of the tuple. Used by the methods of
[`timestep_model`](@ref) of a selection, by those of an inference backend, and by
[`stopping_criterion_of_selection`](@ref).
"""
stopping_criteria_of_models(::Val{()}, ::Tuple{}, state, parameters) = ()
function stopping_criteria_of_models(
    ::Val{names}, models::Tuple, state, parameters
) where {names}
    name = first(names)
    return (
        stopping_criterion(
            first(models), state_of_model(state, Val(name)), getfield(parameters, name)
        ),
        stopping_criteria_of_models(
            Val(Base.tail(names)), Base.tail(models), state, parameters
        )...,
    )
end

"""
    stopping_criterion_of_every_model(::Val{names}, models, state, parameters)

Return whether [`stopping_criterion`](@ref) of every one of `models`, a tuple of the models
of a [`ModelSelection`](@ref), named in `names`, is met, each with its own state in `state`
and its own parameters in `parameters`, as [`stopping_criterion_of_both`](@ref) combines
them, so that it is [`NoStoppingCriterion`](@ref) when any of them has none. The models are
taken one at a time off the front of the tuple. Used by the methods of `stopping_criterion`
of a selection when no model is selected for the whole session.
"""
function stopping_criterion_of_every_model(
    ::Val{names}, models::Tuple{Any}, state, parameters
) where {names}
    name = first(names)
    return stopping_criterion(
        only(models), state_of_model(state, Val(name)), getfield(parameters, name)
    )
end
function stopping_criterion_of_every_model(
    ::Val{names}, models::Tuple, state, parameters
) where {names}
    name = first(names)
    return stopping_criterion_of_both(
        stopping_criterion(
            first(models), state_of_model(state, Val(name)), getfield(parameters, name)
        ),
        stopping_criterion_of_every_model(
            Val(Base.tail(names)), Base.tail(models), state, parameters
        ),
    )
end

"""
    stopping_criterion_of_selected_model(criteria, index)

Return the stopping criterion of a [`ModelSelection`](@ref) per session whose selected model
is the one at `index`, which can be traced, from `criteria`, a tuple with what
[`stopping_criterion`](@ref) of each of its models returned: [`NoStoppingCriterion`](@ref)
when every model has none, and otherwise whether that of the selected model is met, as
[`stopping_criterion_is_met`](@ref) reads it, so that its type is the same whichever model
is selected. Used by [`stopping_criterion_of_selection`](@ref).
"""
function stopping_criterion_of_selected_model(::Tuple{Vararg{NoStoppingCriterion}}, index)
    return NoStoppingCriterion()
end
function stopping_criterion_of_selected_model(criteria::Tuple, index)
    return select_by_index(map(stopping_criterion_is_met, criteria), index)
end

"""
    stopping_criterion_of_selection(model, selected_model, state, parameters)

Return whether the [`stopping_criterion`](@ref) of `model`, a [`ModelSelection`](@ref) per
session, is met, with its state `state` and its parameters `parameters`: that of the model
that `selected_model`, the state of the selection, selects, and when it is no number, as in
a fit which sums the selected model out, whether that of every one of its models is. Used
by the method of `stopping_criterion` of a selection per session.
"""
function stopping_criterion_of_selection(model, selected_model::Number, state, parameters)
    return stopping_criterion_of_selected_model(
        stopping_criteria_of_models(
            Val(keys(model.models)), values(model.models), state, parameters
        ),
        model_index(selected_model, Val(n_models(model))),
    )
end
function stopping_criterion_of_selection(
    model, selected_model::AbstractNoValue, state, parameters
)
    return stopping_criterion_of_every_model(
        Val(keys(model.models)), values(model.models), state, parameters
    )
end

"""
    selected_model_had_stopped(model, previous_state, new_state, parameters)

Return whether the model that `model`, a [`ModelSelection`](@ref), selected on a timestep
had stopped before it: whether the [`stopping_criterion`](@ref) of the model that the state
`selected_model` in `new_state`, the state of the selection after the timestep, names is met
on the state that `previous_state`, the state of the selection before the timestep, keeps
for it, with its own parameters in `parameters`, or whether that model is a selection whose
own selected model had stopped. `false` for any other model. Used by the simulation loops
when the parameters turn invalid on a timestep, which ends a simulation whose selected model
had stopped as a stopping criterion that is met does, without a warning.
"""
selected_model_had_stopped(model, previous_state, new_state, parameters) = false
function selected_model_had_stopped(
    model::ModelSelection, previous_state, new_state, parameters
)
    return selected_model_had_stopped_by_index(
        Val(keys(model.models)),
        values(model.models),
        previous_state,
        new_state,
        parameters,
        model_index(new_state.selected_model, Val(n_models(model))),
    )
end

"""
    selected_model_had_stopped_by_index(::Val{names}, models, previous_state, new_state,
                                        parameters, index)

Return what [`selected_model_had_stopped`](@ref) returns for the model at `index` in
`models`, a tuple of the models of a [`ModelSelection`](@ref), named in `names`: whether its
[`stopping_criterion`](@ref) is met on its own state in `previous_state`, the state of the
selection before a timestep, with its own parameters in `parameters`, or whether it is a
selection whose own selected model had stopped, with its own state in `new_state`, the
state of the selection after the timestep. The models are taken one at a time off the front
of the tuple. An `index` that isn't an integer, such as a number that a compiler like
Reactant.jl traces, selects the flag of each model with [`select_values`](@ref) instead.
Used by `selected_model_had_stopped`.
"""
function selected_model_had_stopped_by_index(
    ::Val{names}, models::Tuple{Any}, previous_state, new_state, parameters, index
) where {names}
    name = first(names)
    previous_state_of_model = state_of_model(previous_state, Val(name))
    parameters_of_model = getfield(parameters, name)
    return stopping_criterion_is_met(
        stopping_criterion(only(models), previous_state_of_model, parameters_of_model)
    ) | selected_model_had_stopped(
        only(models),
        previous_state_of_model,
        state_of_model(new_state, Val(name)),
        parameters_of_model,
    )
end
function selected_model_had_stopped_by_index(
    ::Val{names},
    models::Tuple{Any,Any,Vararg},
    previous_state,
    new_state,
    parameters,
    index::Integer,
) where {names}
    if index == 1
        return selected_model_had_stopped_by_index(
            Val((first(names),)), (first(models),), previous_state, new_state, parameters, 1
        )
    end
    return selected_model_had_stopped_by_index(
        Val(Base.tail(names)),
        Base.tail(models),
        previous_state,
        new_state,
        parameters,
        index - 1,
    )
end

#A traced index can't be branched on, so the flag of the first model is selected with ifelse against the one selected from the others
function selected_model_had_stopped_by_index(
    ::Val{names},
    models::Tuple{Any,Any,Vararg},
    previous_state,
    new_state,
    parameters,
    index,
) where {names}
    return select_values(
        index == 1,
        selected_model_had_stopped_by_index(
            Val((first(names),)), (first(models),), previous_state, new_state, parameters, 1
        ),
        selected_model_had_stopped_by_index(
            Val(Base.tail(names)),
            Base.tail(models),
            previous_state,
            new_state,
            parameters,
            index - 1,
        ),
    )
end
