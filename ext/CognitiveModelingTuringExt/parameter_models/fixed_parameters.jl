### THE SAME GIVEN VALUES FOR EVERY SESSION ###

#The same given values for every session
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::FixedParameters, sessions_info::MultipleSessionsInfo
)
    return ParametersModelOutput(
        map(value -> fill(value, n_sessions(sessions_info)), parameters_model.parameters)
    )
end
