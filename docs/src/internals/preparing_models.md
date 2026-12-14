# Utility functions for preparing models

What runs outside an inference backend's model: preparing the sessions once, before the
model is made, and showing them in the REPL. The parts of a full model are prepared as the
page [Preparing full models](preparing_full_models.md) describes.

```@index
Pages = ["preparing_models.md"]
```

## Preparing the data of a session

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/preparing_models/prepare_session_data.jl"]
```

## Marking the components of values that are missing

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/preparing_models/mark_missing_components.jl"]
```

## The types of the rows of the data of a session

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/preparing_models/rows_of_data.jl"]
```

## Splitting a table into sessions

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/preparing_models/split_table_into_sessions.jl"]
```

## Including the environment in a session, or leaving it out

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/preparing_models/include_environment_in_session.jl"]
```

## Checking the data identifiers of the sessions

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/preparing_models/check_session_identifiers.jl"]
```

## Displaying sessions

```@autodocs
Modules = [CognitiveModeling]
Public = false
Pages = ["inference/utility_functions/preparing_models/display_sessions.jl"]
```
