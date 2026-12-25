# # Predicting for other data
#
# A fitted model can say what it expects for data that it wasn't fitted to: the same
# sessions under another treatment, sessions that are yet to be run, or participants that
# it has never seen. The steps are the same every time. The model is fitted to the table of
# the data, [`condition_sessions`](@ref) gives a copy of the model for another table, and
# the chain of the fit is read with the copy. This page fits a regression on the learning
# rate of a model, and predicts with it in each of those ways.

using CognitiveModeling
using CognitiveModeling: Regression
using LogExpFunctions: logistic
using Random: Xoshiro
using StatsModels: @formula
using Statistics: mean, quantile
using Turing

# ## The model and the data
#
# The Rescorla-Wagner model learns the expected reward of an option from the rewards it
# gets, and chooses the option with a probability that grows with its expected reward:

struct RescorlaWagner <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(
    model::RescorlaWagner, context::InitializationContext
)
    return (; expected_reward=0.5)
end

function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)
    #The expected reward before this timestep, and after its reward
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)

    #The higher the expected reward, the more likely the option is chosen
    Pₜ = BernoulliLogit(context.parameters.inverse_temperature * (Vₜ - 0.5))
    return ModelOutput((; choice=Pₜ), (; expected_reward=Vₜ))
end

function CognitiveModeling.attribute_names(model::RescorlaWagner)
    return ModelAttributes(;
        parameters=(:learning_rate, :inverse_temperature),
        states=:expected_reward,
        inputs=:reward,
        outputs=:choice,
    )
end

# Thirty participants each do the task twice, once after a placebo and once after a drug,
# in sessions of 50 timesteps. On the scale of its logit, the learning rate of a session
# falls by 1 with the drug, and each participant differs from the others by a deviation of
# their own, in both of their sessions. The rewards of a session are in the data, a reward
# on about seven of ten timesteps:

rng = Xoshiro(11)
participants = ["P$number" for number in 1:30]
deviations = 0.7 .* randn(rng, 30)

function simulate_rows(participant, treatment, deviation, rng)
    learning_rate = logistic(-0.5 - 1.0 * (treatment == "drug") + deviation)
    rewards = float.(rand(rng, 50) .< 0.7)
    simulated = simulate_session(
        RescorlaWagner(),
        FixedObservationsEnvironment((; reward=rewards));
        who_starts=EnvironmentStarts(),
        n_steps=50,
        cognitive_parameters=(; learning_rate, inverse_temperature=5.0),
        environment_parameters=(;),
        action_map=NameMap(),
        save_cognitive_trajectories=SaveTrajectories(;
            outputs=:choice, save_initial_timestep=false
        ),
        rng,
    )
    return (;
        session=fill("$(participant)_$treatment", 50),
        participant=fill(participant, 50),
        treatment=fill(treatment, 50),
        reward=rewards,
        choice=[action.choice for action in simulated.actions],
    )
end

#The rows of several sessions as one table
function table_of(rows_of_sessions)
    columns = keys(first(rows_of_sessions))
    return NamedTuple{columns}(
        map(column -> reduce(vcat, getproperty.(rows_of_sessions, column)), columns)
    )
end

table = table_of([
    simulate_rows(participant, treatment, deviation, rng) for
    (participant, deviation) in zip(participants, deviations) for
    treatment in ("placebo", "drug")
])

# The learning rate of a session is a regression on its treatment, with a varying intercept
# for its participant, as the tutorial on regressions on parameters describes:

sessions_info = MultipleSessionsInfo(
    RescorlaWagner(),
    table;
    observation_columns=:reward,
    action_columns=:choice,
    session_columns=:session,
    who_starts=EnvironmentStarts(),
)
parameters_model = HierarchicalRegressionParameters(
    Regression(
        @formula(learning_rate ~ 1 + treatment + (1 | participant));
        categorical_predictors=CategoricalPredictor(:treatment; reference_level="placebo"),
        transformation=logistic,
    ),
    Regression(@formula(inverse_temperature ~ 1); transformation=exp);
    default_priors=DefaultRegressionPriors(;
        intercept=Normal(0, 1.5),
        categorical_predictor=Normal(0, 1),
        varying_intercept=Exponential(1),
    ),
)
model = full_model(TuringBackend(), sessions_info, parameters_model)
chain = sample(Xoshiro(1), model, NUTS(), 300; progress=false)

# ## Other values of the predictors
#
# What would the learning rates have been if every session had been after the drug? The
# table of that question is the table of the data with another column of treatments.
# [`condition_sessions`](@ref) reads it with the settings that read the data, and returns a
# copy of the model with its sessions:

everyone_on_drug = merge(table, (; treatment=fill("drug", length(table.treatment))))
model_on_drug = condition_sessions(model, everyone_on_drug);

# The copy has the variables of the model, so the chain of the fit has a value for each,
# and [`sampled_session_parameters`](@ref) gives the learning rate of every session for
# every sample, with the drug. The same with a placebo for everyone shows what the drug
# changes for these participants:

function mean_learning_rate(model_of_table, chain)
    parameters = sampled_session_parameters(model_of_table, chain)
    sessions = Symbol.(unique(table.session))
    return mean(mean(parameters[@varname($session.learning_rate)]) for session in sessions)
end
everyone_on_placebo = merge(table, (; treatment=fill("placebo", length(table.treatment))))
model_on_placebo = condition_sessions(model, everyone_on_placebo)
learning_rates_by_treatment = (;
    on_drug=mean_learning_rate(model_on_drug, chain),
    on_placebo=mean_learning_rate(model_on_placebo, chain),
)

# Each of these tables has one treatment only. The copy keeps the levels of the model's
# categorical predictors with their reference levels, and the levels of its varying
# effects, so a session gets the coefficients and the deviations that were estimated for
# its levels, whichever of them the other table has and in whichever order.

# ## Sessions that are yet to be run
#
# The sessions of another table are those of the model with the same data identifiers. A
# table can have some of them only, in any order, and it can have sessions that the model
# doesn't have. A session of the model keeps the names of its variables, so what the fit
# sampled for it is read from the chain: its parameters, and a choice that the fit imputed
# and that is missing in the other table too. A choice that the fit had as data and that is
# missing in the other table is sampled, and a session that should have everything sampled
# needs an identifier of its own. Here the first two participants come back for a third
# session, after the drug again. The choices of a session that hasn't been run aren't known,
# so the table has `missing` in their column, which the sessions read as choices to sample:

function rows_to_predict(session, participant, treatment, rng)
    return (;
        session=fill(session, 50),
        participant=fill(participant, 50),
        treatment=fill(treatment, 50),
        reward=float.(rand(rng, 50) .< 0.7),
        choice=fill(missing, 50),
    )
end
third_sessions = table_of([
    rows_to_predict("P1_again", "P1", "drug", rng),
    rows_to_predict("P2_again", "P2", "drug", rng),
])
model_of_third_sessions = condition_sessions(model, third_sessions);

# An info message names the sessions that the model doesn't have, `"P1_again"` and
# `"P2_again"` here, so that a misspelled identifier shows. The chain has no values for the
# choices of these sessions, so [`sampled_session_parameters`](@ref), which reads what was
# sampled, is an error with this copy. With `sample_new_variables = true`, it samples what
# the chain lacks from the model, with the values of each sample for everything else, as the
# other functions that read a fit do. The participants are those of the model, so
# each session has the deviation that was estimated for its participant, and with it the
# learning rate that the fit gave the participant's session after the drug:

predicted_parameters = sampled_session_parameters(
    model_of_third_sessions, chain; sample_new_variables=true, rng=Xoshiro(2)
)
fitted_parameters = sampled_session_parameters(model, chain)
learning_rates_of_first_participant = (;
    third_session=mean(predicted_parameters[@varname(P1_again.learning_rate)]),
    session_after_drug=mean(fitted_parameters[@varname(P1_drug.learning_rate)]),
)

# The choices are simulated with the parameters of each sample, by the sessions of the copy
# after [`decondition_sessions`](@ref), which gives how often each participant is expected
# to choose the option in their third session:

predicted_trajectories = sampled_session_trajectories(
    decondition_sessions(model_of_third_sessions),
    chain;
    sample_new_variables=true,
    rng=Xoshiro(3),
    save_cognitive_trajectories=SaveTrajectories(;
        outputs=:choice, save_initial_timestep=false
    ),
)
shares_of_choices = [
    (;
        session,
        share_of_choices=mean(mean.(predicted_trajectories[@varname($session.choice)])),
    ) for session in (:P1_again, :P2_again)
]

# A table without the column of the choices is an error, which says to add the column with
# a value that the sessions read as a missing choice in every row.

# ## New participants
#
# A participant that the model doesn't have is a new level of the varying effects. Nothing
# was estimated for it, so its deviation is sampled from the distribution of the deviations
# of the participants, with the standard deviation that each sample has. A second info
# message names the new levels, `P99` here:

new_participant = rows_to_predict("P99_drug", "P99", "drug", rng)
model_of_new_participant = condition_sessions(model, new_participant)
parameters_of_new_participant = sampled_session_parameters(
    model_of_new_participant, chain; sample_new_variables=true, rng=Xoshiro(4)
)

# The learning rate of the new participant is as uncertain as the participants differ from
# each other, where that of a participant of the model is known from their choices:

interval(values) = quantile(vec(values), [0.05, 0.95])
intervals_of_learning_rates = (;
    new_participant=interval(
        parameters_of_new_participant[@varname(P99_drug.learning_rate)]
    ),
    participant_of_the_model=interval(
        predicted_parameters[@varname(P1_again.learning_rate)]
    ),
)

# ## What the copy keeps, and what it takes from the other table
#
# - The levels of categorical predictors, with their reference levels and their
#   coefficients, are those of the model. A level that the model doesn't have is an error,
#   since it has no coefficient.
# - The levels of varying effects are those of the model, and one that the model doesn't
#   have is a new level, as above. When the levels are grouped, a new level is in one of the
#   groups of the model, whose standard deviation its deviation is sampled with.
# - The groups of a [`HierarchicalGroupedParameters`](@ref) are those of the model, and a
#   group that the model doesn't have is an error. A session that the model doesn't have is
#   sampled from the distribution of its group, and with [`IndependentParameters`](@ref)
#   from the priors.
# - The values of the predictors are those of the other table, which must have every column
#   that the parameter model reads. A `preprocessing` of a whole column, such as one that
#   standardizes the ages, is applied to the column of the other table, so it uses the mean
#   and the standard deviation of the ages there.
# - The sessions without a predictor are left out of the other table as they are left out of
#   the data, unless `drop_missing_predictor_rows` is `false`, which makes them an error.
#
# Every parameter model of the package takes the sessions of another table in this way,
# except a regression with a [`RegressionSubmodel`](@ref), whose Turing.jl model samples the
# values of the sessions in its own way. It takes the sessions that it was made with, in
# their order, with other values of their predictors. A parameter model of one's own does
# the same, unless it samples the values of its sessions with
# [`CognitiveModeling.turing_variable_per_session`](@ref) and says that it takes other
# sessions, with a method of [`CognitiveModeling.supports_other_tables`](@ref).
