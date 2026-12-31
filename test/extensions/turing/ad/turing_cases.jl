using Turing
using Turing.DynamicPPL:
    LogDensityFunction,
    LogDensityProblems,
    getlogjoint_internal,
    LinkAll,
    InitFromParams,
    InitFromPrior,
    VarInfo
using Random: Xoshiro
#For the values of correlation matrices, which are Cholesky factors, and for the covariance of a vector with one variance
using LinearAlgebra: Cholesky, I

#The code that the suites share, the package in test/common, whose extension for Turing.jl loads with Turing.jl above
#and gives the distributions of Distributions.jl. The simulation cases give real_numbers and with_real_numbers, which make
#the parameters of a case variables, and the full models that only this suite has are made as those of the shared cases are
using CommonTestFunctionality
using CommonTestFunctionality: full_model_case, session_case

# Test cases for the log density of Turing.jl models of sessions and of full models, which only this suite runs, since
# Turing.jl isn't loaded by the AD and Reactant suites of the package itself, in test/ad_and_reactant/ad and
# test/ad_and_reactant/reactant. Each case differentiates the log density the way a sampler does: through a
# LogDensityFunction made once, on the unconstrained values that samplers move in, with the parameters and the latent
# values in one vector in the order of the model. The cases are the shared inference cases whose variables are all
# continuous, since a gradient can't go through a discrete one, such as an imputed choice: every model with its
# environment, the imputed values of each continuous kind, sessions with continuous imputed values, and every parameter
# model, on sessions without missing values. Beside them, a selection of a model whose parameters turn invalid, which the
# selection then keeps at its last valid state, and sessions whose vectors have one variance for every element

#A model of the sessions of a case, whose real parameters are variables with flat priors, so that its log density is the
#sessions' own, and the gradient is that of the parameters and of the latent values. The environment's parameters are
#those of the case
Turing.@model function session_with_flat_priors(case)
    real_parameters ~
    Turing.filldist(Turing.Flat(), length(real_numbers(case.cognitive_parameters)))
    cognitive_parameters, _ = with_real_numbers(
        case.cognitive_parameters, real_parameters, 1
    )
    session ~ to_submodel(
        prefix(
            session_model(
                TuringBackend(),
                case.session_info,
                cognitive_parameters,
                case.environment_parameters,
            ),
            @varname(session),
        ),
        false,
    )
    return nothing
end
Turing.@model function sessions_with_flat_priors(case)
    real_parameters ~
    Turing.filldist(Turing.Flat(), length(real_numbers(case.cognitive_parameters)))
    cognitive_parameters, _ = with_real_numbers(
        case.cognitive_parameters, real_parameters, 1
    )
    sessions ~ to_submodel(
        multiple_sessions_model(
            TuringBackend(),
            case.sessions_info,
            cognitive_parameters,
            case.environment_parameters,
        ),
        false,
    )
    return nothing
end

#A model whose level falls by its rate with each reward, whose parameters are invalid once the level isn't above zero, and
#which chooses with a logit of its slope times the square root of the level before the timestep. The derivative of the
#square root is infinite where the level is zero, and the level of a model which kept running after its parameters
#turned invalid would fall below zero, which reverse mode then multiplies by zero into a gradient that isn't a number
#The second is the same model, which once a selection has ruled it out gives its choice from the level that the selection
#keeps for it, without its update
struct ShrinksUntilInvalid <: AbstractCognitiveModel end
struct ShrinksUntilInvalidWithoutUpdate <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(
    model::Union{ShrinksUntilInvalid,ShrinksUntilInvalidWithoutUpdate}
)
    return ModelAttributes(;
        parameters=(:shrink_rate, :slope), states=:level, inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.initialize_state(
    model::Union{ShrinksUntilInvalid,ShrinksUntilInvalidWithoutUpdate},
    context::InitializationContext,
)
    return (; level=1.0)
end
function CognitiveModeling.timestep_model(
    model::Union{ShrinksUntilInvalid,ShrinksUntilInvalidWithoutUpdate},
    context::ModelContext,
)
    level = context.previous_state.level
    new_level = level - context.parameters.shrink_rate * context.input.reward
    logit = context.parameters.slope * sqrt(max(level, zero(level))) - 1
    return ModelOutput(
        (; choice=BernoulliLogit(logit)),
        (; level=new_level);
        parameters_valid=new_level > 0,
    )
end
function CognitiveModeling.invalid_timestep(
    model::ShrinksUntilInvalidWithoutUpdate, context::ModelContext
)
    level = context.previous_state.level
    logit = context.parameters.slope * sqrt(max(level, zero(level))) - 1
    return ModelOutput(
        (; choice=BernoulliLogit(logit)), (; level); parameters_valid=level > 0
    )
end

#Sessions of a selection per session of the baseline and each of those models, which a fit sums out, on the rewards and
#choices of the tests of selections. Its parameters turn invalid on the third timestep, at its shrink rate and at the
#rate a quarter above it, where the cases are also prepared, and the selection keeps its level from before then. The
#selection probabilities are fixed, as rational numbers, since finite differences would move them off a sum of 1
function shrinking_selection_case(name, shrinking)
    return (;
        name,
        session_info=SessionInfo(
            ModelSelection((; learner=Baseline(DistributionsJl()), shrinking)),
            (; reward=[1.0, 0.0, 1.0, 1.0, 0.0, 1.0]),
            (; choice=[true, false, true, true, true, false]);
            who_starts=EnvironmentStarts(),
        ),
        cognitive_parameters=(;
            selection_probabilities=[1 // 2, 1 // 2],
            learner__learning_rate=0.3,
            learner__inverse_temperature=2.0,
            shrinking__shrink_rate=0.6,
            shrinking__slope=1.5,
        ),
        environment_parameters=(;),
    )
end
const SHRINKING_SELECTION_CASES = [
    shrinking_selection_case(
        "A selection per session of a model whose parameters turn invalid as its level falls",
        ShrinksUntilInvalid(),
    ),
    shrinking_selection_case(
        "A selection per session of a model whose parameters turn invalid as its level falls, which gives its choice without its update once it is ruled out",
        ShrinksUntilInvalidWithoutUpdate(),
    ),
]

#The distributions of Distributions.jl, with one variance for every element of a vector, as MvNormal(means, noise^2 * I)
#has, which holds a vector and a number, where that of the shared cases holds a vector and a matrix. Enzyme.jl's reverse
#mode loses derivatives, without an error, when a vector that grows moves distributions of this form (Enzyme.jl issue
#4143), so a session sets aside room for the distributions of every timestep
struct DistributionsJlWithOneVariance end
function CommonTestFunctionality.categorical(
    ::DistributionsJlWithOneVariance, probabilities
)
    return Categorical(probabilities)
end
function CommonTestFunctionality.independent_normals(
    ::DistributionsJlWithOneVariance, means, standard_deviation
)
    return MvNormal(means, standard_deviation^2 * I)
end

#A session whose actions and observations both have such a distribution, and one of a selection per timestep of two
#models whose actions have one, whose outputs a fit keeps and scores together
const ONE_VARIANCE_CASES = [
    session_case(
        "VectorAttributes with one variance with its environment, environment starts",
        DistributionsJlWithOneVariance();
        pair=pair_named("VectorAttributes"),
        who_starts=EnvironmentStarts(),
        include_environment=true,
    ),
    session_case(
        "A selection per timestep of two models whose vectors have one variance, environment starts",
        DistributionsJlWithOneVariance();
        pair=(;
            name="ModelSelection per timestep of VectorAttributes",
            model=distributions -> ModelSelection(
                (;
                    careful=VectorAttributes(distributions),
                    hasty=VectorAttributes(distributions),
                ),
                SelectedPerTimestep(),
            ),
            environment=VectorAttributesEnvironment,
            cognitive_parameters=(;
                selection_probabilities=[1 // 4, 3 // 4],
                careful__learning_rates=[0.2, 0.3, 0.4],
                careful__noise=0.2,
                hasty__learning_rates=[0.7, 0.8, 0.6],
                hasty__noise=0.4,
            ),
            environment_parameters=(; payoffs=[0.4, 0.6, 0.8], noise=0.1),
        ),
        who_starts=EnvironmentStarts(),
    ),
]

#Whether every variable of a model is continuous, from values sampled from it: a floating-point number, or an array, a
#tuple or a NamedTuple of them, such as the coefficients of a regression, or the Cholesky factor of a correlation matrix
all_continuous(values) = all(name -> is_continuous(values[name]), keys(values))
is_continuous(value::AbstractFloat) = true
is_continuous(values::Union{AbstractArray,Tuple,NamedTuple}) = all(is_continuous, values)
is_continuous(value::Cholesky) = is_continuous(value.factors)
is_continuous(value) = false

#A case of the log density of a model as a function of the vector of its variables, at the point given by an
#initialization strategy, on the unconstrained values. The point holds the parameters of the case, or values sampled from
#the priors of a full model, and latent values sampled from their distributions. Whether every variable is continuous is
#read from values sampled from `model_with_values`, the model itself or, for one with flat priors, which can't be sampled
#from, the model of its sessions with the case's parameters. The LogDensityFunction is made from the same point. The
#case belongs to a part, sessions or full_models, which the runner can select
function log_density_case(name, part, model, initialization, model_with_values=model)
    all_continuous(rand(Xoshiro(2), model_with_values)) || return nothing
    varinfo = VarInfo(Xoshiro(2), model, initialization, LinkAll())
    log_density_function = LogDensityFunction(model, getlogjoint_internal, varinfo)
    x = rand(Xoshiro(2), log_density_function, initialization)
    return (; name, part, f=x -> LogDensityProblems.logdensity(log_density_function, x), x)
end

#The sessions of the cases of one session: every model with its environment, also when the agent starts for the
#models where who starts makes a difference to what is differentiated, and the imputed actions and observations of each
#continuous kind
const SESSION_CASE_NAMES = [
    ["$(pair.name) with its environment, environment starts" for pair in MODEL_PAIRS];
    [
        "$name with its environment, agent starts" for name in
        ("Baseline", "EveryFeature", "Baseline with OutputNotEveryTimestepEnvironment")
    ];
    [
        "ContinuousOutput with a missing rating, environment starts",
        "ContinuousOutput with a missing reward observed, environment starts",
        "ManyAttributes with a missing confidence, environment starts",
        "ManyAttributes with a missing cue observed, environment starts",
        "ManyAttributes with a missing confidence and a missing report, environment starts",
        "ManyAttributes with a missing confidence not imputed, environment starts",
        "Baseline with a missing choice not imputed, environment starts",
        "VectorAttributes with a missing ratings, environment starts",
        "VectorAttributes with a missing rewards observed, environment starts",
        "EveryFeature with a missing rating, environment starts",
        "Baseline with SamplingWithinTimestepEnvironment with a missing reward observed, environment starts",
        "Baseline with fixed observations, some missing with a missing reward observed, environment starts",
        "VectorAttributes with fixed observations, some missing with a missing rewards observed, environment starts",
    ]
]

#The cases of full models with continuous missing values, beside every full model without missing values
const FULL_MODEL_CASE_NAMES_WITH_MISSING_VALUES = (
    "A parameter that is a vector",
    "Every feature with a regression",
    "A selection per timestep of two models with several outputs",
    "A selection of one of two models with several outputs",
)

#Full models whose parameter model has a Turing.jl model in it, which the shared cases can't have: the values of the
#sessions from a normal distribution around the outcome of one regression, sampled non-centered, and from a multivariate
#normal distribution around the outcomes of several, with correlations of its own
Turing.@model function normal_around_outcomes(outcomes)
    sd ~ Exponential(1)
    deviation_z ~ filldist(Normal(), length(outcomes))
    return exp.(outcomes .+ sd .* deviation_z)
end
Turing.@model function multivariate_normal_around_outcomes(outcomes)
    n_regressions = length(first(outcomes))
    correlation ~ LKJCholesky(n_regressions, 2.0)
    sd ~ filldist(Exponential(1), n_regressions)
    deviation_z ~ filldist(Normal(), n_regressions, length(outcomes))
    deviations = (sd .* correlation.L) * deviation_z
    return map(
        session -> to_unit_interval.(outcomes[session] .+ deviations[:, session]),
        eachindex(outcomes),
    )
end
#The parameter model and the distribution of the measurements of the cases with a downstream regression
const PARAMETERS_MODEL_OF_DOWNSTREAM_CASES = IndependentParameters((;
    learning_rate=Beta(2, 2), inverse_temperature=LogNormal(0, 0.5)
))
const FAMILY_OF_DOWNSTREAM_CASES = DistributionFamily(
    Normal, (; mean=RegressionOutcome(), sd=Exponential(1))
)
const TURING_FULL_MODEL_CASES = [
    full_model_case(
        "Regressions with submodels, without missing values",
        DistributionsJl();
        pair=pair_named("VectorAttributes"),
        missing_values=false,
        parameters_model=HierarchicalRegressionParameters((;
            learning_rates=CombinedRegressions(
                fill(
                    Regression(
                        Intercept(Normal(0, 1)), ContinuousPredictor(:age, Normal(0, 1))
                    ),
                    3,
                );
                transformation=RegressionSubmodel(multivariate_normal_around_outcomes),
            ),
            noise=Regression(
                Intercept(Normal(-1, 0.5));
                transformation=RegressionSubmodel(normal_around_outcomes),
            ),
        )),
    ),
    #Regressions in a matrix of one column, each with a distribution of its own, whose variables are named under regressions and the index of each, and a transformation of the matrix
    full_model_case(
        "Regressions in a matrix, with a distribution each, without missing values",
        DistributionsJl();
        pair=pair_named("VectorAttributes"),
        missing_values=false,
        parameters_model=HierarchicalRegressionParameters(
            (;
                learning_rates=CombinedRegressions(
                    fill(
                        Regression(
                            Intercept(Normal(0, 1)),
                            VaryingEffects(:participant, Intercept(Exponential(1)));
                            transformation=DistributionFamily(
                                LogitNormal,
                                (; mean=RegressionOutcome(), sd=Exponential(0.5)),
                            ),
                        ),
                        3,
                        1,
                    );
                    transformation=vec,
                ),
                noise=Regression(Intercept(Normal(-1, 0.5)); transformation=exp),
            );
            #The varying intercepts of the participants are correlated across the three regressions
            default_priors=DefaultRegressionPriors(; correlation=LKJCholeskyPrior(2.0)),
        ),
    ),
    #Full models with a downstream model that regresses data on what the sessions did, whose Turing.jl model reads the states that the sessions saved and the parameters that the parameter model gave on every evaluation, so that the gradient of its log density goes back through the sessions. The measurement is the measured inverse temperature of the shared sessions, which every timestep of a session has the same value of
    full_model_case(
        "Downstream regression on a state for each timestep, without missing values",
        DistributionsJl();
        pair=pair_named("Baseline"),
        missing_values=false,
        parameters_model=PARAMETERS_MODEL_OF_DOWNSTREAM_CASES,
        downstream_model=RegressionDownstreamModel((;
            measured_inverse_temperature=Regression(
                Intercept(Normal(0, 1)),
                ContinuousPredictor(:expected_reward, Normal(0, 1));
                transformation=FAMILY_OF_DOWNSTREAM_CASES,
            ),
        )),
    ),
    #A regression with a row for each session, on a parameter of the session, whose measurement is missing in one session and sampled there, as a continuous latent variable
    full_model_case(
        "Downstream regression on a parameter for each session, with a sampled measurement, without missing values",
        DistributionsJl();
        pair=pair_named("Baseline"),
        missing_values=false,
        parameters_model=PARAMETERS_MODEL_OF_DOWNSTREAM_CASES,
        downstream_model=RegressionDownstreamModel(;
            per_session=(;
                inverse_temperature_measured_in_two=Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:inverse_temperature, Normal(0, 1));
                    transformation=FAMILY_OF_DOWNSTREAM_CASES,
                ),
            ),
            impute_missing_data=true,
        ),
    ),
    #Both kinds of regression together, with varying intercepts of the participants in the one with a row for each timestep
    full_model_case(
        "Downstream regressions for each timestep and for each session, with varying effects, without missing values",
        DistributionsJl();
        pair=pair_named("Baseline"),
        missing_values=false,
        parameters_model=PARAMETERS_MODEL_OF_DOWNSTREAM_CASES,
        downstream_model=RegressionDownstreamModel(
            (;
                measured_inverse_temperature=Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:expected_reward, Normal(0, 1)),
                    VaryingEffects(:participant, Intercept(Exponential(1)));
                    transformation=FAMILY_OF_DOWNSTREAM_CASES,
                ),
            );
            per_session=(;
                age=Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:learning_rate, Normal(0, 1));
                    transformation=FAMILY_OF_DOWNSTREAM_CASES,
                ),
            ),
        ),
    ),
    #Two downstream models in a NamedTuple, which run one after the other, each with its variables under its name
    full_model_case(
        "Two downstream models in a NamedTuple, for each timestep and for each session, without missing values",
        DistributionsJl();
        pair=pair_named("Baseline"),
        missing_values=false,
        parameters_model=PARAMETERS_MODEL_OF_DOWNSTREAM_CASES,
        downstream_model=(;
            by_timestep=RegressionDownstreamModel((;
                measured_inverse_temperature=Regression(
                    Intercept(Normal(0, 1)),
                    ContinuousPredictor(:expected_reward, Normal(0, 1));
                    transformation=FAMILY_OF_DOWNSTREAM_CASES,
                ),
            )),
            by_session=RegressionDownstreamModel(;
                per_session=(;
                    age=Regression(
                        Intercept(Normal(0, 1)),
                        ContinuousPredictor(:learning_rate, Normal(0, 1));
                        transformation=FAMILY_OF_DOWNSTREAM_CASES,
                    ),
                ),
            ),
        ),
    ),
    #A downstream model that scores a column of measured values around a state of the sessions, with the family of such a regression and without coefficients, so that the gradient of its log density goes back through the sessions too
    full_model_case(
        "A measured state for each timestep, without missing values",
        DistributionsJl();
        pair=pair_named("Baseline"),
        missing_values=false,
        parameters_model=PARAMETERS_MODEL_OF_DOWNSTREAM_CASES,
        downstream_model=MeasurementDownstreamModel(
            Measurement(
                :expected_reward,
                FAMILY_OF_DOWNSTREAM_CASES;
                column=:measured_inverse_temperature,
            ),
        ),
    ),
    #The same around a state of the environment model, which the sessions run for it, where no value of the data is missing: the environment samples the drift of its level on every timestep, so the gradient of the measured values' log density goes through the level that the environment saved to the drifts
    full_model_case(
        "A measured state of the environment for each timestep, without missing values",
        DistributionsJl();
        pair=pair_named("Baseline with SamplingWithinTimestepEnvironment"),
        missing_values=false,
        parameters_model=PARAMETERS_MODEL_OF_DOWNSTREAM_CASES,
        downstream_model=MeasurementDownstreamModel(
            Measurement(
                :environment__level,
                FAMILY_OF_DOWNSTREAM_CASES;
                column=:measured_inverse_temperature,
            ),
        ),
    ),
]

#Every case whose variables are continuous, and which has variables
function turing_cases()
    cases = []
    for case in session_cases(DistributionsJl())
        #A model without real parameters has none to differentiate
        case.name in SESSION_CASE_NAMES || continue
        isempty(real_numbers(case.cognitive_parameters)) && continue
        model = session_with_flat_priors(case)
        initialization = InitFromParams(
            (; real_parameters=real_numbers(case.cognitive_parameters)), InitFromPrior()
        )
        with_values = session_model(
            TuringBackend(),
            case.session_info,
            case.cognitive_parameters,
            case.environment_parameters,
        )
        push!(
            cases,
            log_density_case(case.name, "sessions", model, initialization, with_values),
        )
    end
    for case in sessions_cases(DistributionsJl())
        isempty(real_numbers(case.cognitive_parameters)) && continue
        model = sessions_with_flat_priors(case)
        initialization = InitFromParams(
            (; real_parameters=real_numbers(case.cognitive_parameters)), InitFromPrior()
        )
        with_values = multiple_sessions_model(
            TuringBackend(),
            case.sessions_info,
            case.cognitive_parameters,
            case.environment_parameters,
        )
        push!(
            cases,
            log_density_case(case.name, "sessions", model, initialization, with_values),
        )
    end
    #Every full model without missing values, but the one that has none anyway
    full_models = [
        [
            merge(case, (; name="$(case.name), without missing values")) for
            case in full_model_cases(DistributionsJl(); missing_values=false) if
            case.name != "Independent parameters without missing values"
        ];
        filter(
            case -> case.name in FULL_MODEL_CASE_NAMES_WITH_MISSING_VALUES,
            full_model_cases(DistributionsJl()),
        );
        TURING_FULL_MODEL_CASES
    ]
    for case in full_models
        model = full_model(
            TuringBackend(),
            case.sessions_info,
            case.parameters_model;
            case.full_model_keywords...,
        )
        push!(cases, log_density_case(case.name, "full_models", model, InitFromPrior()))
    end
    #The selections with a model whose parameters turn invalid, and the sessions whose vectors have one variance
    for case in [SHRINKING_SELECTION_CASES; ONE_VARIANCE_CASES]
        push!(
            cases,
            log_density_case(
                case.name,
                "sessions",
                session_with_flat_priors(case),
                InitFromParams(
                    (; real_parameters=real_numbers(case.cognitive_parameters)),
                    InitFromPrior(),
                ),
                session_model(
                    TuringBackend(),
                    case.session_info,
                    case.cognitive_parameters,
                    case.environment_parameters,
                ),
            ),
        )
    end
    return filter(case -> case !== nothing && !isempty(case.x), cases)
end

const TURING_CASES = turing_cases()
