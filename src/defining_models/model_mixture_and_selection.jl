## Mixtures and selections of models ##

"""
    ModelMixture(models::NamedTuple; input_maps=(;), output_maps=(;))

A model whose outputs on each timestep are those of one of `models`, drawn on that timestep
with the probabilities in its parameter `mixture_weights`, so that its outputs are a mixture
of theirs, as when a participant uses one of several strategies on each trial. It is used as
its models are: as a cognitive model when they are cognitive models, and as an environment
model when they are environment models.

Every model runs on every timestep, with its own parameters and its own state, the inputs of
the timestep, and the previous output of the mixture, whichever model it came from. The
models receive the same inputs and give the same outputs, with the same [`Domain`](@ref)
wherever they give one, which are those of the mixture.

# Arguments
- `models::NamedTuple`: at least two cognitive models, or environment models, each under a
  name, such as `(; learner = RescorlaWagner(), guesser = RandomChoices())`. They are the
  submodels of the mixture, as [`AbstractSubmodel`](@ref) describes: the parameters of each
  are given under the model's name and `__`, as in `learner__learning_rate`, and the state
  of the mixture keeps the state of each under the model's name.

# Keyword arguments
- `input_maps::NamedTuple=(;)`: a [`NameMap`](@ref) under the name of each model whose
  inputs have other names than the mixture's, or which receives only some of them, from the
  names of the mixture to those in the model's attributes, such as
  `(; guesser = NameMap(:reward => :outcome))`, or `(; guesser = NameMap())` for a model
  without inputs.
- `output_maps::NamedTuple=(;)`: a `NameMap` under the name of each model whose outputs have
  other names than the mixture's, from every output in the model's attributes to the names
  of the mixture, such as `(; guesser = NameMap(:response => :choice))`.

The mixture's own parameter, `mixture_weights`, is a vector with the probability of each
model, in the order of `models`, which sum to 1. Every output of a timestep is from the same
model, in simulations and in fits. In a simulation, the mixture draws the model of each
timestep from the random number generator of its context, as
[`CognitiveModeling.is_stochastic`](@ref) says, and every output of the timestep is that
model's. An inference backend scores the outputs of a timestep together, under the mixture
of the distributions that the models give for them, with the weights: the sum over the
models of the weight of the model times the likelihoods of the outputs under it. It imputes
an output that is missing in the data given the other outputs of its timestep.

The parameters of the mixture are valid on a timestep when those of every model are, and its
[`CognitiveModeling.stopping_criterion`](@ref) is met when that of any model is. The models
are kept in the field `models`, and the maps in `input_maps` and `output_maps`.

See also [`ModelSelection`](@ref), where a parameter selects one of the models for all the
timesteps of a session.

# Examples
```jldoctest
julia> struct Learner <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Learner) = ModelAttributes(;
           parameters = (:learning_rate, :inverse_temperature),
           states = :expected_reward, inputs = :reward, outputs = :choice);

julia> struct Guesser <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Guesser) = ModelAttributes(;
           parameters = :bias, states = (), inputs = :reward, outputs = :choice);

julia> mixture = ModelMixture((; learner = Learner(), guesser = Guesser()));

julia> CognitiveModeling.get_parameter_names(mixture)
(:mixture_weights, :learner__learning_rate, :learner__inverse_temperature, :guesser__bias)

julia> CognitiveModeling.get_attribute_names(mixture).states
(:learner,)
```
"""
struct ModelMixture{
    Tmodels<:NamedTuple,Tinput_maps<:NamedTuple,Toutput_maps<:NamedTuple,Tinputs,Toutputs
} <: AbstractTimestepModel
    models::Tmodels
    input_maps::Tinput_maps
    output_maps::Toutput_maps

    #Takes the models and the maps of their inputs and outputs, checks that the models can be mixed, and keeps the names of the inputs and the outputs of the mixture in its type
    function ModelMixture(
        models::NamedTuple; input_maps::NamedTuple=(;), output_maps::NamedTuple=(;)
    )
        inputs, outputs = check_models_to_combine(
            models, input_maps, output_maps, "ModelMixture"
        )
        mixture = new{typeof(models),typeof(input_maps),typeof(output_maps),inputs,outputs}(
            models, input_maps, output_maps
        )

        #The names of the models and of their parameters are checked as those of any submodels, and the domains of their inputs and outputs agree
        check_submodels(mixture)
        check_domains_of_models_agree(mixture)
        return mixture
    end
end

"""
    ModelSelection(models::NamedTuple; input_maps=(;), output_maps=(;))

A model whose outputs are those of one of `models`, the one that its parameter
`selected_model` selects, on every timestep, as when a participant uses one of several
strategies throughout a session. Fitted, the parameter has a probability for each model. It
is used as its models are: as a cognitive model when they are cognitive models, and as an
environment model when they are environment models.

Every model runs on every timestep, also those that aren't selected, with its own parameters
and its own state, the inputs of the timestep, and the previous output of the selection. The
models receive the same inputs and give the same outputs, with the same [`Domain`](@ref)
wherever they give one, which are those of the selection.

# Arguments
- `models::NamedTuple`: at least two cognitive models, or environment models, each under a
  name, such as `(; learner = RescorlaWagner(), guesser = RandomChoices())`. They are the
  submodels of the selection, as [`AbstractSubmodel`](@ref) describes: the parameters of
  each are given under the model's name and `__`, as in `learner__learning_rate`, and the
  state of the selection keeps the state of each under the model's name.

# Keyword arguments
- `input_maps::NamedTuple=(;)` and `output_maps::NamedTuple=(;)`: a [`NameMap`](@ref) under
  the name of each model whose inputs or outputs have other names than the selection's, as
  for a [`ModelMixture`](@ref).

The selection's own parameter, `selected_model`, is the number of the selected model in the
order of `models`, from 1, and with two models it can also be `false` for the first and
`true` for the second. It is a discrete parameter, as
[`CognitiveModeling.discrete_parameter_names`](@ref) gives it.

The parameters of the selection are valid on a timestep when those of the selected model
are, and its [`CognitiveModeling.stopping_criterion`](@ref) is that of the selected model.
The models are kept in the field `models`, and the maps in `input_maps` and `output_maps`.

# Examples
```jldoctest
julia> struct Learner <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Learner) = ModelAttributes(;
           parameters = (:learning_rate, :inverse_temperature),
           states = :expected_reward, inputs = :reward, outputs = :choice);

julia> struct Guesser <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Guesser) = ModelAttributes(;
           parameters = :bias, states = (), inputs = :reward, outputs = :choice);

julia> selection = ModelSelection((; learner = Learner(), guesser = Guesser()));

julia> CognitiveModeling.get_parameter_names(selection)
(:selected_model, :learner__learning_rate, :learner__inverse_temperature, :guesser__bias)

julia> CognitiveModeling.discrete_parameter_names(selection)
(:selected_model,)
```
"""
struct ModelSelection{
    Tmodels<:NamedTuple,Tinput_maps<:NamedTuple,Toutput_maps<:NamedTuple,Tinputs,Toutputs
} <: AbstractTimestepModel
    models::Tmodels
    input_maps::Tinput_maps
    output_maps::Toutput_maps

    #Takes the models and the maps of their inputs and outputs, checks that one of the models can be selected, and keeps the names of the inputs and the outputs of the selection in its type
    function ModelSelection(
        models::NamedTuple; input_maps::NamedTuple=(;), output_maps::NamedTuple=(;)
    )
        inputs, outputs = check_models_to_combine(
            models, input_maps, output_maps, "ModelSelection"
        )
        selection = new{
            typeof(models),typeof(input_maps),typeof(output_maps),inputs,outputs
        }(
            models, input_maps, output_maps
        )

        #The names of the models and of their parameters are checked as those of any submodels, and the domains of their inputs and outputs agree
        check_submodels(selection)
        check_domains_of_models_agree(selection)
        return selection
    end
end

"""
    CombinationOfModels

Either of the two models that combine other models, [`ModelMixture`](@ref) and
[`ModelSelection`](@ref), with the same type parameters as they have: the types of the
models and of the maps of their inputs and outputs, and the names of the inputs and of the
outputs of the combined model. Used for the methods that the two share.
"""
const CombinationOfModels{Tmodels,Tinput_maps,Toutput_maps,Tinputs,Toutputs} = Union{
    ModelMixture{Tmodels,Tinput_maps,Toutput_maps,Tinputs,Toutputs},
    ModelSelection{Tmodels,Tinput_maps,Toutput_maps,Tinputs,Toutputs},
}

"""
    n_models(model)

Return how many models `model`, a [`ModelMixture`](@ref) or a [`ModelSelection`](@ref),
combines, which is in its type. Used for the size of its own parameter.
"""
n_models(::CombinationOfModels{Tmodels}) where {Tmodels} = fieldcount(Tmodels)

## The models as submodels ##
#The models are the submodels, and the flat names of their parameters always start with the name of their model, since models of the same kind have parameters of the same names
submodels(model::CombinationOfModels) = model.models
uses_submodel_prefixes(model::CombinationOfModels) = true

## The names and the domains ##
#The mixture's own parameter is the weights, and its inputs and outputs are those that its models share
function attribute_names(
    ::ModelMixture{<:Any,<:Any,<:Any,Tinputs,Toutputs}
) where {Tinputs,Toutputs}
    return ModelAttributes{(:mixture_weights,),(),Tinputs,Toutputs}()
end

#The selection's own parameter is the selected model
function attribute_names(
    ::ModelSelection{<:Any,<:Any,<:Any,Tinputs,Toutputs}
) where {Tinputs,Toutputs}
    return ModelAttributes{(:selected_model,),(),Tinputs,Toutputs}()
end

#The weights are a probability for each model, which sum to 1
function parameter_domains(model::ModelMixture)
    return (;
        mixture_weights=Domain(;
            type=AbstractVector{Real},
            lower=0,
            upper=1,
            constraint=ProbabilityOfEachModel{n_models(model)}(),
        ),
    )
end

#The selected model is the number of one of the models, or false or true with two of them
function parameter_domains(model::ModelSelection)
    return (;
        selected_model=Domain(; possible_values=possible_selections(Val(n_models(model)))),
    )
end

#The domains of the inputs and of the outputs are those that the models give, under the names of the combined model
function input_domains(model::CombinationOfModels)
    return domains_of_combined_model(
        model, input_domains, model.input_maps, combined_input_name, "input"
    )
end
function output_domains(model::CombinationOfModels)
    return domains_of_combined_model(
        model, output_domains, model.output_maps, combined_output_name, "output"
    )
end

## Running the models ##
#The state has the state of each model that has one, under the model's name
function initialize_state(model::CombinationOfModels, context::InitializationContext)
    return initial_state_of_each_model(
        Val(keys(model.models)), values(model.models), context
    )
end

#A simulated mixture draws the model of each timestep, so it samples within its timesteps. An inference backend has a method of its own, which gives the mixture of the distributions instead
is_stochastic(model::ModelMixture) = true

#A selection samples within its timesteps when one of its models does
is_stochastic(model::ModelSelection) = any(is_stochastic, values(model.models))

function timestep_model(model::ModelMixture, context::ModelContext)

    #Run every model on the timestep, each with its own parameters and state
    each_model = timestep_of_each_model(
        Val(keys(model.models)), values(model.models), model, context
    )

    #Draw the model of the timestep with the weights
    weights = check_weight_for_each_model(
        context.parameters.mixture_weights, Val(n_models(model))
    )
    index = draw_model_index(context.rng, weights)

    #The outputs are those of the model that was drawn, and the state has the state of every model
    return ModelOutput(
        select_by_index(each_model.outputs, index),
        each_model.new_state;
        parameters_valid=parameters_valid_in_every_model(each_model.parameters_valid),
    )
end

function timestep_model(model::ModelSelection, context::ModelContext)

    #Run every model on the timestep, each with its own parameters and state
    each_model = timestep_of_each_model(
        Val(keys(model.models)), values(model.models), model, context
    )

    #The outputs are those of the selected model, and the state has the state of every model
    index = model_index(context.parameters.selected_model, Val(n_models(model)))
    return ModelOutput(
        select_by_index(each_model.outputs, index),
        each_model.new_state;
        parameters_valid=select_by_index(each_model.parameters_valid, index),
    )
end

#A mixture stops when any of its models does, since each of them can give the outputs of a timestep
function stopping_criterion(model::ModelMixture, state, parameters)
    return stopping_criterion_of_any_model(
        Val(keys(model.models)), values(model.models), state, parameters
    )
end

#A selection stops when the selected model does
function stopping_criterion(model::ModelSelection, state, parameters)
    return stopping_criterion_of_selected_model(
        Val(keys(model.models)),
        values(model.models),
        state,
        parameters,
        model_index(parameters.selected_model, Val(n_models(model))),
    )
end

## Displaying and describing them ##
#What a display and an error message call the two, with the names of their models
model_kind(::ModelMixture) = "mixture of models"
model_kind(::ModelSelection) = "selection of models"
function describe_model(model::ModelMixture)
    return "a ModelMixture of the models $(join(keys(model.models), ", ", " and "))"
end
function describe_model(model::ModelSelection)
    return "a ModelSelection of the models $(join(keys(model.models), ", ", " and "))"
end
