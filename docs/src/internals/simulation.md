# Internals of simulation

```@index
Pages = ["simulation.md"]
```

## Simulating

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = [
    "simulation/utility_functions/sample_outputs.jl",
    "simulation/utility_functions/start_simulation.jl",
    "simulation/utility_functions/collect_timestep_values.jl",
    "simulation/utility_functions/simulate_one_timestep.jl",
    "simulation/utility_functions/simulate_all_timesteps.jl",
    "simulation/utility_functions/simulate_timestep_of_one_model.jl",
]
```

## Masking, for flags that a compiler traces

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["simulation/mask_timesteps.jl"]
```

## Instantiated models

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["simulation/types.jl"]
```

## An environment with fixed observations

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["simulation/fixed_observations_environment.jl"]
```
