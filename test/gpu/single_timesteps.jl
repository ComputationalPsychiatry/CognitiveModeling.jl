## Single timesteps with simulate_timestep, in a kernel and broadcast over sessions ##

#A session of a cognitive model and an environment with simulate_timestep, the environment first on each timestep, with
#the checks of the names and of the domains of the parameters, and the sum of what the two models sampled. The models
#take each other's outputs under the names they are given, so it is for pairs without a map of names. It runs as it is
#in a kernel and in Julia
function simulate_with_single_timesteps(
    model, environment, cognitive_parameters, environment_parameters, n_timesteps, rng
)
    #The first timestep starts from the initial state of each model
    observation, environment_state, _ = simulate_timestep(
        environment,
        input_before_first_timestep(environment);
        parameters=environment_parameters,
        rng,
        warn_on_invalid_parameters=false,
    )
    action, state, _ = simulate_timestep(
        model,
        observation;
        parameters=cognitive_parameters,
        rng,
        warn_on_invalid_parameters=false,
    )
    total = sum_of_sampled(action) + sum_of_sampled(observation)

    #The other timesteps continue from what the one before returned
    for _ in 2:n_timesteps
        observation, environment_state, _ = simulate_timestep(
            environment,
            action;
            parameters=environment_parameters,
            rng,
            previous_state=environment_state,
            previous_output=observation,
            warn_on_invalid_parameters=false,
        )
        action, state, _ = simulate_timestep(
            model,
            observation;
            parameters=cognitive_parameters,
            rng,
            previous_state=state,
            previous_output=action,
            warn_on_invalid_parameters=false,
        )
        total += sum_of_sampled(action) + sum_of_sampled(observation)
    end
    return total
end

#One session for each work item, each with a generator of its own
@kernel function simulate_with_single_timesteps!(
    totals,
    generator_states,
    model,
    environment,
    cognitive_parameters,
    environment_parameters,
    n_timesteps,
)
    session = @index(Global)
    @inbounds totals[session] = simulate_with_single_timesteps(
        model,
        environment,
        cognitive_parameters,
        environment_parameters,
        n_timesteps,
        WorkItemGenerator(generator_states, session),
    )
end

#The totals of sessions with single timesteps, from a kernel with one session for each work item
function single_timesteps_in_kernel(arguments, n_sessions)
    totals = on_backend(zeros(n_sessions))
    run_kernel(
        simulate_with_single_timesteps!,
        totals,
        on_backend(generator_seeds(n_sessions)),
        arguments...;
        n=n_sessions,
    )
    return Array(totals)
end

#The same sessions in Julia, each with a generator that starts as that of its work item
function single_timesteps_in_julia(arguments, n_sessions)
    generator_states = generator_seeds(n_sessions)
    return [
        simulate_with_single_timesteps(
            arguments..., WorkItemGenerator(generator_states, session)
        ) for session in 1:n_sessions
    ]
end

#What simulate_timestep can't do in a kernel, each with its limit and the pairs it stops, as the known failures of
#the simulations. The page of the documentation on GPUs lists the same limits, so update both together
const KNOWN_FAILURES_OF_SINGLE_TIMESTEPS = [(;
    limit="simulate_timestep warns when the parameters turn invalid, which a kernel can't do. With warn_on_invalid_parameters = false, the call that warns is only left out of the kernel when the compiler puts the code of simulate_timestep into the code that calls it, which depends on the model",
    only_sometimes=true,
    cases=["WithInvalidParameters"],
),]

#A generator that gives one number from 0 to 1, drawn beforehand, for a timestep that draws once
struct GivenUniformNumber <: AbstractRNG
    number::Float64
end
function Random.rand(
    rng::GivenUniformNumber, ::Random.SamplerTrivial{Random.CloseOpen01{Float64}}
)
    return rng.number
end

#The first timestep of the baseline model on a reward, and a later timestep from what the one before returned, each
#with the number it draws its choice with. Functions of positional arguments, to broadcast over sessions
function first_timestep(model, parameters, reward, uniform_number)
    return simulate_timestep(
        model,
        (; reward);
        parameters,
        rng=GivenUniformNumber(uniform_number),
        warn_on_invalid_parameters=false,
    )
end
function later_timestep(model, parameters, returned, reward, uniform_number)
    choice, state, _ = returned
    return simulate_timestep(
        model,
        (; reward);
        parameters,
        rng=GivenUniformNumber(uniform_number),
        previous_state=state,
        previous_output=choice,
        warn_on_invalid_parameters=false,
    )
end

#The choices of sessions of the baseline model over the timesteps of the rewards, a matrix of timesteps by sessions,
#with one timestep of every session at a time, on arrays of a type
function choices_by_broadcasting(array_type, model, parameters, rewards, uniform_numbers)
    parameters = array_type(parameters)
    returned = first_timestep.(
        Ref(model), parameters, array_type(rewards[1, :]), array_type(uniform_numbers[1, :])
    )
    choices = [Array(map(values -> values[1].choice, returned))]
    for t in 2:size(rewards, 1)
        returned = later_timestep.(
            Ref(model),
            parameters,
            returned,
            array_type(rewards[t, :]),
            array_type(uniform_numbers[t, :]),
        )
        push!(choices, Array(map(values -> values[1].choice, returned)))
    end
    return reduce(hcat, choices)
end

@testset "Single timesteps with simulate_timestep" begin
    n_sessions = 8
    n_timesteps = 10

    #A plain pair, one whose parameters have domains, which are checked on every timestep, one with submodels, and one
    #whose parameters can turn invalid, which is a known failure
    names = ("Baseline", "WithDomains", "WithSubmodels", "WithInvalidParameters")

    @testset "Every known failure names a pair that is tested" begin
        for failure in KNOWN_FAILURES_OF_SINGLE_TIMESTEPS
            @test all(name -> name in names, failure.cases)
        end
    end

    @testset "$name in a kernel, $kind" for name in names,
        (kind, distributions) in DISTRIBUTIONS_IN_KERNELS

        pair = pair_named(name)
        arguments = (
            pair.model(distributions),
            pair.environment(distributions),
            pair.cognitive_parameters,
            pair.environment_parameters,
            n_timesteps,
        )
        test_same_in_kernel_as_in_julia(
            single_timesteps_in_kernel,
            single_timesteps_in_julia,
            arguments,
            n_sessions,
            known_failure(KNOWN_FAILURES_OF_SINGLE_TIMESTEPS, name),
        )
    end

    #JLArrays.jl's array is the type of a GPU's arrays on the CPU: it compiles a broadcast as a kernel, and reading
    #single elements of it is an error, as it is slow on a GPU
    @testset "Broadcast over sessions on a GPU's kind of array, $kind" for (
            kind, distributions
        ) in DISTRIBUTIONS_IN_KERNELS

        pair = pair_named("Baseline")
        model = pair.model(distributions)
        parameters = [
            merge(pair.cognitive_parameters, (; learning_rate=session / (n_sessions + 1)))
            for session in 1:n_sessions
        ]
        rng = Xoshiro(1)
        rewards = Float64.(rand(rng, n_timesteps, n_sessions) .< 0.7)
        uniform_numbers = rand(rng, n_timesteps, n_sessions)

        on_gpu_arrays = choices_by_broadcasting(
            JLArray, model, parameters, rewards, uniform_numbers
        )
        in_julia = choices_by_broadcasting(
            Array, model, parameters, rewards, uniform_numbers
        )
        @test on_gpu_arrays == in_julia
        @test size(on_gpu_arrays) == (n_sessions, n_timesteps)
    end
end
