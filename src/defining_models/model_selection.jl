### SELECTIONS OF MODELS ###

"""
    AbstractSelectionTiming

Supertype of the markers of when a [`ModelSelection`](@ref) selects its model:
[`SelectedPerSession`](@ref) and [`SelectedPerTimestep`](@ref).
"""
abstract type AbstractSelectionTiming end

"""
    SelectedPerSession()

Marker for a [`ModelSelection`](@ref) which selects one of its models for a whole session,
sampled when the session starts. It is the default.
"""
struct SelectedPerSession <: AbstractSelectionTiming end

"""
    SelectedPerTimestep()

Marker for a [`ModelSelection`](@ref) which selects one of its models on each timestep,
sampled anew every time, so that its outputs are a mixture of those of its models.
"""
struct SelectedPerTimestep <: AbstractSelectionTiming end

"""
    AbstractSelectionFitting

Supertype of the markers of how a fit treats the model that a [`ModelSelection`](@ref)
selected, which it doesn't know: [`MarginalizedFitting`](@ref) and
[`SampledFitting`](@ref).
"""
abstract type AbstractSelectionFitting end

"""
    MarginalizedFitting()

Marker for a [`ModelSelection`](@ref) whose selected model a fit sums out, so that the fit
has no discrete variable for it, as `ModelSelection` describes. It is the default.
"""
struct MarginalizedFitting <: AbstractSelectionFitting end

"""
    SampledFitting()

Marker for a [`ModelSelection`](@ref) whose selected model a fit samples, as a discrete
variable of each session, or of each timestep with [`SelectedPerTimestep`](@ref), which
needs a sampler for discrete variables.
"""
struct SampledFitting <: AbstractSelectionFitting end

"""
    ModelSelection(models::NamedTuple, markers...; input_maps=(;), output_maps=(;))

A model whose outputs are those of one of `models`, selected with the probabilities in its
parameter `selection_probabilities`: one model for a whole session, as when a participant
uses one of several strategies throughout, or one on each timestep with
[`SelectedPerTimestep`](@ref), as when a participant switches between strategies from trial
to trial. It is used as its models are: as a cognitive model when they are cognitive models,
and as an environment model when they are environment models.

Every model runs on every timestep, with its own parameters and its own state, the inputs of
the timestep, and the previous output of the selection, whichever model it came from. The
models receive the same inputs and give the same outputs, with the same [`Domain`](@ref)
wherever they give one, which are those of the selection.

# Arguments
- `models::NamedTuple`: at least two cognitive models, or environment models, each under a
  name, such as `(; learner = RescorlaWagner(), guesser = RandomChoices())`. They are the
  submodels of the selection, as [`AbstractSubmodel`](@ref) describes: the parameters of
  each are given under the model's name and `__`, as in `learner__learning_rate`, and the
  state of the selection keeps the state of each under the model's name.
- `markers...`: at most one marker of each kind, in any order. When the model is selected:
  [`SelectedPerSession`](@ref), the default, or [`SelectedPerTimestep`](@ref). How a fit
  treats the selected model, which it doesn't know: [`MarginalizedFitting`](@ref), the
  default, or [`SampledFitting`](@ref).

# Keyword arguments
- `input_maps::NamedTuple=(;)`: a [`NameMap`](@ref) under the name of each model whose
  inputs have other names than the selection's, or which receives only some of them, from
  the names of the selection to those in the model's attributes, such as
  `(; guesser = NameMap(:reward => :outcome))`, or `(; guesser = NameMap())` for a model
  without inputs.
- `output_maps::NamedTuple=(;)`: a `NameMap` under the name of each model whose outputs have
  other names than the selection's, from every output in the model's attributes to the names
  of the selection, such as `(; guesser = NameMap(:response => :choice))`.

The models are kept in the field `models`, the maps in `input_maps` and `output_maps`, and
the markers in `timing` and `fitting`.

The selection's own parameter, `selection_probabilities`, is a vector with the probability
of each model before the data, in the order of `models`, which sum to 1. By default every
model has the same probability. A probability can be 0, as in `[1, 0]`, which always selects
the first model.

In a simulation, a selection per session samples its model when the session starts, with the
random number generator of its [`InitializationContext`](@ref), and a selection per timestep
samples one on each timestep, with that of its [`ModelContext`](@ref). The state
`selected_model` is the number of the sampled model, in the order of `models`, and every
output of a timestep is that model's. Before its first timestep, a selection per timestep
has sampled no model, so its `selected_model` is [`NoInitialValue`](@ref), not a number,
which the initial timestep of its trajectories has when it is saved, apart from the selected
models of the timesteps. So a selection per session is
[`CognitiveModeling.is_stochastic_at_initialization`](@ref), and a selection per timestep
[`CognitiveModeling.is_stochastic`](@ref).

Under a compiler like Reactant.jl, the number that a selection samples its model with is
traced when it comes from a generator that the compiler traces, such as a
`Reactant.ReactantRNG`, and so is `selected_model`. Nothing can branch on it, so a
simulation samples the outputs of every model, and keeps those of the sampled model, number
by number. The samples that the models give for an output must then have one layout:
numbers, or `NamedTuple`s, tuples and arrays of numbers of one size, and the models must
leave an output out on the same timesteps. A saved output distribution is then a
[`CognitiveModeling.SelectedModelOutput`](@ref), which holds what each model gave, with the
number of the sampled model.

A fit doesn't know which model was selected. With `MarginalizedFitting()`, an inference
backend sums the selected model out: the outputs of each timestep are scored under the
mixture of the distributions that the models give for them, weighted by the probability of
each model given the outputs of the session before them for a selection per session, and by
`selection_probabilities` for a selection per timestep. The state
`log_model_selection_posterior` then has the logarithm of the posterior probability of each
model, under the model's name: given the outputs of the session so far for a selection per
session, and given the outputs of the timestep for a selection per timestep. With
`SampledFitting()`, the backend samples the selected model instead, as a discrete variable,
and `selected_model` has the sampled number, and `NoInitialValue()` before the first
timestep for a selection per timestep. A state that doesn't apply, such as
`log_model_selection_posterior` in a simulation, is [`NoValue`](@ref).
[`model_selection_posterior`](@ref) gives the posterior probability of each model from a
fit.

An output that the selected model leaves out on a timestep, with `no_output` in its
[`ModelOutput`](@ref), is left out by the selection. A fit which sums the selected model out
has no selected model, so every model that can give the outputs of a timestep must leave the
same ones out, or an informative error is thrown.

A selection can be one of the models of another, such as a selection between families of
models, each a selection between its members. The posterior probabilities in the state of
such a selection whose selected model a fit sums out are then those given the outputs on the
hypothesis that they came from it. A selection per session whose selected model a fit sums
out updates them with the outputs of every timestep, so it can be one of the models of a
selection per session, but not of a selection per timestep, where [`SampledFitting`](@ref)
can be given to it instead.

A model can't give the outputs of a timestep on which its parameters are invalid, nor of any
after it in the session, nor of a timestep after its
[`CognitiveModeling.stopping_criterion`](@ref) is met: it is ruled out. The state
`invalid_models` has 1 under the name of each model that is ruled out on a timestep, and 0
under the others. A model that is ruled out keeps the state it had before the first timestep
on which it is ruled out, and gives what [`CognitiveModeling.invalid_timestep`](@ref) gives
from it on every timestep after, which by default runs the model from that state. A
selection that is a model of another keeps the state it gives when it is ruled out, in which
it keeps the states of its own models. A selection per timestep that is a model of another
is ruled out only when every one of its own models is, and a timestep on which it samples a
model that is ruled out is one whose outputs it can't give.

In a simulation, and in a fit which samples the selected model, the parameters of the
selection are valid on a timestep when the selected model isn't ruled out, and a simulation
whose selected model had stopped ends there, as when a stopping criterion is met, without a
warning. In a fit which sums the selected model out, an inference backend gives a model that
is ruled out a weight of zero, and the parameters of the selection are invalid when every
model is ruled out that has a weight above zero. So the posterior probability of a model is
the same in both fits, and includes the probability, under its prior, that its parameters
are valid and that it doesn't stop before the session ends.

The stopping criterion of a selection per session is met when that of the selected model is,
or that of every one of its models when no model is selected, as in a fit which sums the
selected model out, and that of a selection per timestep when that of every one of its
models is. It is [`NoStoppingCriterion`](@ref) when none of its models has a criterion, and
also when one of them has none and no model is selected for the session.

A model that gives [`ValidByDefault`](@ref) and has no stopping criterion is never ruled
out, and a selection of only such models gives `ValidByDefault()` too.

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
(:selection_probabilities, :learner__learning_rate, :learner__inverse_temperature, :guesser__bias)

julia> CognitiveModeling.get_default_parameters(selection)
(selection_probabilities = [0.5, 0.5],)

julia> CognitiveModeling.get_attribute_names(selection).states
(:selected_model, :log_model_selection_posterior, :invalid_models, :learner)

julia> switching = ModelSelection(
           (; learner = Learner(), guesser = Guesser()),
           SelectedPerTimestep(),
           SampledFitting(),
       );

julia> (switching.timing, switching.fitting)
(SelectedPerTimestep(), SampledFitting())
```
"""
struct ModelSelection{
    Tmodels<:NamedTuple,
    Tinput_maps<:NamedTuple,
    Toutput_maps<:NamedTuple,
    Tinputs,
    Toutputs,
    Ttiming<:AbstractSelectionTiming,
    Tfitting<:AbstractSelectionFitting,
} <: AbstractTimestepModel
    models::Tmodels
    input_maps::Tinput_maps
    output_maps::Toutput_maps
    timing::Ttiming
    fitting::Tfitting

    #Takes the models, the markers and the maps of the models' inputs and outputs, checks that one of the models can be selected, and keeps the names of the inputs and the outputs of the selection in its type
    function ModelSelection(
        models::NamedTuple,
        markers...;
        input_maps::NamedTuple=(;),
        output_maps::NamedTuple=(;),
    )
        timing, fitting = selection_markers(markers)
        inputs, outputs = check_models_of_selection(models, input_maps, output_maps)
        selection = new{
            typeof(models),
            typeof(input_maps),
            typeof(output_maps),
            inputs,
            outputs,
            typeof(timing),
            typeof(fitting),
        }(
            models, input_maps, output_maps, timing, fitting
        )

        #The names of the models and of their parameters are checked as those of any submodels, and the domains of their inputs and outputs agree. The selection and its models are then checked as any model that is first used, so that the domains and the default parameters of each model are under its own names. A selection per session which a fit sums out can't be a model of a selection per timestep
        check_submodels(selection)
        check_domains_of_models_agree(selection)
        check_model(selection)
        check_no_selection_summed_out_per_session(models, timing)

        #A model with a stopping criterion and no method of invalid_timestep is warned of
        warn_of_stopping_criteria_without_invalid_timestep(models)
        return selection
    end
end

"""
    SelectionWith{Ttiming,Tfitting}

A [`ModelSelection`](@ref) with the markers of the types `Ttiming`, of when it selects its
model, and `Tfitting`, of how a fit treats the selected model, whatever its models. Either
can be left out, as in `SelectionWith{SelectedPerSession}`, for the methods that the forms
share.
"""
const SelectionWith{Ttiming<:AbstractSelectionTiming,Tfitting<:AbstractSelectionFitting} = ModelSelection{
    <:NamedTuple,<:NamedTuple,<:NamedTuple,<:Any,<:Any,Ttiming,Tfitting
}

"""
    SelectedModelOutput(selected_model, outputs)

What a [`ModelSelection`](@ref) gives for one of its outputs on a timestep when
`selected_model`, the number of its selected model, is traced by a compiler like
Reactant.jl, so that nothing can branch on it: `outputs`, a tuple with what each of its
models gave for the output, in the order of the models. A simulation samples the output of
every model, and keeps the sample of the selected model, with
[`CognitiveModeling.sample_output`](@ref). Made by
[`CognitiveModeling.outputs_of_selected_model`](@ref).
"""
struct SelectedModelOutput{Tselected_model,Toutputs<:Tuple}
    selected_model::Tselected_model
    outputs::Toutputs
end

"""
    n_models(model)

Return how many models `model`, a [`ModelSelection`](@ref), selects between, which is in its
type. Used for the size of its own parameter. Used wherever a selection goes through its
models.
"""
n_models(::ModelSelection{Tmodels}) where {Tmodels} = fieldcount(Tmodels)

### THE MODELS AS SUBMODELS ###
#The models are the submodels, and the flat names of their parameters always start with the name of their model, since models of the same kind have parameters of the same names
submodels(model::ModelSelection) = model.models
uses_submodel_prefixes(model::ModelSelection) = true

### THE NAMES, THE DEFAULTS AND THE DOMAINS ###
#The selection's own parameter is the probability of each model, and its own states are the selected model, the posterior probability of each model and whether each is ruled out. Its inputs and outputs are those that its models share
function attribute_names(
    ::ModelSelection{<:Any,<:Any,<:Any,Tinputs,Toutputs}
) where {Tinputs,Toutputs}
    return ModelAttributes{
        (:selection_probabilities,),
        (:selected_model, :log_model_selection_posterior, :invalid_models),
        Tinputs,
        Toutputs,
    }()
end

#Every model is as probable as every other, unless the probabilities are given
function default_parameters(model::ModelSelection)
    return (; selection_probabilities=fill(1 / n_models(model), n_models(model)))
end

#The probabilities are a probability for each model, which sum to 1
function parameter_domains(model::ModelSelection)
    return (;
        selection_probabilities=Domain(;
            type=AbstractVector{Real},
            lower=0,
            upper=1,
            constraint=ProbabilityOfEachModel{n_models(model)}(),
        ),
    )
end

#The selected model is the number of one of the models
function state_domains(model::ModelSelection)
    return (; selected_model=Domain(; possible_values=1:n_models(model)))
end

#The domains of the inputs and of the outputs are those that the models give, under the names of the selection
function input_domains(model::ModelSelection)
    return domains_of_selection(
        model, input_domains, model.input_maps, input_name_in_selection, "input"
    )
end
function output_domains(model::ModelSelection)
    return domains_of_selection(
        model, output_domains, model.output_maps, output_name_in_selection, "output"
    )
end

#The domains of the inputs and the outputs of a selection are worked out from those of its models, under names that come from its maps, and checked when the selection is made, with check_domains_of_models_agree. Working them out again is more than the compiler follows, so the check of a model that is first used leaves them out for the selection itself, and checks those of its models, each against its own names
check_input_and_output_domain_names(::ModelSelection) = nothing

### RUNNING THE MODELS IN A SIMULATION ###
#A selection per session samples its model before the first timestep, and its state has the state of each model that has one, under the model's name. No model is ruled out yet
function initialize_state(
    model::SelectionWith{SelectedPerSession}, context::InitializationContext
)
    probabilities = check_probability_for_each_model(
        context.parameters.selection_probabilities, Val(n_models(model))
    )
    return merge(
        (;
            selected_model=sample_model_index(context.rng, probabilities),
            log_model_selection_posterior=NoValue(),
            invalid_models=no_model_invalid(model),
        ),
        initial_state_of_each_model(Val(keys(model.models)), values(model.models), context),
    )
end

#A selection per timestep samples its model on each timestep, so none is selected before the first, which NoInitialValue marks, as it marks the outputs before the first timestep
function initialize_state(
    model::SelectionWith{SelectedPerTimestep}, context::InitializationContext
)
    return merge(
        (;
            selected_model=NoInitialValue(),
            log_model_selection_posterior=NoValue(),
            invalid_models=no_model_invalid(model),
        ),
        initial_state_of_each_model(Val(keys(model.models)), values(model.models), context),
    )
end

#A selection per session samples its model when it initializes, so it is stochastic then. A selection per timestep is when one of its models is
is_stochastic_at_initialization(model::SelectionWith{SelectedPerSession}) = true
function is_stochastic_at_initialization(model::SelectionWith{SelectedPerTimestep})
    return any(is_stochastic_at_initialization, values(model.models))
end

#A selection per timestep samples the model of each timestep, so it is stochastic within its timesteps. A selection per session is when one of its models is. An inference backend has its own methods of the timestep of a selection, which sum the selected model out or sample it
is_stochastic(model::SelectionWith{SelectedPerTimestep}) = true
function is_stochastic(model::SelectionWith{SelectedPerSession})
    return any(is_stochastic, values(model.models))
end

function timestep_model(model::SelectionWith{SelectedPerSession}, context::ModelContext)

    #A model is ruled out for the rest of the session from the first timestep on which its parameters are invalid, or after its stopping criterion is met, and keeps the state it had before
    criteria = stopping_criteria_of_models(
        Val(keys(model.models)),
        values(model.models),
        context.previous_state,
        context.parameters,
    )
    ruled_out = models_ruled_out_before_timestep(
        context.previous_state.invalid_models, criteria
    )

    #Run every model on the timestep, each with its own parameters and state, and a model that is ruled out with invalid_timestep
    each_model = timestep_of_each_model(
        Val(keys(model.models)), values(model.models), model, context, values(ruled_out)
    )
    invalid_models = models_invalid_after_timestep(
        model, ruled_out, each_model.parameters_valid, each_model.new_state
    )

    #The outputs are those of the model selected for the session, whose parameters must be valid, and the state has the state of every model. The selected model is never ruled out on a timestep that counts, since the session ends when its parameters turn invalid or its stopping criterion is met
    index = model_index(context.previous_state.selected_model, Val(n_models(model)))
    return ModelOutput(
        outputs_of_selected_model(each_model.outputs, index),
        merge(
            (;
                selected_model=index,
                log_model_selection_posterior=NoValue(),
                invalid_models,
            ),
            states_kept_for_models(
                model,
                Val(keys(each_model.new_state)),
                invalid_models,
                context.previous_state,
                each_model.new_state,
            ),
        );
        parameters_valid=parameters_valid_of_selected_model(
            each_model.parameters_valid, index
        ),
        no_output=no_output_of_selected_model(
            each_model.no_outputs, index, Val(attribute_names(model).outputs)
        ),
    )
end

function timestep_model(model::SelectionWith{SelectedPerTimestep}, context::ModelContext)

    #A model is ruled out for the rest of the session from the first timestep on which its parameters are invalid, or after its stopping criterion is met, and keeps the state it had before
    criteria = stopping_criteria_of_models(
        Val(keys(model.models)),
        values(model.models),
        context.previous_state,
        context.parameters,
    )
    ruled_out = models_ruled_out_before_timestep(
        context.previous_state.invalid_models, criteria
    )

    #Run every model on the timestep, each with its own parameters and state, and a model that is ruled out with invalid_timestep
    each_model = timestep_of_each_model(
        Val(keys(model.models)), values(model.models), model, context, values(ruled_out)
    )
    invalid_models = models_invalid_after_timestep(
        model, ruled_out, each_model.parameters_valid, each_model.new_state
    )

    #Sample the model of the timestep with the probabilities
    probabilities = check_probability_for_each_model(
        context.parameters.selection_probabilities, Val(n_models(model))
    )
    index = sample_model_index(context.rng, probabilities)

    #The outputs are those of the model that was sampled, whose parameters must be valid on this timestep and which mustn't be ruled out before it, and the state has the state of every model
    return ModelOutput(
        outputs_of_selected_model(each_model.outputs, index),
        merge(
            (;
                selected_model=index,
                log_model_selection_posterior=NoValue(),
                invalid_models,
            ),
            states_kept_for_models(
                model,
                Val(keys(each_model.new_state)),
                invalid_models,
                context.previous_state,
                each_model.new_state,
            ),
        );
        parameters_valid=parameters_valid_of_selected_model(
            map(
                valid_unless_ruled_out,
                each_model.parameters_valid,
                values(ruled_out),
                criteria,
            ),
            index,
        ),
        no_output=no_output_of_selected_model(
            each_model.no_outputs, index, Val(attribute_names(model).outputs)
        ),
    )
end

#A selection per session stops when its selected model does, and when no model is selected, as in a fit which sums it out, when every one of them does
function stopping_criterion(model::SelectionWith{SelectedPerSession}, state, parameters)
    return stopping_criterion_of_selection(model, state.selected_model, state, parameters)
end

#A selection per timestep stops when every one of its models does. A model that stops before the others is ruled out from the next timestep on
function stopping_criterion(model::SelectionWith{SelectedPerTimestep}, state, parameters)
    return stopping_criterion_of_every_model(
        Val(keys(model.models)), values(model.models), state, parameters
    )
end

### DISPLAYING AND DESCRIBING THEM ###
#What a display and an error message call a selection, with the names of its models
model_kind(::ModelSelection) = "selection of models"
function describe_model(model::ModelSelection)
    return "a ModelSelection of the models $(join(keys(model.models), ", ", " and "))"
end
