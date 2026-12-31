### PREPARING THE PARTS OF A FULL MODEL ###

"""
    prepare_full_model(sessions_info::MultipleSessionsInfo, parameters_model;
                       downstream_model=NoDownstreamModel(), fixed_parameters=(;))

Prepare the parts of a full model once, before an inference backend makes its model of them,
and return them as a [`PreparedFullModel`](@ref): the sessions without their table, the
parameter model and the downstream model prepared for the sessions, and the two models as
they were before, which [`prepare_full_model_again`](@ref) prepares for the sessions of a
new table. Useful for an inference backend, whose full model takes what it returns, so that
what doesn't change between the evaluations of the model is worked out once, and the table
is read here and nowhere after.

The parameter model gives the parameters of the cognitive model and those of the environment
model, whose names start with `environment__`, as in `environment__reward_probability`. Its
[`ParametersModelOutput`](@ref) splits them with [`split_parameters_of_models`](@ref), and
the full model gives the environment model its own without the prefix. A parameter model can
be given as a tuple of parameter models, or a `NamedTuple` of them, which is made into a
[`CompositeParameters`](@ref) of them by [`as_parameters_model`](@ref), with each part of a
`NamedTuple` under its name. A downstream model can be given as a `NamedTuple` of downstream
models, which is made into a [`CompositeDownstreamModel`](@ref) of them by
[`as_downstream_model`](@ref), with each part under its name. It checks that the parameter
model and the downstream model are of the right kind, and that no parameter of the cognitive
model has a name that starts with `environment__`. The values in `fixed_parameters`, such as
`(; initial_value = 0.3, environment__reward_probability = 0.7)`, are given to every session
for the parameters they name: the parameter model is combined with them in a
[`CompositeParameters`](@ref), so a parameter is either fixed or given by the parameter
model. It checks the fixed parameters, and those that the parameter model gives when
[`CognitiveModeling.parameter_names`](@ref) knows them, against those of the cognitive model
and of the environment model: a parameter that isn't in the attributes of either is an
error, and so is one in their attributes which is neither given nor has a default value,
unless it is a parameter of an environment that no session runs. It prepares the parameter
model for the sessions with [`CognitiveModeling.prepare_parameters_model`](@ref), and the
downstream model with [`CognitiveModeling.prepare_downstream_model`](@ref). The sessions
that the parameter model leaves out, from [`sessions_to_leave_out`](@ref), aren't among the
returned sessions, such as those without a predictor of a
[`HierarchicalRegressionParameters`](@ref) whose `drop_missing_predictor_rows` is `true` or
`nothing`. When the parameter model estimates a parameter of the environment, every session
with an environment includes it in the returned sessions, which also save the trajectories
that the downstream model reads, from [`CognitiveModeling.trajectories_to_save`](@ref), with
a warning when they weren't made to save them, and include their environment when its
trajectories are among them. It warns when the sessions save anything and there is no
downstream model to use what they save.
"""
function prepare_full_model(
    sessions_info::MultipleSessionsInfo,
    parameters_model;
    downstream_model=NoDownstreamModel(),
    fixed_parameters::NamedTuple=(;),
)

    #A tuple or a NamedTuple of parameter models is made into a composite of them, and so is a NamedTuple of downstream models
    parameters_model = as_parameters_model(parameters_model)
    downstream_model = as_downstream_model(downstream_model)

    #Check that each part is of the right kind
    check_is_parameters_model(parameters_model)
    check_is_downstream_model(downstream_model)

    #The names of the environment's parameters start with a prefix, which the names of the cognitive model's parameters can't start with
    first_session = first(sessions_info.sessions)
    check_no_environment_prefix(first_session.cognitive_model)

    #Combine the parameter model with the values that are fixed, which every session then gets next to the parameters the model gives
    parameters_model = with_fixed_parameters(
        parameters_model,
        fixed_parameters,
        first_session.cognitive_model,
        first_session.environment,
    )

    #The sessions that the parameter model can't give parameters are left out, before anything is prepared for them
    sessions_info = without_sessions_left_out(parameters_model, sessions_info)

    #When the environment's parameters are sampled, every session runs its environment, so that its observations inform them
    sessions_info = include_environments_if_estimated(parameters_model, sessions_info)

    #Saving adds a cost to every evaluation of a model, which nothing in it uses without a downstream model
    warn_if_saving_without_downstream_model(sessions_info, downstream_model)

    #The sessions save the trajectories that the downstream model reads, beside what they save already, and run their environment when its trajectories are among them
    sessions_info = with_trajectories_of_downstream_model(sessions_info, downstream_model)

    #Check the parameters that the parameter model gives against those of the models. An environment that no session runs doesn't need its parameters
    first_session = first(sessions_info.sessions)
    check_given_parameters(
        parameters_model,
        first_session.cognitive_model,
        first_session.environment,
        any(session -> session.includes_environment, sessions_info.sessions),
    )

    #Prepare the two models for the sessions, which read what they need from the table here, and keep them as they were before too, so that they can be prepared again when the sessions get a new table. The sessions are kept without the table
    return PreparedFullModel(
        sessions_info,
        prepare_parameters_model(parameters_model, sessions_info),
        prepare_downstream_model(downstream_model, sessions_info),
        parameters_model,
        downstream_model,
    )
end
