# Internals of the designs of regressions

How the design of a regression is built from the table of the sessions: its coefficients
and their values for every unit, and the levels, the groups and the correlations of its
varying effects. The units, which have a row of the design each, are on the page
[Units](regression_units.md).

```@index
Pages = ["regression_designs.md"]
```

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = [
    "inference/parameter_models/regressions/utility_functions/designs.jl",
    "inference/parameter_models/regressions/utility_functions/varying_effects_designs.jl",
    "inference/parameter_models/regressions/utility_functions/correlated_varying_effects.jl",
]
```
