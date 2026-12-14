using CognitiveModeling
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

#Whether this process runs on macOS without bounds checks forced on, as the suite does on one's own Mac, but not on CI,
#which runs Linux
on_macos_without_bounds_checks() = Sys.isapple() && Base.JLOptions().check_bounds != 1

# Gradients that are wrong or throw because of a bug or a limitation in a backend, which the
# package doesn't work around. Their tests are marked broken, so that the suite passes while the
# bug is there, and a fix shows up as an unexpected pass. A bug that kills the process, which no
# test can catch, says kills_the_process = true, and its tests are skipped, so that a fix doesn't
# show up, and the bug must be checked by hand. A bug that only happens in some settings says
# only_when, a function which tells whether this process is in them, and is tested as any other
# case elsewhere. A gradient that is only wrong when it is prepared at another point says
# only_when_prepared_elsewhere = true. Each entry has the bug, the backends and the test cases it
# hits. The documentation page on automatic differentiation lists the same bugs, so update both
# together.

const KNOWN_FAILURES = [
    (;
        bug="Enzyme without runtime activity throws an EnzymeRuntimeActivityError on every full model, and on many sessions: those with imputed values, of models whose outputs are numbers from a normal distribution, vectors or NamedTuples, of a model which uses the sizes of the timesteps, and with an environment which samples within a timestep. Turing.jl's own tests run Enzyme only with runtime activity. The sessions of the baseline and of most models whose outputs are choices pass",
        backends=["Enzyme forward", "Enzyme reverse"],
        cases=[
            "ManyAttributes with its environment, environment starts",
            "ManyAttributes with a missing confidence, environment starts",
            "ManyAttributes with a missing cue observed, environment starts",
            "VectorAttributes with its environment, environment starts",
            "VectorAttributes with missing elements of its ratings, environment starts",
            "VectorAttributes with missing elements of its rewards observed, environment starts",
            "NamedTupleAttributes with its environment, environment starts",
            "NamedTupleAttributes with a missing time, environment starts",
            "ContinuousOutput with its environment, environment starts",
            "ContinuousOutput with a missing rating, environment starts",
            "ContinuousOutput with a missing reward observed, environment starts",
            "UsesTimestepSize with its environment, environment starts",
            "Baseline with SamplingWithinTimestepEnvironment with its environment, environment starts",
            "Baseline with SamplingWithinTimestepEnvironment with a missing reward observed, environment starts",
            "ManyAttributes with a missing confidence and a missing report, environment starts",
            "ContinuousOutput, sessions, environment starts",
            "Independent parameters, without missing values",
            "Independent parameters, agent starts, without missing values",
            "Identical parameters, without missing values",
            "A parameter fixed by keyword, without missing values",
            "Hierarchical parameters, centered and non-centered, without missing values",
            "A regression with every kind of term, without missing values",
            "Composite parameters, without missing values",
            "Environment parameters estimated, without missing values",
            "A parameter that is a vector, without missing values",
            "Every feature with a regression, without missing values",
            "Parameters that can turn invalid, without missing values",
            "A selection per timestep of two models, without missing values",
            "A selection per timestep of two models with several outputs, without missing values",
            "A selection of one of two models, with how common each is, without missing values",
            "A selection of one of two models with several outputs, without missing values",
            "A model with submodels, with prefixes, without missing values",
            "A parameter that is a vector",
            "Every feature with a regression",
            "A selection per timestep of two models with several outputs",
            "A selection of one of two models with several outputs",
        ],
    ),
    (;
        bug="Enzyme throws an IllegalTypeAnalysisException, in every form, on a session where an action or an observation is a vector which is missing on one timestep and imputed: the imputed vector is a view of the vector of parameters, a SubArray, which meets the recorded vectors, each a Vector{Float64}, in the loop over the timesteps. Enzyme.jl issue 4106 reports it. A workaround is possible if it is needed: returning an imputed array as an Array of its own from turing_impute_value makes reverse mode with runtime activity right on the session with a missing vector action and on its full model, though not on the session with a missing vector observation",
        backends=[
            "Enzyme forward",
            "Enzyme reverse",
            "Enzyme forward, runtime activity",
            "Enzyme reverse, runtime activity",
        ],
        cases=[
            "VectorAttributes with a missing ratings, environment starts",
            "VectorAttributes with a missing rewards observed, environment starts",
        ],
    ),
    (;
        bug="Enzyme with runtime activity throws the same IllegalTypeAnalysisException, of Enzyme.jl issue 4106, on a full model of such sessions, with a parameter that is a vector and vectors of ratings that are missing and imputed. Without runtime activity, the EnzymeRuntimeActivityError above comes first, and in reverse mode on macOS without bounds checks the LLVMException below does",
        backends=["Enzyme forward, runtime activity", "Enzyme reverse, runtime activity"],
        cases=["A parameter that is a vector"],
    ),
    (;
        bug="Enzyme throws an IllegalTypeAnalysisException, in every form, when a value of one of two types goes from one timestep to the next: on the model with every feature, whose choice is NoValue on some timesteps among outputs of other kinds, and on sessions where the agent starts, so that an observation which is a number or imputed is carried to the next timestep, and on a session whose confidence, among outputs of other kinds, isn't imputed where it is missing, so that it is a number on some timesteps and UnimputedMissingValue on others. A choice that isn't imputed, as the only output of its model, is right. Without runtime activity, the full models throw the EnzymeRuntimeActivityError above instead. It is related to Enzyme.jl issue 4031, on a value that is one of two NamedTuples",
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
            "ManyAttributes with a missing confidence not imputed, environment starts",
            "ContinuousOutput, sessions, agent starts",
            "Every feature with a regression, without missing values",
            "Every feature with a regression",
        ],
    ),
    (;
        bug="Enzyme forward without runtime activity throws an EnzymeRuntimeActivityError on sessions with their environment whose outputs are NoValue on some timesteps, where the session scores its actions in the product of its outputs: the type of the product isn't known there, so the call that scores the actions is chosen at runtime, and Enzyme reports constant memory stored with what it differentiates. They passed with Distributions.jl's product of a NamedTuple, which the product of the outputs replaced so that pointwise log-likelihoods split every kind of output. With runtime activity it is right, and Turing.jl's own tests run Enzyme only with it. Not reported yet",
        backends=["Enzyme forward"],
        cases=[
            "OutputNotEveryTimestep with its environment, environment starts",
            "Baseline with OutputNotEveryTimestepEnvironment with its environment, environment starts",
            "Baseline with OutputNotEveryTimestepEnvironment with its environment, agent starts",
            "Baseline with NoOutputBeforeFirstInputEnvironment with its environment, environment starts",
        ],
    ),
    (;
        bug="Enzyme reverse, with and without runtime activity, throws a TypeError, that a RefValue was given where a value was expected, when an output of a model is NoValue on some timesteps, so that it has two types in the loop over the timesteps. Enzyme.jl issue 4044 reports it",
        backends=["Enzyme reverse", "Enzyme reverse, runtime activity"],
        cases=[
            "OutputNotEveryTimestep with its environment, environment starts",
            "Baseline with OutputNotEveryTimestepEnvironment with its environment, environment starts",
            "Baseline with OutputNotEveryTimestepEnvironment with its environment, agent starts",
        ],
    ),
    (;
        bug="Enzyme forward with runtime activity throws an EnzymeNoDerivativeError for the log density of a normal distribution over vectors whose covariance depends on what is differentiated, since it has no forward rule for LAPACK's triangular solve, trtrs, which Enzyme.jl issue 1991 reports. Without runtime activity, the EnzymeRuntimeActivityError above comes first. Reverse mode is right",
        backends=["Enzyme forward, runtime activity"],
        cases=[
            "VectorAttributes with its environment, environment starts",
            "VectorAttributes with missing elements of its ratings, environment starts",
            "VectorAttributes with missing elements of its rewards observed, environment starts",
            "A parameter that is a vector, without missing values",
        ],
    ),
    (;
        bug="Enzyme reverse with runtime activity throws an LLVMException on macOS without bounds checks, \"Referring to an instruction in another function!\", when it links its code for the full model with a parameter that is a vector, with and without missing values. LLVM's GVN pass makes a load in one function refer to a load in another, which llvm/llvm-project#223456 fixes, after LLVM 20.1.8 of Julia 1.13.4. With --check-bounds=yes, and on CI's Linux, it is right without missing values, and with them it throws the IllegalTypeAnalysisException above. Not reported to Enzyme.jl yet",
        backends=["Enzyme reverse, runtime activity"],
        only_when=on_macos_without_bounds_checks,
        cases=[
            "A parameter that is a vector, without missing values",
            "A parameter that is a vector",
        ],
    ),
    (;
        bug="Enzyme forward with runtime activity throws an EnzymeNoDerivativeError on the full model of a regression with correlated varying effects, since it has no forward rule for BLAS's product of a triangular matrix and a matrix, trmm, with which the Cholesky factor of the correlation matrix, sampled from an LKJCholesky, multiplies the standard normal values of the coefficients. Reverse mode with runtime activity is right. Without runtime activity, the EnzymeRuntimeActivityError above comes first. Not reported yet",
        backends=["Enzyme forward, runtime activity"],
        cases=["A regression with every kind of term, without missing values"],
    ),
    (;
        bug="ReverseDiff's compiled tape records the path through the code at the point where it is compiled, and the tests compile it at another point too, where a session whose stopping criterion is met once a value passes a threshold, which the session checks on every timestep, ends on another timestep, so the tape gives the gradient of that path, with no error. This is a limitation of compiled tapes, which the page on automatic differentiation describes among its pitfalls",
        backends=["ReverseDiff, compiled tape"],
        only_when_prepared_elsewhere=true,
        cases=["WithStoppingCriterion with its environment, environment starts"],
    ),
    (;
        bug="ReverseDiff, also with a compiled tape, throws an InexactError on sessions of a model whose actions are numbers from a normal distribution, when the agent starts: the first action of a session, before any reward, has a mean that is a constant, so that its distribution has another type of tracked numbers than the later ones, and Distributions.jl's product_distribution makes their means a TrackedReal{Real}, whose log ReverseDiff can't take. Not reported yet",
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
    (;
        bug="Mooncake forward throws the same UndefRefError on a session in which elements of a vector are missing on some timesteps and imputed one at a time, differentiated as a function that holds the LogDensityFunction. A Turing.jl model whose variables are some elements of an array is right on its own, so it comes with the session, whose timesteps without imputed elements have nothing assigned. Mooncake reverse is right",
        backends=["Mooncake forward"],
        cases=[
            "VectorAttributes with missing elements of its ratings, environment starts",
            "VectorAttributes with missing elements of its rewards observed, environment starts",
        ],
    ),
]

#The known failure of a case and a backend on this system, or nothing. One that kills the process is looked for first,
#so that it is never run
function known_failure(case_name, backend_name)
    function matches(failure)
        return backend_name in failure.backends &&
               case_name in failure.cases &&
               get(failure, :only_when, Returns(true))()
    end
    index = findfirst(
        failure -> matches(failure) && get(failure, :kills_the_process, false),
        KNOWN_FAILURES,
    )
    index === nothing && (index = findfirst(matches, KNOWN_FAILURES))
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
            elseif get(failure, :kills_the_process, false)
                # Not run, since the backend would end the suite
                @test_skip DI.gradient(f, backend, x) ≈ reference rtol = 1.0e-6
                @test_skip DI.gradient(
                    f, DI.prepare_gradient(f, backend, x .+ 0.25), backend, x
                ) ≈ reference rtol = 1.0e-6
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
