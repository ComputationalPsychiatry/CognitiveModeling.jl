# Internals of defining models

```@index
Pages = ["defining_models.md"]
```

## Types

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/types.jl"]
```

## Utility functions

### Checking a model's own methods

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/check_model_methods.jl"]
```

### Whether the parameters are valid

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/read_parameters_valid.jl"]
```

### Whether a stopping criterion is met

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/read_stopping_criterion.jl"]
```

### Comparing names

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/compare_names.jl"]
```

### Outputs that are left out on a timestep

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/leave_out_outputs.jl"]
```

### Error messages made when they are shown

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/lazy_messages.jl"]
```

### Passing values on under other names

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/map_names.jl"]
```

### Checking attributes against a model's names

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/check_attributes_against_names.jl"]
```

### Checking parameters against their domains

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/check_parameters_in_domains.jl"]
```

### Checking the domains against a model's names

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/check_domains_against_names.jl"]
```

### Checking the default values of the parameters against a model's names

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/check_default_parameters_against_names.jl"]
```

### Outputs and inputs before the first timestep

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/outputs_and_inputs_before_first_timestep.jl"]
```

### The initial state, with the states that `initialize_state` leaves out

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/complete_initial_state.jl"]
```

### Displaying models, and describing them in messages

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/display_models.jl"]
```
