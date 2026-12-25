# Regression parameter models

A [`HierarchicalRegressionParameters`](@ref) gives each parameter of every session from a
regression on columns of the table that the sessions were split from. This page has the
parameter model, the terms that a regression is written with, the ways from its outcome to
the parameter, and the combination of several regressions into one parameter. The tutorial
[Regressions on parameters](../generated/regressions_on_parameters.md) shows them in use,
and the other parameter models are on the page [Parameter models](parameter_models.md).

```@index
Pages = ["regressions.md"]
```

```@autodocs
Modules = [CognitiveModeling]
Private = false
Pages = [
    "inference/parameter_models/regressions/terms.jl",
    "inference/parameter_models/regressions/default_priors_and_settings.jl",
    "inference/parameter_models/regressions/transformations.jl",
    "inference/parameter_models/regressions/regression.jl",
    "inference/parameter_models/regressions/combined_regressions.jl",
    "inference/parameter_models/regressions/hierarchical_regression_parameters.jl",
    "inference/parameter_models/regressions/utility_functions/sessions_without_predictors.jl",
    "inference/parameter_models/regressions/utility_functions/data_values.jl",
    "inference/parameter_models/regressions/utility_functions/regressions_of_parameters.jl",
    "inference/parameter_models/regressions/utility_functions/terms_with_defaults.jl",
    "inference/parameter_models/regressions/utility_functions/designs.jl",
    "inference/parameter_models/regressions/utility_functions/varying_effects_designs.jl",
    "inference/parameter_models/regressions/utility_functions/correlated_varying_effects.jl",
]
```
