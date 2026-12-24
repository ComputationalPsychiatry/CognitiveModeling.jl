# Fitting

The sessions to fit, with their data, models and settings, and what runs after them, which
are the same for every inference backend. A backend fits several sessions with a full model
in three parts: a parameter model gives or samples the parameters of every session,
for the cognitive model and for the environment model, as on the page
[Parameter models](parameter_models.md), the sessions run with them, and a
downstream model can use the trajectories the sessions saved. Each backend has a page of its
own, with the models it makes and what a model can add for it:
[Fitting with Turing.jl](fitting_with_turing.md).

```@index
Pages = ["fitting.md"]
```

## Sessions and settings

A value in the data is missing as a whole. The missing parts of a value with several parts,
such as a vector or a `NamedTuple`, can't be imputed at present, because the inference
backends don't allow it: they condition on a variable or sample it as a whole. So a value
that is built from several columns is missing when one of its columns is, and a value with
`missing` inside it that is given in one column is data like any other, which the
distribution that scores it must take. The tutorial
[Models from SequentialSamplingModels.jl as cognitive models](../generated/interfacing_with_sequential_sampling_models.md)
writes a distribution which scores a response by the part of it that is there.

```@autodocs
Modules = [CognitiveModeling]
Private = false
Pages = ["inference/types.jl"]
Filter = t -> t !== AbstractParametersModel && t !== ParametersModelOutput && t !== CognitiveModeling.PreparedFullModel
```

## The models of an inference backend

Each inference backend makes its full model with [`full_model`](@ref), the model of one
session with [`session_model`](@ref), and that of several sessions with
[`multiple_sessions_model`](@ref), given the marker of the backend, such as
[`TuringBackend`](@ref) on the page [Fitting with Turing.jl](fitting_with_turing.md).

```@autodocs
Modules = [CognitiveModeling]
Private = false
Pages = ["inference/full_model.jl"]
```

## Preparing a full model

This is what an inference backend calls before it makes its full model, and what it
returns, which the backend's full model takes as one argument. The parameter model and the
downstream model read the table of the sessions here, once, and the full model runs the
sessions without it. They are public, but not exported.

```@autodocs
Modules = [CognitiveModeling]
Private = false
Pages = ["inference/utility_functions/preparing_models/prepare_full_model.jl"]
```

```@docs
CognitiveModeling.PreparedFullModel
```

## Functions that a downstream model can implement

A downstream model of one's own can add methods of these: one for what it reads from the
table of the sessions, once, when the full model is prepared, and one for the trajectories
that the sessions must save for it. They are public, but not exported.

```@docs
CognitiveModeling.prepare_downstream_model
CognitiveModeling.trajectories_to_save
```

## Reading the sessions

A session is identified in three ways: by its order among the sessions, by its data
identifier, which is the value of its session column, or a `NamedTuple` of the values of
several, and by its symbol name, a `Symbol` made from the data identifier, which the chains
of a fit name its entries after. These functions are public, but not exported.

```@docs
CognitiveModeling.n_sessions
CognitiveModeling.session_index
CognitiveModeling.session_number
CognitiveModeling.session_id_to_symbol
CognitiveModeling.session_column_values
```

## Workflow and postprocessing

What is done with the sessions and with an inference backend's model around a fit.
[`decondition_sessions`](@ref) takes the sessions alike for every backend. Each backend adds
methods for its own models to it and to [`condition_sessions`](@ref),
[`sampled_session_trajectories`](@ref), [`sampled_session_parameters`](@ref),
[`sampled_parameters_model`](@ref), [`sampled_downstream_model`](@ref),
[`predict_session_trajectories`](@ref) and [`model_selection_posterior`](@ref), and its
page describes which models they take.

```@autodocs
Modules = [CognitiveModeling]
Private = false
Pages = [
    "inference/workflow_and_postprocessing/get_sampled_variables.jl",
    "inference/workflow_and_postprocessing/predict_session_trajectories.jl",
    "inference/workflow_and_postprocessing/model_selection_posterior.jl",
    "inference/workflow_and_postprocessing/conditioning_sessions.jl",
]
```
