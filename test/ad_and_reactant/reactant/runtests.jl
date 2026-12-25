using CognitiveModeling
using Test
using Enzyme: Enzyme, Reverse
using FiniteDifferences: central_fdm, grad
using Reactant: Reactant, @jit

#The code that the suites share, the package in test/common: the models of the tests and the simulation cases. And the
#sessions run by hand
using CommonTestFunctionality
include("../session_by_hand.jl")

# The test cases read their parameters from a vector one number at a time. The package doesn't need this
Reactant.allowscalar(true)

# Checks that a function of a vector gives the same number when Reactant compiles it, and that its compiled gradient is
# that of finite differences. Reactant differentiates through Enzyme. The absolute tolerance is for a gradient of zero,
# as that of a simulation that ends on its first timestep, which keeps nothing that depends on the point: finite
# differences then give noise around 1e-11, which no relative tolerance takes
function test_compiled(f, x; gradient=true)
    x_reactant = Reactant.to_rarray(x)

    @testset "Compiled function" begin
        @test Float64(@jit f(x_reactant)) ≈ f(x) rtol = 1.0e-8
    end

    #A log density of -Inf has no gradient to compare
    gradient || return nothing

    @testset "Compiled gradient" begin
        gradient_function(y) = Enzyme.gradient(Reverse, f, y)[1]
        reference = grad(central_fdm(5, 1), f, x)[1]
        @test Array(@jit gradient_function(x_reactant)) ≈ reference rtol = 1.0e-6 atol =
            1.0e-8
    end
end

# A generator of Reactant, which it traces, with the seed of a case, made anew for every run, since a compiled run
# advances the seed that it is given
function reactant_generator(case)
    return Reactant.ReactantRNG(Reactant.to_rarray(case.traced_generator_seed))
end

# The uniform number in the middle of the probability of a model of a selection, which samples that model
function uniform_number_sampling(model, probabilities)
    probability_before = sum(probabilities[1:(model - 1)]; init=0)
    return Float64(probability_before + probabilities[model] / 2)
end

# Checks that a case whose selection samples its model, compiled with a generator of Reactant, gives the number that the
# simulation in Julia gives when it samples the same models, and that its compiled gradient is that of finite differences
# of the simulation in Julia. The models sampled are read from the selected models in the states that the compiled
# simulation saved: a selection per timestep has none before its first timestep, and one per session has the model it
# drew once in every state
function test_compiled_with_generator(case)
    x_reactant = Reactant.to_rarray(case.x)
    simulate = case.simulate_with_generator
    sum_of_trajectories = case.sum_of_trajectories
    total(x, rng) = sum_of_trajectories(simulate(x, rng))
    selected_models(x, rng) =
        Tuple(state.selected_model for state in simulate(x, rng).states)

    #The simulation in Julia samples the models that the compiled one drew
    compiled_models = @jit selected_models(x_reactant, reactant_generator(case))
    sampled = [Int(model) for model in compiled_models if !(model isa NoInitialValue)]
    numbers = [
        uniform_number_sampling(model, case.selection_probabilities) for model in sampled
    ]
    in_julia(x) = total(x, GivenUniformNumbers(numbers))

    @testset "Compiled function" begin
        @test Float64(@jit total(x_reactant, reactant_generator(case))) ≈ in_julia(case.x) rtol =
            1.0e-8
    end
    @testset "Compiled gradient" begin
        gradient_function(x, rng) = Enzyme.gradient(Reverse, y -> total(y, rng), x)[1]
        reference = grad(central_fdm(5, 1), in_julia, case.x)[1]
        @test Array(@jit gradient_function(x_reactant, reactant_generator(case))) ≈
            reference rtol = 1.0e-6 atol = 1.0e-8
    end
end

@testset "Reactant" begin
    #Every simulation case with a gradient that Reactant can compile, with the means of the distributions, as the sum of
    #every number that it saved. The cases of selections with a model that has a stopping criterion and no method of
    #invalid_timestep warn of it when they are made
    cases = filter(
        case -> case.reactant && case.differentiated,
        (@test_logs (:warn, r"no method of CognitiveModeling.invalid_timestep") match_mode =
            :any simulation_cases(Means())),
    )
    @testset "$(case.name)" for case in filter(
        case -> !haskey(case, :simulate_with_generator), cases
    )
        run = case.run
        test_compiled(x -> sum_of_reals(run(x)), case.x)
    end

    #The cases whose selections sample their model, with a generator of Reactant, so that the number of the selected model
    #is traced, and the selection keeps what the sampled model gave without branching
    @testset "$(case.name), with a generator of Reactant" for case in filter(
        case -> haskey(case, :simulate_with_generator), cases
    )
        test_compiled_with_generator(case)
    end

    # The functions for use within the model of an inference backend, in sessions that are run by hand
    @testset "Sessions run by hand" begin
        @testset "A session run by hand has the log density that is worked out on paper" begin
            # With a learning rate of 0.5, the expected reward is 0.75 after the reward 1 and 0.375 after the reward 0,
            # so with an inverse temperature of 2 the two choices have the probabilities below
            logistic(value) = 1 / (1 + exp(-value))
            session_info = SessionInfo(
                LearnsRewards{ChoiceByHand}(),
                (; reward=[1.0, 0.0]),
                (; choice=[true, false]);
                who_starts=EnvironmentStarts(),
            )
            @test log_density_by_hand(
                session_by_hand,
                session_info,
                (; learning_rate=0.5, inverse_temperature=2.0),
                (;),
                (),
                0.0,
            ) ≈ log(logistic(0.5)) + log(1 - logistic(-0.25))
        end

        @testset "$(case.name)" for case in SESSION_BY_HAND_CASES
            test_compiled(case.f, case.x; gradient=get(case, :gradient, true))
        end
    end
end
