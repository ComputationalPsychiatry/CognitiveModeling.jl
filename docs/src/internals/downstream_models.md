# Internals of downstream models

How a [`RegressionDownstreamModel`](@ref) keeps its regressions, reads the measurement of
each from the table of the sessions, and gives its designs the columns that the sessions
give when the model runs, and how a [`MeasurementDownstreamModel`](@ref) reads its columns
and what was measured. What the sessions give includes the states and the parameters of
their environment model, which are named with the prefix `environment__` and found by
[`CognitiveModeling.kind_of_session_name`](@ref). The designs themselves are built as those
of the regressions of parameters, on the page [Designs](regression_designs.md).

```@index
Pages = ["downstream_models.md"]
```

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = [
    "inference/downstream_models/regressions/regression_downstream_model.jl",
    "inference/downstream_models/regressions/prepare_for_sessions.jl",
    "inference/downstream_models/regressions/utility_functions/measurements.jl",
    "inference/downstream_models/regressions/utility_functions/units_without_predictors.jl",
    "inference/downstream_models/regressions/utility_functions/fill_designs.jl",
    "inference/downstream_models/measurements/measurement_downstream_model.jl",
    "inference/downstream_models/measurements/prepare_for_sessions.jl",
    "inference/downstream_models/composite_downstream_model.jl",
]
```
