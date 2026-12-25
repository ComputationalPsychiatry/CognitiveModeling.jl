# Utility functions for workflow and postprocessing

What the functions that condition and decondition sessions, and that read or simulate a fit
again, call.

```@index
Pages = ["workflow_and_postprocessing.md"]
```

## Sessions with other data

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/workflow_and_postprocessing/conditioning_sessions.jl"]
```

## Sessions that save other trajectories

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/workflow_and_postprocessing/with_save_trajectories.jl"]
```

## Reading the sampled variables of a fit

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/workflow_and_postprocessing/sampled_variables.jl"]
```

## Reading the selected models of a fit

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/workflow_and_postprocessing/model_selection_posterior.jl"]
```
