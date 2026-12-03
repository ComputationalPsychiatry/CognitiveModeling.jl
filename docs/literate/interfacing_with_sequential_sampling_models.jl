# # Models from SequentialSamplingModels.jl as cognitive models
#
# SequentialSamplingModels.jl has distributions over a choice and the time it took, such as
# the drift diffusion model (DDM). A value of one is a `NamedTuple` with both, such as
# `(choice = 1, rt = 0.53)`. This page uses a DDM as the distribution that a cognitive model
# samples its response from, simulates the model on a task with two choices, fits it to the
# responses of three simulated participants with Turing.jl, compares two such fits with
# leave-one-out cross-validation, and fits it also when a response has only its choice or
# only its time. It was run with SequentialSamplingModels.jl 0.13.3.

using CognitiveModeling
using SequentialSamplingModels: DDM
using Turing
using Distributions: Distributions
using LogExpFunctions: logsumexp
using PosteriorStats: compare, loo
using Random: AbstractRNG, Xoshiro
using Statistics: mean

# ## The cognitive model
#
# On each trial, the model sees a stimulus, 1 or 2, and responds with a choice and a
# response time from a DDM. The evidence drifts toward the upper boundary, choice 1, when
# the stimulus is 1, and toward the lower boundary, choice 2, when it is 2. The parameters
# are those of the DDM: the drift rate, the separation of the boundaries, the starting point
# as a share of the separation, and the non-decision time. The model keeps no state between
# trials.

struct DriftDiffusion <: AbstractCognitiveModel end

#No state carries over from one trial to the next
function CognitiveModeling.initialize_state(
    model::DriftDiffusion, context::InitializationContext
)
    return (;)
end

function CognitiveModeling.timestep_model(model::DriftDiffusion, context::ModelContext)
    #The drift points toward the boundary of the choice that matches the stimulus
    parameters = context.parameters
    drift_rate = if context.input.stimulus == 1
        parameters.drift_rate
    else
        -parameters.drift_rate
    end

    #The choice and the response time are sampled together from the DDM
    response = DDM(
        drift_rate,
        parameters.boundary_separation,
        parameters.starting_point,
        parameters.non_decision_time,
    )
    return ModelOutput((; response))
end

function CognitiveModeling.attribute_names(model::DriftDiffusion)
    return ModelAttributes(;
        parameters=(:drift_rate, :boundary_separation, :starting_point, :non_decision_time),
        states=(),
        inputs=:stimulus,
        outputs=:response,
    )
end

# The DDM takes a separation and a non-decision time of zero or more, and a starting point
# between 0 and 1, which the domains of the parameters say:

function CognitiveModeling.parameter_domains(model::DriftDiffusion)
    return (;
        boundary_separation=Domain(; lower=0),
        starting_point=Domain(; lower=0, upper=1),
        non_decision_time=Domain(; lower=0),
    )
end

# ## The task
#
# To simulate the model, the environment shows stimulus 1 or 2 at random on each trial. It
# takes the response, but does nothing with it:

struct RandomStimuli <: AbstractEnvironmentModel end

#The environment keeps no state either
function CognitiveModeling.initialize_state(
    model::RandomStimuli, context::InitializationContext
)
    return (;)
end

function CognitiveModeling.timestep_model(model::RandomStimuli, context::ModelContext)
    #Each stimulus is as likely as the other
    return ModelOutput((; stimulus=Categorical(2)))
end

function CognitiveModeling.attribute_names(model::RandomStimuli)
    return ModelAttributes(; parameters=(), states=(), inputs=:response, outputs=:stimulus)
end

# ## Simulating
#
# Each response is a `NamedTuple` with the choice and the response time, as the DDM gives
# it:

#The parameters of one participant
parameters = (;
    drift_rate=1.5, boundary_separation=1.2, starting_point=0.5, non_decision_time=0.3
)

#Five trials, where the environment shows the stimulus before the model responds
trajectories = simulate_session(
    DriftDiffusion(),
    RandomStimuli();
    who_starts=EnvironmentStarts(),
    n_steps=5,
    cognitive_parameters=parameters,
    environment_parameters=(;),
    rng=Xoshiro(1),
    save_cognitive_trajectories=SaveTrajectories(
        SaveEverything(); save_initial_timestep_values=false
    ),
)
trajectories.actions

# ## Data
#
# The data are 150 trials of each of three participants, with drift rates of 0.5, 1.5 and
# 2.5, in a table with a row for each trial and the choice and the response time in columns
# of their own:

#The trials of one participant, simulated with their drift rate
function simulate_participant(drift_rate, n_trials, seed)
    parameters = (;
        drift_rate, boundary_separation=1.2, starting_point=0.5, non_decision_time=0.3
    )
    trajectories = simulate_session(
        DriftDiffusion(),
        RandomStimuli();
        who_starts=EnvironmentStarts(),
        n_steps=n_trials,
        cognitive_parameters=parameters,
        environment_parameters=(;),
        rng=Xoshiro(seed),
        save_cognitive_trajectories=SaveTrajectories(
            SaveEverything(); save_initial_timestep_values=false
        ),
    )
    stimuli = [observation.stimulus for observation in trajectories.observations]
    responses = [action.response for action in trajectories.actions]
    return stimuli, responses
end

#The table, with a row for each trial of each participant
true_drift_rates = [0.5, 1.5, 2.5]
n_trials = 150
trials = [
    simulate_participant(drift_rate, n_trials, seed) for
    (seed, drift_rate) in enumerate(true_drift_rates)
]
data = (;
    participant=repeat(["P1", "P2", "P3"]; inner=n_trials),
    stimulus=reduce(vcat, [stimuli for (stimuli, responses) in trials]),
    choice=reduce(vcat, [[r.choice for r in responses] for (stimuli, responses) in trials]),
    rt=reduce(vcat, [[r.rt for r in responses] for (stimuli, responses) in trials]),
)

# `action_columns = (; choice = :choice, rt = :rt)` builds the model's one action, the
# response, from the two columns, as a `NamedTuple` with those names on each row:

sessions_info = MultipleSessionsInfo(
    DriftDiffusion(),
    data;
    observation_columns=:stimulus,
    action_columns=(; choice=:choice, rt=:rt),
    session_columns=:participant,
    who_starts=EnvironmentStarts(),
)
first(sessions_info.sessions).actions.response[1:3]

# ## Fitting
#
# Each participant gets their own parameters. The DDM throws an error, rather than giving a
# density of zero, for a response time shorter than the non-decision time. So the prior of
# the non-decision time stays below the shortest response time in the data, or the sampler
# stops at the first value above it:

#The priors, the same for every participant
priors = (;
    drift_rate=Normal(1, 1),
    boundary_separation=LogNormal(0, 0.5),
    starting_point=Beta(5, 5),
    non_decision_time=Uniform(0, minimum(data.rt)),
)

#The full model, and the samples of its posterior
model = full_model(TuringBackend(), sessions_info, IndependentParameters(priors))
chain = sample(Xoshiro(1), model, NUTS(), 500)

# The fitted parameters of each participant, as averages over the samples:

session_parameters = sampled_session_parameters(model, chain)
for (participant, true_drift_rate) in zip((:P1, :P2, :P3), true_drift_rates)
    drift_rate = mean(session_parameters[@varname($participant.drift_rate)])
    non_decision_time = mean(session_parameters[@varname($participant.non_decision_time)])
    println(
        participant,
        ": drift rate ",
        round(drift_rate; digits=2),
        " (",
        true_drift_rate,
        "), non-decision time ",
        round(non_decision_time; digits=3),
        " (0.3)",
    )
end

# ## Comparing models
#
# How well a fitted model predicts responses it wasn't fitted to can be estimated from the
# fit itself, with leave-one-out cross-validation by Pareto-smoothed importance sampling,
# PSIS-LOO. It needs the log-likelihood of each response with the parameters of each
# sample. Turing.jl's `pointwise_loglikelihoods` gives them with `factorize = true`: each
# session scores its responses together, and `factorize` splits them into a value for each
# response, of its choice and its time together, in the order of the trials:

pointwise = pointwise_loglikelihoods(model, chain; factorize=true)

# The `loo` of [PosteriorStats.jl](https://github.com/arviz-devs/PosteriorStats.jl), which
# smooths with PSIS.jl, takes them in an array of samples by chains by responses:

#The log-likelihoods of one output of the model, with the values of each session in turn
function log_likelihood_array(pointwise, output)
    session_names = collect(keys(pointwise))
    n_samples, n_chains = size(pointwise[first(session_names)])
    return stack(
        [
            getproperty(pointwise[session_name][sample_index, chain_index], output)[i] for
            sample_index in 1:n_samples, chain_index in 1:n_chains
        ] for session_name in session_names for
        i in eachindex(getproperty(pointwise[session_name][1, 1], output))
    )
end
log_likelihood = log_likelihood_array(pointwise, :response)
independent_parameters_loo = loo(log_likelihood)

# For each response, PSIS-LOO says how far its estimate can be trusted, with the shape of
# the Pareto distribution fitted to its largest importance weights: above 0.7, the estimate
# is unreliable. Here, that happens at the fastest response of some participants. The
# DDM's density is close to zero for a response time just above the non-decision time, so
# a participant's fastest response limits their non-decision time the most, and the
# posterior without it differs more than importance sampling can make up for:

#The responses whose estimates are unreliable, and the fastest response of each participant, which are in the order of
#the table's rows, since no response is missing
unreliable_responses = findall(>(0.7), independent_parameters_loo.pointwise.pareto_shape)
fastest_responses = [
    argmin(row -> data.rt[row], findall(==(participant), data.participant)) for
    participant in ("P1", "P2", "P3")
]
unreliable_responses, fastest_responses

# A model in which the three participants share their parameters, with
# [`IdenticalParameters`](@ref), is fitted to the same data, and the two fits are compared
# by their PSIS-LOO estimates. The participants were simulated with different drift rates,
# so the model that gives each their own predicts their responses better:

model_with_identical_parameters = full_model(
    TuringBackend(), sessions_info, IdenticalParameters(priors)
)
chain_with_identical_parameters = sample(
    Xoshiro(3), model_with_identical_parameters, NUTS(), 500
)
identical_parameters_loo = loo(
    log_likelihood_array(
        pointwise_loglikelihoods(
            model_with_identical_parameters, chain_with_identical_parameters; factorize=true
        ),
        :response,
    ),
)
comparison = compare((;
    independent_parameters=independent_parameters_loo,
    identical_parameters=identical_parameters_loo,
))

# ## Missing responses
#
# A trial without a response has a missing response as a whole. A whole response can't be
# imputed: a DDM can't be a variable that a sampler draws, since its choice is discrete and
# its response time continuous. So such trials are left out of the fit, with
# `impute_missing_actions = false`.
#
# A trial with only one of its two columns has a response with one component missing, since
# the response is read from the columns by their names. Below, the fifth trial of the first
# participant has a choice but no response time, the sixth a response time but no choice,
# and the seventh neither:

#The data with a missing response time, a missing choice, and both missing
data_with_missing = merge(
    data,
    (;
        choice=Vector{Union{Missing,Int}}(data.choice),
        rt=Vector{Union{Missing,Float64}}(data.rt),
    ),
)
data_with_missing.rt[5] = missing
data_with_missing.choice[6] = missing
data_with_missing.choice[7] = missing
data_with_missing.rt[7] = missing

sessions_info_with_missing = MultipleSessionsInfo(
    DriftDiffusion(),
    data_with_missing;
    observation_columns=:stimulus,
    action_columns=(; choice=:choice, rt=:rt),
    session_columns=:participant,
    who_starts=EnvironmentStarts(),
    impute_missing_actions=false,
)
first(sessions_info_with_missing.sessions).actions.response[4:7]

# ### A response with only one of its components
#
# A fit scores the component of a response that is in the data on its own, under its
# marginal distribution, and imputes a missing component from its distribution given the
# other, when missing actions are imputed. The DDM gives these with methods of two
# functions, for the choice and the response time by their names: the choice on its own is
# the probability that the evidence ends at its boundary, and the response time on its own
# the density of the DDM summed over both choices. Given the choice, the response time has
# the density of the DDM divided by the probability of the choice, and given the response
# time, the choice has a probability in proportion to the density of the DDM at it.

#The probability that the evidence ends at the boundary of a choice, choice 1 being the upper boundary, as in the DDM. It is the ratio of expm1(x * z) and expm1(x), with x = -2να, written so that a large x doesn't overflow, and z itself without a drift
function choice_probability(ddm::DDM, choice)
    (; ν, α, z) = ddm
    x = -2 * ν * α
    upper_boundary = if iszero(x)
        z
    elseif x > 0
        exp(x * (z - 1)) * expm1(-x * z) / expm1(-x)
    else
        expm1(x * z) / expm1(x)
    end
    return choice == 1 ? upper_boundary : 1 - upper_boundary
end

#The response time of the DDM on its own, given its choice, or summed over both choices when the choice is nothing. It is longer than the non-decision time
struct ResponseTime{Tddm,Tchoice} <: Distributions.ContinuousUnivariateDistribution
    ddm::Tddm
    choice::Tchoice
end
function Distributions.logpdf(distribution::ResponseTime{<:Any,Nothing}, rt::Real)
    return logsumexp((logpdf(distribution.ddm, 1, rt), logpdf(distribution.ddm, 2, rt)))
end
function Distributions.logpdf(distribution::ResponseTime, rt::Real)
    (; ddm, choice) = distribution
    return logpdf(ddm, choice, rt) - log(choice_probability(ddm, choice))
end
function Base.rand(rng::AbstractRNG, distribution::ResponseTime)
    #A response of the DDM, drawn again until it has the choice, when there is one
    while true
        response = rand(rng, distribution.ddm)
        if distribution.choice === nothing || response.choice == distribution.choice
            return response.rt
        end
    end
end
Base.minimum(distribution::ResponseTime) = distribution.ddm.τ
Base.maximum(distribution::ResponseTime) = Inf
function Distributions.insupport(distribution::ResponseTime, rt::Real)
    return rt > minimum(distribution)
end

#The choice on its own, and the response time on its own
function CognitiveModeling.marginal_distribution(ddm::DDM, ::Val{(:choice,)})
    upper_boundary = choice_probability(ddm, 1)
    return product_distribution((;
        choice=Categorical([upper_boundary, 1 - upper_boundary])
    ))
end
function CognitiveModeling.marginal_distribution(ddm::DDM, ::Val{(:rt,)})
    return product_distribution((; rt=ResponseTime(ddm, nothing)))
end

#The response time given the choice, and the choice given the response time
function CognitiveModeling.conditional_distribution(
    ddm::DDM, ::Val{:rt}, known_components::NamedTuple{(:choice,)}
)
    return ResponseTime(ddm, known_components.choice)
end
function CognitiveModeling.conditional_distribution(
    ddm::DDM, ::Val{:choice}, known_components::NamedTuple{(:rt,)}
)
    densities = [pdf(ddm, choice, known_components.rt) for choice in (1, 2)]
    return Categorical(densities ./ sum(densities))
end

# Without imputation, each of the two responses counts with the component it has, and the
# third is left out. The responses of different trials don't depend on each other, so the
# fit is the same as with the missing components imputed:

model_with_missing = full_model(
    TuringBackend(), sessions_info_with_missing, IndependentParameters(priors)
)
chain_with_missing = sample(Xoshiro(2), model_with_missing, NUTS(), 500)

# A missing response time is continuous, so NUTS samples it as a latent variable, given
# the choice, when missing actions are imputed, as they are by default:

#The data with only the response time of the fifth trial missing
data_with_missing_time = merge(data, (; rt=Vector{Union{Missing,Float64}}(data.rt)))
data_with_missing_time.rt[5] = missing
sessions_info_with_missing_time = MultipleSessionsInfo(
    DriftDiffusion(),
    data_with_missing_time;
    observation_columns=:stimulus,
    action_columns=(; choice=:choice, rt=:rt),
    session_columns=:participant,
    who_starts=EnvironmentStarts(),
)
model_with_missing_time = full_model(
    TuringBackend(), sessions_info_with_missing_time, IndependentParameters(priors)
)
chain_with_missing_time = sample(Xoshiro(3), model_with_missing_time, NUTS(), 200)
#The name of the imputed response time among the variables of the chain
imputed_time_name = only(
    filter(
        name -> endswith(string(name), "rt.imputed"),
        Turing.FlexiChains.parameters(chain_with_missing_time),
    ),
)

# A missing choice is discrete, so a sampler of its own samples it, as the tutorial on
# discrete parameters shows.

# ## Automatic differentiation
#
# NUTS uses ForwardDiff.jl for its gradients by default. Mooncake.jl, and Enzyme.jl with
# runtime activity, give the same gradients on this model. ReverseDiff.jl doesn't run on
# it: a function of SequentialSamplingModels.jl that computes the density takes two numbers
# that must be of the same type, which ReverseDiff.jl's tracked numbers aren't.
