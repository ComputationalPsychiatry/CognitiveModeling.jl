### TYPES FOR WHAT GIVES THE PARAMETERS OF THE SESSIONS IN A FULL MODEL ###

"""
    AbstractParametersModel

Supertype for parameter models: the part of a full model, the model that an inference
backend fits to several sessions, which gives or estimates the parameters of every session,
for the cognitive model and for the environment model, whose parameters are named with the
prefix `environment__`, as in `environment__reward_probability`. The package comes with
[`NoParameters`](@ref), [`FixedParameters`](@ref), [`SessionwiseFixedParameters`](@ref),
[`IdenticalParameters`](@ref), [`IndependentParameters`](@ref),
[`HierarchicalGroupedParameters`](@ref) and [`HierarchicalRegressionParameters`](@ref), and
[`CompositeParameters`](@ref) combines several, each giving some of the parameters.

# Implementation
Create a subtype, and for each inference backend it is used with, add a method of that
backend's function for parameter models, as the backend's documentation describes, whose
model returns a [`ParametersModelOutput`](@ref). A method of
[`CognitiveModeling.parameter_names`](@ref) lets the parameters it gives be checked before a
fit, and a method of [`CognitiveModeling.prepare_parameters_model`](@ref) lets it work out
once, before the backend's model is made, what doesn't change between evaluations. A model
which only gives values, and estimates nothing, adds a method of
[`CognitiveModeling.estimates_parameters`](@ref).
"""
abstract type AbstractParametersModel end

"""
    ParametersModelOutput(parameters::NamedTuple; additional_output=(;))

What a parameter model returns in a full model: the parameters of every session, and
anything else that it computes. It keeps the parameters of the cognitive model under
`cognitive_parameters`, those of the environment model under `environment_parameters`,
under their names without the prefix `environment__`, and the rest under
`additional_output`. The sessions get the parameters, and the downstream model of the full
model gets the whole output, which the full model returns as `parameters_model_output`.

# Arguments
- `parameters::NamedTuple`: the parameters of every session, with one entry for each
  parameter, named as the model names it, a parameter of the environment model with the
  prefix `environment__`, and a vector in each with one value for every session, in the
  order of the sessions. A parameter model that gives no parameters gives an empty
  `NamedTuple`, `(;)`.
- `additional_output=(;)`: anything else that the parameter model computes, in a
  `NamedTuple` with a name for each value, such as the predictions of a regression.
  [`sampled_parameters_model`](@ref) gives its entries for every sample of a fit. A
  parameter model that computes nothing else leaves the default, which is empty.

# Examples
```jldoctest
julia> output = ParametersModelOutput((;
           learning_rate = [0.1, 0.2], environment__reward_probability = [0.7, 0.8]
       ));

julia> output.cognitive_parameters
(learning_rate = [0.1, 0.2],)

julia> output.environment_parameters
(reward_probability = [0.7, 0.8],)

julia> output.additional_output
NamedTuple()

julia> ParametersModelOutput(
           (; learning_rate = [0.1, 0.2]); additional_output = (; mean_learning_rate = 0.15)
       ).additional_output
(mean_learning_rate = 0.15,)
```
"""
struct ParametersModelOutput{
    Tcognitive_parameters<:NamedTuple,
    Tenvironment_parameters<:NamedTuple,
    Tadditional_output<:NamedTuple,
}
    cognitive_parameters::Tcognitive_parameters
    environment_parameters::Tenvironment_parameters
    additional_output::Tadditional_output

    #Takes the parameters of both models in one NamedTuple, as a parameter model names them, each with a vector of values, and splits them into those of the cognitive model and those of the environment, which is decided when the code is compiled
    function ParametersModelOutput(parameters::NamedTuple; additional_output=(;))
        check_parameters_are_vectors(parameters)
        check_additional_output_has_names(additional_output)
        parameters_of_models = split_parameters_of_models(parameters)
        return new{
            typeof(parameters_of_models.cognitive_parameters),
            typeof(parameters_of_models.environment_parameters),
            typeof(additional_output),
        }(
            parameters_of_models.cognitive_parameters,
            parameters_of_models.environment_parameters,
            additional_output,
        )
    end

    #Takes the parameters as they are kept, already split, for what several parameter models gave together
    function ParametersModelOutput(
        cognitive_parameters::NamedTuple,
        environment_parameters::NamedTuple,
        additional_output::NamedTuple,
    )
        return new{
            typeof(cognitive_parameters),
            typeof(environment_parameters),
            typeof(additional_output),
        }(
            cognitive_parameters, environment_parameters, additional_output
        )
    end
end

### TYPES FOR WHAT RUNS AFTER THE SESSIONS IN A FULL MODEL ###

"""
    AbstractDownstreamModel

Supertype for downstream models: the final submodel of a full model, which is run after the
sessions with the trajectories they saved, such as for correlations with other kinds of
data, or a regression of a measurement on a state. [`NoDownstreamModel`](@ref) is the
default, and a [`CompositeDownstreamModel`](@ref) runs several, one after the other.

# Implementation
Create a subtype, and for each inference backend it is used with, add a method of that
backend's function for downstream models, as the backend's documentation describes. A
method of [`CognitiveModeling.trajectories_to_save`](@ref) says which trajectories of the
sessions it reads, so that a full model makes its sessions save them, and a method of
[`CognitiveModeling.prepare_downstream_model`](@ref) reads what it needs from the table of
the sessions when a full model is prepared.
"""
abstract type AbstractDownstreamModel end

"""
    NoDownstreamModel()

The `downstream_model` of a full model that has no third part, so that nothing runs after
the sessions. This is the default.
"""
struct NoDownstreamModel <: AbstractDownstreamModel end

### THE PARTS OF A FULL MODEL, PREPARED FOR AN INFERENCE BACKEND ###

#The table is read when the parts are prepared, and isn't among what the model then holds: nothing that the model runs can read a value of the table that no longer fits its sessions, and an inference backend doesn't carry columns that nothing reads through every evaluation and every gradient
"""
    PreparedFullModel(sessions_info, parameters_model, downstream_model,
                      unprepared_parameters_model, unprepared_downstream_model)

The parts of a full model as [`prepare_full_model`](@ref) prepares them, which an inference
backend's full model takes as one argument, such as [`turing_full_model`](@ref). Each
argument is kept in a field of the same name:

- `sessions_info`: the [`MultipleSessionsInfo`](@ref) of the sessions as the full model runs
  them, without the table they were split from, as [`without_table`](@ref) leaves it out.
  The parameter model and the downstream model are given these sessions while the full
  model runs.
- `parameters_model`: the parameter model prepared for the sessions, by
  [`CognitiveModeling.prepare_parameters_model`](@ref), with what it reads from the table.
- `downstream_model`: the downstream model prepared for the sessions, by
  [`CognitiveModeling.prepare_downstream_model`](@ref), with what it reads from the table.
- `unprepared_parameters_model` and `unprepared_downstream_model`: the two models as they
  were before they were prepared, which [`prepare_full_model_again`](@ref) prepares for the
  sessions of a new table.

The table is read once, when the two models are prepared, so a parameter model or a
downstream model of one's own reads the columns it needs in its method of
`prepare_parameters_model` or `prepare_downstream_model`, and keeps their values.
"""
struct PreparedFullModel{
    Tsessions_info<:MultipleSessionsInfo,
    Tparameters_model,
    Tdownstream_model,
    Tunprepared_parameters_model,
    Tunprepared_downstream_model,
}
    sessions_info::Tsessions_info
    parameters_model::Tparameters_model
    downstream_model::Tdownstream_model
    unprepared_parameters_model::Tunprepared_parameters_model
    unprepared_downstream_model::Tunprepared_downstream_model

    #The sessions are kept without their table
    function PreparedFullModel(
        sessions_info::MultipleSessionsInfo,
        parameters_model,
        downstream_model,
        unprepared_parameters_model,
        unprepared_downstream_model,
    )
        sessions_without_table = without_table(sessions_info)
        return new{
            typeof(sessions_without_table),
            typeof(parameters_model),
            typeof(downstream_model),
            typeof(unprepared_parameters_model),
            typeof(unprepared_downstream_model),
        }(
            sessions_without_table,
            parameters_model,
            downstream_model,
            unprepared_parameters_model,
            unprepared_downstream_model,
        )
    end
end

### TYPES FOR HOW THE MODELS OF SEVERAL SESSIONS RUN ###

"""
    SerialSessions()

The default `parallelization` of an inference backend's models of several sessions: the
sessions run one after the other. See [`ParallelSessions`](@ref) for the other choice.
"""
struct SerialSessions end

"""
    ParallelSessions()

Given as `parallelization` to an inference backend's model of several sessions, it spreads
the sessions over the threads Julia was started with, as `Threads.@threads` does. What the
model then needs, which automatic differentiation packages work with it and how much faster
it is are described in the documentation of each inference backend.
"""
struct ParallelSessions end
