### MODEL OF THE FULL MODEL ###

#The Turing.jl model of a full model, from the parts that full_model prepared, outside this model's body, with the variables of the parameter model under parameters_model and those of the downstream model under downstream_model. Turing.jl doesn't sample a model that is conditioned on a variable whose name starts with the name of one of its arguments, so no argument has one of those two names. Its docstring is in the package, beside full_model
#The prepared parts are one argument, which also keeps the parameter model and the downstream model as they were before they were prepared. The body doesn't read those: condition_sessions prepares them again when the sessions get another table
Turing.@model function CognitiveModeling.turing_full_model(
    prepared_full_model::PreparedFullModel; parallelization=SerialSessions()
)
    #The sessions, without the table they were split from, and the two models with what they read from it
    sessions_info = prepared_full_model.sessions_info
    prepared_parameters_model = prepared_full_model.parameters_model
    prepared_downstream_model = prepared_full_model.downstream_model

    #Give or sample the parameters of every session, for the cognitive model and for the environment, with the variables under parameters_model
    parameters_model_output ~ to_submodel(
        prefix(
            turing_parameters_model(prepared_parameters_model, sessions_info),
            @varname(parameters_model),
        ),
        false,
    )

    #The parameter model gives a ParametersModelOutput, which has the parameters of the cognitive model and those of the environment apart, with a value of each for every session, and what else it computed, and which the full model returns
    check_is_parameters_model_output(parameters_model_output, prepared_parameters_model)
    check_values_for_every_session(parameters_model_output, n_sessions(sessions_info))
    cognitive_parameters = parameters_model_output.cognitive_parameters
    environment_parameters = parameters_model_output.environment_parameters

    #Run all behavioral sessions
    sessions_result ~ to_submodel(
        turing_multiple_behavioral_sessions(
            sessions_info, cognitive_parameters, environment_parameters, parallelization
        ),
        false,
    )

    #The sessions return the parameters they were given too, which are those above
    saved_trajectories = sessions_result.saved_trajectories

    #A sample whose parameters turned invalid in a session, or whose stopping criterion ended a session while its data continues, has a log density of -Inf already, so the downstream model doesn't run on the trajectories that ended early. Its variables then don't exist for that sample, and a sampler takes the variables of the model from one sample from the prior, so sampling can fail to start when the downstream model has variables of its own, as the docstring describes
    if !parameters_valid_in_every_session(saved_trajectories)
        return (; parameters_model_output, saved_trajectories, downstream_values=nothing)
    end

    #Do the optional downstream model, with its variables under downstream_model
    downstream_values ~ to_submodel(
        prefix(
            turing_downstream_model(
                prepared_downstream_model,
                sessions_info,
                parameters_model_output,
                saved_trajectories,
            ),
            @varname(downstream_model),
        ),
        false,
    )

    return (; parameters_model_output, saved_trajectories, downstream_values)
end

#Creates the Turing model for fitting a cognitive model to several sessions, after preparing its parts once, which warns when the sessions save trajectories that no downstream model uses
#The preparation is done here, when the model is made, and not in the model, whose body is differentiated and runs on every evaluation: a warning holds a try block, which Mooncake can't differentiate
function CognitiveModeling.full_model(
    ::TuringBackend,
    sessions_info::MultipleSessionsInfo,
    parameters_model;
    downstream_model=NoDownstreamModel(),
    fixed_parameters::NamedTuple=(;),
    parallelization=SerialSessions(),
)

    #Prepare the parts once, as every inference backend does: the parameter model and the downstream model for the sessions, with the values that are fixed and what they read from the table, and the sessions with their environment running when its parameters are sampled
    prepared_full_model = prepare_full_model(
        sessions_info, parameters_model; downstream_model, fixed_parameters
    )
    return CognitiveModeling.turing_full_model(prepared_full_model; parallelization)
end
