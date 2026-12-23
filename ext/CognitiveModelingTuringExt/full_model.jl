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

    #Prepare the parts once, as every inference backend does: the parameter model and the downstream model for the sessions, with the values that are fixed and what they read from the table, and the sessions with their environment running when its parameters are sampled
    prepared_full_model = prepare_full_model(
        sessions_info, parameters_model; downstream_model, fixed_parameters
    )
    return CognitiveModeling.turing_full_model(prepared_full_model; parallelization)
end
