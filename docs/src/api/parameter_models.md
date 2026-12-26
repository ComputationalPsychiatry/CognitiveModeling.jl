# Parameter models

How a full model gives the parameters of every session, for the cognitive model and for the
environment model, which is the same for every inference backend. The sessions themselves
are on the page [Fitting](fitting.md), and each backend's page says how its models sample
the parameters: [Fitting with Turing.jl](fitting_with_turing.md).

One parameter model gives the parameters of both models. Those of the environment model are
named with the prefix `environment__`, as in `environment__reward_probability`, in the
priors, in the formulas of a regression and in the names of the variables, and the full
model gives them to the environment model without it. A parameter of each model can then
come from the same parts of a parameter model, such as a varying effect of a regression
which is correlated across a parameter of the cognitive model and one of the environment, as
for the two agents of a dyad.

```@index
Pages = ["parameter_models.md"]
```

## Models

```@docs
AbstractParametersModel
ParametersModelOutput
```

```@autodocs
Modules = [CognitiveModeling]
Private = false
Pages = [
    "inference/parameter_models/no_parameters.jl",
    "inference/parameter_models/fixed_parameters.jl",
    "inference/parameter_models/sessionwise_fixed_parameters.jl",
    "inference/parameter_models/identical_parameters.jl",
    "inference/parameter_models/independent_parameters.jl",
    "inference/parameter_models/hierarchical_grouped_parameters.jl",
    "inference/parameter_models/composite_parameters.jl",
]
```

## Regressions

[`HierarchicalRegressionParameters`](@ref), and what its regressions are written with, are on
the page [Regression parameter models](regressions.md).

## Functions that a parameter model can implement

A parameter model of one's own can add methods of these. They are public, but not
exported.

```@docs
CognitiveModeling.parameter_names
CognitiveModeling.estimates_parameters
CognitiveModeling.prepare_parameters_model
CognitiveModeling.supports_other_tables
```
