# Internals of fitting

The internals of the sessions and of reading them from a table. Those of parameter
models and of the utility functions are on pages of their own:
[Parameter models](parameter_models.md),
[Preparing models](preparing_models.md), [Preparing full models](preparing_full_models.md),
[Within models](within_models.md) and
[Workflow and postprocessing](workflow_and_postprocessing.md).

```@index
Pages = ["fitting.md"]
```

## Sessions

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/types.jl"]
```

## The defaults of the functions that the distribution of an output can implement

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/functions_to_extend.jl"]
```

## Reading tables with Tables.jl

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["extensions/tables/column_table.jl"]
```
