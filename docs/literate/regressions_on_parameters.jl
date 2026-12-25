# # Regressions on parameters
#
# The parameters of a cognitive model often differ between sessions for reasons that are in
# the data, such as the age of a participant or the treatment before a session. A
# regression gives a parameter to every session from columns of the data. It is fitted
# together with the parameters, so its coefficients take into account how little the choices
# of one session say about its parameters. This page shows how to write a regression on a
# parameter, the ways in which its outcome can give the parameter, and how several
# regressions give one parameter together.

using CognitiveModeling
using CognitiveModeling: Regression
using LinearAlgebra: Symmetric
using LogExpFunctions: logistic, softmax
using Random: Xoshiro
using StatsModels: @formula
using Statistics: mean, std
using Turing

# ## The model and the data
#
# This model sees the rewards of two options on every timestep, learns the expected reward
# of each, and chooses the right option more often the more it expects from it. What it
# expects before the first reward is a parameter with a value for each option, a vector:

struct LearnsTwoOptions <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(
    model::LearnsTwoOptions, context::InitializationContext
)
    left, right = context.parameters.starting_rewards
    return (; expected_left=left, expected_right=right)
end

function CognitiveModeling.timestep_model(model::LearnsTwoOptions, context::ModelContext)
    (; learning_rate, inverse_temperature) = context.parameters
    (; expected_left, expected_right) = context.previous_state

    #The expected reward of each option moves towards its reward
    expected_left += learning_rate * (context.input.reward_left - expected_left)
    expected_right += learning_rate * (context.input.reward_right - expected_right)

    #The more the right option is expected to give, the more often it is chosen
    chooses_right = BernoulliLogit(inverse_temperature * (expected_right - expected_left))
    return ModelOutput((; chooses_right), (; expected_left, expected_right))
end

function CognitiveModeling.attribute_names(model::LearnsTwoOptions)
    return ModelAttributes(;
        parameters=(:learning_rate, :inverse_temperature, :starting_rewards),
        states=(:expected_left, :expected_right),
        inputs=(:reward_left, :reward_right),
        outputs=:chooses_right,
    )
end

function CognitiveModeling.default_parameters(model::LearnsTwoOptions)
    return (; starting_rewards=[0.5, 0.5])
end

# Eighty participants are simulated in a session of 60 timesteps each, half of them after a
# placebo and half after a drug. On the scale of its logit, the learning rate of a
# participant rises with their age, which is standardized, by 0.8, and falls by 1 with the
# drug. Beyond that, the participants differ from each other, and older ones more than
# younger ones: the logarithm of the standard deviation rises with the age by 0.5.

rng = Xoshiro(3)
ages = randn(rng, 80)
treatments = repeat(["placebo", "drug"], 40)
learning_rates = map(ages, treatments) do age, treatment
    outcome = -0.5 + 0.8 * age - 1.0 * (treatment == "drug")
    return logistic(outcome + exp(-0.5 + 0.5 * age) * randn(rng))
end

# The rewards of the options change places every ten timesteps. Each session is simulated
# with them as the observations of a [`FixedObservationsEnvironment`](@ref), and gives 60
# rows of the table:

function simulate_choices(learning_rate, rng)
    left_is_better = [isodd(cld(timestep, 10)) for timestep in 1:60]
    observations = (;
        reward_left=ifelse.(left_is_better, 0.7, 0.3) .+ 0.1 .* randn(rng, 60),
        reward_right=ifelse.(left_is_better, 0.3, 0.7) .+ 0.1 .* randn(rng, 60),
    )
    simulated = simulate_session(
        LearnsTwoOptions(),
        FixedObservationsEnvironment(observations);
        who_starts=EnvironmentStarts(),
        n_steps=60,
        cognitive_parameters=(; learning_rate, inverse_temperature=10.0),
        environment_parameters=(;),
        action_map=NameMap(),
        save_cognitive_trajectories=SaveTrajectories(;
            outputs=:chooses_right, save_initial_timestep=false
        ),
        rng,
    )
    return (;
        observations...,
        chooses_right=[action.chooses_right for action in simulated.actions],
    )
end
simulations = [simulate_choices(learning_rate, rng) for learning_rate in learning_rates]
table = (;
    participant=repeat(1:80; inner=60),
    age=repeat(ages; inner=60),
    treatment=repeat(treatments; inner=60),
    reward_left=reduce(vcat, [simulation.reward_left for simulation in simulations]),
    reward_right=reduce(vcat, [simulation.reward_right for simulation in simulations]),
    chooses_right=reduce(vcat, [simulation.chooses_right for simulation in simulations]),
)
sessions_info = MultipleSessionsInfo(
    LearnsTwoOptions(),
    table;
    observation_columns=(:reward_left, :reward_right),
    action_columns=:chooses_right,
    session_columns=:participant,
    who_starts=EnvironmentStarts(),
)

# ## A regression for each parameter
#
# A [`HierarchicalRegressionParameters`](@ref) has a
# [`Regression`](@ref CognitiveModeling.Regression) for each parameter. `Regression` is
# public but not exported, so it is brought in by name above. With StatsModels.jl loaded, a
# regression can be written as a formula, whose left-hand side is the name of the
# parameter. The learning rate depends on the age and the treatment here, and varies
# between the participants beyond that, and the inverse temperature is the same in every
# session. `transformation` maps the outcome of a regression, the sum of its effects on a
# session, to the values that the parameter can have.
#
# The `~` of a formula doesn't mean that the learning rate is sampled around its outcome, as
# the data are around the predictions of a regression of data. The learning rate of a
# session is the logistic of its outcome itself, as if sampled from a distribution with all
# of its mass there, a Dirac delta. So the learning rates differ beyond the age and the
# treatment only by the varying intercepts of the participants, who have one session each
# here, as the residuals of a regression of data do. A [`DistributionFamily`](@ref), below,
# is the other way:

parameters_model = HierarchicalRegressionParameters(
    Regression(
        @formula(learning_rate ~ 1 + age + treatment + (1 | participant));
        categorical_predictors=CategoricalPredictor(:treatment; reference_level="placebo"),
        transformation=logistic,
    ),
    Regression(@formula(inverse_temperature ~ 1); transformation=exp);
    default_priors=DefaultRegressionPriors(;
        intercept=Normal(0, 1.5),
        continuous_predictor=Normal(0, 1),
        categorical_predictor=Normal(0, 1),
        varying_intercept=Exponential(1),
    ),
)
model = full_model(TuringBackend(), sessions_info, parameters_model)
chain = sample(Xoshiro(1), model, NUTS(), 300; progress=false)

# The non-varying coefficients of a parameter are one variable, `coef`, with each under its
# name. Their means are near the effects that the learning rates were simulated with, 0.8
# and -1:

coefficients = vec(chain[@varname(parameters_model.learning_rate.coef)])
effects = (;
    age=mean(sample.age for sample in coefficients),
    treatment_drug=mean(sample.treatment_drug for sample in coefficients),
)

# [`sampled_session_parameters`](@ref) gives the learning rate of every session itself.

# ## A function of a predictor
#
# A function of a column in the formula, such as `log(age)` or `age^2`, is applied to the
# value of each session, as StatsModels.jl applies it to each row. It is a predictor of its
# own, named after what is written: `age_power_2` here, which is also the name that its
# prior is given under. A function is named in this way when it is made of functions that
# have a name and of `+`, `-`, `*`, `/` and `^`. Anything else, such as `age > 30`, is given
# after the formula with a name of its own, as the standardized age is below.

learning_rate_with_curve = Regression(
    @formula(learning_rate ~ 1 + age + age^2 + treatment);
    categorical_predictors=:treatment,
    priors=(; age_power_2=Normal(0, 0.01)),
    transformation=logistic,
);

# The function is the `preprocessing` of that predictor. A predictor which is given beside
# the formula takes a `preprocessing` of its own: a function of the whole column, a vector
# with the value of each session, which returns the values to use in their place. It can
# use those of all sessions together, as to standardize them, and the predictor has a name
# of its own:

standardized_age = ContinuousPredictor(
    :age; name=:standardized_age, preprocessing=ages -> (ages .- mean(ages)) ./ std(ages)
)
learning_rate_with_standardized_age = Regression(
    @formula(learning_rate ~ 1 + treatment),
    standardized_age;
    categorical_predictors=:treatment,
    transformation=logistic,
);

# The function of a [`CategoricalPredictor`](@ref) takes the level of each session, and can
# put levels together.

# ## Sessions without a predictor
#
# A regression needs the value of every column that it reads in every session. When a column
# is `missing` in a session, the full model leaves the session out, as a regression of data
# leaves out the rows with a missing predictor, with a warning that names it, since a
# missing predictor can be meant or a mistake in the data. With
# `drop_missing_predictor_rows = true`, as here, it leaves such sessions out without the
# warning, and with `false` a session without a predictor is an error, which names the
# column and the session:

parameters_model_without_those_sessions = HierarchicalRegressionParameters(
    learning_rate_with_curve,
    Regression(@formula(inverse_temperature ~ 1); transformation=exp);
    default_priors=DefaultRegressionPriors(;
        intercept=Normal(0, 1.5),
        continuous_predictor=Normal(0, 1),
        categorical_predictor=Normal(0, 1),
    ),
    drop_missing_predictor_rows=true,
);

# The sessions that are left are numbered in their own order, and the results name them by
# their data identifiers, as they do every session.

# ## From the outcome to the parameter
#
# `transformation` takes one of three kinds of things. A function, such as `logistic` above,
# is applied to the outcome of each session.
#
# A [`DistributionFamily`](@ref) samples the value of each session from a distribution, one
# of whose parameters is the outcome. A discrete parameter needs one, since an outcome is
# never discrete, as the tutorial on discrete parameters shows. For a continuous parameter,
# it lets the sessions differ beyond what their predictors say. A function which the outcome
# goes through first is a part of the distribution. Here the learning rate of a session
# comes from a Beta distribution around the logistic of its outcome. Its precision is
# another parameter of the distribution, which is given after it with a prior, and
# [`RegressionOutcome`](@ref) is in the place of the parameter that the regression gives:

learning_rate_from_beta = Regression(
    @formula(learning_rate ~ 1 + age + treatment);
    categorical_predictors=:treatment,
    transformation=DistributionFamily(
        #logistic(-mean) is 1 - logistic(mean)
        (mean, precision) -> Beta(logistic(mean) * precision, logistic(-mean) * precision),
        (; mean=RegressionOutcome(), precision=Gamma(2, 10)),
    ),
);

# With one parameter, the distribution is enough, such as for a count whose expected value
# is the exponential of the outcome:

memory_span = Regression(
    @formula(memory_span ~ 1 + age);
    transformation=DistributionFamily(outcome -> Poisson(exp(outcome))),
);

# When the value of a parameter was measured in the sessions, such as a memory span from
# another task, the measurements are the `data` of the family: `data` names the column of
# the table with the value of each session, or takes a vector with them. Every session then
# runs with its own value, which isn't sampled, and the regression is fitted to the values,
# as a regression of data is. A session whose value is `missing` has it sampled, as every
# session has without data, in a variable named after its number, such as
# `memory_span.sessions[3].imputed`, and `missing_data_values` gives other values that stand
# for a missing one:

measured_memory_span = Regression(
    @formula(memory_span ~ 1 + age);
    transformation=DistributionFamily(
        outcome -> Poisson(exp(outcome)); data=:measured_span
    ),
);

# A [`RegressionSubmodel`](@ref) gives the values of all sessions with a Turing.jl model,
# which takes a vector with the outcome of each. It can sample anything, such as the same
# normal distribution around the outcomes as a `DistributionFamily` could, but non-centered,
# which often samples better:

@model function normal_around_outcomes(outcomes)
    sd ~ Exponential(1)
    deviation_z ~ filldist(Normal(), length(outcomes))
    return logistic.(outcomes .+ sd .* deviation_z)
end
learning_rate_from_submodel = Regression(
    @formula(learning_rate ~ 1 + age + treatment);
    categorical_predictors=:treatment,
    transformation=RegressionSubmodel(normal_around_outcomes),
);

# A model that samples nothing is a function of the outcomes of all sessions, such as the
# difference of each from their mean:

@model function difference_from_mean(outcomes)
    return outcomes .- mean(outcomes)
end

# ## The same regression for several parameters
#
# Names joined by `+` on the left-hand side stand for a regression of each with the same
# terms, and a `NamedTuple` gives each the transformation of its own. Regressions written
# with terms take the names in `name = (:learning_rate, :inverse_temperature)`:

both_parameters = Regression(
    @formula(learning_rate + inverse_temperature ~ 1 + age + (1 | participant));
    transformation=(; learning_rate=logistic, inverse_temperature=exp),
);

# The varying effects of one name, here of the participants, are correlated across the
# parameters, with the prior that `correlation` gives in the default priors, or independent
# when it is `nothing`, see [`HierarchicalRegressionParameters`](@ref).

# ## Several regressions for one parameter
#
# [`CombinedRegressions`](@ref) puts the values of several regressions for each session
# together, and has a `transformation` of its own for them. Regressions in a vector give
# each session a vector, those in a `Tuple` a tuple, and those in a `NamedTuple` a
# `NamedTuple`. A parameter that is a vector, such as the starting rewards of the two
# options, has a regression for each of its elements. Here both are the same regression,
# whose name is that of the parameter:

starting_rewards = CombinedRegressions(
    fill(Regression(@formula(starting_rewards ~ 1 + age); transformation=logistic), 2)
);

# The variables of each regression are under `regressions` and its number then, as in
# `starting_rewards.regressions[1].coef`. Turing.jl warns that it creates a growable array
# for them, which does no harm here.
#
# A `transformation` of the combination takes the values of a session together. With a
# softmax, regressions give the probabilities of several options, such as of each model in a
# [`ModelSelection`](@ref). There is a regression for every option but the first, whose
# outcome is 0, since a softmax only depends on the differences between the outcomes:

selection_probabilities = CombinedRegressions(
    fill(Regression(@formula(selection_probabilities ~ 1 + age)), 2);
    transformation=outcomes -> softmax([0.0; outcomes]),
);

# With `DistributionFamily(outcomes -> Categorical(softmax([0.0; outcomes])))`, the same
# regressions give a discrete parameter, which of the three options a session uses.
#
# Regressions in a matrix, or in an array of more dimensions, give each session an array of
# the same size, which the transformation takes. Here they give the probabilities of moving
# from each of two states to each, with a softmax over each row. The variables of each
# regression are under its row and column, as in
# `transition_probabilities.regressions[2, 1].coef`:

transition_probabilities = CombinedRegressions(
    fill(Regression(@formula(transition_probabilities ~ 1 + age)), 2, 2);
    transformation=outcomes -> stack(softmax.(eachrow(outcomes)); dims=1),
);

# ### A distributional regression
#
# The learning rates of older participants were simulated to differ more from each other
# than those of younger ones. A regression on the standard deviation of a distribution
# estimates such an effect, beside one on its mean. The two regressions are named after what
# they give, and the distribution takes the values of both. The learning rate of every
# session is sampled from the distribution, so the mean needs no varying intercept of the
# participants:

parameters_model = HierarchicalRegressionParameters(
    (;
        learning_rate=CombinedRegressions(
            (;
                mean=Regression(
                    @formula(mean ~ 1 + age + treatment);
                    categorical_predictors=CategoricalPredictor(
                        :treatment; reference_level="placebo"
                    ),
                ),
                sd=Regression(@formula(sd ~ 1 + age); transformation=exp),
            );
            transformation=DistributionFamily(
                outcomes -> LogitNormal(outcomes.mean, outcomes.sd)
            ),
        ),
        inverse_temperature=Regression(
            @formula(inverse_temperature ~ 1); transformation=exp
        ),
    );
    default_priors=DefaultRegressionPriors(;
        intercept=Normal(0, 1.5),
        continuous_predictor=Normal(0, 1),
        categorical_predictor=Normal(0, 1),
    ),
)
model = full_model(TuringBackend(), sessions_info, parameters_model)
distributional_chain = sample(Xoshiro(2), model, NUTS(), 300; progress=false)

# The variables of each regression are named under the parameter and its own name. The
# effect of the age on the logarithm of the standard deviation was simulated as 0.5:

effect_on_sd = [
    sample.age for
    sample in vec(distributional_chain[@varname(parameters_model.learning_rate.sd.coef)])
]
(; mean=mean(effect_on_sd), sd=std(effect_on_sd))

# ### Parts that vary together
#
# The parts of a parameter can vary together beyond what their predictors say. Varying
# effects of one name are correlated across the regressions of a combination too, such as
# the varying intercepts of the participants in both starting rewards with
# `@formula(starting_rewards ~ 1 + age + (1 | participant))`. The sessions themselves can
# vary around the outcomes with a multivariate normal distribution, whose standard
# deviations and correlation matrix are its other parameters:

function around_outcomes(outcomes, sds, correlation)
    #The covariance matrix from its Cholesky factor, that of the correlation matrix times the standard deviations
    factor = sds .* correlation.L
    return MvNormal(outcomes, Symmetric(factor * factor'))
end
correlated_rewards = CombinedRegressions(
    fill(Regression(@formula(starting_rewards ~ 1 + age)), 2);
    transformation=DistributionFamily(
        around_outcomes,
        (;
            outcomes=RegressionOutcome(),
            sds=filldist(Exponential(0.5), 2),
            correlation=LKJCholesky(2, 2.0),
        ),
    ),
);

# ## The names of the variables
#
# Each variable is named after its parameter, and the variables of a fit are under
# `parameters_model`. The coefficients of a parameter named `bias` are named by how its
# regressions are given:
#
# | Regressions of `bias` | Coefficients of one of them |
# |:---|:---|
# | one | `bias.coef` |
# | several in a `NamedTuple`, such as `mean` and `sd` | `bias.mean.coef` |
# | several in a vector or a `Tuple` | `bias.regressions[1].coef` |
# | several in a matrix | `bias.regressions[2, 1].coef` |
#
# Varying effects are under their name, such as `bias.participant.intercept.sd`. With a
# [`DistributionFamily`](@ref), the values of the sessions are `bias.sessions`, unless it
# is conditioned on them, and the other parameters of the distribution are under
# `bias.family`. The variables of a [`RegressionSubmodel`](@ref) are under `bias.submodel`.
# Those of a regression's own transformation are under its name or its number, as in
# `bias.regressions[1].sessions`.
