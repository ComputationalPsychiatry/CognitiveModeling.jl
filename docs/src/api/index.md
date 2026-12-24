# API

What users work with, by topic:

- [Defining models](defining_models.md): the types that a cognitive model or an environment
  model is written with, and the functions it implements.
- [Simulation](simulation.md): simulating models, alone or together.
- [Saving trajectories](saving_trajectories.md): what a simulation or a fitted session saves
  of each model.
- [Fitting](fitting.md): the sessions to fit, and what runs after them.
- [Parameter models](parameter_models.md): how the parameters of several sessions are given.
- [Regression parameter models](regressions.md): the parameter model that gives each
  parameter from a regression, and what a regression is written with.
- [Downstream models](downstream_models.md): what runs after the sessions, with what they
  saved, and the downstream model that regresses measurements on it.
- [Fitting with Turing.jl](fitting_with_turing.md): the Turing.jl models of the sessions,
  and reading the trajectories they saved from a chain.

The functions and types that are only used inside the package are under [Internals](@ref).

```@docs
CognitiveModeling
```

```@index
Pages = [
    "defining_models.md",
    "simulation.md",
    "saving_trajectories.md",
    "fitting.md",
    "parameter_models.md",
    "regressions.md",
    "downstream_models.md",
    "fitting_with_turing.md",
]
```
