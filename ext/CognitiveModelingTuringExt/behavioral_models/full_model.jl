### MODEL OF THE FULL MODEL ###

#The Turing.jl model of a full model, from the parts that full_model prepared, outside this model's body, with the variables of the parameter model under parameters_model and those of the downstream model under downstream_model. Its docstring is in the package, beside full_model
Turing.@model function CognitiveModeling.turing_full_model(
    sessions_info::MultipleSessionsInfo,
    parameters_model;
    downstream_model=NoDownstreamModel(),
    parallelization=SerialSessions(),
)

    #Give or sample the parameters of every session, for the cognitive model and for the environment, with the variables under parameters_model
    parameters ~ to_submodel(
        prefix(
            turing_parameters_model(parameters_model, sessions_info),
            @varname(parameters_model),
        ),
        false,
    )

    #Split them into the cognitive model's and the environment's, whose names start with environment__, which is decided when the model is compiled
    parameters_of_models = split_parameters_of_models(parameters)
    cognitive_parameters = parameters_of_models.cognitive_parameters
    environment_parameters = parameters_of_models.environment_parameters

    #Run all behavioral sessions
    sessions_result ~ to_submodel(
        turing_multiple_behavioral_sessions(
            sessions_info, cognitive_parameters, environment_parameters, parallelization
        ),
        false,
    )

    #The sessions return the parameters they were given too, which are those above
    saved_trajectories = sessions_result.saved_trajectories

    #A draw whose parameters turned invalid in a session, or whose stopping criterion ended a session while its data continues, has a log density of -Inf already, so the downstream model doesn't run on the trajectories that ended early. Its variables then don't exist for that draw, and a sampler takes the variables of the model from one draw from the prior, so sampling can fail to start when the downstream model has variables of its own, as the docstring describes
    if !parameters_valid_in_every_session(saved_trajectories)
        return (;
            cognitive_parameters,
            environment_parameters,
            saved_trajectories,
            downstream_values=nothing,
        )
    end

    #Do the optional downstream model, with its variables under downstream_model
    downstream_values ~ to_submodel(
        prefix(
            turing_downstream_model(
                downstream_model, saved_trajectories, cognitive_parameters, sessions_info
            ),
            @varname(downstream_model),
        ),
        false,
    )

    return (;
        cognitive_parameters, environment_parameters, saved_trajectories, downstream_values
    )
end
