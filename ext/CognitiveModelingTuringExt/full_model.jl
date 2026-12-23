### THE FULL MODEL, MADE FROM ITS PARTS ###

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

    #Prepare the parts once, as every inference backend does: the parameter model for the sessions, with the values that are fixed, and the sessions with their environment running when its parameters are sampled
    prepared = prepare_full_model(
        sessions_info, parameters_model; downstream_model, fixed_parameters
    )
    return CognitiveModeling.turing_full_model(
        prepared.sessions_info,
        prepared.parameters_model;
        prepared_downstream_model=prepared.downstream_model,
        parallelization,
        unprepared_parameters_model=prepared.unprepared_parameters_model,
        unprepared_downstream_model=prepared.unprepared_downstream_model,
    )
end
