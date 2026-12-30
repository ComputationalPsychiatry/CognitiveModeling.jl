"""
Computational modeling of cognition and behavior.
"""
module CognitiveModeling

using Random: AbstractRNG, default_rng

include("defining_models/types.jl")
include("defining_models/functions_to_extend.jl")
include("defining_models/functions_to_call.jl")
include("defining_models/model_selection.jl")
include("defining_models/utility_functions/check_model_methods.jl")
include("defining_models/utility_functions/read_parameters_valid.jl")
include("defining_models/utility_functions/read_stopping_criterion.jl")
include("defining_models/utility_functions/bundle_submodel_parameters.jl")
include("defining_models/utility_functions/collect_submodel_names.jl")
include("defining_models/utility_functions/collect_submodel_parameters.jl")
include("defining_models/utility_functions/collect_submodel_state_domains.jl")
include("defining_models/utility_functions/compare_names.jl")
include("defining_models/utility_functions/lazy_messages.jl")
include("defining_models/utility_functions/leave_out_outputs.jl")
include("defining_models/utility_functions/map_names.jl")
include("defining_models/utility_functions/selecting_models/check_models_of_selection.jl")
include("defining_models/utility_functions/selecting_models/domains_of_selection.jl")
include(
    "defining_models/utility_functions/selecting_models/markers_and_parameters_of_selection.jl",
)
include("defining_models/utility_functions/selecting_models/run_models_of_selection.jl")
include("defining_models/utility_functions/selecting_models/ruled_out_models.jl")
include(
    "defining_models/utility_functions/selecting_models/stopping_criteria_of_selection.jl"
)
include("defining_models/utility_functions/check_attributes_against_names.jl")
include("defining_models/utility_functions/check_parameters_in_domains.jl")
include("defining_models/utility_functions/check_domains_against_names.jl")
include("defining_models/utility_functions/check_default_parameters_against_names.jl")
include("defining_models/utility_functions/outputs_and_inputs_before_first_timestep.jl")
include("defining_models/utility_functions/complete_initial_state.jl")
include("defining_models/utility_functions/display_models.jl")
include("saving_trajectories/types.jl")
include("saving_trajectories/utility_functions/read_selection.jl")
include("saving_trajectories/utility_functions/combine_selections.jl")
include("saving_trajectories/utility_functions/select_values_to_save.jl")
include("saving_trajectories/utility_functions/check_selection_names.jl")
include("saving_trajectories/utility_functions/storage.jl")
include("saving_trajectories/utility_functions/display_save_trajectories.jl")
include("saving_trajectories/utility_functions/display_session_trajectories.jl")
include("saving_trajectories/utility_functions/initial_timestep_in_front.jl")
include("saving_trajectories/functions_to_call.jl")
include("simulation/types.jl")
include("simulation/utility_functions/sample_outputs.jl")
include("simulation/utility_functions/start_simulation.jl")
include("simulation/utility_functions/collect_timestep_values.jl")
include("simulation/utility_functions/simulate_one_timestep.jl")
include("simulation/utility_functions/simulate_all_timesteps.jl")
include("simulation/functions_to_call.jl")
include("simulation/utility_functions/simulate_timestep_of_one_model.jl")
include("simulation/mask_timesteps.jl")
include("simulation/fixed_observations_environment.jl")
include("simulation/display_name_maps_and_instantiated_models.jl")
include("inference/types/missing_value_markers.jl")
include("inference/types/columns_with_markers.jl")
include("inference/types/session_info.jl")
include("inference/types/multiple_sessions_info.jl")
include("inference/types/full_model_parts.jl")
include("inference/parameter_models/no_parameters.jl")
include("inference/parameter_models/fixed_parameters.jl")
include("inference/parameter_models/sessionwise_fixed_parameters.jl")
include("inference/parameter_models/identical_parameters.jl")
include("inference/parameter_models/independent_parameters.jl")
include("inference/parameter_models/hierarchical_grouped_parameters.jl")
#The regressions: their terms and what they are made of, the parameter model with what its constructor uses, and then what
#prepares it for the sessions, in the order of its steps
include("inference/parameter_models/regressions/terms.jl")
include("inference/parameter_models/regressions/default_priors_and_settings.jl")
include("inference/parameter_models/regressions/transformations.jl")
include("inference/parameter_models/regressions/regression.jl")
include("inference/parameter_models/regressions/combined_regressions.jl")
include("inference/parameter_models/regressions/hierarchical_regression_parameters.jl")
include(
    "inference/parameter_models/regressions/utility_functions/regressions_of_parameters.jl"
)
include("inference/parameter_models/regressions/utility_functions/terms_with_defaults.jl")
include(
    "inference/parameter_models/regressions/utility_functions/sessions_without_predictors.jl",
)
include("inference/parameter_models/regressions/utility_functions/units.jl")
include("inference/parameter_models/regressions/utility_functions/columns_from_sessions.jl")
include("inference/parameter_models/regressions/utility_functions/designs.jl")
include(
    "inference/parameter_models/regressions/utility_functions/varying_effects_designs.jl"
)
include(
    "inference/parameter_models/regressions/utility_functions/correlated_varying_effects.jl"
)
include("inference/parameter_models/regressions/utility_functions/data_values.jl")
include("inference/parameter_models/composite_parameters.jl")
include("inference/parameter_models/functions_to_extend.jl")
include("inference/downstream_models/functions_to_extend.jl")
include("inference/downstream_models/regressions/regression_downstream_model.jl")
include("inference/downstream_models/regressions/prepare_for_sessions.jl")
include("inference/downstream_models/regressions/utility_functions/measurements.jl")
include(
    "inference/downstream_models/regressions/utility_functions/units_without_predictors.jl"
)
include("inference/downstream_models/regressions/utility_functions/fill_designs.jl")
include("inference/downstream_models/measurements/measurement_downstream_model.jl")
include("inference/downstream_models/measurements/prepare_for_sessions.jl")
include("inference/downstream_models/composite_downstream_model.jl")
include("inference/functions_to_call.jl")
include("inference/full_model.jl")
include("inference/preparing_models/prepare_full_model.jl")
include("inference/utility_functions/preparing_models/prepare_full_model.jl")
include("inference/utility_functions/preparing_models/prepare_session_data.jl")
include("inference/utility_functions/preparing_models/data_columns.jl")
include("inference/utility_functions/preparing_models/split_table_into_sessions.jl")
include("inference/utility_functions/preparing_models/rows_of_data.jl")
include("inference/utility_functions/preparing_models/include_environment_in_session.jl")
include("inference/utility_functions/preparing_models/check_session_identifiers.jl")
include("inference/utility_functions/preparing_models/read_session_columns.jl")
include("inference/utility_functions/preparing_models/display_sessions.jl")
include("inference/utility_functions/within_models/read_session_setup.jl")
include("inference/utility_functions/within_models/read_timestep_data.jl")
include("inference/utility_functions/within_models/to_condition_on.jl")
include("inference/utility_functions/within_models/save_fitted_session_trajectories.jl")
include("inference/utility_functions/within_models/mask_fitted_timesteps.jl")
include("inference/utility_functions/within_models/split_parameters_of_models.jl")
include("inference/utility_functions/within_models/check_parameters_model_output.jl")
include("inference/utility_functions/workflow_and_postprocessing/with_save_trajectories.jl")
include("inference/utility_functions/workflow_and_postprocessing/conditioning_sessions.jl")
include("inference/utility_functions/workflow_and_postprocessing/sampled_variables.jl")
include(
    "inference/utility_functions/workflow_and_postprocessing/model_selection_posterior.jl"
)
include("inference/workflow_and_postprocessing/sampled_variables.jl")
include("inference/workflow_and_postprocessing/model_selection_posterior.jl")
include("inference/workflow_and_postprocessing/conditioning_sessions.jl")

#What the package has for its CommonRLInterface.jl, Tables.jl and Turing.jl extensions, which add the methods: the types
#and functions users reach through the package, with their docstrings, and the helpers that call an extension. The
#functions that the FlexiChains.jl extension adds methods to are with the workflow, in sampled_variables.jl above
include("extensions/common_rl_interface/common_rl_environment.jl")
include("extensions/tables/column_table.jl")
include("extensions/turing/functions_to_extend.jl")
include("extensions/turing/turing_models.jl")

#What users work with directly
export AbstractCognitiveModel, AbstractEnvironmentModel, AbstractSubmodel
export AbstractNoValue, NoValue, NoInitialValue
export ImputedValue, UnimputedValue, SimulatedValue
export ModelContext, InitializationContext, ModelOutput, ModelAttributes, Deterministic
export ValidByDefault, EveryOutputGiven, NoStoppingCriterion
export Domain, ParameterDomainError
export ModelSelection, SelectedPerSession, SelectedPerTimestep
export MarginalizedFitting, SampledFitting
export FixedObservationsEnvironment, CommonRLEnvironment
export InstantiatedModel, AgentStarts, EnvironmentStarts, UnknownWhoStarts
export SaveTrajectories, SaveEverything, SessionTrajectories, NameMap
export with_initial_timestep
export simulate_session, simulate_session!, simulate_timestep, simulate_timestep!, reset!
export SessionInfo, MultipleSessionsInfo, NoEnvironment
export decondition_sessions, condition_sessions
export AbstractParametersModel,
    ParametersModelOutput,
    NoParameters,
    FixedParameters,
    SessionwiseFixedParameters,
    IdenticalParameters,
    IndependentParameters,
    HierarchicalGroupedParameters,
    HierarchicalParameter,
    HierarchicalRegressionParameters,
    CombinedRegressions,
    DistributionFamily,
    RegressionOutcome,
    RegressionSubmodel,
    Intercept,
    ContinuousPredictor,
    CategoricalPredictor,
    Interaction,
    VaryingEffects,
    DefaultRegressionPriors,
    DefaultRegressionSettings,
    LKJCholeskyPrior,
    CompositeParameters
export AbstractDownstreamModel, NoDownstreamModel, RegressionDownstreamModel
export MeasurementDownstreamModel, CompositeDownstreamModel
export SerialSessions, ParallelSessions
export AbstractInferenceBackend, TuringBackend
export full_model, session_model, multiple_sessions_model
export sampled_session_trajectories, sampled_session_parameters
export sampled_parameters_model, sampled_downstream_model, sampled_downstream_values
export model_selection_posterior

#What users call with the package's name, as in CognitiveModeling.timestep_model
public timestep_model, initialize_state, attribute_names
public prepare_state_for_saving, default_parameters, stopping_criterion, invalid_timestep
public is_stochastic
public is_stochastic_at_initialization
public parameter_domains, state_domains, input_domains, output_domains
public submodel_fields, submodels, uses_submodel_prefixes, get_attribute_names
public get_parameter_names, get_default_parameters, get_parameter_domains
public get_state_domains
public check_model
public discrete_parameter_names, continuous_parameter_names
public bundle_parameters, flatten_parameters
public turing_timestep_model,
    turing_invalid_timestep,
    turing_initialize_state,
    turing_parameters_model,
    turing_downstream_model
public turing_behavioral_session, turing_multiple_behavioral_sessions, turing_full_model
public TrajectoryHistory,
    n_sessions, session_index, session_id_to_symbol, session_column_values
public DataColumn
public parameter_names, estimates_parameters, prepare_parameters_model, prepare_full_model
public supports_new_tables, turing_variable_per_session, session_number
public OwnSessionNumbers, PreviousModelSessionNumbers
public PreparedFullModel
public prepare_downstream_model, trajectories_to_save
#The regression of one parameter and one measurement of a downstream model, whose names other packages may well have too, so they are brought in by name
public Regression, Measurement

end
