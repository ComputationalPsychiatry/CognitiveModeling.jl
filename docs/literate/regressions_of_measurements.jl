# # Regressing measurements on what a model did
#
# A cognitive model says what went on in a participant during a task: what they expected,
# how fast they learned. Other measurements of the same sessions are often thought to
# follow those quantities, such as a rating of how well it is going after each trial, or a
# questionnaire score of each participant. A [`RegressionDownstreamModel`](@ref) regresses
# such measurements on what the model did, in one fit with the parameters of the sessions,
# so that the uncertainty about what the model did is in the coefficients. This page
# regresses a rating of each timestep on the expected reward that a model learns, and a
# score of each session on its learning rate.

using CognitiveModeling
using CognitiveModeling: Regression
using Random: Xoshiro
using StatsModels: @formula
using Statistics: cor, mean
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

# Twelve participants do the task for 40 timesteps each. After a timestep they rate how
# well it is going, and the rating follows the reward that they expect: it is 1 plus twice
# the expected reward, with some noise. One rating in ten is missing. Each participant
# also has a symptom score, which is lower the faster they learn:

rng = Xoshiro(21)
n_timesteps = 40

function simulate_rows(participant, learning_rate, rng)
    rewards = float.(rand(rng, n_timesteps) .< 0.7)
    simulated = simulate_session(
        RescorlaWagner(),
        FixedObservationsEnvironment((; reward=rewards));
        who_starts=EnvironmentStarts(),
        n_steps=n_timesteps,
        cognitive_parameters=(; learning_rate, inverse_temperature=5.0),
        environment_parameters=(;),
        action_map=NameMap(),
        save_cognitive_trajectories=SaveTrajectories(;
            states=:expected_reward, outputs=:choice, save_initial_timestep=false
        ),
        rng,
    )

    #The rating of each timestep follows the expected reward after it, and some are missing
    ratings = Union{Missing,Float64}[
        1 + 2 * state.expected_reward + 0.3 * randn(rng) for state in simulated.states
    ]
    ratings[rand(rng, n_timesteps) .< 0.1] .= missing
    return (;
        participant=fill(participant, n_timesteps),
        reward=rewards,
        choice=[action.choice for action in simulated.actions],
        rating=ratings,
        symptoms=fill(10 - 8 * learning_rate + 0.5 * randn(rng), n_timesteps),
    )
end

#The rows of several sessions as one table
function table_of(rows_of_sessions)
    columns = keys(first(rows_of_sessions))
    return NamedTuple{columns}(
        map(column -> reduce(vcat, getproperty.(rows_of_sessions, column)), columns)
    )
end

learning_rates = range(0.1, 0.6; length=12)
table = table_of([
    simulate_rows("P$number", learning_rates[number], rng) for number in 1:12
])

# ## The regressions
#
# A regression of a downstream model is written as the regression of a parameter is, with
# terms or with a formula, as in the tutorial
# [Regressions on parameters](regressions_on_parameters.md). Three things differ. The left
# side of the formula names the measurement, a column of the table. A predictor can be a
# column of the table too, or what the sessions give when the model runs: a state of the
# cognitive model, an observation, an action, or a parameter of the session. And the
# `transformation` is a [`DistributionFamily`](@ref), which gives the distribution of the
# measurement around the outcome of the regression: a normal distribution here, with a
# standard deviation that is estimated.
#
# The regression of the rating has a row for each timestep, with the expected reward after
# that timestep. The symptom score is a measurement of a session, so its regression is
# given as `per_session`, and has a row for each session, with the learning rate of the
# session:

normal_around_outcome = DistributionFamily(
    Normal, (; mean=RegressionOutcome(), sd=Exponential(1))
)
downstream_model = RegressionDownstreamModel(
    Regression(
        @formula(rating ~ 1 + expected_reward); transformation=normal_around_outcome
    );
    per_session=Regression(
        @formula(symptoms ~ 1 + learning_rate); transformation=normal_around_outcome
    ),
    default_priors=DefaultRegressionPriors(;
        intercept=Normal(0, 10), continuous_predictor=Normal(0, 10)
    ),
    impute_missing_data=true,
)

# The downstream model reads the expected reward that the sessions save, so the sessions
# are made to save it, without the timestep before the first, which has no rating. A full
# model makes its sessions save what its downstream model reads in any case, with a
# warning when they weren't made to. The parameters of the sessions have priors of their
# own here, and could be regressions as well. The sampler has a higher target acceptance
# than its default, which avoids divergent transitions in this model:

sessions_info = MultipleSessionsInfo(
    RescorlaWagner(),
    table;
    observation_columns=:reward,
    action_columns=:choice,
    session_columns=:participant,
    who_starts=EnvironmentStarts(),
    save_cognitive_trajectories=SaveTrajectories(;
        states=:expected_reward, save_initial_timestep=false
    ),
)
parameters_model = IndependentParameters((;
    learning_rate=Beta(2, 2), inverse_temperature=LogNormal(1, 0.5)
))
model = full_model(TuringBackend(), sessions_info, parameters_model; downstream_model)
chain = sample(Xoshiro(1), model, NUTS(0.95), 300; progress=false)

# ## The coefficients
#
# The variables of each regression are under `downstream_model` and the name of its
# measurement in the chain, as in `downstream_model.rating.coef`, and
# [`sampled_downstream_model`](@ref) gives them without `downstream_model`. The
# coefficients of a regression are one variable, with a value for each under its name, and
# the standard deviation of the family is in `family`:

regression_variables = sampled_downstream_model(model, chain)
rating_coefficients = vec(regression_variables[@varname(rating.coef)])
symptom_coefficients = vec(regression_variables[@varname(symptoms.coef)])
posterior_means = (;
    rating=(;
        intercept=mean(sample -> sample.intercept, rating_coefficients),
        expected_reward=mean(sample -> sample.expected_reward, rating_coefficients),
        sd=mean(sample -> sample.sd, vec(regression_variables[@varname(rating.family)])),
    ),
    symptoms=(;
        intercept=mean(sample -> sample.intercept, symptom_coefficients),
        learning_rate=mean(sample -> sample.learning_rate, symptom_coefficients),
    ),
)

# The ratings were simulated with an intercept of 1, a slope of 2 and a standard deviation
# of 0.3, and the symptom scores with an intercept of 10 and a slope of -8. The slope of the
# symptoms is the least certain, since it is estimated from twelve learning rates that
# are themselves estimated from 40 choices each, which the fit takes into account.

# ## Measurements that are missing
#
# By default, a timestep without a measurement has no row in its regression, and neither has
# a session without one, with a warning that says how many have none, since a missing
# measurement can be meant, as a rating on some of the timesteps only, or a mistake in the
# data. `impute_missing_data = false` leaves them out without the warning. With
# `impute_missing_data = true`, as here, every timestep has a row, and a rating that is
# missing is sampled from the regression, in a variable which is named after its session and
# its timestep. The fit has one for each rating that is missing in the data:

names_of_sampled_ratings = filter(
    name -> startswith(string(name), "rating.sessions"),
    collect(Turing.FlexiChains.parameters(regression_variables)),
)

# A timestep without a value of a predictor is left out of the regression that reads it,
# with a warning that says how many rows lack it. `drop_missing_predictor_rows = true`
# leaves them out without the warning, and `false` makes such a timestep an error.

# ## Predicting the measurements
#
# The same flag is what predicts a measurement. [`condition_sessions`](@ref) gives a copy
# of the model for a table in which the rating is missing on every timestep, so the copy
# samples every rating. [`sampled_downstream_values`](@ref) with
# `sample_new_variables = true` runs the copy for every sample of the chain, with the values
# of the sample for everything that the chain has and the rest sampled from the model, and
# returns what the downstream model returned as a chain: an entry for each measurement of
# each session, such as `P1.rating`, with a rating for each of the 40 timesteps of the
# session, and `P1.symptoms`, with the score of the participant.

without_ratings = merge(table, (; rating=fill(missing, length(table.rating))))
model_without_ratings = condition_sessions(model, without_ratings)
predictions = sampled_downstream_values(
    model_without_ratings, chain; sample_new_variables=true, rng=Xoshiro(2)
)
rating_entries = filter(
    name -> endswith(string(name), ".rating"),
    collect(Turing.FlexiChains.parameters(predictions)),
)

# Each sample has a rating of every timestep, sampled around the regression with the
# coefficients and the expected rewards of that sample. Their mean over the samples is
# what the fit expects of each rating, which follows the ratings in the data, here in the
# order of the sessions and their timesteps, as in the table:

expected_ratings = reduce(vcat, [mean(vec(predictions[name])) for name in rating_entries])
has_rating = .!ismissing.(table.rating)
correlation_with_data = cor(
    expected_ratings[has_rating], Float64.(table.rating[has_rating])
)

# The table given to [`condition_sessions`](@ref) can be any new table of sessions, as on
# the page [Predicting for other data](predicting_for_other_data.md): the sessions of the
# fit under other conditions, or participants that the model doesn't have, whose parameters
# are sampled too.

# ## Other predictors
#
# - A categorical predictor can be what the sessions give too, with the levels that it is
#   given as `levels`, or without them the possible values that the cognitive model says it
#   can take, with [`state_domains`](@ref CognitiveModeling.state_domains) for a state.
#   With `levels`, it can also have a preprocessing, or read several columns, of the table
#   and of the sessions.
# - A predictor can be what a function makes of several columns, of the table and of the
#   sessions, such as how far the reward of a timestep is from the expected reward after
#   it: `ContinuousPredictor((:reward, :expected_reward); name = :surprise, preprocessing =
#   (rewards, expected_rewards) -> abs.(rewards .- expected_rewards))`.
# - In a regression with a row for each session, a state, an observation or an action is
#   the vector of its values over the timesteps of the session, which the `preprocessing`
#   of its predictor makes one number of, such as the last.
# - Interactions, varying effects and their correlations are those of the regressions of
#   parameters. The levels of varying effects and their groups are read from the table.
