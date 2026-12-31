using CognitiveModeling
#The regression of one parameter, which is public but not exported
using CognitiveModeling: Regression, Measurement
using Test
using ADTypes
using DifferentiationInterface: DifferentiationInterface as DI
using Enzyme: Const, Forward, Reverse, set_runtime_activity
using FiniteDifferences: central_fdm, grad
using ForwardDiff: ForwardDiff
using Mooncake: Mooncake
using ReverseDiff: ReverseDiff
using Turing

include("turing_cases.jl")

# Every form of every supported backend, as in test/ad_and_reactant/ad/runtests.jl. The functions are marked constant
# for Enzyme, as Turing.jl does, because the derivative data is in x alone: the function holds a
# VarInfo which is written during evaluation, which Enzyme otherwise refuses as not read-only.
const BACKENDS = [
    "ForwardDiff" => AutoForwardDiff(),
    "ForwardDiff, chunk size 1" => AutoForwardDiff(; chunksize=1),
    "ReverseDiff" => AutoReverseDiff(),
    "ReverseDiff, compiled tape" => AutoReverseDiff(; compile=true),
    "Enzyme forward" => AutoEnzyme(; mode=Forward, function_annotation=Const),
    "Enzyme reverse" => AutoEnzyme(; mode=Reverse, function_annotation=Const),
    "Enzyme forward, runtime activity" =>
        AutoEnzyme(; mode=set_runtime_activity(Forward), function_annotation=Const),
    "Enzyme reverse, runtime activity" =>
        AutoEnzyme(; mode=set_runtime_activity(Reverse), function_annotation=Const),
    "Mooncake reverse" => AutoMooncake(),
    "Mooncake forward" => AutoMooncakeForward(),
]

#The two parts of the cases: sessions, the models of one or several sessions, and full_models, the full models with a
#parameter model. An argument that names a part selects it, and every part runs when none is named, so that CI can test a
#backend whose gradients of every case need more memory than a runner has in a job for each part:
#julia --project=<this folder> <this folder>/runtests.jl "Enzyme forward" full_models
const PARTS = ("sessions", "full_models")
const NAMED_PARTS = filter(argument -> argument in PARTS, ARGS)
const SELECTED_PARTS = isempty(NAMED_PARTS) ? collect(PARTS) : NAMED_PARTS

#The backends that this run tests: every one when the suite is run without arguments other than parts, and otherwise
#those whose names start with one of the other arguments, such as Enzyme or "Enzyme forward", so that CI can test the
#backends in jobs of their own: julia --project=<this folder> <this folder>/runtests.jl ForwardDiff ReverseDiff
const BACKEND_ARGUMENTS = filter(argument -> !(argument in PARTS), ARGS)
const SELECTED_BACKENDS = filter(BACKENDS) do (name, backend)
    return isempty(BACKEND_ARGUMENTS) ||
           any(prefix -> startswith(name, prefix), BACKEND_ARGUMENTS)
end
isempty(SELECTED_BACKENDS) && throw(
    ArgumentError(
        "No backend's name starts with any of $(BACKEND_ARGUMENTS). The backends are $(first.(BACKENDS)), and the parts of the cases $(PARTS).",
    ),
)

# Gradients that are wrong or throw because of a bug or a limitation in a backend, which the
# package doesn't work around. Their tests are marked broken, so that the suite passes while the
# bug is there, and a fix shows up as an unexpected pass. A gradient that is only wrong when it is
# prepared at another point says only_when_prepared_elsewhere = true. Each entry has the bug, the
# backends and the test cases it hits. The documentation page on automatic differentiation lists
# the same bugs, so update both together.

const KNOWN_FAILURES = [
    (;
        bug="Enzyme without runtime activity throws an EnzymeRuntimeActivityError on the full models with a regression, of a parameter or of a downstream model, with a downstream model of measured values, with a parameter that is a vector or with a selection of models, but those of the two entries below, and on many sessions: those with missing values, imputed or not, of models whose outputs are numbers from a normal distribution, vectors or NamedTuples, with an environment which samples within a timestep, with fixed observations that are vectors or NamedTuples, or come from their prior where they are missing, and of models that leave every output out on some timesteps with one no_output flag. Turing.jl's own tests run Enzyme only with runtime activity. The other full models pass, and so do the sessions of the baseline and of most models whose outputs are choices",
        backends=["Enzyme forward", "Enzyme reverse"],
        cases=[
            "ManyAttributes with its environment, environment starts",
            "ManyAttributes with a missing confidence, environment starts",
            "ManyAttributes with a missing cue observed, environment starts",
            "VectorAttributes with its environment, environment starts",
            "VectorAttributes with one variance with its environment, environment starts",
            "A selection per timestep of two models whose vectors have one variance, environment starts",
            "NamedTupleAttributes with its environment, environment starts",
            "ContinuousOutput with its environment, environment starts",
            "ContinuousOutput with a missing rating, environment starts",
            "ContinuousOutput with a missing reward observed, environment starts",
            "Baseline with SamplingWithinTimestepEnvironment with its environment, environment starts",
            "Baseline with SamplingWithinTimestepEnvironment with a missing reward observed, environment starts",
            "Baseline with fixed observations, some missing with its environment, environment starts",
            "Baseline with fixed observations, some missing with a missing reward observed, environment starts",
            "VectorAttributes with fixed observations with its environment, environment starts",
            "VectorAttributes with fixed observations, some missing with its environment, environment starts",
            "VectorAttributes with fixed observations, some missing with a missing rewards observed, environment starts",
            "NamedTupleAttributes with fixed observations with its environment, environment starts",
            "LeavesOutputsOut, one flag with its environment, environment starts",
            "Baseline with LeavesOutputsOutEnvironment with its environment, environment starts",
            "ManyAttributes with a missing confidence and a missing report, environment starts",
            "ManyAttributes with a missing confidence not imputed, environment starts",
            "Baseline with a missing choice not imputed, environment starts",
            "ContinuousOutput, sessions, environment starts",
            "ContinuousOutput, sessions, agent starts",
            "A regression with every kind of term, without missing values",
            "A regression conditioned on a column, without missing values",
            "A regression with data for two of three sessions, without missing values",
            "Regressions combined into a vector, and into a distribution, without missing values",
            "Regressions with submodels, without missing values",
            "Regressions in a matrix, with a distribution each, without missing values",
            "A parameter that is a vector, without missing values",
            "A selection per timestep of two models, without missing values",
            "A selection per timestep of two models with several outputs, without missing values",
            "A selection of one of two models, with how common each is, without missing values",
            "A selection of one of two models, whose probabilities a regression gives, without missing values",
            "A selection of one of two models with several outputs, without missing values",
            "A selection per timestep of two models with several outputs",
            "A selection of one of two models with several outputs",
            "Downstream regression on a state for each timestep, without missing values",
            "Downstream regression on a parameter for each session, with a sampled measurement, without missing values",
            "Downstream regressions for each timestep and for each session, with varying effects, without missing values",
            "Two downstream models in a NamedTuple, for each timestep and for each session, without missing values",
            "A measured state for each timestep, without missing values",
            "A measured state of the environment for each timestep, without missing values",
        ],
    ),
    (;
        bug="Enzyme throws an IllegalTypeAnalysisException, in every form, on a session where an action or an observation is a vector which is missing on one timestep and imputed: the imputed vector is a view of the vector of parameters, a SubArray, which meets the recorded vectors, each a Vector{Float64}, in the loop over the timesteps. So does a full model of such sessions, with a parameter that is a vector. Enzyme.jl issue 4106 reports it. A workaround is possible if it is needed: returning an imputed array as an Array of its own from turing_impute_value makes reverse mode with runtime activity right on the session with a missing vector action and on its full model, though not on the session with a missing vector observation",
        backends=[
            "Enzyme forward",
            "Enzyme reverse",
            "Enzyme forward, runtime activity",
            "Enzyme reverse, runtime activity",
        ],
        cases=[
            "VectorAttributes with a missing ratings, environment starts",
            "VectorAttributes with a missing rewards observed, environment starts",
            "A parameter that is a vector",
        ],
    ),
    (;
        bug="Enzyme throws an IllegalTypeAnalysisException, in every form, when a value of a timestep has one of several types: on the model with every feature, whose choice is left out on some timesteps among outputs of other kinds, and on a session of a model that leaves outputs out on some timesteps with a no_output flag for each of several. A session of a model that leaves every output out together, with one flag, is right with runtime activity. It is related to Enzyme.jl issue 4031, on a value that is one of two NamedTuples",
        backends=[
            "Enzyme forward",
            "Enzyme reverse",
            "Enzyme forward, runtime activity",
            "Enzyme reverse, runtime activity",
        ],
        cases=[
            "EveryFeature with its environment, environment starts",
            "EveryFeature with a missing rating, environment starts",
            "EveryFeature with its environment, agent starts",
            "EveryFeatureWithoutSampling with its environment, environment starts",
            "Every feature with a regression, without missing values",
            "Every feature with a regression",
            "LeavesOutputsOut, separate flags with its environment, environment starts",
        ],
    ),
    (;
        bug="Enzyme reverse, with and without runtime activity, throws a TypeError, that a RefValue was given where a value was expected, or an EnzymeNoTypeError when the observation is a vector, when an output of a model is NoValue on some timesteps, or an observation is fixed on some and comes from its prior on the others, so that it has two types in the loop over the timesteps. With fixed observations, the EnzymeRuntimeActivityError above comes first without runtime activity. Enzyme.jl issue 4044 reports it",
        backends=["Enzyme reverse", "Enzyme reverse, runtime activity"],
        cases=[
            "OutputNotEveryTimestep with its environment, environment starts",
            "Baseline with OutputNotEveryTimestepEnvironment with its environment, environment starts",
            "Baseline with OutputNotEveryTimestepEnvironment with its environment, agent starts",
            "Baseline with fixed observations, some missing with its environment, environment starts",
            "Baseline with fixed observations, some missing with a missing reward observed, environment starts",
            "VectorAttributes with fixed observations, some missing with its environment, environment starts",
            "VectorAttributes with fixed observations, some missing with a missing rewards observed, environment starts",
        ],
    ),
    (;
        bug="ReverseDiff's compiled tape records the path through the code at the point where it is compiled, and the tests compile it at another point too, where a session whose stopping criterion is met once a value passes a threshold, which the session checks on every timestep, ends on another timestep, so the tape gives the gradient of that path, with no error. This is a limitation of compiled tapes, which the page on automatic differentiation describes among its pitfalls",
        backends=["ReverseDiff, compiled tape"],
        only_when_prepared_elsewhere=true,
        cases=["WithStoppingCriterion with its environment, environment starts"],
    ),
    (;
        bug="ReverseDiff, also with a compiled tape, throws an InexactError on sessions of a model whose actions are numbers from a normal distribution, when the agent starts: the first action of a session, before any reward, has a mean that is a constant, so that its distribution has another type of tracked numbers than the later ones, and Distributions.jl's product_distribution makes their means a TrackedReal{Real}, whose log ReverseDiff can't take. ReverseDiff.jl issue 345 reports it",
        backends=["ReverseDiff", "ReverseDiff, compiled tape"],
        cases=["ContinuousOutput, sessions, agent starts"],
    ),
    (;
        bug="Mooncake forward throws an UndefRefError on several sessions where only some have latent variables. Preparing its cache, it reads every element of the arrays that the differentiated function holds, here through the closure over the LogDensityFunction, and DynamicPPL's GrowableArray has elements that aren't assigned for the sessions without latent variables. Mooncake.jl issue 1476 reports it. Turing.jl's samplers, which differentiate through LogDensityFunction(model; adtype), aren't affected",
        backends=["Mooncake forward"],
        cases=[
            "ContinuousOutput, sessions, environment starts",
            "ContinuousOutput, sessions, agent starts",
        ],
    ),
]

#The known failure of a case and a backend, or nothing
function known_failure(case_name, backend_name)
    matches(failure) = backend_name in failure.backends && case_name in failure.cases
    index = findfirst(matches, KNOWN_FAILURES)
    return index === nothing ? nothing : KNOWN_FAILURES[index]
end

@testset "AD backends on Turing.jl models" begin
    @testset "Every known failure names test cases and backends that exist" begin
        for failure in KNOWN_FAILURES
            @test all(name -> any(case -> case.name == name, TURING_CASES), failure.cases)
            @test all(
                name -> any(backend -> first(backend) == name, BACKENDS), failure.backends
            )
        end
    end

    @testset "$(case.name)" for case in
                                filter(case -> case.part in SELECTED_PARTS, TURING_CASES)
        (; f, x) = case
        reference = grad(central_fdm(5, 1), f, x)[1]

        @testset "$name" for (name, backend) in SELECTED_BACKENDS
            failure = known_failure(case.name, name)
            if failure === nothing
                # With an absolute tolerance too, since some cases have a gradient of zero, which finite differences give
                # up to rounding: a model without outputs, and models which guess or don't learn, whose parameters
                # don't change the log density
                @test DI.gradient(f, backend, x) ≈ reference rtol = 1.0e-6 atol = 1.0e-10

                # Prepare at a different point, so that stale compiled tapes get caught
                preparation = DI.prepare_gradient(f, backend, x .+ 0.25)
                @test DI.gradient(f, preparation, backend, x) ≈ reference rtol = 1.0e-6 atol =
                    1.0e-10
            elseif get(failure, :only_when_prepared_elsewhere, false)
                # Right when prepared at the point itself, and broken when prepared at another
                @test DI.gradient(f, backend, x) ≈ reference rtol = 1.0e-6 atol = 1.0e-10
                @test_broken DI.gradient(
                    f, DI.prepare_gradient(f, backend, x .+ 0.25), backend, x
                ) ≈ reference rtol = 1.0e-6 atol = 1.0e-10
            else
                # Broken until the bug is fixed, which then shows up as an unexpected pass
                @test_broken DI.gradient(f, backend, x) ≈ reference rtol = 1.0e-6
                @test_broken DI.gradient(
                    f, DI.prepare_gradient(f, backend, x .+ 0.25), backend, x
                ) ≈ reference rtol = 1.0e-6
            end
        end
    end
end
