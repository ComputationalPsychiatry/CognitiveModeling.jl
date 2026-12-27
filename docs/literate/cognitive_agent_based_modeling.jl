# # Cognitive agent-based modeling
#
# *This page is a sketch of a tutorial.*
#
# An agent-based model simulates many agents that act on each other. When each agent is a
# cognitive model, what a group does follows from how its members learn and choose.
# [Agents.jl](https://juliadynamics.github.io/Agents.jl/stable/) runs such simulations. This
# page simulates an economic game between cognitive agents, fits the cognitive model to what
# each player did, plays the game again with the fitted parameters, and last fits a whole
# simulation at once.

using Agents
using CognitiveModeling
using Random: Xoshiro
using Statistics: mean
using Turing

# ## The game and the model of a player
#
# In a public goods game, each player of a group has 20 points in every round, and gives as
# many of them as they want to the group. What is given is multiplied and shared equally, so
# the group does best when everyone gives everything, and each player does best by giving
# nothing. At the end of a round, everyone sees what the others gave on average.
#
# Many people give about as much as they expect from the others. The model of a player has
# that expectation as its state. It learns it from what the others gave, and gives a share
# of it, its cooperation, with some noise:

struct ConditionalCooperator <: AbstractCognitiveModel end

function CognitiveModeling.attribute_names(model::ConditionalCooperator)
    return ModelAttributes(;
        parameters=(:learning_rate, :cooperation, :noise),
        states=:expected_from_others,
        inputs=:given_by_others,
        outputs=:contribution,
    )
end

function CognitiveModeling.initialize_state(
    model::ConditionalCooperator, context::InitializationContext
)
    return (; expected_from_others=10.0)
end

function CognitiveModeling.timestep_model(
    model::ConditionalCooperator, context::ModelContext
)
    (; learning_rate, cooperation, noise) = context.parameters
    (; expected_from_others) = context.previous_state
    (; given_by_others) = context.input

    #Learn from what the others gave in the round before, which there isn't in the first
    if !(given_by_others isa NoInitialValue)
        expected_from_others += learning_rate * (given_by_others - expected_from_others)
    end

    #Give a share of what is expected, between nothing and all of the points
    contribution = truncated(
        Normal(cooperation * expected_from_others, noise); lower=0, upper=20
    )
    return ModelOutput((; contribution), (; expected_from_others))
end

# ## Simulating the game
#
# Each player is an agent of Agents.jl, which holds a cognitive model with its parameters
# and its state, an [`InstantiatedModel`](@ref), beside its group, what it gave and what it
# saw of the others:

@agent struct Player(NoSpaceAgent)
    group::Int
    mind::InstantiatedModel
    contribution::Any
    given_by_others::Any
end

# In a round, every player gives something, and then everyone sees what the others gave.
# [`simulate_timestep!`](@ref) runs the model of a player on what the player saw last, and
# returns what it does:

function contribute!(player, game)
    observation = (; player.given_by_others)
    action = simulate_timestep!(player.mind, observation; rng=abmrng(game))
    player.contribution = action.contribution
    return nothing
end

function show_contributions!(game)
    for player in allagents(game)
        player.given_by_others = mean(
            other.contribution for
            other in allagents(game) if other.group == player.group && other !== player
        )
    end
    return nothing
end

function public_goods_game(
    parameters_of_players, groups; (agent_step!)=contribute!, keywords...
)
    game = StandardABM(
        Player;
        agent_step!,
        (model_step!)=show_contributions!,
        container=Vector,
        scheduler=Schedulers.ByID(),
        keywords...,
    )
    for (parameters, group) in zip(parameters_of_players, groups)
        mind = InstantiatedModel(ConditionalCooperator(), parameters)
        add_agent!(
            game;
            group,
            mind,
            contribution=NoInitialValue(),
            given_by_others=NoInitialValue(),
        )
    end
    return game
end

# Twelve players, who differ in how much they cooperate, play 20 rounds in three groups. The
# data has a row for each player in each round, as that of an experiment does. The first
# round is played before Agents.jl collects data, since the columns take the types of what
# the agents hold then:

function play!(game, n_rounds)
    step!(game, 1)
    data, _ = run!(game, n_rounds - 1; adata=[:group, :contribution, :given_by_others])
    return data
end

groups = repeat(1:3; outer=4)
true_players = [
    (; learning_rate=0.4, cooperation, noise=1.5) for
    cooperation in range(0.75, 1.15; length=12)
]
data = play!(public_goods_game(true_players, groups; rng=Xoshiro(1)), 20)
first(data, 5)

# ## Fitting the players
#
# Each player is a session, whose observations are what the others gave. A player gives
# first and then sees the others, so the agent starts. The others don't have to be modeled
# to fit a player: what they gave is in the data, and nothing else of them reaches the
# player. So the players of a game are fitted as the participants of any other experiment:

sessions_info = MultipleSessionsInfo(
    ConditionalCooperator(),
    data;
    observation_columns=:given_by_others,
    action_columns=:contribution,
    session_columns=:id,
    who_starts=AgentStarts(),
)
priors = (; learning_rate=Beta(2, 2), cooperation=Normal(1, 0.5), noise=LogNormal(0, 0.5))
model = full_model(TuringBackend(), sessions_info, IndependentParameters(priors))
chain = sample(Xoshiro(1), model, NUTS(), 300; progress=false)

#The average of each parameter over the samples, for every player
parameters = sampled_session_parameters(model, chain)
fitted_players = [
    (;
        learning_rate=mean(parameters[@varname($player.learning_rate)]),
        cooperation=mean(parameters[@varname($player.cooperation)]),
        noise=mean(parameters[@varname($player.noise)]),
    ) for player in Symbol.(1:12)
]

# ## Playing again with the fitted parameters
#
# The fitted players can play a game that they haven't played. Here they are the same
# players in other groups, where those who cooperate the least are together, and those who
# cooperate the most. What each group gives on average in the last five rounds shows what the
# groups make of the same players:

sorted_groups = similar(groups)
sorted_groups[sortperm([player.cooperation for player in fitted_players])] = repeat(
    1:3; inner=4
)
new_data = play!(public_goods_game(fitted_players, sorted_groups; rng=Xoshiro(2)), 20)

function average_in_the_end(data, group)
    return mean(data.contribution[(data.group .== group) .& (data.time .> 15)])
end
averages = (;
    mixed_groups=[average_in_the_end(data, group) for group in 1:3],
    sorted_groups=[average_in_the_end(new_data, group) for group in 1:3],
)

# ## Fitting a whole simulation
#
# A player can't be fitted alone when it isn't known what they saw. Say that what the first
# player gave in the last ten rounds wasn't saved. The others of the group saw it, so what
# they saw isn't known either. A model of the whole game can still be fitted, where the lost
# contributions are variables like the parameters, and the simulation works out what everyone
# saw.
#
# The simulation can't sample what the players do, since the probability of the data would
# then differ each time it is computed for the same parameters. Each player gives what it
# gave in the data instead, and the simulation adds up how probable that was, with the
# distribution that [`CognitiveModeling.timestep_model`](@ref) gives:

function score_contribution!(player, game)
    #Run the model of the player on what it saw
    mind = player.mind
    context = ModelContext(;
        input=(; player.given_by_others),
        previous_state=mind.state,
        previous_output=mind.previous_output,
        parameters=mind.parameters,
    )
    output = CognitiveModeling.timestep_model(mind.model, context)

    #Give what the player gave in this round, and add how probable it was
    player.contribution = game.contributions[abmtime(game) + 1, player.id]
    game.log_likelihood += logpdf(
        output.output_distribution.contribution, player.contribution
    )

    #Keep the state and what was given for the next round
    mind.state = output.new_state
    mind.previous_output = (; player.contribution)
    return nothing
end

# The model of the game samples the parameters and the lost contributions, and runs the
# simulation with them. The prior of the lost contributions is flat, since the simulation
# scores them as it does the others:

@model function whole_game(contributions, groups)
    #The parameters of the players, who share all but how much they cooperate
    learning_rate ~ Beta(2, 2)
    noise ~ LogNormal(0, 0.5)
    cooperation ~ filldist(Normal(1, 0.5), length(groups))
    players = [(; learning_rate, cooperation=c, noise) for c in cooperation]

    #The contributions with the lost ones filled in
    lost ~ filldist(Uniform(0, 20), count(ismissing, contributions))
    all_contributions = Matrix{eltype(lost)}(undef, size(contributions))
    all_contributions[ismissing.(contributions)] = lost
    all_contributions[.!ismissing.(contributions)] = collect(skipmissing(contributions))

    #Run the whole simulation, and add the log likelihood that it gives
    game = public_goods_game(
        players,
        groups;
        (agent_step!)=score_contribution!,
        properties=Dict(:contributions => all_contributions, :log_likelihood => 0.0),
    )
    step!(game, size(contributions, 1))
    @addlogprob! (; loglikelihood=game.log_likelihood)
end

#The contributions with a row for each round and a column for each player, without the last ten of the first player
contributions = Matrix{Union{Missing,Float64}}(reshape(data.contribution, 12, 20)')
lost_contributions = Float64.(contributions[11:20, 1])
contributions[11:20, 1] .= missing

chain_of_game = sample(
    Xoshiro(1), whole_game(contributions, groups), NUTS(), 300; progress=false
)

# The chain has the lost contributions beside the parameters. What the first player gave
# before and what the others gave afterwards both tell something about them. The estimates
# are on average this far from what the player gave, beside how far the player's average in
# the first ten rounds is:

estimated = vec(mean(reduce(hcat, vec(chain_of_game[@varname(lost)])); dims=2))
average_before = mean(contributions[1:10, 1])
(;
    error_of_estimates=mean(abs, estimated .- lost_contributions),
    error_of_average_before=mean(abs, average_before .- lost_contributions),
)

# ## When only an aggregate was recorded
#
# *The two examples of this section are still to be written.* Often what each player gave
# isn't in the data at all, only something about the group, such as how much it gave in
# total in every round. The game can still be fitted, in one of two ways:
#
# - With Markov chain Monte Carlo, as above. If the players only react to what was recorded,
#   the distribution of the total follows from the distributions of what each player gives.
#   Otherwise what each player gave is a variable in every round, as the lost contributions
#   are above.
# - With [NeuralEstimators.jl](https://msainsburydale.github.io/NeuralEstimators.jl/dev/),
#   which trains a neural network on simulated games to estimate the parameters from what
#   was recorded. It only needs to simulate the game, so it also works with too many players
#   to sample what each of them gave, and with discrete choices, which NUTS can't sample.
