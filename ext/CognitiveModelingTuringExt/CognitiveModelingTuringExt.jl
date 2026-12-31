module CognitiveModelingTuringExt

using CognitiveModeling
using CognitiveModeling:
    AbstractTimestepModel,
    timestep_model,
    invalid_timestep,
    initialize_state,
    attribute_names,
    NoEnvironment,
    sampled_session_trajectories,
    sampled_session_parameters,
    with_save_trajectories,
    with_data,
    with_common_element_types,
    cut_after_last_timestep_with_data,
    simulates_values,
    with_sessions,
    value_passed_on,
    LatentValueMarker
using CognitiveModeling:
    turing_timestep_model,
    turing_invalid_timestep,
    turing_initialize_state,
    turing_parameters_model,
    turing_downstream_model,
    turing_behavioral_session,
    turing_multiple_behavioral_sessions,
    turing_full_model
using CognitiveModeling:
    merge_default_parameters,
    check_match_attribute_names,
    check_parameters_in_domains,
    check_model_output,
    map_names
using CognitiveModeling:
    check_environment_parameters,
    action_names_to_condition_on,
    observation_names_to_condition_on,
    find_outputs_to_condition_on,
    n_sessions,
    session_number,
    OwnSessionNumbers,
    PreviousModelSessionNumbers,
    SessionAndTimestepNumbers,
    has_environment,
    remake_session_without_environment,
    collect_parameters_in_session_order,
    prepare_full_model,
    PreparedFullModel,
    with_sessions_info,
    merge_outputs_of_parts,
    check_is_parameters_model_output,
    check_values_for_every_session,
    part_names,
    build_family_distribution,
    places_of_regressions,
    collect_values,
    Regression
using CognitiveModeling:
    initialize_output_distributions_for_conditioning,
    store_output_distributions_for_conditioning,
    output_distributions_to_score,
    groups_of_every_level,
    fill_designs,
    PreparedHierarchicalRegressionParameters,
    UnpreparedHierarchicalRegressionParameters,
    PreparedRegressionDownstreamModel,
    UnpreparedRegressionDownstreamModel,
    PreparedMeasurementDownstreamModel,
    UnpreparedMeasurementDownstreamModel,
    read_measured_values,
    select_row,
    select_row_values,
    statuses_of_row,
    build_named_entry,
    build_named_values,
    collect_fitted_timestep_values,
    has_value_to_sample
using CognitiveModeling:
    select_timestep_values_to_save,
    select_initial_timestep_values_to_save,
    map_saved,
    initialize_all_storage,
    store_timestep_values!,
    saved_trajectories,
    saves_nothing,
    with_empty_environment_trajectories
using CognitiveModeling:
    stopping_criterion_of_either_model,
    check_stopping_criterion_not_met,
    stopping_criterion_is_met
using CognitiveModeling: data_continues_after, session_parameters_valid
using CognitiveModeling: is_stochastic, is_stochastic_at_initialization, describe_model
using CognitiveModeling:
    SelectionWith,
    AbstractSelectionTiming,
    n_models,
    context_of_model,
    outputs_in_names_of_selection,
    named_state,
    select_by_index,
    model_index,
    check_probability_for_each_model,
    sample_model_index,
    map_of_model,
    map_names_back,
    no_model_invalid,
    stopping_criteria_of_models,
    models_ruled_out_before_timestep,
    models_invalid_after_timestep,
    parameters_valid_of_selected_model,
    no_output_in_names_of_selection,
    no_output_of_selected_model,
    combine_no_output,
    valid_unless_ruled_out,
    states_kept_for_models,
    state_value_kept,
    runs_invalid_timestep
using CognitiveModeling: bundle_parameters, submodel_states_of
using CognitiveModeling: complete_initial_state, submodels, submodel_state_names
using CognitiveModeling: with_selection_states_saved
using CognitiveModeling: is_value_to_condition_on
using CognitiveModeling: RowValueStatus, is_value_to_sample, is_value_to_simulate
using CognitiveModeling: DataColumn, VALUE_TO_IMPUTE
using CognitiveModeling:
    leaves_out, leaves_out_every_output, flags_of_single_outputs, value_left_out
using CognitiveModeling:
    parameters_are_valid, combine_parameters_valid, parameters_valid_in_every_session
using CognitiveModeling:
    select_names, saves_initial_timestep, initialize_storage, store_value!
using Random: AbstractRNG, default_rng
using Turing
using Turing: DynamicPPL
using Turing.DynamicPPL: VarName
using Turing.DynamicPPL.AbstractPPL: Iden, Index, Property
#Loaded with Turing.jl, through DynamicPPL.jl, and a trigger of the extension, for the pointwise log-likelihoods of a session
using PartitionedDistributions: PartitionedDistributions
#Loaded with Turing.jl too, through Distributions.jl, and a trigger of the extension, for the log density of a selection of models whose selected model a fit sums out
using LogExpFunctions: logsumexp

include("extension_defaults.jl")
#The distribution of an output that isn't random, which the selections of models and the scoring of the recorded values use
include("utility_functions/point_mass.jl")
#The Turing.jl models of the selections of models, and the distributions of their outputs
include("defining_models/model_selection/initial_state_of_selection.jl")
include("defining_models/model_selection/timesteps_of_each_model.jl")
include("defining_models/model_selection/weights_of_valid_models.jl")
include("defining_models/model_selection/timestep_of_selection.jl")
include("defining_models/model_selection/combine_outputs_of_models.jl")
include("defining_models/model_selection/output_distributions.jl")
include("defining_models/model_selection/score_and_sample_outputs.jl")
include("defining_models/model_selection/jointly_mixed_outputs.jl")
include("defining_models/model_selection/posterior_of_models.jl")
include("defining_models/initial_state.jl")
#The Turing.jl models of the full model, the sessions, a session and a timestep, each in a file named after it, and the
#helpers they use: the names of the sessions with what sessions that run in parallel saved, the scoring of the values to
#condition on, and the scoring of the outputs of a selection of models that are mixed together
include("behavioral_models/full_model.jl")
include("behavioral_models/multiple_behavioral_sessions.jl")
include("behavioral_models/behavioral_session.jl")
include("behavioral_models/behavioral_timestep.jl")
include("behavioral_models/impute_missing_values.jl")
include("utility_functions/name_and_collect_sessions.jl")
include("utility_functions/score_values_to_condition_on.jl")
include("utility_functions/score_jointly_mixed_outputs.jl")

#The Turing.jl models of the parameter models, which give or sample the parameters of every session, each
#in a file named as the file of its type in the package. The same kinds serve the parameters of the cognitive model and
#those of the environment model, and each returns one vector for each parameter, with a value for every session, which
#the helpers in their own file split from an array when the parameter is an array
include("utility_functions/parameter_models.jl")
include("parameter_models/no_parameters.jl")
include("parameter_models/fixed_parameters.jl")
include("parameter_models/sessionwise_fixed_parameters.jl")
include("parameter_models/identical_parameters.jl")
include("parameter_models/independent_parameters.jl")
include("parameter_models/hierarchical_grouped_parameters.jl")
include("parameter_models/regressions/hierarchical_regression_parameters.jl")
include("parameter_models/regressions/regression.jl")
include("parameter_models/regressions/combined_regressions.jl")
include("parameter_models/regressions/transformations.jl")
include("parameter_models/regressions/effects.jl")
include("parameter_models/regressions/correlated_varying_effects.jl")
include("parameter_models/composite_parameters.jl")

#The downstream model that regresses data on what the sessions did, which runs the regressions of the parameter models above
include("downstream_models/regression_downstream_model.jl")

#The downstream model that scores measured values around what the sessions did, with the family of such a regression
include("downstream_models/measurement_downstream_model.jl")

#Several downstream models, one after the other, each with its variables under its name
include("downstream_models/composite_downstream_model.jl")

#Reading the trajectories and the parameters of fitted sessions from a chain, simulating the sessions again, and taking their data out of them and putting it back
include("workflow_and_postprocessing/sampled_variables.jl")
include("workflow_and_postprocessing/conditioning_sessions.jl")

end
