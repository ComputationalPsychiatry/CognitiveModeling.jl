### TYPES FOR HOW A SESSION IS SET UP, WHICH ARE THE SAME WHATEVER IT IS FITTED WITH ###

"""
    NoEnvironment()

The environment of a session that has none, which is the default of [`SessionInfo`](@ref).
Every observation then comes from the data, and none can be [`ImputedMissingValue`](@ref),
since nothing imputes it. The [`SessionTrajectories`](@ref) of such a session have it in
place of the trajectories of an environment.
"""
struct NoEnvironment end

#A session without an environment has no trajectories of an environment whose names could be checked
check_save_trajectories_selection_names(::SaveTrajectories, ::NoEnvironment) = nothing
#A session without an environment has no environment model to check
check_model(::NoEnvironment) = nothing
#A session without an environment has no environment whose stopping criterion could be met
stopping_criterion(::NoEnvironment, state, parameters) = NoStoppingCriterion()

"""
    SessionInfo(cognitive_model, observations, actions; who_starts, <keyword arguments>)

Everything about one behavioral session that is fixed within a generative model to be
fitted: the data, the models and the settings, checked and prepared once. An inference
backend's model of the session takes it together with the parameters, which are what
changes between evaluations. [`MultipleSessionsInfo`](@ref) makes one for each session in a
table.

# Arguments
- `cognitive_model::AbstractTimestepModel`: the cognitive model, usually an
  [`AbstractCognitiveModel`](@ref).
- `observations`: the observations in the data, as a `NamedTuple` with one vector for each
  name and one entry for each timestep, such as `(; reward = [1.0, 0.0, 1.0])`. The data
  must have every observation in the model's attributes, from [`attribute_names`](@ref), and
  can have more. When the model has only one kind of observation in its attributes, a single
  vector, `[1.0, 0.0, 1.0]`, is the data of that observation, whatever its name. An
  observation that wasn't recorded is [`ImputedMissingValue`](@ref), which `environment`
  imputes unless `impute_missing_observations` is `false`, and one that wasn't made is
  [`NoValue`](@ref).
- `actions`: the actions in the data, in the same forms, with exactly the actions in the
  model's attributes. An action that was taken but not recorded is `ImputedMissingValue()`,
  which is imputed unless `impute_missing_actions` is `false`, and an action that wasn't
  taken is `NoValue()`. Neither is scored. The observations are checked against the domains
  of the cognitive model's inputs, in [`input_domains`](@ref), and the actions against those
  of its outputs, in [`output_domains`](@ref), and a value outside its domain is an
  `ArgumentError` that names its timestep.

# Keyword arguments
- `who_starts::Union{AgentStarts, EnvironmentStarts}`: whether the model acts on the
  observation of the same timestep, `EnvironmentStarts()`, or on the observation of the
  timestep before, `AgentStarts()`, as in [`simulate_session`](@ref). It has no default,
  because a wrong choice shifts the model by a timestep without any error.
- `environment::Union{NoEnvironment, AbstractTimestepModel}=NoEnvironment()`: an environment
  model, usually an [`AbstractEnvironmentModel`](@ref), which imputes the observations that
  are `ImputedMissingValue()`, and against whose distributions the observations in the data
  are scored. Its outputs must be the inputs of `cognitive_model` and the other way round,
  directly or through `observation_map` and `action_map`. Without it, the data can't have
  observations that are `ImputedMissingValue()`. Whether the session includes it is decided
  by `include_environment`, and it is kept in the session either way.
- `include_environment::Union{Nothing, Bool}=nothing`: whether the session includes
  `environment`, so that it runs on every timestep. By default, with `nothing`, it is
  included where an observation, or an action that it receives, is `ImputedMissingValue()`
  or [`SimulatedMissingValue`](@ref), where `save_environment_trajectories` saves anything,
  or where the environment is a [`ModelSelection`](@ref): the scored observations then
  inform what is imputed, such as which arm of a bandit a missing choice was, from the
  reward that followed, and which of its models the environment selected. It is also
  included in every session of an inference backend's full model that estimates the
  environment's parameters, so that the observations inform them. Otherwise it is left out,
  since the scores of its observations would be the same for every value of the parameters,
  and the session has none of its variables, as where only actions that it doesn't receive
  are imputed, such as with a [`FixedObservationsEnvironment`](@ref), which receives none.
  With `true` it is always included, such as for a model of one's own which estimates its
  parameters. With `false` it never is: an observation that is `ImputedMissingValue()` and a
  selection in `save_environment_trajectories` are then errors, and an action that is
  `ImputedMissingValue()` is imputed without the observations informing it.
- `observation_map::Union{Nothing, NameMap}=nothing` and `action_map::Union{Nothing,
  NameMap}=nothing`: which observations of `environment` the cognitive model receives, and
  which of its actions the environment receives, and under which names, as
  [`NameMap`](@ref)s, as for `simulate_session`. The data is in the cognitive model's names,
  and is scored against the environment's distributions as the map passes them on. An output
  of the environment that the map doesn't pass on isn't in the data, so it is imputed on
  every timestep, or simulated when the data can hold `SimulatedMissingValue()`. Each
  model's trajectories are in its own names.
- `timestep_sizes=1`: how much time each timestep covers, as in `simulate_session`.
- `save_cognitive_trajectories::SaveTrajectories=SaveTrajectories()`: which states, inputs,
  outputs and output distributions of `cognitive_model` a fitted session returns, by name,
  and whether the initial timestep is, as a [`SaveTrajectories`](@ref) in the model's own
  names.
  Nothing is selected by default. What is returned names them by their role, as `states`,
  `observations`, `actions` and `action_distributions`, as [`simulate_session`](@ref) does.
- `save_environment_trajectories::SaveTrajectories=SaveTrajectories()`: the same for
  `environment`, whose inputs are the actions and whose outputs are the observations,
  returned under `environment`. Selecting anything makes the environment run in the session,
  also when nothing is missing, which adds its scores of the observations to the log
  density; with fixed environment parameters they are the same for every value of the
  cognitive parameters, so the posterior is unchanged. Whether the initial timestep is saved
  follows `save_cognitive_trajectories`.
- `check_parameter_domains::Bool=true`: whether the parameters of the two models are checked
  against their domains in [`parameter_domains`](@ref) each time the session runs, where a
  value outside its domain throws a [`ParameterDomainError`](@ref), which stops a fit.
- `missing_observation_values=(missing,)` and `missing_action_values=(missing,)`: the values
  in the data which stand for a missing observation or action, as one value, such as `-1`,
  or several in a tuple or a vector, such as `(missing, -1)`. Each is replaced by
  `ImputedMissingValue()`. A value is compared to them with `isequal`, and `()` keeps every
  value as it is, `missing` too. A function among them is called on each value instead,
  which is then missing when it returns `true`, such as `value -> value isa AbstractVector
  && any(ismissing, value)` for a vector with a missing element. `ImputedMissingValue()` can
  also be put in the data directly. The arrays in the values that are kept are narrowed to
  the types they hold, such as a `Vector{Float64}` for a `Vector{Union{Missing,Float64}}`
  without a missing element.
- `impute_missing_observations=nothing` and `impute_missing_actions=nothing`: whether the
  observations and the actions that are `ImputedMissingValue()` are imputed, as latent
  variables. By default they are, with a warning that says how many values are imputed,
  since each is a variable that a fit samples, a discrete one for a choice. With `true` they
  are imputed without the warning. With `false`, nothing is sampled for them, and they are
  replaced by [`UnimputedMissingValue`](@ref) here, which the models receive as it is.
- `previous_observation` and `previous_action`: what the first timestep receives as the
  observation and the action before it, in the cognitive model's names, with
  [`NoInitialValue`](@ref) for each name by default, as in `simulate_session`. The
  environment starts from the same observation in its own names, with
  `NoInitialValue()` for an output that `observation_map` doesn't pass on. The states
  where the session starts are not given here, since they come from
  [`initialize_state`](@ref) with the parameters that are fitted.

Each argument is kept in a field of the same name, except the values that stand for a
missing one and whether they are imputed, whose work is done in the data here. A column of
the data that can hold a marker, such as `ImputedMissingValue()` or `NoValue()`, is kept as
a [`CognitiveModeling.DataColumn`](@ref), which reads as the column it was made from, and
has its values without the markers beside a status for each timestep, which says whether the
value is in the data or which marker the data has for it. The other fields are
`includes_environment`, whether the session includes the environment, as
`include_environment` decides it, `environment_observations`, the data of the environment's
outputs in its own names, `row_type_of_observations`, `row_type_of_actions` and
`row_type_of_environment_observations`, the types of the rows of each timestep of the data
that occur, which a fitted session reads its rows as, alike in every session of a
[`MultipleSessionsInfo`](@ref), `previous_environment_observation`, the observation the
environment starts from in its own names, `actions_to_condition_on` and
`observations_to_condition_on`, the values in the data of each name, which fitting
conditions on, with the observations in the environment's names, `n_timesteps`,
`saved_timestep_sizes`, the sizes a fitted session returns with what it saves, and
`last_timestep_with_action` and `last_timestep_with_observation`, the last timestep where an
action or an observation in the data isn't `ImputedMissingValue()` or
`SimulatedMissingValue()`, and 0 when there is none.

    SessionInfo(session_info; save_cognitive_trajectories, save_environment_trajectories)

Update a session to have other `SaveTrajectories`, which returns a new `SessionInfo`. This
is for after a fit: a session is fitted fastest when it saves nothing, and its states, or
anything else it can save, are read afterwards from the updated session, by evaluating its
model with each sample of the fit. The two models have the same variables, so every sample
fits both. The documentation of each inference backend describes how.

In the REPL, a session shows a summary on one line each: its models, its number of
timesteps, the names of the observations and the actions in its data, which are the
cognitive model's names, and who starts.

# Examples
```jldoctest
julia> struct Counter <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Counter) = ModelAttributes(; parameters = :probability, states = :n_timesteps, inputs = :reward, outputs = :choice);

julia> session_info = SessionInfo(Counter(), (; reward = [1.0, 0.0, missing]), (; choice = [true, missing, false]); who_starts = EnvironmentStarts(), impute_missing_observations = false, impute_missing_actions = true)
SessionInfo
Cognitive model: Counter
Environment: none
Timesteps: 3
Observations: reward
Actions: choice
Who starts: environment

julia> session_info.observations.reward[3], session_info.actions.choice[2]
(UnimputedMissingValue(), ImputedMissingValue())

julia> session_info.actions_to_condition_on
(choice = Bool[1, 0],)
```

# Extended help
A fitted session checks the [`stopping_criterion`](@ref) of the cognitive model before every
timestep, and that of the environment when the session includes it, and ends where one is
met, as a simulation does. The last timestep with data is the last one where an action isn't
`ImputedMissingValue()` or `SimulatedMissingValue()`, or an observation isn't, when the
session includes its environment and scores the observations. A criterion that is met before
it means that the parameters can't give the data, as when they turn invalid, so the session
gives them a log density of `-Inf` and ends there. A criterion met after it ends the session
with the timesteps that ran, as in a session from [`decondition_sessions`](@ref), whose data
is all `SimulatedMissingValue()`. A criterion that is met already before the first timestep,
with the initial states and the parameters of the session, is an error, with data and
without. The `parameters_valid` that a fitted session returns is a `Bool`, also for models
that can't set it. The observations of a session that leaves its environment out are what
the cognitive model receives, as in a simulation with a
[`FixedObservationsEnvironment`](@ref), which the cognitive model's criterion can end before
the last of them, and the criterion of the environment would depend on the data alone.
"""
struct SessionInfo{
    Tcognitive_model,
    Tenvironment,
    Tobservations,
    Tactions,
    Tactions_to_condition_on,
    Tobservations_to_condition_on,
    Twho_starts,
    Ttimestep_sizes,
    Tsaved_timestep_sizes,
    Tsave_cognitive_trajectories,
    Tsave_environment_trajectories,
    Tprevious_observation,
    Tprevious_action,
    Tobservation_map,
    Taction_map,
    Tenvironment_observations,
    Tprevious_environment_observation,
    Tinclude_environment,
    Trow_type_of_observations,
    Trow_type_of_actions,
    Trow_type_of_environment_observations,
}
    cognitive_model::Tcognitive_model
    environment::Tenvironment
    observation_map::Tobservation_map
    action_map::Taction_map
    #The choice as it was given, nothing or a Bool, with a type parameter of its own, so that the field has a concrete
    #type: Enzyme kills the process when it differentiates a function that returns a struct with a field of a Union
    #type which Julia stores inline, such as Union{Nothing,Bool}, see Enzyme.jl issue 3476
    include_environment::Tinclude_environment
    includes_environment::Bool
    observations::Tobservations
    actions::Tactions
    environment_observations::Tenvironment_observations
    #The types of the rows of each timestep that occur in the data, which a fitted session reads its rows as
    row_type_of_observations::Trow_type_of_observations
    row_type_of_actions::Trow_type_of_actions
    row_type_of_environment_observations::Trow_type_of_environment_observations
    actions_to_condition_on::Tactions_to_condition_on
    observations_to_condition_on::Tobservations_to_condition_on
    n_timesteps::Int
    who_starts::Twho_starts
    timestep_sizes::Ttimestep_sizes
    saved_timestep_sizes::Tsaved_timestep_sizes
    save_cognitive_trajectories::Tsave_cognitive_trajectories
    save_environment_trajectories::Tsave_environment_trajectories
    last_timestep_with_action::Int
    last_timestep_with_observation::Int
    check_parameter_domains::Bool
    previous_observation::Tprevious_observation
    previous_action::Tprevious_action
    previous_environment_observation::Tprevious_environment_observation
end

#Prepares the session
function SessionInfo(
    cognitive_model::AbstractTimestepModel, observations, actions; keywords...
)
    return prepare_session(cognitive_model, observations, actions; keywords...)
end

#The same session with other SaveTrajectories, prepared again, since whether the environment runs can follow from them. Its data has its markers already, so nothing more is replaced in it, and the session said how it treats its missing values when it was made, so it is prepared without the warning for the values that it imputes
function SessionInfo(
    session_info::SessionInfo;
    save_cognitive_trajectories::SaveTrajectories=session_info.save_cognitive_trajectories,
    save_environment_trajectories::SaveTrajectories=session_info.save_environment_trajectories,
)
    return prepare_session(
        session_info.cognitive_model,
        session_info.observations,
        session_info.actions;
        missing_observation_values=(),
        missing_action_values=(),
        impute_missing_observations=true,
        impute_missing_actions=true,
        who_starts=session_info.who_starts,
        environment=session_info.environment,
        observation_map=session_info.observation_map,
        action_map=session_info.action_map,
        include_environment=session_info.include_environment,
        timestep_sizes=session_info.timestep_sizes,
        save_cognitive_trajectories,
        save_environment_trajectories,
        check_parameter_domains=session_info.check_parameter_domains,
        previous_observation=session_info.previous_observation,
        previous_action=session_info.previous_action,
    )
end

"""
    prepare_session(cognitive_model, observations, actions; who_starts, <keyword arguments>)

Return the [`SessionInfo`](@ref) of one session, with the checks of the data and the names,
the missing values in the data marked, whether the environment runs, and what is scored and
returned prepared, as its constructor describes. Used by `SessionInfo`,
[`MultipleSessionsInfo`](@ref) and [`with_data`](@ref).
"""
function prepare_session(
    cognitive_model::AbstractTimestepModel,
    observations,
    actions;
    who_starts::Union{AgentStarts,EnvironmentStarts},
    environment::Union{NoEnvironment,AbstractTimestepModel}=NoEnvironment(),
    observation_map::Union{Nothing,NameMap}=nothing,
    action_map::Union{Nothing,NameMap}=nothing,
    include_environment::Union{Nothing,Bool}=nothing,
    timestep_sizes=1,
    save_cognitive_trajectories::SaveTrajectories=SaveTrajectories(),
    save_environment_trajectories::SaveTrajectories=SaveTrajectories(),
    check_parameter_domains::Bool=true,
    missing_observation_values=(missing,),
    missing_action_values=(missing,),
    impute_missing_observations::Union{Nothing,Bool}=nothing,
    impute_missing_actions::Union{Nothing,Bool}=nothing,
    previous_observation=input_before_first_timestep(cognitive_model),
    previous_action=output_before_first_timestep(cognitive_model),
)

    #Check what can be checked of each model alone, before its data is read: its attributes, its submodels, and that its domains and its default parameters are under names in its attributes
    check_model(cognitive_model)
    check_model(environment)

    #A single vector is the data of the observation or the action, when the model has only one kind of them in its attributes
    observations = named_data(observations, cognitive_model, ObservationKind())
    actions = named_data(actions, cognitive_model, ActionKind())

    #Replace the values in the data which stand for a missing value by the marker for one, which is the marker for a missing value that isn't imputed when the session is told not to impute
    observations = mark_missing_values(
        observations,
        as_tuple(missing_observation_values),
        impute_missing_observations !== false,
    )
    actions = mark_missing_values(
        actions, as_tuple(missing_action_values), impute_missing_actions !== false
    )

    #Check the data against the names in the cognitive model's attributes, and that the environment fits
    n_timesteps = check_data_fits(cognitive_model, observations, actions)
    check_data_in_domains(cognitive_model, observations, actions, false)
    check_environment_fits(
        cognitive_model, environment, observations, observation_map, action_map
    )

    #Imputing is the default, and every imputed value is a variable that a fit samples, so a session that wasn't told whether to impute says how many of its values it imputes
    if impute_missing_observations === nothing
        warn_of_imputed_values(
            [sum(imputed_in_rows(observations); init=0)], ObservationKind(), "the session"
        )
    end
    if impute_missing_actions === nothing
        warn_of_imputed_values(
            [sum(imputed_in_rows(actions); init=0)], ActionKind(), "the session"
        )
    end

    #Check that the SaveTrajectories select names in the models' attributes
    check_save_trajectories_selection_names(save_cognitive_trajectories, cognitive_model)
    check_save_trajectories_selection_names(save_environment_trajectories, environment)

    #A vector of timestep sizes must have one size for each timestep
    if timestep_sizes isa AbstractVector && length(timestep_sizes) != n_timesteps
        throw(
            DimensionMismatch(
                "timestep_sizes must have one size for each timestep, but it has $(length(timestep_sizes)) sizes and the data has $n_timesteps timesteps.",
            ),
        )
    end

    #Whether the session includes its environment: as it is told, and otherwise only when something is to be imputed, an observation it fills in or an action it receives, which the observations it scores inform, or when its trajectories are saved
    includes_environment = decide_whether_environment_is_included(
        include_environment,
        environment,
        observations,
        actions,
        action_map,
        save_environment_trajectories,
    )

    #The environment's data is in its own names, as the observation map passes it on, with outputs that the map doesn't pass on imputed on every timestep, or simulated when the data can hold values to simulate, and it starts from the previous observation in the same way
    environment_observations = map_to_environment_outputs(
        observations,
        environment,
        observation_map,
        as_data_column(
            fill(marker_of_unmapped_outputs(observations, actions), n_timesteps)
        ),
    )
    previous_environment_observation = map_to_environment_outputs(
        previous_observation, environment, observation_map, NoInitialValue()
    )

    #The types of the rows of each timestep that occur in the data, which a fitted session reads its rows as, so that it doesn't look up what to call on every timestep when several columns can hold a marker that the model receives
    row_type_of_observations = RowType{row_types_that_occur(observations, n_timesteps)}()
    row_type_of_actions = RowType{row_types_that_occur(actions, n_timesteps)}()
    row_type_of_environment_observations = RowType{
        row_types_that_occur(environment_observations, n_timesteps)
    }()

    #The actions and observations in the data are scored at the end, the observations in the environment's names, and the sizes of the timesteps are returned with what is saved
    actions_to_condition_on = collect_values_to_condition_on(actions)
    observations_to_condition_on = collect_values_to_condition_on(environment_observations)
    saved_sizes = saved_timestep_sizes(
        timestep_sizes, n_timesteps, save_cognitive_trajectories
    )

    #A stopping criterion met before the last timestep with data means that the parameters can't give the data
    last_action_timestep = last_timestep_with_data(actions)
    last_observation_timestep = last_timestep_with_data(observations)

    return SessionInfo(
        cognitive_model,
        environment,
        observation_map,
        action_map,
        include_environment,
        includes_environment,
        observations,
        actions,
        environment_observations,
        row_type_of_observations,
        row_type_of_actions,
        row_type_of_environment_observations,
        actions_to_condition_on,
        observations_to_condition_on,
        n_timesteps,
        who_starts,
        timestep_sizes,
        saved_sizes,
        save_cognitive_trajectories,
        save_environment_trajectories,
        last_action_timestep,
        last_observation_timestep,
        check_parameter_domains,
        previous_observation,
        previous_action,
        previous_environment_observation,
    )
end
