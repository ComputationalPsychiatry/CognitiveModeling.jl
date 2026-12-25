#The expected rewards of a session by hand, from timestep 0, when the environment starts
function expected_rewards_by_hand(rewards, learning_rate)
    expected_rewards = [0.5]
    for reward in rewards
        push!(
            expected_rewards,
            expected_rewards[end] + learning_rate * (reward - expected_rewards[end]),
        )
    end
    return expected_rewards
end

#Three sessions of one, two and five timesteps, where the choices on the last timestep of S2 and of S3 are missing and imputed, so that the variables of a session sit at timesteps which the sessions before it don't have
const DIFFERENT_LENGTHS_TABLE = (;
    id=["S1", "S2", "S2", "S3", "S3", "S3", "S3", "S3"],
    reward=[1.0, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0, 0.0],
    choice=Union{Missing,Bool}[true, false, missing, true, true, false, true, missing],
)

#A parameter model of one's own which samples a variable named environment, a name that the parameter model of a full
#model can give a variable, as any other
struct SamplesVariableNamedEnvironment <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::SamplesVariableNamedEnvironment, sessions_info::MultipleSessionsInfo
)
    environment ~ Beta(2, 2)
    n_sessions = CognitiveModeling.n_sessions(sessions_info)
    return ParametersModelOutput((;
        learning_rate=fill(environment, n_sessions),
        inverse_temperature=fill(2.0, n_sessions),
    ))
end

#Parameter models of one's own which compute something beside the parameters: one which samples nothing, and one which
#samples a variable named additional_output, the name that the entries of what it computed are under in a chain
struct GivenValuesWithTheirSum <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::GivenValuesWithTheirSum, sessions_info::MultipleSessionsInfo
)
    n_sessions = CognitiveModeling.n_sessions(sessions_info)
    return ParametersModelOutput(
        (; learning_rate=fill(0.3, n_sessions), inverse_temperature=fill(2.0, n_sessions));
        additional_output=(; sum_of_learning_rates=0.3 * n_sessions),
    )
end
struct SamplesVariableNamedAsTheOutput <: AbstractParametersModel end
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::SamplesVariableNamedAsTheOutput, sessions_info::MultipleSessionsInfo
)
    additional_output ~ Beta(2, 2)
    n_sessions = CognitiveModeling.n_sessions(sessions_info)
    return ParametersModelOutput(
        (;
            learning_rate=fill(additional_output, n_sessions),
            inverse_temperature=fill(2.0, n_sessions),
        );
        additional_output=(; doubled=2 * additional_output),
    )
end

#A full model of the sessions of TWO_MISSING_REWARDS_TABLE, where S1 and S3 run their environment, whose mean is fixed, to impute a reward each, and S2 doesn't run it
function some_sessions_running_environment()
    return full_model(
        TuringBackend(),
        sessions_for_test(
            WithDefaultParameters(DistributionsJl()),
            TWO_MISSING_REWARDS_TABLE;
            environment=RewardsAroundMean(),
            impute_missing_actions=false,
        ),
        IndependentParameters(FULL_PRIORS);
        fixed_parameters=(; environment__mean_reward=0.6),
    )
end

@testset "sampled_session_trajectories" begin
    #A full model of the sessions of the table, where S3's missing choice isn't imputed, so that NUTS samples the parameters alone
    sessions_info = sessions_for_test(; impute_missing_actions=false)
    model = full_model(TuringBackend(), sessions_info, IndependentParameters(FULL_PRIORS))
    chain = sample(Xoshiro(1), model, NUTS(), 20; progress=false)

    @testset "The chain from a fitted full model has the saved trajectories of each session, numbered as the fit, and the parameters are a chain of their own" begin
        session_trajectories = sampled_session_trajectories(
            model,
            chain;
            save_cognitive_trajectories=SaveTrajectories(;
                outputs=:choice, states=:expected_reward
            ),
        )
        @test Turing.FlexiChains.iter_indices(session_trajectories) ==
            Turing.FlexiChains.iter_indices(chain)
        @test Turing.FlexiChains.get_name.(keys(session_trajectories)) == [
            @varname(S1.choice),
            @varname(S1.expected_reward),
            @varname(S1.parameters_valid),
            @varname(S2.choice),
            @varname(S2.expected_reward),
            @varname(S2.parameters_valid),
            @varname(S3.choice),
            @varname(S3.expected_reward),
            @varname(S3.parameters_valid),
        ]
        parameters = sampled_session_parameters(model, chain)
        @test Turing.FlexiChains.iter_indices(parameters) ==
            Turing.FlexiChains.iter_indices(chain)
        @test Turing.FlexiChains.get_name.(keys(parameters)) == [
            @varname(S1.learning_rate),
            @varname(S1.inverse_temperature),
            @varname(S2.learning_rate),
            @varname(S2.inverse_temperature),
            @varname(S3.learning_rate),
            @varname(S3.inverse_temperature),
        ]
        @test vec(parameters[@varname(S2.learning_rate)]) == vec(
            map(
                learning_rates -> learning_rates[2],
                chain[@varname(parameters_model.learning_rate.sessions)],
            ),
        )
        #The saved states are those of each sample's parameters, from timestep 0
        rows = findall(==("S1"), FULL_TABLE.id)
        @test session_trajectories[@varname(S1.expected_reward)][5] ≈
            expected_rewards_by_hand(
            FULL_TABLE.reward[rows], parameters[@varname(S1.learning_rate)][5]
        )
        @test session_trajectories[@varname(S1.choice)][5] ==
            [NoInitialValue(), true, false, true]
        #S3 saves UnimputedMissingValue() for its missing choice, so its saved trajectories have another type than the other sessions'
        @test session_trajectories[@varname(S3.choice)][5] ==
            [NoInitialValue(), true, true, UnimputedMissingValue(), true]
        #The two chains merge into one
        merged = merge(session_trajectories, parameters)
        @test @varname(S1.choice) in Turing.FlexiChains.parameters(merged) &&
            @varname(S1.learning_rate) in Turing.FlexiChains.parameters(merged)
        #A model of several sessions gives the parameters it was given, the same for every sample
        given = sampled_session_parameters(
            turing_multiple_behavioral_sessions(
                sessions_info,
                (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[2.0, 2.0, 2.0]),
            ),
            chain,
        )
        @test Turing.FlexiChains.get_name.(keys(given)) ==
            Turing.FlexiChains.get_name.(keys(parameters))
        @test all(==(0.3), vec(given[@varname(S2.learning_rate)]))
    end

    @testset "The same works for several sessions and a single session" begin
        save_cognitive_trajectories = SaveTrajectories(; states=:expected_reward)
        sessions = turing_multiple_behavioral_sessions(
            sessions_info,
            (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[2.0, 2.0, 2.0]),
        )
        @test Turing.FlexiChains.get_name.(
            keys(sampled_session_trajectories(sessions, chain; save_cognitive_trajectories))
        ) == [
            @varname(S1.expected_reward),
            @varname(S1.parameters_valid),
            @varname(S2.expected_reward),
            @varname(S2.parameters_valid),
            @varname(S3.expected_reward),
            @varname(S3.parameters_valid),
        ]
        session_trajectories = sampled_session_trajectories(
            session_for_test(), chain; save_cognitive_trajectories
        )
        @test Turing.FlexiChains.get_name.(keys(session_trajectories)) ==
            [@varname(expected_reward), @varname(parameters_valid)]
        @test session_trajectories[@varname(expected_reward)][1] ≈ expected_rewards_by_hand(
            SESSION_REWARDS.reward, SESSION_PARAMETERS.learning_rate
        )
        #A single session gives its parameters without a session in their names
        @test Turing.FlexiChains.get_name.(
            keys(sampled_session_parameters(session_for_test(), chain))
        ) == [@varname(learning_rate), @varname(inverse_temperature)]
    end

    @testset "A model of one's own around the sessions gives the parameters it passes to them, and what they saved, to both chains" begin
        #A hierarchical model written by hand: the learning rates of the sessions come from a population on the logit scale, and the sessions share one inverse temperature
        Turing.@model function own_hierarchical_model(sessions_info)
            n = CognitiveModeling.n_sessions(sessions_info)
            mean_logit ~ Normal(0, 1)
            sd_logit ~ Exponential(0.5)
            standardized ~ filldist(Normal(), n)
            learning_rate = to_unit_interval.(mean_logit .+ sd_logit .* standardized)
            inverse_temperature ~ LogNormal(0, 0.5)
            sessions ~ to_submodel(
                turing_multiple_behavioral_sessions(
                    sessions_info,
                    (; learning_rate, inverse_temperature=fill(inverse_temperature, n)),
                ),
                false,
            )
            return sessions
        end
        hierarchical_model = own_hierarchical_model(sessions_info)
        own_chain = sample(Xoshiro(8), hierarchical_model, Prior(), 10; progress=false)
        parameters = sampled_session_parameters(
            returned(hierarchical_model, own_chain), sessions_info
        )
        @test Turing.FlexiChains.get_name.(keys(parameters)) == [
            @varname(S1.learning_rate),
            @varname(S1.inverse_temperature),
            @varname(S2.learning_rate),
            @varname(S2.inverse_temperature),
            @varname(S3.learning_rate),
            @varname(S3.inverse_temperature),
        ]
        #The learning rates are the transformed values, which the chain itself doesn't have
        @test parameters[@varname(S2.learning_rate)][4] ≈ to_unit_interval(
            own_chain[@varname(mean_logit)][4] +
            own_chain[@varname(sd_logit)][4] * own_chain[@varname(standardized)][4][2],
        )
        @test vec(parameters[@varname(S3.inverse_temperature)]) ==
            vec(own_chain[@varname(inverse_temperature)])
        #The trajectories come from the same model with sessions that save them, and merge with the parameters
        saving_model = own_hierarchical_model(
            MultipleSessionsInfo(
                sessions_info;
                save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
            ),
        )
        trajectories = sampled_session_trajectories(
            returned(saving_model, own_chain), sessions_info
        )
        rows = findall(==("S1"), FULL_TABLE.id)
        @test trajectories[@varname(S1.expected_reward)][4] ≈ expected_rewards_by_hand(
            FULL_TABLE.reward[rows], parameters[@varname(S1.learning_rate)][4]
        )
        merged = merge(trajectories, parameters)
        @test @varname(S1.expected_reward) in Turing.FlexiChains.parameters(merged) &&
            @varname(S1.learning_rate) in Turing.FlexiChains.parameters(merged)
        #The form with a model takes only the package's models, which have the session info to name the parameters by
        @test_throws "sampled_session_parameters(model, chain) takes a model made by full_model, multiple_sessions_model or session_model" sampled_session_parameters(
            hierarchical_model, own_chain
        )

        #A single session in a model of one's own, whose learning rate is sampled on the logit scale
        Turing.@model function own_single_session_model(session_info)
            learning_rate_logit ~ Normal(0, 1)
            session ~ to_submodel(
                prefix(
                    turing_behavioral_session(
                        session_info,
                        (;
                            learning_rate=to_unit_interval(learning_rate_logit),
                            inverse_temperature=2.0,
                        ),
                    ),
                    @varname(session),
                ),
                false,
            )
            return session
        end
        single_model = own_single_session_model(
            SessionInfo(
                WithDefaultParameters(DistributionsJl()),
                SESSION_REWARDS,
                SESSION_CHOICES;
                who_starts=EnvironmentStarts(),
                save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
            ),
        )
        single_chain = sample(Xoshiro(9), single_model, Prior(), 10; progress=false)
        returned_values = returned(single_model, single_chain)
        single_parameters = sampled_session_parameters(returned_values)
        @test Turing.FlexiChains.get_name.(keys(single_parameters)) ==
            [@varname(learning_rate), @varname(inverse_temperature)]
        @test vec(single_parameters[@varname(learning_rate)]) ≈
            to_unit_interval.(vec(single_chain[@varname(learning_rate_logit)]))
        single_trajectories = sampled_session_trajectories(returned_values)
        @test single_trajectories[@varname(expected_reward)][3] ≈ expected_rewards_by_hand(
            SESSION_REWARDS.reward, single_parameters[@varname(learning_rate)][3]
        )
        @test Turing.FlexiChains.get_name.(
            keys(merge(single_trajectories, single_parameters))
        ) == [
            @varname(expected_reward),
            @varname(parameters_valid),
            @varname(learning_rate),
            @varname(inverse_temperature),
        ]
    end

    @testset "A fit with values imputed in several sessions, at different timesteps, can be read" begin
        #FlexiChains.jl can't rebuild such a sample when the session parameters are a variable for each session, so this guards their naming
        table = (;
            FULL_TABLE...,
            choice=Union{Missing,Bool}[
                missing, false, true, false, true, true, true, false, missing
            ],
        )
        imputing = full_model(
            TuringBackend(),
            sessions_for_test(WithDefaultParameters(DistributionsJl()), table),
            IndependentParameters(FULL_PRIORS),
        )
        prior_chain = sample(Xoshiro(6), imputing, Prior(), 5; progress=false)
        session_trajectories = @test_logs match_mode = :any sampled_session_trajectories(
            imputing,
            prior_chain;
            save_cognitive_trajectories=SaveTrajectories(; outputs=:choice),
        )
        @test length(session_trajectories[@varname(S3.choice)][1]) == 5
    end

    @testset "Sessions of different lengths each keep their own timesteps, also with values imputed at timesteps that the sessions before them don't have" begin
        different_lengths = full_model(
            TuringBackend(),
            sessions_for_test(
                WithDefaultParameters(DistributionsJl()), DIFFERENT_LENGTHS_TABLE
            ),
            IndependentParameters(FULL_PRIORS),
        )
        prior_chain = sample(Xoshiro(8), different_lengths, Prior(), 5; progress=false)
        session_trajectories = @test_logs match_mode = :any sampled_session_trajectories(
            different_lengths,
            prior_chain;
            save_cognitive_trajectories=SaveTrajectories(;
                states=:expected_reward, outputs=:choice
            ),
        )
        #Each entry has timestep 0 and the timesteps of its own session, for every sample
        for (name, n_timesteps) in (
            (@varname(S1.expected_reward), 1),
            (@varname(S2.expected_reward), 2),
            (@varname(S3.expected_reward), 5),
        )
            @test all(
                rewards -> length(rewards) == n_timesteps + 1,
                vec(session_trajectories[name]),
            )
        end
        #The imputed choices are read like the recorded ones
        @test all(
            choices -> length(choices) == 3 && choices[3] isa Bool,
            vec(session_trajectories[@varname(S2.choice)]),
        )
        @test all(
            choices -> length(choices) == 6 && choices[6] isa Bool,
            vec(session_trajectories[@varname(S3.choice)]),
        )
        #The parameters of the sessions are read in the same way
        parameters = sampled_session_parameters(different_lengths, prior_chain)
        @test vec(parameters[@varname(S3.learning_rate)]) == map(
            rates -> rates[3],
            vec(prior_chain[@varname(parameters_model.learning_rate.sessions)]),
        )
    end

    @testset "A fit where only some sessions run their environment can be read, also with the record of every session's environment" begin
        some_running = some_sessions_running_environment()
        prior_chain = sample(Xoshiro(9), some_running, Prior(), 5; progress=false)
        session_trajectories = @test_logs match_mode = :any sampled_session_trajectories(
            some_running,
            prior_chain;
            save_cognitive_trajectories=SaveTrajectories(; inputs=:reward),
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )

        #On their second timestep, S1 and S3 observed the rewards imputed in the fit, and S2 observed those in the data
        @test map(rewards -> rewards[3], vec(session_trajectories[@varname(S1.reward)])) ==
            vec(
            prior_chain[@varname(sessions[1].timesteps[2].environment.reward.imputed)]
        )
        @test map(rewards -> rewards[3], vec(session_trajectories[@varname(S3.reward)])) ==
            vec(
            prior_chain[@varname(sessions[3].timesteps[2].environment.reward.imputed)]
        )
        @test all(
            rewards -> rewards[2:end] == [0.0, 1.0],
            vec(session_trajectories[@varname(S2.reward)]),
        )

        #Every session's environment, which runs for its record, S2's too, gave the same rewards
        for (environment_name, cognitive_name) in (
            (@varname(S1.environment.reward), @varname(S1.reward)),
            (@varname(S2.environment.reward), @varname(S2.reward)),
            (@varname(S3.environment.reward), @varname(S3.reward)),
        )
            @test vec(session_trajectories[environment_name]) ==
                vec(session_trajectories[cognitive_name])
        end

        #The parameters of the sessions are read in the same way
        parameters = sampled_session_parameters(some_running, prior_chain)
        @test vec(parameters[@varname(S2.inverse_temperature)]) == map(
            temperatures -> temperatures[2],
            vec(prior_chain[@varname(parameters_model.inverse_temperature.sessions)]),
        )
    end

    @testset "The functions that read a fit run the full model again without its downstream model, which can then read a state that they don't save" begin
        #The downstream model reads the last expected reward of each session, which the sessions of the fit save
        saving = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        runs = Ref(0)
        with_downstream = full_model(
            TuringBackend(),
            saving,
            IndependentParameters(FULL_PRIORS);
            downstream_model=CountsItsRuns(
                runs, saved -> saved.states[end].expected_reward
            ),
        )
        fitted = sample(Xoshiro(1), with_downstream, NUTS(), 20; progress=false)
        @test runs[] > 0
        runs[] = 0
        #What they read is that of the same model without a downstream model, and the downstream model doesn't run
        without_downstream = saving_full_model(saving, IndependentParameters(FULL_PRIORS))
        choices = SaveTrajectories(; outputs=:choice)
        @test vec(
            sampled_session_trajectories(
                with_downstream, fitted; save_cognitive_trajectories=choices
            )[@varname(S2.choice)],
        ) == vec(
            sampled_session_trajectories(
                without_downstream, fitted; save_cognitive_trajectories=choices
            )[@varname(S2.choice)],
        )
        @test all(
            vec(
                sampled_session_trajectories(with_downstream, fitted)[@varname(
                    S3.parameters_valid
                )],
            ),
        )
        @test vec(
            sampled_session_parameters(with_downstream, fitted)[@varname(S1.learning_rate)]
        ) == vec(
            sampled_session_parameters(without_downstream, fitted)[@varname(
                S1.learning_rate
            )],
        )
        @test vec(
            sampled_parameters_model(with_downstream, fitted)[@varname(
                learning_rate.sessions
            )],
        ) == vec(fitted[@varname(parameters_model.learning_rate.sessions)])
        @test runs[] == 0
        #The model itself still has its downstream model
        @test returned(with_downstream, fitted)[1].downstream_values isa Vector{Float64}
        @test runs[] == 20
    end

    @testset "A model of one's own is an error" begin
        Turing.@model own_model() = (x ~ Normal(); return x)
        @test_throws "sampled_session_trajectories(model, chain; save_cognitive_trajectories) takes a model made by full_model" sampled_session_trajectories(
            own_model(), chain; save_cognitive_trajectories=SaveTrajectories()
        )
    end

    @testset "A chain that isn't a FlexiChain is an error" begin
        not_a_chain = (; learning_rate=[0.3])
        @test_throws "sampled_session_trajectories(model, chain) takes a FlexiChain, but the chain is of type NamedTuple." sampled_session_trajectories(
            model,
            not_a_chain;
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        @test_throws "sampled_session_parameters(model, chain) takes a FlexiChain, but the chain is of type NamedTuple." sampled_session_parameters(
            model, not_a_chain
        )
    end
end

@testset "sampled_parameters_model and sampled_downstream_model" begin
    #A full model whose learning rates come from the distribution of their group, whose environment's mean reward is
    #sampled once, and whose downstream model regresses a measurement on the last expected reward of each session. S3's
    #choice that wasn't recorded is imputed, so that the chain has a variable of a session too
    sessions_info = sessions_for_test(
        WithDefaultParameters(DistributionsJl()),
        GROUPED_FULL_TABLE;
        environment=RewardsAroundMean(),
        save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
    )
    model = full_model(
        TuringBackend(),
        sessions_info,
        (
            HierarchicalGroupedParameters((;
                learning_rate=HierarchicalParameter(
                    GROUP_PRIORS; transformation=to_unit_interval, group_by=:group
                ),
            )),
            IdenticalParameters((; environment__mean_reward=Normal(0, 1))),
        );
        downstream_model=MeasurementRegression([0.4, 0.6, 0.5]),
    )
    chain = sample(Xoshiro(1), model, Prior(), MCMCSerial(), 4, 2; progress=false)
    #A full model with a part of a composite, under its name, and a fixed value, without a downstream model
    composite = full_model(
        TuringBackend(),
        sessions_for_test(; impute_missing_actions=false),
        (; learning=IndependentParameters((; learning_rate=Beta(2, 2))));
        fixed_parameters=(; inverse_temperature=2.0),
    )
    composite_chain = sample(Xoshiro(2), composite, Prior(), 3; progress=false)

    @testset "sampled_parameters_model gives the variables of the parameter model without its name in the full model, those of the environment's parameters under their names with the prefix, for every sample" begin
        parameters_model_variables = sampled_parameters_model(model, chain)
        @test Turing.FlexiChains.parameters(parameters_model_variables) == [
            @varname(learning_rate.mean.group),
            @varname(learning_rate.sd.group),
            @varname(learning_rate.session_z),
            @varname(environment__mean_reward.shared),
        ]
        @test vec(parameters_model_variables[@varname(learning_rate.mean.group)]) ==
            vec(chain[@varname(parameters_model.learning_rate.mean.group)])
        @test vec(parameters_model_variables[@varname(environment__mean_reward.shared)]) ==
            vec(chain[@varname(parameters_model.environment__mean_reward.shared)])
        #The samples are numbered as the fit, and the statistics of the sampler and the log densities stay in its chain
        @test size(parameters_model_variables) == size(chain) == (4, 2)
        @test Turing.FlexiChains.iter_indices(parameters_model_variables) ==
            Turing.FlexiChains.iter_indices(chain)
        @test Turing.FlexiChains.chain_indices(parameters_model_variables) ==
            Turing.FlexiChains.chain_indices(chain)
        @test isempty(Turing.FlexiChains.extras(parameters_model_variables)) &&
            !isempty(Turing.FlexiChains.extras(chain))
    end

    @testset "sampled_downstream_model gives the variables of the downstream model without its name in the full model" begin
        downstream_variables = sampled_downstream_model(model, chain)
        @test Turing.FlexiChains.parameters(downstream_variables) == [@varname(slope)]
        @test vec(downstream_variables[@varname(slope)]) ==
            vec(chain[@varname(downstream_model.slope)])
        @test size(downstream_variables) == size(chain) &&
            Turing.FlexiChains.chain_indices(downstream_variables) ==
              Turing.FlexiChains.chain_indices(chain)
        @test isempty(Turing.FlexiChains.extras(downstream_variables))
    end

    @testset "A part of a composite has its variables under its name, and a fixed value isn't a variable" begin
        @test Turing.FlexiChains.parameters(
            sampled_parameters_model(composite, composite_chain)
        ) == [@varname(learning.learning_rate.sessions)]
    end

    @testset "sampled_parameters_model adds a variable for each entry of what the parameter model computed beside the parameters, under additional_output, unless it is left out" begin
        with_output = full_model(
            TuringBackend(),
            sessions_for_test(; impute_missing_actions=false),
            SharedLearningRateWithMean(),
        )
        with_output_chain = sample(
            Xoshiro(4), with_output, Prior(), MCMCSerial(), 3, 2; progress=false
        )
        variables = sampled_parameters_model(with_output, with_output_chain)
        @test Turing.FlexiChains.parameters(variables) == [
            @varname(learning_rate),
            @varname(inverse_temperature),
            @varname(additional_output.mean_inverse_temperature),
            @varname(additional_output.doubled_inverse_temperature),
        ]
        #The entries have what the full model returns for each sample, whatever an entry holds: a number, or a vector
        returned_values = returned(with_output, with_output_chain)
        @test vec(variables[@varname(additional_output.mean_inverse_temperature)]) == vec(
            map(
                value ->
                    value.parameters_model_output.additional_output.mean_inverse_temperature,
                returned_values,
            ),
        )
        @test vec(variables[@varname(additional_output.mean_inverse_temperature)]) ≈ vec(
            map(
                temperatures -> sum(temperatures) / 3,
                with_output_chain[@varname(parameters_model.inverse_temperature)],
            ),
        )
        @test vec(variables[@varname(additional_output.doubled_inverse_temperature)]) ==
            vec(
            map(
                temperatures -> 2 .* temperatures,
                with_output_chain[@varname(parameters_model.inverse_temperature)],
            ),
        )
        @test vec(variables[@varname(learning_rate)]) ==
            vec(with_output_chain[@varname(parameters_model.learning_rate)])
        @test size(variables) == size(with_output_chain) == (3, 2)
        @test Turing.FlexiChains.iter_indices(variables) ==
            Turing.FlexiChains.iter_indices(with_output_chain)
        @test Turing.FlexiChains.chain_indices(variables) ==
            Turing.FlexiChains.chain_indices(with_output_chain)
        #Left out, the chain has the variables alone, as that of a parameter model that computes nothing else has either way
        @test Turing.FlexiChains.parameters(
            sampled_parameters_model(
                with_output, with_output_chain; with_additional_output=false
            ),
        ) == [@varname(learning_rate), @varname(inverse_temperature)]
        @test Turing.FlexiChains.parameters(
            sampled_parameters_model(model, chain; with_additional_output=false)
        ) == Turing.FlexiChains.parameters(sampled_parameters_model(model, chain))
        #Some of the samples of a chain are numbered as they are in it
        later_samples = with_output_chain[iter = 2:3]
        later_variables = sampled_parameters_model(with_output, later_samples)
        @test Turing.FlexiChains.iter_indices(later_variables) ==
            Turing.FlexiChains.iter_indices(later_samples)
        @test vec(later_variables[@varname(additional_output.mean_inverse_temperature)]) ==
            vec(variables[@varname(additional_output.mean_inverse_temperature)][2:3, :])

        #A parameter model that samples nothing gives what it computed alone
        saving_sessions = sessions_for_test(;
            impute_missing_actions=false,
            save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
        )
        only_computes = full_model(
            TuringBackend(),
            saving_sessions,
            GivenValuesWithTheirSum();
            downstream_model=MeasurementRegression([0.4, 0.6, 0.5]),
        )
        only_computes_chain = sample(Xoshiro(5), only_computes, Prior(), 2; progress=false)
        computed = sampled_parameters_model(only_computes, only_computes_chain)
        @test Turing.FlexiChains.parameters(computed) ==
            [@varname(additional_output.sum_of_learning_rates)]
        @test all(≈(0.9), computed[@varname(additional_output.sum_of_learning_rates)])
        @test_throws "The parameter model of the full model, a GivenValuesWithTheirSum, samples no variables, and nothing that it computed beside the parameters is read." sampled_parameters_model(
            only_computes, only_computes_chain; with_additional_output=false
        )

        #What the parts of a composite computed is read in the same way
        composite = full_model(
            TuringBackend(),
            sessions_for_test(; impute_missing_actions=false),
            CompositeParameters(
                LearningRateWithItsLogit(); temperature=InverseTemperaturesWithTheirSum()
            ),
        )
        composite_chain = sample(Xoshiro(6), composite, Prior(), 2; progress=false)
        composite_variables = sampled_parameters_model(composite, composite_chain)
        @test Turing.FlexiChains.parameters(composite_variables) == [
            @varname(learning_rate),
            @varname(temperature.inverse_temperature),
            @varname(additional_output.logit_learning_rate),
            @varname(additional_output.sum_of_inverse_temperatures),
        ]
        @test vec(
            composite_variables[@varname(additional_output.sum_of_inverse_temperatures)]
        ) ≈ vec(
            map(
                sum,
                composite_chain[@varname(parameters_model.temperature.inverse_temperature)],
            ),
        )

        #A variable of the parameter model under the name of the entries is an error, unless they are left out
        named_as_output = full_model(
            TuringBackend(),
            sessions_for_test(; impute_missing_actions=false),
            SamplesVariableNamedAsTheOutput(),
        )
        named_as_output_chain = sample(
            Xoshiro(7), named_as_output, Prior(), 2; progress=false
        )
        @test_throws "The chain has what the parameter model computed beside the parameters under additional_output, but the parameter model has a variable under that name too." sampled_parameters_model(
            named_as_output, named_as_output_chain
        )
        @test Turing.FlexiChains.parameters(
            sampled_parameters_model(
                named_as_output, named_as_output_chain; with_additional_output=false
            ),
        ) == [@varname(additional_output)]
    end

    @testset "Parts that sample nothing, models other than a full model and chains of another kind are errors" begin
        only_downstream = full_model(
            TuringBackend(),
            sessions_for_test(;
                impute_missing_actions=false,
                save_cognitive_trajectories=SaveTrajectories(; states=:expected_reward),
            ),
            FixedParameters((; learning_rate=0.3, inverse_temperature=2.0));
            downstream_model=MeasurementRegression([0.4, 0.6, 0.5]),
        )
        only_downstream_chain = sample(
            Xoshiro(3), only_downstream, Prior(), 2; progress=false
        )
        @test_throws "The parameter model of the full model, a FixedParameters, samples no variables, and nothing that it computed beside the parameters is read. sampled_session_parameters gives the parameters that it gave each session." sampled_parameters_model(
            only_downstream, only_downstream_chain
        )
        @test_throws "The downstream model of the full model, a NoDownstreamModel, samples no variables." sampled_downstream_model(
            composite, composite_chain
        )
        #Only a full model has a parameter model and a downstream model
        sessions_only = multiple_sessions_model(
            TuringBackend(),
            sessions_for_test(; impute_missing_actions=false),
            (; learning_rate=[0.2, 0.3, 0.4], inverse_temperature=[1.0, 2.0, 3.0]),
        )
        @test_throws "sampled_parameters_model(model, chain) takes a model made by full_model, but this one is made by" sampled_parameters_model(
            sessions_only, composite_chain
        )
        @test_throws "sampled_downstream_model(model, chain) takes a model made by full_model, but this one is made by" sampled_downstream_model(
            sessions_only, composite_chain
        )
        #A chain of another kind
        @test_throws "sampled_parameters_model(model, chain) takes a FlexiChain, but the chain is of type NamedTuple." sampled_parameters_model(
            model, (;)
        )
        @test_throws "sampled_downstream_model(model, chain) takes a FlexiChain, but the chain is of type NamedTuple." sampled_downstream_model(
            model, (;)
        )
    end

    @testset "A variable of the parameter model can be named environment, also when the parameter model gives parameters of the environment" begin
        #Without an environment, the variable is under its own name
        without_environment = full_model(
            TuringBackend(),
            sessions_for_test(; impute_missing_actions=false),
            SamplesVariableNamedEnvironment(),
        )
        without_environment_chain = sample(
            Xoshiro(4), without_environment, Prior(), 2; progress=false
        )
        @test Turing.FlexiChains.parameters(
            sampled_parameters_model(without_environment, without_environment_chain)
        ) == [@varname(environment)]
        #With an environment whose mean reward is sampled too, its variable is under the name of the parameter, beside it
        with_environment = full_model(
            TuringBackend(),
            sessions_for_test(;
                environment=RewardsAroundMean(), impute_missing_actions=false
            ),
            (
                SamplesVariableNamedEnvironment(),
                IdenticalParameters((; environment__mean_reward=Normal(0, 1))),
            ),
        )
        with_environment_chain = sample(
            Xoshiro(5), with_environment, Prior(), 2; progress=false
        )
        @test Turing.FlexiChains.parameters(
            sampled_parameters_model(with_environment, with_environment_chain)
        ) == [@varname(environment), @varname(environment__mean_reward.shared)]
    end
end
