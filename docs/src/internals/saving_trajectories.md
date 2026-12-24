# Internals of saving trajectories

```@index
Pages = ["saving_trajectories.md"]
```

## Types

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["saving_trajectories/types.jl"]
```

## Utility functions

### Reading the selection of a SaveTrajectories

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["saving_trajectories/utility_functions/read_selection.jl"]
```

### Combining what two SaveTrajectories select

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["saving_trajectories/utility_functions/combine_selections.jl"]
```

### Selecting the values to save

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["saving_trajectories/utility_functions/select_values_to_save.jl"]
```

### Checking the names a SaveTrajectories selects

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["saving_trajectories/utility_functions/check_selection_names.jl"]
```

### The sizes of the timesteps that are saved

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["saving_trajectories/utility_functions/timestep_sizes.jl"]
```

### Storing what is saved

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["saving_trajectories/utility_functions/storage.jl"]
```

### Putting the initial timestep in front

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["saving_trajectories/utility_functions/initial_timestep_in_front.jl"]
```

### Displaying what is selected and what was saved

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = [
    "saving_trajectories/utility_functions/display_save_trajectories.jl",
    "saving_trajectories/utility_functions/display_session_trajectories.jl",
]
```
