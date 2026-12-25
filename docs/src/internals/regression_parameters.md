# Internals of the regression parameter model

How a [`HierarchicalRegressionParameters`](@ref) is prepared for the sessions: the
regressions of its parameters by name and by place, the sessions without a predictor, and
the values that a distribution family is conditioned on.

```@index
Pages = ["regression_parameters.md"]
```

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = [
    "inference/parameter_models/regressions/hierarchical_regression_parameters.jl",
    "inference/parameter_models/regressions/utility_functions/sessions_without_predictors.jl",
    "inference/parameter_models/regressions/utility_functions/data_values.jl",
    "inference/parameter_models/regressions/utility_functions/regressions_of_parameters.jl",
]
```
