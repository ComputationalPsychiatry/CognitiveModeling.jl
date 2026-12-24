# Internals of the designs of regressions

How the design of a regression is built from the table of the sessions: the units that
have a row of the design each, its coefficients and their values for every unit, and the
levels, the groups and the correlations of its varying effects.

```@index
Pages = ["regression_designs.md"]
```

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = [
    "inference/parameter_models/regressions/units.jl",
    "inference/parameter_models/regressions/columns_from_sessions.jl",
    "inference/parameter_models/regressions/designs.jl",
    "inference/parameter_models/regressions/varying_effects_designs.jl",
]
```
