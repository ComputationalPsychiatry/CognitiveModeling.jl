using CognitiveModeling
using Test
using ADTypes
using DifferentiationInterface: DifferentiationInterface as DI
using Enzyme: Const, Forward, Reverse, set_runtime_activity
using FiniteDifferences: central_fdm, grad
using ForwardDiff: ForwardDiff
using Mooncake: Mooncake
using ReverseDiff: ReverseDiff

using Random: AbstractRNG, Xoshiro

#The code that the suites share, the package in test/common: the models of the tests and the simulation cases
using CommonTestFunctionality

#The cases of the suite, each differentiated as the sum of every real number that it saved: every simulation case with the
#means of the distributions, which is deterministic, so that the gradient goes all the way round the loop, and those of
#the baseline and of the models that sample within a timestep with the distributions written by hand, which sample from
#a seeded Xoshiro
const SAMPLED_CASES = (
    "Baseline, environment starts",
    "Baseline, agent starts",
    "SamplingWithinTimestep, environment starts",
    "SamplingWithinTimestep, agent starts",
    "Baseline with SamplingWithinTimestepEnvironment, environment starts",
    "Baseline with SamplingWithinTimestepEnvironment, agent starts",
)
#Each case with the function that is differentiated, which holds only the case's own function
function with_sum(case)
    run = case.run
    return merge(case, (; f=x -> sum_of_reals(run(x))))
end
#The cases that reproduce a bug in a backend which the shared cases don't hit
include("bug_reproducers.jl")

#The shared simulation cases, of which those of selections with a model that has a stopping criterion and no method of
#invalid_timestep warn of it when they are made
function cases_with(distributions)
    return @test_logs (:warn, r"no method of CognitiveModeling.invalid_timestep") match_mode =
        :any simulation_cases(distributions)
end

const TEST_CASES = [
    map(with_sum, filter(case -> case.differentiated, cases_with(Means())));
    [
        merge(with_sum(case), (; name="$(case.name), sampled")) for
        case in cases_with(ByHand()) if case.name in SAMPLED_CASES
    ];
    BUG_REPRODUCERS
]

# Every form of every supported backend. Zygote is left out on purpose, because the
# package uses for loops. The Turing.jl models have their own suite in
# test/extensions/turing/ad, so that the package is tested without Turing.jl here. The
# functions are marked constant for Enzyme, because the derivative data is in x alone: each
# case's function holds the models, the data and the forms of the parameters, which aren't
# differentiated, some of them in vectors, which Enzyme otherwise refuses as not read-only.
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

#The backends that this run tests: every one when the suite is run without arguments, and otherwise those whose names
#start with one of the arguments, such as Enzyme or "Enzyme forward", so that CI can test the backends in jobs of their
#own: julia --project=<this folder> <this folder>/runtests.jl ForwardDiff ReverseDiff
const SELECTED_BACKENDS = filter(BACKENDS) do (name, backend)
    return isempty(ARGS) || any(prefix -> startswith(name, prefix), ARGS)
end
isempty(SELECTED_BACKENDS) && throw(
    ArgumentError(
        "No backend's name starts with any of $(ARGS). The backends are $(first.(BACKENDS)).",
    ),
)

# Gradients that are wrong or throw because of a bug or a limitation in a backend, which the
# package doesn't work around. Their tests are marked broken, so that the suite passes while the
# bug is there, and a fix shows up as an unexpected pass. Each entry has the bug, the backends and
# the test cases it hits, and an entry whose gradient is only wrong when it is prepared at another
# point has only_when_prepared_elsewhere = true. The documentation page on automatic
# differentiation lists the same bugs, so update both together.
const KNOWN_FAILURES = [
    (;
        bug="Enzyme reverse gives wrong gradients, with no error, through a loop that samples from a Xoshiro",
        backends=["Enzyme reverse", "Enzyme reverse, runtime activity"],
        cases=["Choices and rewards sampled from a Xoshiro for 30 timesteps, agent starts"],
    ),
    (;
        bug="Enzyme with runtime activity gives wrong gradients (forward) or throws (reverse) when a state read from an untyped field starts as a constant, as an agent's does",
        backends=["Enzyme forward, runtime activity", "Enzyme reverse, runtime activity"],
        cases=[
            "An agent and an environment, $starts" for
            starts in ("environment starts", "agent starts")
        ] ∪ [
            "An agent and an environment saving the states only, $starts" for
            starts in ("environment starts", "agent starts")
        ] ∪ [
            "An agent and an environment simulated twice, $starts" for
            starts in ("environment starts", "agent starts")
        ] ∪ [
            "An agent and an environment reset before the second simulation, $starts" for
            starts in ("environment starts", "agent starts")
        ],
    ),
    (;
        bug="Enzyme without runtime activity throws an EnzymeRuntimeActivityError when the observations of a FixedObservationsEnvironment have two types, such as a reward that is NoValue on some timesteps, or are vectors. Observations that are numbers are right",
        backends=["Enzyme forward", "Enzyme reverse"],
        cases=[
            "Baseline with fixed observations that aren't always given, environment starts",
            "Baseline with fixed observations that aren't always given, agent starts",
            "VectorAttributes with fixed observations, environment starts",
            "VectorAttributes with fixed observations, agent starts",
            "VectorAttributes with fixed observations, some missing, environment starts",
            "VectorAttributes with fixed observations, some missing, agent starts",
        ],
    ),
    (;
        bug="Enzyme, with and without runtime activity, throws an IllegalTypeAnalysisException when the observations of a FixedObservationsEnvironment have two types, and the trajectories of the cognitive model are saved without those of the environment. Saving those of both, or the states only, is right with runtime activity",
        backends=[
            "Enzyme forward",
            "Enzyme reverse",
            "Enzyme forward, runtime activity",
            "Enzyme reverse, runtime activity",
        ],
        cases=[
            "Baseline with fixed observations that aren't always given saving the cognitive model only, environment starts",
            "Baseline with fixed observations that aren't always given saving the cognitive model only, agent starts",
        ],
    ),
    (;
        bug="Enzyme reverse, with and without runtime activity, throws a TypeError, that a RefValue was given where a value was expected, or an EnzymeNoTypeError, when an output of a model is NoValue on some timesteps, so that it has two types in the loop over the timesteps",
        backends=["Enzyme reverse", "Enzyme reverse, runtime activity"],
        cases=[
            "OutputNotEveryTimestep, environment starts",
            "OutputNotEveryTimestep, agent starts",
            "Baseline with OutputNotEveryTimestepEnvironment, environment starts",
            "Baseline with OutputNotEveryTimestepEnvironment, agent starts",
            "Baseline with OutputNotEveryTimestepEnvironment saving the states only, environment starts",
            "Baseline with OutputNotEveryTimestepEnvironment saving the states only, agent starts",
            "Baseline with NoOutputBeforeFirstInputEnvironment, environment starts",
        ],
    ),
    (;
        bug="Enzyme forward, with and without runtime activity, gives wrong gradients, with no error, when the cognitive model's action is NoValue on some timesteps and the environment starts. It is right when the agent starts. Enzyme.jl issue 4295 reports a smaller case, which is right with runtime activity",
        backends=["Enzyme forward", "Enzyme forward, runtime activity"],
        cases=["OutputNotEveryTimestep, environment starts"],
    ),
    (;
        bug="Enzyme reverse, with and without runtime activity, gives wrong gradients, with no error, when a model leaves outputs out on some timesteps with a flag for each of several, and they are saved. It is right when only the states are saved, and wrong in the same way when the model gives NoValue for them instead. Not reported yet",
        backends=["Enzyme reverse", "Enzyme reverse, runtime activity"],
        cases=[
            "LeavesOutputsOut, separate flags, environment starts",
            "LeavesOutputsOut, separate flags, agent starts",
        ],
    ),
    (;
        bug="Enzyme throws an IllegalTypeAnalysisException in every form when a state changes type after the first timestep of a simulation, as an integer that is a number from the first reward on, which comes after the first timestep when the agent starts, and when a model leaves its outputs out on some timesteps with one flag, and they are saved, so that the values of a timestep have one of two types, as it does on the model with every feature, whose choice is left out among outputs of other kinds, also when only its states are saved. A state that has another type only before the first timestep, as that integer when the environment starts, is right, since the initial timestep is kept apart from the states after it",
        backends=[
            "Enzyme forward",
            "Enzyme reverse",
            "Enzyme forward, runtime activity",
            "Enzyme reverse, runtime activity",
        ],
        cases=[
            "StateChangesType, agent starts",
            "EveryFeatureWithoutSampling, environment starts",
            "EveryFeatureWithoutSampling, agent starts",
            "EveryFeatureWithoutSampling as an agent with an environment, environment starts",
            "EveryFeatureWithoutSampling as an agent with an environment, agent starts",
            "EveryFeatureWithoutSampling continuing from a given state and action, environment starts",
            "EveryFeatureWithoutSampling continuing from a given state and action, agent starts",
            "EveryFeatureWithoutSampling saving the states only, environment starts",
            "EveryFeatureWithoutSampling saving the states only, agent starts",
            "LeavesOutputsOut, one flag, environment starts",
            "LeavesOutputsOut, one flag, agent starts",
            "Baseline with LeavesOutputsOutEnvironment, environment starts",
            "Baseline with LeavesOutputsOutEnvironment, agent starts",
        ],
    ),
    (;
        bug="ReverseDiff's compiled tape records the path through the code at the point where it is compiled, and the tests compile it at another point too, where a simulation that stops once a value passes a threshold, whose parameters turn invalid on another timestep, that samples its choices and rewards, or of a selection whose model is ruled out or stops on another timestep, takes another path, so the tape gives the gradient of that path, with no error. This is a limitation of compiled tapes, which the page on automatic differentiation describes among its pitfalls",
        backends=["ReverseDiff, compiled tape"],
        only_when_prepared_elsewhere=true,
        cases=[
            "WithStoppingCriterion, environment starts",
            "WithStoppingCriterion, agent starts",
            "WithStoppingCriterion until its criterion is met, environment starts",
            "WithStoppingCriterion until its criterion is met, agent starts",
            "WithInvalidParameters from an expected reward above the highest valid one, environment starts",
            "Baseline, environment starts, sampled",
            "Baseline, agent starts, sampled",
            "SamplingWithinTimestep, environment starts, sampled",
            "SamplingWithinTimestep, agent starts, sampled",
            "Baseline with SamplingWithinTimestepEnvironment, environment starts, sampled",
            "Baseline with SamplingWithinTimestepEnvironment, agent starts, sampled",
            "ModelSelection per timestep of the baseline and WithInvalidParameters, environment starts",
            "ModelSelection per timestep of the baseline and WithStoppingCriterion, environment starts",
            "ModelSelection of the baseline and WithInvalidParameters from a state that selects the baseline, environment starts",
            "ModelSelection of the baseline and WithInvalidParameters from a state that selects WithInvalidParameters, environment starts",
            "ModelSelection of the baseline and WithStoppingCriterion from a state that selects the baseline, environment starts",
            "ModelSelection of the baseline and WithStoppingCriterion from a state that selects WithStoppingCriterion, environment starts",
        ],
    ),
    (;
        bug="Enzyme without runtime activity throws an EnzymeRuntimeActivityError on simulations of a ModelSelection of the baseline and WithStoppingCriterion that start from a given state, and of a ModelSelection per timestep that samples its model, of the baseline and WithStoppingCriterion or WithInvalidParameters, at the store of the selection's state into the vector of saved states, whose flags of invalid_models, combined with | with those of the timestep before, Enzyme can't deduce the type of. The error asks for runtime activity, with which they are right. Not reported yet",
        backends=["Enzyme forward", "Enzyme reverse"],
        cases=[
            "ModelSelection of the baseline and WithStoppingCriterion from a state that selects the baseline, environment starts",
            "ModelSelection of the baseline and WithStoppingCriterion from a state that selects WithStoppingCriterion, environment starts",
            "ModelSelection per timestep of the baseline and WithInvalidParameters, environment starts",
            "ModelSelection per timestep of the baseline and WithStoppingCriterion, environment starts",
        ],
    ),
]

#The known failure of a case and a backend, or nothing
function known_failure(case_name, backend_name)
    index = findfirst(
        failure -> backend_name in failure.backends && case_name in failure.cases,
        KNOWN_FAILURES,
    )
    return index === nothing ? nothing : KNOWN_FAILURES[index]
end

@testset "AD backends" begin
    @testset "Every known failure names test cases and backends that exist" begin
        for failure in KNOWN_FAILURES
            @test all(name -> any(case -> case.name == name, TEST_CASES), failure.cases)
            @test all(
                name -> any(backend -> first(backend) == name, BACKENDS), failure.backends
            )
        end
    end

    #The absolute tolerance is for a gradient of zero, as that of a simulation that ends on its first timestep, which keeps
    #nothing that depends on the point: finite differences then give noise around 1e-11, which no relative tolerance takes
    @testset "$(case.name)" for case in TEST_CASES
        (; f, x) = case
        reference = grad(central_fdm(5, 1), f, x)[1]

        @testset "$name" for (name, backend) in SELECTED_BACKENDS
            failure = known_failure(case.name, name)
            if failure === nothing
                @test DI.gradient(f, backend, x) ≈ reference rtol = 1.0e-6 atol = 1.0e-8

                # Prepare at a different point, so that stale compiled tapes get caught
                preparation = DI.prepare_gradient(f, backend, x .+ 0.25)
                @test DI.gradient(f, preparation, backend, x) ≈ reference rtol = 1.0e-6 atol =
                    1.0e-8
            elseif get(failure, :only_when_prepared_elsewhere, false)
                # Right when prepared at the point itself, and broken when prepared at another
                @test DI.gradient(f, backend, x) ≈ reference rtol = 1.0e-6 atol = 1.0e-8
                @test_broken DI.gradient(
                    f, DI.prepare_gradient(f, backend, x .+ 0.25), backend, x
                ) ≈ reference rtol = 1.0e-6 atol = 1.0e-8
            else
                # Broken until the bug is fixed, which then shows up as an unexpected pass
                @test_broken DI.gradient(f, backend, x) ≈ reference rtol = 1.0e-6 atol =
                    1.0e-8
                @test_broken DI.gradient(
                    f, DI.prepare_gradient(f, backend, x .+ 0.25), backend, x
                ) ≈ reference rtol = 1.0e-6 atol = 1.0e-8
            end
        end
    end
end
