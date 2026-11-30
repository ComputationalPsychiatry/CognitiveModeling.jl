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

### The parameters of a model with submodels

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/bundle_submodel_parameters.jl"]
```

### The names of a model with submodels

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/collect_submodel_names.jl"]
```

### The parameters and the states of the submodels of a model

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/collect_submodel_parameters.jl"]
```

### Comparing names

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/compare_names.jl"]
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

### Outputs and inputs before the first timestep

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/outputs_and_inputs_before_first_timestep.jl"]
```

### Displaying models, and describing them in messages

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["defining_models/utility_functions/display_models.jl"]
```
