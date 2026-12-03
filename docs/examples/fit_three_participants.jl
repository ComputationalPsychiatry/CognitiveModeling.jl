#A small example of fitting a cognitive model to several participants with Turing.jl, and plotting the results with Makie.
#It runs in the docs environment. Run it line by line, or as a whole from the root of the repository with
#   julia --project=docs docs/examples/fit_three_participants.jl

using CognitiveModeling
using Turing
using CairoMakie
import Turing.FlexiChains.Makie as FM

## The cognitive model ##

#A Rescorla-Wagner model which predicts the next outcome, with Gaussian noise on its prediction
struct PredictingRescorlaWagner <: AbstractCognitiveModel end

#The expected value starts at a parameter, which is 0 unless it is given
function CognitiveModeling.initialize_state(
    model::PredictingRescorlaWagner, context::InitializationContext
)
    return (; expected_value=context.parameters.initial_value)
end

function CognitiveModeling.timestep_model(
    model::PredictingRescorlaWagner, context::ModelContext
)

    ## Unpack the context ##
    #The outcome observed on the previous trial, which is BeforeFirstTimestep() on the first
    r = context.input.outcome
    #Expected value from the previous state
    V₋₁ = context.previous_state.expected_value
    #Learning rate and noise parameters
    α = context.parameters.learning_rate
    σ = context.parameters.noise

    ## Update state ##
    #Learn from the prediction error, when there is an outcome to learn from
    Vₜ = r isa AbstractNoValue ? V₋₁ : V₋₁ + α * (r - V₋₁)

    ## Predict ##
    #The prediction of the next outcome is the expected value, with Gaussian noise
    return ModelOutput((; prediction=Normal(Vₜ, σ)), (; expected_value=Vₜ))
end

function CognitiveModeling.attribute_names(model::PredictingRescorlaWagner)
    return ModelAttributes(;
        parameters=(:learning_rate, :noise, :initial_value),
        states=:expected_value,
        inputs=:outcome,
        outputs=:prediction,
    )
end

function CognitiveModeling.default_parameters(model::PredictingRescorlaWagner)
    return (; initial_value=0.0)
end

## The data ##

#Three participants with five trials each. On each trial, the participant predicts the outcome,
#and then sees it. The data was simulated with learning rates of 0.2, 0.5 and 0.8, and a noise of 0.1.
#A DataFrame works the same way after Tables.columntable(dataframe)
data = (;
    participant=[
        "P1",
        "P1",
        "P1",
        "P1",
        "P1",
        "P2",
        "P2",
        "P2",
        "P2",
        "P2",
        "P3",
        "P3",
        "P3",
        "P3",
        "P3",
    ],
    prediction=[
        -0.07,
        0.34,
        0.43,
        0.36,
        0.58,
        -0.16,
        0.09,
        0.42,
        0.66,
        0.23,
        -0.07,
        0.76,
        0.07,
        -0.02,
        0.86,
    ],
    outcome=[1.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0, 1.0, 0.0, 1.0, 1.0, 0.0, 0.0, 1.0, 0.0],
)

#One session for each participant. The participant acts before seeing the outcome, so the agent starts each trial
sessions_info = MultipleSessionsInfo(
    PredictingRescorlaWagner(),
    data;
    observation_columns=:outcome,
    action_columns=:prediction,
    session_columns=:participant,
    who_starts=AgentStarts(),
)

## The Turing model ##

#Each participant has their own parameters, all from the same priors. The initial value isn't fitted, so it takes its default.
#The parameters are named after the parameters model's names, under cognitive_parameters_model, so the learning rate of the
#third participant is cognitive_parameters_model.learning_rate.sessions[3]
cognitive_parameters_model = IndependentParameters((;
    learning_rate=Beta(2, 2), noise=LogNormal(-2, 1)
))

model = full_model(TuringBackend(), sessions_info, cognitive_parameters_model)

## Fitting ##

chain = sample(model, NUTS(), 1000)

## The results ##

#The model was fitted without saving the expected values, which is fastest. sampled_session_trajectories reruns it on every sample
#with sessions that save them, and gives a chain with the expected values of each participant, named after them, as
#P1.expected_value. sampled_session_parameters gives the parameters of each participant the same way, as P1.learning_rate
session_trajectories = sampled_session_trajectories(
    model, chain; save_cognitive_trajectories=SaveTrajectories(; states=:expected_value)
)
session_parameters = sampled_session_parameters(model, chain)

#The participants, as the first part of those names
participants = Symbol.(sessions_info.session_ids)

#The fitted parameters of each participant, as averages over the samples
for participant in participants
    learning_rate = mean(session_parameters[@varname($participant.learning_rate)])
    noise = mean(session_parameters[@varname($participant.noise)])
    println(
        participant,
        ": learning rate ",
        round(learning_rate; digits=2),
        ", noise ",
        round(noise; digits=2),
    )
end

## Plots ##

#Trace and density of every parameter, to check the sampling
Makie.plot(chain)

#The learning rates of the participants side by side, with their medians and intervals
FM.forestplot(chain, @varname(cognitive_parameters_model.learning_rate.sessions))

#The same as densities
FM.ridgeline(chain, @varname(cognitive_parameters_model.learning_rate.sessions))

#The learning rates again, named after the participants
FM.forestplot(
    session_parameters,
    [@varname($participant.learning_rate) for participant in participants],
)

#The expected values of the first participant over the trials. The first is from before the first trial
FM.forestplot(session_trajectories, @varname(P1.expected_value))

#The expected value of each participant over the trials, with the median and a 90 % interval over the samples, against their predictions and the outcomes
figure = Figure(; size=(900, 330))
for (i, participant) in enumerate(participants)
    axis = Axis(
        figure[1, i];
        title=string(participant),
        xlabel="Trial",
        ylabel=i == 1 ? "Expected value" : "",
    )

    #The expected values with a row for each sample and a column for each trial, starting with trial 0, before the first
    expected_values = stack(
        vec(session_trajectories[@varname($participant.expected_value)]); dims=1
    )
    timesteps = 0:5
    band!(
        axis,
        timesteps,
        [quantile(column, 0.05) for column in eachcol(expected_values)],
        [quantile(column, 0.95) for column in eachcol(expected_values)];
        color=(:steelblue, 0.3),
    )
    lines!(
        axis,
        timesteps,
        [median(column) for column in eachcol(expected_values)];
        color=:steelblue,
        label="Expected value",
    )

    #The data of the participant
    session = sessions_info.sessions[i]
    scatter!(axis, 1:5, session.actions.prediction; color=:black, label="Prediction")
    scatter!(
        axis,
        1:5,
        session.observations.outcome;
        color=:orange,
        marker=:diamond,
        label="Outcome",
    )
end
Legend(figure[2, :], content(figure[1, 1]); orientation=:horizontal, framevisible=false)
figure
