## Preparing the parts of a full model ##

"""
    prepare_full_model(sessions_info::MultipleSessionsInfo, parameters_model;
                       downstream_model=NoDownstreamModel(), fixed_parameters=(;))

Prepare the parts of a full model once, before an inference backend makes its model of
them, and return them in a `NamedTuple` with `sessions_info`, `parameters_model` and
`downstream_model`. Useful for an inference backend, whose full model calls it, so that what
doesn't change between the evaluations of the model is worked out once.

The parameter model gives the parameters of the cognitive model and those of the environment
model, whose names start with `environment__`, as in `environment__reward_probability`. Its
[`ParametersModelOutput`](@ref) splits them with [`split_parameters_of_models`](@ref), and
the full model gives the environment model its own without the prefix. A parameter model can
be given as a tuple of parameter models, or a `NamedTuple` of them, which is made into a
[`CompositeParameters`](@ref) of them by [`as_parameters_model`](@ref), with each part of a
`NamedTuple` under its name. It checks that the parameter model and the downstream model are
of the right kind, and that no parameter of the cognitive model has a name that starts with
`environment__`. The values in `fixed_parameters`, such as `(; initial_value = 0.3,
environment__reward_probability = 0.7)`, are given to every session for the parameters they
name: the parameter model is combined with them in a [`CompositeParameters`](@ref), so a
parameter is either fixed or given by the parameter model. It checks the fixed parameters,
and those that the parameter model gives when [`CognitiveModeling.parameter_names`](@ref)
knows them, against those of the cognitive model and of the environment model: a parameter
that isn't in the attributes of either is an error, and so is one in their attributes which
is neither given nor has a default value, unless it is a parameter of an environment that no
session runs. It prepares the parameter model for the sessions with
[`CognitiveModeling.prepare_parameters_model`](@ref). When the parameter model estimates a
parameter of the environment, every session with an environment includes it in the returned
`sessions_info`. It warns when the sessions save anything and there is no downstream model
to use what they save.
"""
function prepare_full_model(
    sessions_info::MultipleSessionsInfo,
    parameters_model;
    downstream_model=NoDownstreamModel(),
    fixed_parameters::NamedTuple=(;),
)

    #A tuple or a NamedTuple of parameter models is made into a composite of them
    parameters_model = as_parameters_model(parameters_model)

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

    #When the environment's parameters are sampled, every session runs its environment, so that its observations inform them
    sessions_info = include_environments_if_estimated(parameters_model, sessions_info)

    #Check the parameters that the parameter model gives against those of the models. An environment that no session runs doesn't need its parameters
    first_session = first(sessions_info.sessions)
    check_given_parameters(
        parameters_model,
        first_session.cognitive_model,
        first_session.environment,
        any(session -> session.includes_environment, sessions_info.sessions),
    )

    #Saving adds a cost to every evaluation of a model, which nothing in it uses without a downstream model
    warn_if_saving_without_downstream_model(sessions_info, downstream_model)

    #Prepare the parameter model for the sessions
    return (;
        sessions_info,
        parameters_model=prepare_parameters_model(parameters_model, sessions_info),
        downstream_model,
    )
end

#The trajectories are read after a fit with sampled_session_trajectories instead, from sessions that save nothing
"""
    warn_if_saving_without_downstream_model(sessions_info, downstream_model)

Warn when a session in `sessions_info` saves anything and `downstream_model` is
[`NoDownstreamModel`](@ref). Used by [`prepare_full_model`](@ref).
"""
function warn_if_saving_without_downstream_model(
    sessions_info::MultipleSessionsInfo, downstream_model
)
    downstream_model isa NoDownstreamModel || return nothing
    sessions_save_anything(sessions_info) || return nothing
    @warn "The sessions save trajectories, which adds a cost to each gradient, but there is no downstream model to use them. A fit is fastest with sessions that save nothing, and sampled_session_trajectories(model, chain; save_cognitive_trajectories, save_environment_trajectories) then gives the trajectories of every sample afterwards."
    return nothing
end

"""
    with_fixed_parameters(parameters_model, fixed_parameters, cognitive_model, environment)

Return `parameters_model`, a parameter model, combined with the values in
`fixed_parameters`, which every session gets for the parameters they name: a
[`CompositeParameters`](@ref) of its parts, which keep their names, and a
[`FixedParameters`](@ref) without a name, or `parameters_model` itself when no values are
fixed. It is an error when a fixed parameter isn't in the attributes of `cognitive_model`,
or, with the prefix `environment__`, in those of `environment`, as
[`check_parameters_of_models`](@ref) checks, and when `parameters_model` gives it too, which
is checked here when [`parameter_names`](@ref) knows its parameters, and when the full model
runs otherwise. Used by [`prepare_full_model`](@ref).
"""
function with_fixed_parameters(
    parameters_model, fixed_parameters::NamedTuple, cognitive_model, environment
)
    isempty(fixed_parameters) && return parameters_model

    #A fixed parameter must be one of the cognitive model, or, with the prefix of the environment's parameters, one of the environment model
    check_parameters_of_models(
        keys(fixed_parameters), cognitive_model, environment, "fixed_parameters fixes"
    )

    #A parameter is either fixed or given by the parameter model
    given_names = parameter_names(parameters_model)
    if given_names !== nothing
        shared_names = Tuple(name for name in keys(fixed_parameters) if name in given_names)
        if !isempty(shared_names)
            throw(
                ArgumentError(
                    "fixed_parameters fixes the parameters $shared_names, which the parameter model, a $(nameof(typeof(parameters_model))), gives too. A parameter is either fixed or given by the parameter model.",
                ),
            )
        end
    end

    #Without parameters of its own, the fixed values are all there is. Otherwise they join the model, or the parts of a composite, which keep their names
    parameters_model isa NoParameters && return FixedParameters(fixed_parameters)
    return add_part_without_name(parameters_model, FixedParameters(fixed_parameters))
end

"""
    check_parameters_of_models(names, cognitive_model, environment, what_gives_them)

Throw an informative error if a name in `names`, the names of parameters that the sessions
of a full model are given, isn't one in the attributes of `cognitive_model`, from
[`get_attribute_names`](@ref), with those of its submodels, or the name of one in those of
`environment`, the environment model, after the prefix `environment__`, as
[`environment_parameter_name`](@ref) gives it. For sessions without an environment, where
`environment` is `NoEnvironment()`, a name with the prefix is an error. The error begins
with `what_gives_them`, as in `"fixed_parameters fixes"`, lists the parameters of the
models, those of the environment with the prefix, and says what the prefix is when a name is
that of a parameter of the environment without it. Used by [`with_fixed_parameters`](@ref)
and [`check_given_parameters`](@ref).
"""
function check_parameters_of_models(
    names, cognitive_model::AbstractTimestepModel, environment, what_gives_them::String
)
    cognitive_names = get_attribute_names(cognitive_model).parameters
    environment_names = names_of_environment_parameters(environment)

    #A parameter of an environment, when the sessions have none
    if environment isa NoEnvironment
        names_for_environment = Tuple(
            name for name in names if is_environment_parameter_name(name)
        )
        if !isempty(names_for_environment)
            throw(
                ArgumentError(
                    "$what_gives_them the parameters $names_for_environment, whose names start with $ENVIRONMENT_PARAMETER_PREFIX, which marks the parameters of the environment model, but the sessions have no environment model.",
                ),
            )
        end
    end

    #Every name must be that of a parameter of one of the models
    unknown_names = Tuple(
        name for name in names if !(name in cognitive_names) && !(name in environment_names)
    )
    isempty(unknown_names) && return nothing
    parameters_of_models = if environment isa NoEnvironment
        "which aren't in the attributes of $(describe_model(cognitive_model)). Its attributes have the parameters $cognitive_names."
    else
        "which aren't in the attributes of $(describe_model(cognitive_model)) or of $(describe_model(environment)). The cognitive model has the parameters $cognitive_names, and the environment model the parameters $environment_names, whose names start with $ENVIRONMENT_PARAMETER_PREFIX."
    end

    #A parameter of the environment, without the prefix
    without_prefix = Tuple(
        name for
        name in unknown_names if environment_parameter_name(name) in environment_names
    )
    prefix_missing = if isempty(without_prefix)
        ""
    else
        " A parameter of the environment model is named with the prefix $ENVIRONMENT_PARAMETER_PREFIX, as in $(environment_parameter_name(first(without_prefix)))."
    end
    return throw(
        ArgumentError(
            "$what_gives_them the parameters $unknown_names, $parameters_of_models$prefix_missing",
        ),
    )
end

"""
    names_of_environment_parameters(environment)

Return the names of the parameters of `environment`, the environment model of the sessions
of a full model, as its parameter model gives them: each name in its attributes, from
[`get_attribute_names`](@ref), with those of its submodels, after the prefix
`environment__`, as [`environment_parameter_name`](@ref) gives it. Sessions without an
environment, where `environment` is `NoEnvironment()`, have none. Used by
[`check_parameters_of_models`](@ref) and [`check_given_parameters`](@ref).
"""
function names_of_environment_parameters(environment::AbstractTimestepModel)
    return map(environment_parameter_name, get_attribute_names(environment).parameters)
end
names_of_environment_parameters(::NoEnvironment) = ()

"""
    check_no_environment_prefix(cognitive_model)

Throw an informative error if a parameter of `cognitive_model`, from
[`get_attribute_names`](@ref), with those of its submodels, has a name that starts with the
prefix `environment__`, which marks the parameters of the environment model in a full model,
as [`is_environment_parameter_name`](@ref) says. Used by [`prepare_full_model`](@ref).
"""
function check_no_environment_prefix(cognitive_model::AbstractTimestepModel)
    names_with_prefix = Tuple(
        name for name in get_attribute_names(cognitive_model).parameters if
        is_environment_parameter_name(name)
    )
    isempty(names_with_prefix) && return nothing
    return throw(
        ArgumentError(
            "$(uppercasefirst(describe_model(cognitive_model))) has the parameters $names_with_prefix, whose names start with $ENVIRONMENT_PARAMETER_PREFIX, which marks the parameters of the environment model in a full model. Give them other names.",
        ),
    )
end

"""
    check_is_parameters_model(parameters_model)
    check_is_downstream_model(downstream_model)

Throw an informative error if `parameters_model` isn't a subtype of
[`AbstractParametersModel`](@ref), such as the priors on their own, or if
`downstream_model` isn't a subtype of [`AbstractDownstreamModel`](@ref). Used by
[`prepare_full_model`](@ref).
"""
check_is_parameters_model(::AbstractParametersModel) = nothing
function check_is_parameters_model(parameters_model)
    return throw(
        ArgumentError(
            "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it has type $(typeof(parameters_model)).",
        ),
    )
end
check_is_downstream_model(::AbstractDownstreamModel) = nothing
function check_is_downstream_model(downstream_model)
    return throw(
        ArgumentError(
            "The downstream model must be a subtype of AbstractDownstreamModel, or NoDownstreamModel() for none, but it has type $(typeof(downstream_model)).",
        ),
    )
end

"""
    check_given_parameters(parameters_model, cognitive_model, environment, environment_runs)

Throw an informative error if `parameters_model`, a parameter model, gives a parameter that
isn't in the attributes of `cognitive_model` or, with the prefix `environment__`, of
`environment`, the environment model, as [`check_parameters_of_models`](@ref) checks, or if
it doesn't give one in the attributes of `cognitive_model` that has no default value in
[`default_parameters`](@ref) of the model or of its submodels, or, when `environment_runs`
is `true`, one of `environment` that has none. For sessions without an environment,
`environment` is `NoEnvironment()`. Nothing is checked when [`parameter_names`](@ref)
doesn't know the parameters. Used by [`prepare_full_model`](@ref).
"""
function check_given_parameters(
    parameters_model::AbstractParametersModel,
    cognitive_model::AbstractTimestepModel,
    environment,
    environment_runs::Bool,
)
    given_names = parameter_names(parameters_model)
    given_names === nothing && return nothing

    #Every parameter that is given must be one of the cognitive model or of the environment model
    check_parameters_of_models(
        given_names,
        cognitive_model,
        environment,
        "The parameter model, a $(nameof(typeof(parameters_model))), gives",
    )

    #Every parameter of the cognitive model must be given, or have a default value, and so must those of the environment model when it runs
    check_given_or_default(parameters_model, given_names, cognitive_model, identity)
    if environment_runs
        check_given_or_default(
            parameters_model, given_names, environment, environment_parameter_name
        )
    end
    return nothing
end

"""
    check_given_or_default(parameters_model, given_names, model, name_in_full_model)

Throw an informative error if a parameter in the attributes of `model`, a cognitive model or
an environment model, from [`get_attribute_names`](@ref), with those of its submodels, isn't
in `given_names`, the parameters that `parameters_model` gives, under the name that
`name_in_full_model` gives it, and has no default value in [`default_parameters`](@ref) of
the model or of its submodels. The names of the environment's parameters are given with
[`environment_parameter_name`](@ref). Used by [`check_given_parameters`](@ref).
"""
function check_given_or_default(
    parameters_model, given_names, model::AbstractTimestepModel, name_in_full_model
)
    default_names = keys(collected_default_parameters(model))
    missing_names = Tuple(
        name_in_full_model(name) for name in get_attribute_names(model).parameters if
        !(name_in_full_model(name) in given_names) && !(name in default_names)
    )
    isempty(missing_names) && return nothing
    return throw(
        ArgumentError(
            "The parameter model, a $(nameof(typeof(parameters_model))), doesn't give the parameters $missing_names of $(describe_model(model)), which have no default values.",
        ),
    )
end
