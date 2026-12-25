#The Turing.jl part of the code that the test suites share: the Turing.jl methods of the models which sample something of
#their own, with ~ instead of from a random number generator. It loads with Turing.jl. The distributions of
#Distributions.jl, which Turing.jl scores, are in the extension that loads with Distributions.jl
module CommonTestFunctionalityTuringExt

using CognitiveModeling
using CommonTestFunctionality
using Turing

### THE MODELS WHICH SAMPLE SOMETHING OF THEIR OWN ###
#The noise of each timestep, named timesteps[t].noise in a session
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::Union{SamplingWithinTimestep,EveryFeature}, context::ModelContext
)
    noise ~ CommonTestFunctionality.normal(
        model.distributions, 0.0, context.parameters.update_noise
    )
    return CommonTestFunctionality.update_with_noise(model, context, noise)
end

#The offset of where the expected reward starts, named initial_state.initial_offset in a session
Turing.@model function CognitiveModeling.turing_initialize_state(
    model::Union{SampledInitialState,EveryFeature}, context::InitializationContext
)
    initial_offset ~ CommonTestFunctionality.normal(
        model.distributions, 0.0, context.parameters.initial_noise
    )
    state = CognitiveModeling.initialize_state(model, context)
    return merge(state, (; expected_reward=state.expected_reward + initial_offset))
end

#The drift of each timestep, named timesteps[t].environment.drift in a session
Turing.@model function CognitiveModeling.turing_timestep_model(
    environment::Union{SamplingWithinTimestepEnvironment,EveryFeatureEnvironment},
    context::ModelContext,
)
    drift ~ CommonTestFunctionality.normal(
        environment.distributions, 0.0, context.parameters.drift_noise
    )
    return CommonTestFunctionality.update_with_drift(environment, context, drift)
end

end
