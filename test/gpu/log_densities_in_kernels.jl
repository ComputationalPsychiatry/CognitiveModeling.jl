### THE LOG DENSITY OF THE ACTIONS OF SESSIONS, COMPUTED IN A KERNEL ###
#What a fit does with a cognitive model, as a session written by hand: on each timestep the model receives the
#observation in the data, and the action in the data is scored under the distribution that the model gives. A kernel
#does it for one session per work item, with the data in arrays on the device

#A generator for a model that samples nothing, which only fills the generator's place in the context
struct NoGenerator <: AbstractRNG end

#The log density of a value under a distribution written by hand, and under one of Distributions.jl
function log_density_of(distribution, value)
    return CommonTestFunctionality.log_density(distribution, value)
end
function log_density_of(distribution::Distributions.Distribution, value)
    return Distributions.logpdf(distribution, value)
end

#The log density of each action of a timestep under its distribution, added up
function log_density_of_actions(distributions::NamedTuple, actions::NamedTuple)
    return sum(map(log_density_of, values(distributions), values(actions)); init=0.0)
end

#The log density of the actions of one session, a column of the data, given its observations. It runs as it is in a
#kernel and in Julia
function log_density_of_session(
    model, parameters, who_starts, observations, actions, session
)
    parameters = bundle_parameters(model, merge_default_parameters(model, parameters))
    state = initial_state(
        model, InitializationContext(parameters, NoGenerator(), who_starts)
    )

    #The first timestep, before which there is no action
    output = timestep_model(
        model,
        ModelContext(
            first_observation_received(who_starts, model, observations, session),
            state,
            output_before_first_timestep(model),
            parameters,
            1,
            NoGenerator(),
            who_starts,
        ),
    )
    log_density = log_density_of_actions(output.output_distribution, actions[1, session])

    #Loop through the other timesteps
    for t in 2:size(actions, 1)
        output = timestep_model(
            model,
            ModelContext(
                observation_received(who_starts, observations, t, session),
                output.new_state,
                actions[t - 1, session],
                parameters,
                1,
                NoGenerator(),
                who_starts,
            ),
        )
        log_density += log_density_of_actions(
            output.output_distribution, actions[t, session]
        )
    end
    return log_density
end

#The observation that the cognitive model receives on a timestep: that of the timestep when the environment starts, and
#that of the timestep before when it starts itself, which on the first timestep is none yet
function first_observation_received(::EnvironmentStarts, model, observations, session)
    return observations[1, session]
end
function first_observation_received(::AgentStarts, model, observations, session)
    return input_before_first_timestep(model)
end
function observation_received(::EnvironmentStarts, observations, t, session)
    return observations[t, session]
end
observation_received(::AgentStarts, observations, t, session) = observations[t - 1, session]

#The log density of one session for each work item
@kernel function log_densities_of_sessions!(
    log_densities, model, parameters, who_starts, observations, actions
)
    session = @index(Global)
    @inbounds log_densities[session] = log_density_of_session(
        model, parameters, who_starts, observations, actions, session
    )
end

#The observations and the actions of sessions of a pair, simulated in Julia, each in a matrix of timesteps by sessions.
#The initial timestep isn't saved, which has markers where the timesteps have values
function simulated_data(pair, distributions, who_starts, n_sessions, n_timesteps)
    simulations = [
        simulate_session(
            pair.model(distributions),
            pair.environment(distributions);
            who_starts,
            n_steps=n_timesteps,
            cognitive_parameters=pair.cognitive_parameters,
            environment_parameters=pair.environment_parameters,
            rng=Xoshiro(session),
            save_cognitive_trajectories=SaveTrajectories(;
                inputs=SaveEverything(),
                outputs=SaveEverything(),
                save_initial_timestep=false,
            ),
        ) for session in 1:n_sessions
    ]
    observations = reduce(hcat, [simulation.observations for simulation in simulations])
    actions = reduce(hcat, [simulation.actions for simulation in simulations])
    return observations, actions
end

#Pairs whose cognitive model samples nothing of its own and whose observations and actions are plain data on every
#timestep, with a choice of two options, a number, several outputs, an action that the next timestep reads, submodels
#and values with components
const PAIRS_TO_SCORE = [
    "Baseline",
    "ContinuousOutput",
    "ManyAttributes",
    "DependsOnPreviousOutput",
    "WithSubmodels",
    "NamedTupleAttributes",
]

@testset "The log density of the actions of sessions in a kernel" begin
    n_sessions = 8
    n_timesteps = 10

    @testset "$name, $starts, $kind" for name in PAIRS_TO_SCORE,
        (who_starts, starts) in WHO_STARTS,
        (kind, distributions) in DISTRIBUTIONS_IN_KERNELS

        pair = pair_named(name)
        model = pair.model(distributions)
        parameters = as_plain_data(pair.cognitive_parameters)
        observations, actions = simulated_data(
            pair, distributions, who_starts, n_sessions, n_timesteps
        )

        #The data is plain, as arrays on a device hold it
        @test isbitstype(eltype(observations)) && isbitstype(eltype(actions))

        log_densities = on_backend(zeros(n_sessions))
        run_kernel(
            log_densities_of_sessions!,
            log_densities,
            model,
            parameters,
            who_starts,
            on_backend(observations),
            on_backend(actions);
            n=n_sessions,
        )
        in_julia = [
            log_density_of_session(
                model, parameters, who_starts, observations, actions, session
            ) for session in 1:n_sessions
        ]
        @test Array(log_densities) ≈ in_julia
        @test all(isfinite, in_julia)
    end
end
