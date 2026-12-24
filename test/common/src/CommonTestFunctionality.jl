#The code that the test suites share, as a package which each suite's environment has: cognitive models and environments
#which each have one feature beside the baseline they vary, the distributions they give in each suite, the log
#likelihoods of their outputs by hand, each cognitive model with the environment it runs with, and the simulation and
#inference cases made from them. Its extension for Distributions.jl, which loads with Distributions.jl, adds the
#distributions of Distributions.jl and the priors of the inference cases, and its extension for Turing.jl, which loads
#with Turing.jl, the Turing.jl methods of the models. The distributions written by hand and log_density aren't exported,
#since tests of their own define the same names, so they are reached as CommonTestFunctionality.BernoulliByHand
module CommonTestFunctionality

using CognitiveModeling
using CognitiveModeling: timestep_model, initialize_state, attribute_names
#The regression of one parameter, which is public but not exported
using CognitiveModeling: Regression
using Random: Random, AbstractRNG, Xoshiro

include("distributions.jl")
include("cognitive_models.jl")
include("environments.jl")
include("model_pairs.jl")
include("helpers.jl")
include("new_processes.jl")
include("traced_stand_ins.jl")
include("simulation_cases.jl")
include("inference_cases.jl")

#The kinds of distributions, and the functions that give the distributions of a kind. The functions that give the priors
#of the inference cases, beta, log_normal, exponential and product_of, aren't exported, since only the cases use them
export ByHand, Means, DistributionsJl
export bernoulli, bernoulli_logit, normal, categorical, symbol_choice, independent_normals
export choice_and_time, reward_and_cue

#The cognitive models
export Baseline, WithoutParameters, WithoutStates, WithoutInputs, WithoutOutputs
export ManyAttributes,
    VectorAttributes, NamedTupleAttributes, ContinuousOutput, SymbolOutput
export WithSymbolParameter, WithDiscreteParameter, WithDefaultParameters, WithDomains
export WithStoppingCriterion, DependsOnPreviousOutput, UsesTimestepSize
export InitialStateFromParameter, SampledInitialState, SamplingWithinTimestep
export OutputNotEveryTimestep, LeavesOutputsOut, GivesNoValueInstead
export WithInvalidParameters
export StateChangedInPlace, StateChangedInPlaceSavedWithDeepcopy, StateChangesType
export StateWithoutInitialValue
export WithSubmodels, WithNestedSubmodels, WithSubmodelChangedInPlace
export LearnsRewards, ChoosesByRewards, PerceivesThroughLearning, LearnsRewardsInPlace
export BaselineFamily, MethodsFromSupertype
export EveryFeatureFamily, EveryFeature, EveryFeatureWithoutSampling

#The environments
export BaselineEnvironment, WithoutStatesEnvironment, WithoutParametersEnvironment
export WithoutInputsEnvironment, WithoutOutputsEnvironment
export OutputNotEveryTimestepEnvironment, LeavesOutputsOutEnvironment
export GivesNoValueInsteadEnvironment, environment_with_missing_rewards
export environment_with_fixed_reward_vectors, environment_with_missing_reward_vectors
export environment_with_fixed_feedback
export WithStoppingCriterionEnvironment
export WithSubmodelsEnvironment, RewardSchedule
export NoOutputBeforeFirstInputEnvironment, SamplingWithinTimestepEnvironment
export OtherNamesEnvironment, ManyAttributesEnvironment, VectorAttributesEnvironment
export NamedTupleAttributesEnvironment, ContinuousInputEnvironment, SymbolInputEnvironment
export EveryFeatureEnvironment

#The log likelihoods by hand, and what the models sample of their own
export log_likelihood_by_hand, latents_from_states, log_density_of_latents_by_hand
export timestep_model_with_latents

#Each cognitive model with the environment it runs with, and helpers to simulate them and to read their data
export MODEL_PAIRS, PAIRS_WITH_MEANS, pair_named, simulate_pair
export SELECTION_PAIR, SAMPLED_SELECTION_PAIR
export SELECTION_PER_TIMESTEP_PAIR, SAMPLED_SELECTION_PER_TIMESTEP_PAIR
export SELECTION_WITH_SEVERAL_OUTPUTS_PAIR, SELECTION_PER_TIMESTEP_WITH_SEVERAL_OUTPUTS_PAIR
export inputs_received, timesteps_of, sizes_of_timesteps, columns, WHO_STARTS

#What the models sampled in a session of an inference backend, read by the names of its variables
export latents_from_variables, variables_of

#Scripts that run in a Julia process of their own, for the tests of saved files
export run_script_in_new_process

#Stand-ins for the values that a compiler traces
export TracedBoolStandIn, TracedIndexStandIn

#The simulation cases, and what the suites read of them, and a generator of given uniform numbers
export simulation_cases, sum_of_reals, real_numbers, with_real_numbers, GivenUniformNumbers

#The inference cases, their log densities by hand, and what the suites take from them
export session_cases, sessions_cases, full_model_cases
export session_log_density_by_hand, sessions_log_density_by_hand
export simulated_data, with_missing, renamed, environment_name, to_unit_interval

end
