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
    check_no_selection_summed_out_per_session(models)

Throw an informative error if one of `models`, the models of a [`ModelSelection`](@ref), is
itself a selection per session whose selected model a fit sums out, which only the session
whose model it is updates the probabilities of its models for. Used by the constructor of
`ModelSelection`.
"""
function check_no_selection_summed_out_per_session(models::NamedTuple)
    for (name, model) in pairs(models)
        if model isa SelectionWith{SelectedPerSession,MarginalizedFitting}
            throw(
                ArgumentError(
                    "The model $name of a ModelSelection is a ModelSelection per session whose selected model a fit sums out, which is the cognitive model or the environment of a session itself, since the session updates the probabilities of its models with the outputs of each timestep. Give it SampledFitting(), or give its models to the outer ModelSelection.",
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
                "The parameter selection_probabilities of a ModelSelection has $(length(probabilities)) probabilities, but it has a probability for each of its $n_models models, in their order.",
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
[`NoValue`](@ref) in the state of a fit which sums the selected model out. Used by the
methods of [`timestep_model`](@ref) and [`stopping_criterion`](@ref) of a selection per
session.
"""
function model_index(selected_model::Real, ::Val{n_models}) where {n_models}
    if !(isinteger(selected_model) && 1 <= selected_model <= n_models)
        throw_not_a_model_index(selected_model, n_models)
    end
    return Int(selected_model)
end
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
            "The state selected_model of a ModelSelection is $(repr(selected_model)), but it must be the number of one of its $n_models models, in their order, from 1 to $n_models. A simulation draws it when the session starts, and the state of a fit which sums the selected model out has none.",
        ),
    )
end

"""
    draw_model_index(rng, probabilities)

Return the number of a model of a [`ModelSelection`](@ref), drawn with `rng`: each number
with the probability at its place in `probabilities`. Used when a simulated selection draws
its model, for a session or for a timestep.
"""
function draw_model_index(rng::AbstractRNG, probabilities)

    #The first model whose cumulative probability passes a uniform number
    threshold = rand(rng)
    cumulative = zero(eltype(probabilities))
    for index in eachindex(probabilities)
        cumulative += probabilities[index]
        threshold < cumulative && return index
    end
    return lastindex(probabilities)
end

## Running the models of a selection ##

"""
    map_of_model(maps, ::Val{name})

Return the [`NameMap`](@ref) that `maps`, the `input_maps` or the `output_maps` of a
[`ModelSelection`](@ref), has for the model `name`, or `nothing` when it has none. Used by
[`context_of_model`](@ref) and [`outputs_in_combined_names`](@ref).
"""
function map_of_model(maps::NamedTuple, ::Val{name}) where {name}
    return hasfield(typeof(maps), name) ? getfield(maps, name) : nothing
end

"""
    state_of_model(state, ::Val{name})

Return the state of the model `name` of a [`ModelSelection`](@ref), which `state`, the state
of the selection, keeps under the model's name, or an empty `NamedTuple` for a model without
a state, which has no entry. Used by [`context_of_model`](@ref) and by the stopping criteria
of a selection.
"""
function state_of_model(state::NamedTuple, ::Val{name}) where {name}
    return hasfield(typeof(state), name) ? getfield(state, name) : (;)
end

"""
    named_state(::Val{name}, state)

Return `state`, the state of the model `name` of a [`ModelSelection`](@ref), in a
`NamedTuple` under the model's name, as the state of the selection keeps it, or an empty
`NamedTuple` for a model without a state. Used by [`initial_state_of_each_model`](@ref) and
[`timestep_of_each_model`](@ref).
"""
named_state(::Val, ::NamedTuple{()}) = (;)
named_state(::Val{name}, state) where {name} = NamedTuple{(name,)}((state,))

"""
    initial_state_of_each_model(::Val{names}, models, context)

Return the states that the models of a [`ModelSelection`](@ref) start from: the initial
state of each of `models`, a tuple of its models, named in `names`, from
[`initialize_state`](@ref) with the model's own context, which
[`context_of_submodel`](@ref) makes from `context`, the [`InitializationContext`](@ref) of
the selection, under the model's name, as [`named_state`](@ref) keeps it. The models are
taken one at a time off the front of the tuple. Used by the methods of `initialize_state` of
a selection.
"""
initial_state_of_each_model(::Val{()}, ::Tuple{}, context) = (;)
function initial_state_of_each_model(::Val{names}, models::Tuple, context) where {names}
    name = first(names)
    state = initialize_state(first(models), context_of_submodel(context, name))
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
[`timestep_of_each_model`](@ref), and by the models of an inference backend which run the
models of a selection.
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
    timestep_of_each_model(::Val{names}, models, model, context)

Run a timestep of each of `models`, a tuple of the models of `model`, a
[`ModelSelection`](@ref), named in `names`, with [`timestep_model`](@ref) on the context
that [`context_of_model`](@ref) makes of `context`. Return a `NamedTuple` with `outputs`, a
tuple with what each model gave for the outputs, under the names of the selection,
`new_state`, the state of each model under its name, as [`named_state`](@ref) keeps it, and
`parameters_valid`, a tuple with whether the parameters of each model are valid, as the
model gave it. The models are taken one at a time off the front of the tuple. Used by the
methods of `timestep_model` of a selection.
"""
function timestep_of_each_model(::Val{()}, ::Tuple{}, model, context::ModelContext)
    return (; outputs=(), new_state=(;), parameters_valid=())
end
function timestep_of_each_model(
    ::Val{names}, models::Tuple, model, context::ModelContext
) where {names}
    name = first(names)
    submodel = first(models)

    #Run the model on its own context, and check that it returned a ModelOutput
    output = check_model_output(
        timestep_model(submodel, context_of_model(model, Val(name), context)), submodel
    )

    #Run the other models, and put what this one gave before theirs
    others = timestep_of_each_model(
        Val(Base.tail(names)), Base.tail(models), model, context
    )
    return (;
        outputs=(
            outputs_in_combined_names(model, Val(name), output.output_distribution),
            others.outputs...,
        ),
        new_state=merge(named_state(Val(name), output.new_state), others.new_state),
        parameters_valid=(output.parameters_valid, others.parameters_valid...),
    )
end

"""
    select_by_index(values, index)

Return the element of the tuple `values` at `index`, going through the tuple one element at
a time, so that the compiler knows the types it can have. Used for what the selected model
of a [`ModelSelection`](@ref) gave.
"""
select_by_index(values::Tuple{Any}, index::Integer) = first(values)
function select_by_index(values::Tuple, index::Integer)
    return index == 1 ? first(values) : select_by_index(Base.tail(values), index - 1)
end

"""
    parameters_valid_in_every_model(parameters_valid)

Return whether the parameters of every model of a [`ModelSelection`](@ref) are valid on a
timestep, from `parameters_valid`, a tuple with what each model gave, combined with
[`combine_parameters_valid`](@ref). Used when no model is selected for the whole session: by
a selection per timestep, and by the models of an inference backend which sum the selected
model out of a selection per session.
"""
parameters_valid_in_every_model(::Tuple{}) = ValidByDefault()
function parameters_valid_in_every_model(parameters_valid::Tuple)
    return combine_parameters_valid(
        first(parameters_valid),
        parameters_valid_in_every_model(Base.tail(parameters_valid)),
    )
end

## The stopping criteria of the models ##

"""
    stopping_criterion_of_any_model(::Val{names}, models, state, parameters)

Return whether [`stopping_criterion`](@ref) of any of `models`, a tuple of the models of a
[`ModelSelection`](@ref), named in `names`, is met, each with its own state in `state` and
its own parameters in `parameters`, combined with `|`, so that a criterion that a compiler
traces is combined too. Used by the methods of `stopping_criterion` of a selection when no
model is selected for the whole session.
"""
stopping_criterion_of_any_model(::Val{()}, ::Tuple{}, state, parameters) = false
function stopping_criterion_of_any_model(
    ::Val{names}, models::Tuple, state, parameters
) where {names}
    name = first(names)
    return stopping_criterion(
        first(models), state_of_model(state, Val(name)), getfield(parameters, name)
    ) | stopping_criterion_of_any_model(
        Val(Base.tail(names)), Base.tail(models), state, parameters
    )
end

"""
    stopping_criterion_of_selected_model(::Val{names}, models, state, parameters, index)

Return whether [`stopping_criterion`](@ref) of the model at `index` in `models`, a tuple of
the models of a [`ModelSelection`](@ref), named in `names`, is met, with its own state in
`state` and its own parameters in `parameters`. Used by
[`stopping_criterion_of_selection`](@ref).
"""
function stopping_criterion_of_selected_model(
    ::Val{names}, models::Tuple{Any}, state, parameters, index::Integer
) where {names}
    name = first(names)
    return stopping_criterion(
        first(models), state_of_model(state, Val(name)), getfield(parameters, name)
    )
end
function stopping_criterion_of_selected_model(
    ::Val{names}, models::Tuple, state, parameters, index::Integer
) where {names}
    name = first(names)
    if index == 1
        return stopping_criterion(
            first(models), state_of_model(state, Val(name)), getfield(parameters, name)
        )
    end
    return stopping_criterion_of_selected_model(
        Val(Base.tail(names)), Base.tail(models), state, parameters, index - 1
    )
end

"""
    stopping_criterion_of_selection(model, selected_model, state, parameters)

Return whether the [`stopping_criterion`](@ref) of `model`, a [`ModelSelection`](@ref) per
session, is met, with its state `state` and its parameters `parameters`: that of the model
that `selected_model`, the state of the selection, selects, and when it is no number, as in
a fit which sums the selected model out, whether that of any of its models is. Used by the
method of `stopping_criterion` of a selection per session.
"""
function stopping_criterion_of_selection(model, selected_model::Real, state, parameters)
    return stopping_criterion_of_selected_model(
        Val(keys(model.models)),
        values(model.models),
        state,
        parameters,
        model_index(selected_model, Val(n_models(model))),
    )
end
function stopping_criterion_of_selection(
    model, selected_model::AbstractNoValue, state, parameters
)
    return stopping_criterion_of_any_model(
        Val(keys(model.models)), values(model.models), state, parameters
    )
end
