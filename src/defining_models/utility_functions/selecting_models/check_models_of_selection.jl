### CHECKING THE MODELS OF A SELECTION ###

"""
    check_models_of_selection(models, input_maps, output_maps)

Throw an informative error if `models` can't be the models of a [`ModelSelection`](@ref)
with the maps `input_maps` and `output_maps`, and otherwise return the names of the inputs
that the selection receives and of the outputs that it gives, each as a tuple. There must be
at least two models, each a timestep model. Each map must be a [`NameMap`](@ref) under the
name of a model. The selection receives every input that one of its models receives, and a
model without a map of its inputs must receive them all. After mapping, every model must
give the same outputs, as [`names_received_by_model`](@ref) and
[`names_given_by_model`](@ref) read them. Used by the constructor of `ModelSelection`.
"""
function check_models_of_selection(
    models::NamedTuple, input_maps::NamedTuple, output_maps::NamedTuple
)

    #At least two models, each a cognitive model or an environment model
    if length(models) < 2
        throw(
            ArgumentError(
                "A ModelSelection takes at least two models, each under a name, as in ModelSelection((; learner = Learner(), guesser = Guesser())), but it was given $(length(models)).",
            ),
        )
    end
    for (name, model) in pairs(models)
        if !(model isa AbstractTimestepModel)
            throw(
                ArgumentError(
                    "The model $name of a ModelSelection is a $(typeof(model)), but each of its models must be a cognitive model or an environment model.",
                ),
            )
        end
    end

    #Each map is a NameMap under the name of a model
    check_maps_of_models(input_maps, keys(models), "input_maps")
    check_maps_of_models(output_maps, keys(models), "output_maps")

    #The inputs that each model receives and the outputs that it gives, under the names of the selection
    names_of_models = map(keys(models), values(models)) do name, model
        attributes = check_type_attribute_names(attribute_names(model), model)
        return (;
            name,
            inputs=names_received_by_model(
                name, attributes.inputs, get(input_maps, name, nothing)
            ),
            outputs=names_given_by_model(
                name, attributes.outputs, get(output_maps, name, nothing)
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
                    "The models of a ModelSelection receive the same inputs, which are $inputs here, but the attributes of the model $(names.name) have $(names.inputs) as inputs. Give it a map of the inputs it receives, as in input_maps = (; $(names.name) = NameMap(...)), which selects them and gives them the model's names.",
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
                    "The models of a ModelSelection give the same outputs, but the model $(first(names_of_models).name) gives $outputs and the model $(names.name) gives $(names.outputs). Give one of them a map of its outputs, as in output_maps = (; $(names.name) = NameMap(...)), which gives them the names of the other's.",
                ),
            )
        end
    end
    return inputs, outputs
end

"""
    check_maps_of_models(maps, model_names, keyword)

Throw an informative error if `maps`, the `input_maps` or the `output_maps` of a
[`ModelSelection`](@ref), as `keyword` names them, has an entry that isn't a
[`NameMap`](@ref), or one under a name that isn't in `model_names`, the names of the models.
Used by [`check_models_of_selection`](@ref).
"""
function check_maps_of_models(maps::NamedTuple, model_names::Tuple, keyword::String)
    for (name, name_map) in pairs(maps)
        if !(name in model_names)
            throw(
                ArgumentError(
                    "The $keyword of a ModelSelection have a map under $name, but its models are named $model_names. A map is given under the name of the model whose names it maps.",
                ),
            )
        end
        if !(name_map isa NameMap)
            throw(
                ArgumentError(
                    "The $keyword of a ModelSelection have $(repr(name_map)), of type $(typeof(name_map)), under $name, but each of them must be a NameMap.",
                ),
            )
        end
    end
    return nothing
end

"""
    names_received_by_model(model_name, input_names, input_map)

Return the names of the inputs that the model `model_name` of a [`ModelSelection`](@ref)
receives, as the selection names them: `input_names`, those in the model's attributes,
without a map, and the names that `input_map` takes with one, which must give exactly
`input_names`, or an informative error is thrown. Used by [`check_models_of_selection`](@ref).
"""
names_received_by_model(model_name, input_names::Tuple, ::Nothing) = input_names
function names_received_by_model(
    model_name, input_names::Tuple, ::NameMap{Tgiven,Treceived}
) where {Tgiven,Treceived}
    if !same_names(Treceived, input_names)
        throw(
            ArgumentError(
                "The map of the inputs of the model $model_name of a ModelSelection gives the inputs $Treceived, but the attributes of the model have $input_names as inputs. A map must give exactly the inputs in the model's attributes.",
            ),
        )
    end
    return Tgiven
end

"""
    names_given_by_model(model_name, output_names, output_map)

Return the names of the outputs that the model `model_name` of a [`ModelSelection`](@ref)
gives, as the selection names them: `output_names`, those in the model's attributes, without
a map, and the names that `output_map` gives with one, which must take exactly
`output_names`, or an informative error is thrown. Used by
[`check_models_of_selection`](@ref).
"""
names_given_by_model(model_name, output_names::Tuple, ::Nothing) = output_names
function names_given_by_model(
    model_name, output_names::Tuple, ::NameMap{Tgiven,Treceived}
) where {Tgiven,Treceived}
    if !same_names(Tgiven, output_names)
        throw(
            ArgumentError(
                "The map of the outputs of the model $model_name of a ModelSelection takes the outputs $Tgiven, but the model gives $output_names. A map must take every output of its model, since each is an output of the ModelSelection.",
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
