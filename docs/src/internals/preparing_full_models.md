# Utility functions for preparing full models

What runs outside an inference backend's model to prepare the parts of a full model once,
before the model is made: the parameter model and the downstream model with what they read
of the sessions and of their table, which the full model then runs without. The functions
that copy the prepared parts with other sessions, without the downstream model, or for the
sessions of another table are here too. The sessions themselves are prepared as the page
[Preparing models](preparing_models.md) describes.

```@index
Pages = ["preparing_full_models.md"]
```

## Preparing a full model

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/preparing_models/prepare_full_model.jl"]
```

## Reading the columns that a parameter model uses

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/preparing_models/read_session_columns.jl"]
```
