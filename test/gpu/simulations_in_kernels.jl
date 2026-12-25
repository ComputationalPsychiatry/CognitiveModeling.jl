### SIMULATIONS OF EVERY PAIR OF MODELS INSIDE A KERNEL ###

#The sum of the real numbers in what a model sampled, which adds nothing for anything else, such as a marker
sum_of_sampled(value::Real) = Float64(value)
sum_of_sampled(values::Tuple) = sum(sum_of_sampled, values; init=0.0)
sum_of_sampled(values::NamedTuple) = sum_of_sampled(Base.values(values))
sum_of_sampled(values::AbstractArray) = sum(sum_of_sampled, values; init=0.0)
sum_of_sampled(value) = 0.0

#A session of a pair of models as a simulation runs it, with the package's function for a timestep of both models and
#nothing saved, and the sum of what the two models sampled. It runs as it is in a kernel and in Julia
function simulate_without_saving(
    model,
    environment,
    cognitive_parameters,
    environment_parameters,
    who_starts,
    observation_map,
    action_map,
    timestep_sizes,
    n_timesteps,
    rng,
)
    #The parameters as a simulation gives them to the models
    cognitive_parameters = bundle_parameters(
        model, merge_default_parameters(model, cognitive_parameters)
    )
    environment_parameters = bundle_parameters(
        environment, merge_default_parameters(environment, environment_parameters)
    )

    #The values from before the first timestep
    state = initial_state(
        model, InitializationContext(cognitive_parameters, rng, who_starts)
    )
    environment_state = initial_state(
        environment, InitializationContext(environment_parameters, rng, who_starts)
    )
    before_first_timestep = (;
        state,
        action=output_before_first_timestep(model),
        environment=(;
            state=environment_state, observation=output_before_first_timestep(environment)
        ),
    )

    #The first timestep, whose values have other types than those before it
    timestep_values = simulate_timestep_both_models(
        who_starts,
        model,
        environment,
        cognitive_parameters,
        environment_parameters,
        SaveTrajectories(),
        SaveTrajectories(),
        observation_map,
        action_map,
        rng,
        size_of_timestep(timestep_sizes, 1),
        before_first_timestep,
    )
    total =
        sum_of_sampled(timestep_values.action) +
        sum_of_sampled(timestep_values.environment.observation)

    #Loop through the other timesteps
    for t in 2:n_timesteps
        timestep_values = simulate_timestep_both_models(
            who_starts,
            model,
            environment,
            cognitive_parameters,
            environment_parameters,
            SaveTrajectories(),
            SaveTrajectories(),
            observation_map,
            action_map,
            rng,
            size_of_timestep(timestep_sizes, t),
            timestep_values,
        )
        total +=
            sum_of_sampled(timestep_values.action) +
            sum_of_sampled(timestep_values.environment.observation)
    end
    return total
end

#One session for each work item, each with a generator of its own
@kernel function simulate_sessions!(
    totals,
    generator_states,
    model,
    environment,
    cognitive_parameters,
    environment_parameters,
    who_starts,
    observation_map,
    action_map,
    timestep_sizes,
    n_timesteps,
)
    session = @index(Global)
    @inbounds totals[session] = simulate_without_saving(
        model,
        environment,
        cognitive_parameters,
        environment_parameters,
        who_starts,
        observation_map,
        action_map,
        timestep_sizes,
        n_timesteps,
        WorkItemGenerator(generator_states, session),
    )
end

#A kernel takes plain data, so the vectors among the parameters, and the sizes of the timesteps, are static vectors
as_plain_data(values::AbstractVector) = SVector{length(values)}(values)
as_plain_data(values::NamedTuple) = map(as_plain_data, values)
as_plain_data(value) = value

#What a pair of models is simulated with: the models with a kind of distributions, and the pair's own settings
function simulation_arguments(pair, distributions, who_starts, n_timesteps)
    keywords = get(pair, :keywords, (;))
    timestep_sizes = if haskey(keywords, :timestep_sizes)
        as_plain_data(sizes_of_timesteps(keywords, n_timesteps))
    else
        1
    end
    return (
        pair.model(distributions),
        pair.environment(distributions),
        as_plain_data(pair.cognitive_parameters),
        as_plain_data(pair.environment_parameters),
        who_starts,
        get(keywords, :observation_map, nothing),
        get(keywords, :action_map, nothing),
        timestep_sizes,
        n_timesteps,
    )
end

#The total of each session of a pair, simulated in a kernel on the backend, and by the same loop in Julia
function simulated_in_kernel(arguments, n_sessions)
    totals = on_backend(zeros(n_sessions))
    generator_states = on_backend(generator_seeds(n_sessions))
    run_kernel(simulate_sessions!, totals, generator_states, arguments...; n=n_sessions)
    return Array(totals)
end
function simulated_in_julia(arguments, n_sessions)
    generator_states = generator_seeds(n_sessions)
    return [
        simulate_without_saving(arguments..., WorkItemGenerator(generator_states, session))
        for session in 1:n_sessions
    ]
end

#Every pair of models of the shared code, those of the selections of models among them, with either side starting and
#with both kinds of distributions that sample
const PAIRS_IN_KERNELS = [
    MODEL_PAIRS
    SELECTION_PAIR
    SAMPLED_SELECTION_PAIR
    SELECTION_PER_TIMESTEP_PAIR
    SAMPLED_SELECTION_PER_TIMESTEP_PAIR
    SELECTION_WITH_SEVERAL_OUTPUTS_PAIR
    SELECTION_PER_TIMESTEP_WITH_SEVERAL_OUTPUTS_PAIR
]
const DISTRIBUTIONS_IN_KERNELS = (
    ("distributions written by hand", ByHand()), ("Distributions.jl", DistributionsJl())
)

#Simulations that can't run inside a kernel, with what stops each. Their tests are marked broken, so that the suite
#passes while the limit is there, and a change that lifts it shows up as an unexpected pass. Each entry has the limit and
#the cases it stops, with both kinds of distributions. An entry with only_sometimes = true stops its cases on some
#systems and in some orders only, so its tests are skipped. The page of the documentation on GPUs lists the same limits,
#so update both together
const KNOWN_FAILURES = [
    (;
        limit="A kernel takes plain data, and a Symbol isn't, so a parameter that is a Symbol can't be given to one",
        cases=[
            "WithSymbolParameter, $strategy, $starts" for
            strategy in ("learning", "guessing"), (_, starts) in WHO_STARTS
        ],
    ),
    (;
        limit="A kernel takes plain data, and the observations of a FixedObservationsEnvironment are vectors, so one can't be given to a kernel",
        cases=[
            "$pair, $starts" for pair in (
                "Baseline with fixed observations, some missing",
                "VectorAttributes with fixed observations",
                "VectorAttributes with fixed observations, some missing",
                "NamedTupleAttributes with fixed observations",
            ),
            (_, starts) in WHO_STARTS
        ],
    ),
    (;
        limit="A kernel can't make a Vector, which the models with vectors among their states and outputs make on every timestep",
        cases=["VectorAttributes, $starts" for (_, starts) in WHO_STARTS],
    ),
    (;
        limit="A kernel can't make a Vector, so a state that is one only runs when the compiler can do without the Vector, which depends on the system and on who starts",
        only_sometimes=true,
        cases=[
            "$name, $starts" for name in (
                "StateChangedInPlace",
                "StateChangedInPlaceSavedWithDeepcopy",
                "WithSubmodelChangedInPlace",
            ),
            (_, starts) in WHO_STARTS
        ],
    ),
    (;
        limit="A model that gives NoValue in place of a distribution on some timesteps, or that leaves its outputs out with a no_output flag for each of several, and two models that both leave outputs out, change the types of the values of a timestep while the simulation runs, in more ways than the compiler follows, and a kernel only runs code whose types are known when it is compiled. One model that leaves outputs out with one flag runs in one",
        cases=[
            "$name, $starts" for name in (
                "OutputNotEveryTimestep",
                "Baseline with OutputNotEveryTimestepEnvironment",
                "LeavesOutputsOut, separate flags",
                "EveryFeature",
                "EveryFeatureWithoutSampling",
            ),
            (_, starts) in WHO_STARTS
        ],
    ),
]

@testset "Simulations of every pair of models in a kernel" begin
    n_sessions = 8
    n_timesteps = 10
    case_names = [
        "$(pair.name), $starts" for pair in PAIRS_IN_KERNELS, (_, starts) in WHO_STARTS
    ]

    @testset "Every known failure names cases that exist" begin
        for failure in KNOWN_FAILURES
            @test all(name -> name in case_names, failure.cases)
        end
    end

    @testset "$(pair.name), $starts, $kind" for pair in PAIRS_IN_KERNELS,
        (who_starts, starts) in WHO_STARTS,
        (kind, distributions) in DISTRIBUTIONS_IN_KERNELS

        test_same_in_kernel_as_in_julia(
            simulated_in_kernel,
            simulated_in_julia,
            simulation_arguments(pair, distributions, who_starts, n_timesteps),
            n_sessions,
            known_failure(KNOWN_FAILURES, "$(pair.name), $starts"),
        )
    end
end
