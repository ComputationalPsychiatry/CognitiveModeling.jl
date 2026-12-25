# Internals of regressions

The terms of a regression, its default priors and settings, the ways from its outcome to
the parameter, and the regressions of one parameter and of several together.

```@index
Pages = ["regressions.md"]
```

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = [
    "inference/parameter_models/regressions/terms.jl",
    "inference/parameter_models/regressions/default_priors_and_settings.jl",
    "inference/parameter_models/regressions/transformations.jl",
    "inference/parameter_models/regressions/regression.jl",
    "inference/parameter_models/regressions/combined_regressions.jl",
    "inference/parameter_models/regressions/utility_functions/terms_with_defaults.jl",
]
```
