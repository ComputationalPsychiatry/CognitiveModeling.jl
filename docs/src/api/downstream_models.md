# Downstream models

A downstream model is the last part of a full model: it runs after the sessions, with the
parameters that the parameter model gave them and the trajectories that they saved, and
samples what depends on them, as on the page [Fitting](fitting.md). The package has two:
[`RegressionDownstreamModel`](@ref), which regresses measurements in the data on what the
sessions did, as in the tutorial
[Regressing measurements on what a model did](../generated/regressions_of_measurements.md),
and [`MeasurementDownstreamModel`](@ref), for values that were measured, with noise, of
what the sessions did.
Several downstream models run after the same sessions when they are given in a `NamedTuple`,
which makes a [`CompositeDownstreamModel`](@ref) of them. A downstream model of one's own is
a subtype of
[`AbstractDownstreamModel`](@ref) with a model of the inference backend, as in the section
on downstream models of the tutorial
[Custom Turing.jl models](../generated/custom_turing_models.md).

```@index
Pages = ["downstream_models.md"]
```

## Regressions of measurements

A [`RegressionDownstreamModel`](@ref) has a regression for each measurement, written with
the terms, the priors and the settings on the page
[Regression parameter models](regressions.md). It differs from the regression of a
parameter in three ways: it has a row for each timestep of each session, a predictor can be
what the sessions give when the model runs, and its outcome gives the distribution of a
measurement in the data. What the sessions give is a state, an observation, an action or a
parameter of the cognitive model, under its name, and a state or a parameter of the
environment model, under its name with the prefix `environment__`, as in
`environment__volatility`.

```@autodocs
Modules = [CognitiveModeling]
Private = false
Pages = [
    "inference/downstream_models/regressions/regression_downstream_model.jl",
    "inference/downstream_models/regressions/prepare_for_sessions.jl",
    "inference/downstream_models/regressions/utility_functions/measurements.jl",
    "inference/downstream_models/regressions/utility_functions/units_without_predictors.jl",
    "inference/downstream_models/regressions/utility_functions/fill_designs.jl",
]
```

## Measured values

A [`MeasurementDownstreamModel`](@ref) has a
[`Measurement`](@ref CognitiveModeling.Measurement) for each column of values that were
measured, with noise, of an action, an observation or a state of the cognitive model, or
of a state of the environment model, which is named with the prefix `environment__`, as in
`:environment__ball_position`. It gives the distribution of each measured value with the
family of a regression of data, with what was measured in the place of the outcome of the
regression, and has no coefficients.

The sessions of a full model include their environment when a downstream model reads a
state of it, also when no value of the data is missing, so the environment model then
needs its parameters.

```@autodocs
Modules = [CognitiveModeling]
Private = false
Pages = [
    "inference/downstream_models/measurements/measurement_downstream_model.jl",
    "inference/downstream_models/measurements/prepare_for_sessions.jl",
]
```

## Several downstream models

A full model takes several downstream models in a `NamedTuple`, as in
`downstream_model = (; rating = rating_model, camera = camera_model)`. They run after the
sessions, one after the other, and the variables of each are named under its name, such as
`downstream_model.rating.slope`.

```@autodocs
Modules = [CognitiveModeling]
Private = false
Pages = ["inference/downstream_models/composite_downstream_model.jl"]
```

## Functions that a downstream model can implement

A downstream model of one's own can add methods of these: one for what it reads from the
table of the sessions, once, when the full model is prepared, and one for the trajectories
that the sessions must save for it. They are public, but not exported. The model that an
inference backend runs for it is a method of a function of the backend, such as
[`CognitiveModeling.turing_downstream_model`](@ref) on the page
[Fitting with Turing.jl](fitting_with_turing.md).

```@docs
CognitiveModeling.prepare_downstream_model
CognitiveModeling.trajectories_to_save
```
