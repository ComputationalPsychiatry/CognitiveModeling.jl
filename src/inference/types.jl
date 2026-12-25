## Types for data where a value wasn't recorded ##

"""
    ImputedMissingValue()

Stand-in for an action or an observation that happened on a timestep but isn't in the data,
and which fitting imputes, as one entry of a column or a `NamedTuple`, such as
`(; choice = ImputedMissingValue())`. Whether it is an action or an observation is given by
where it is.

Fitting imputes a missing action by sampling it from the model's action distribution on that
timestep. It imputes a missing observation from what an environment model gives for the
observation on that timestep: as a latent variable with that distribution, or as the value
of a [`Deterministic`](@ref). A value that isn't in the data and isn't to be imputed is
[`UnimputedMissingValue`](@ref) instead, and one that a model simulates instead of being
fitted to is [`SimulatedMissingValue`](@ref). [`NoValue`](@ref) is different: it says that
nothing was done or observed on the timestep. Unlike `missing`, arithmetic on it is an
error. By default, a [`SessionInfo`](@ref) replaces `missing` in the data by it.
"""
struct ImputedMissingValue end

"""
    SimulatedMissingValue()

Stand-in for an action or an observation that a model simulates instead of being fitted to,
as one entry of a column or a `NamedTuple`, such as `(; choice = SimulatedMissingValue())`.
The sessions that [`decondition_sessions`](@ref) gives have it in place of every action, and
of every observation when the session has an environment model.

Fitting treats it as an [`ImputedMissingValue`](@ref): it samples an action from the model's
action distribution on that timestep, and an observation from what the environment model
gives, but the inference backend names the variable apart from that of an imputed value. In
a session whose data can hold it, an output of the environment that the observation map
doesn't pass on is simulated in the same way, on every timestep.
"""
struct SimulatedMissingValue end

#Both are sampled from what a model gives in the same way, and only the names of their variables differ, so that the variables of a simulation are never given the values that a fit imputed
"""
    LatentValueMarker

The markers of a value that isn't in the data and that fitting samples from what a model
gives: [`ImputedMissingValue`](@ref), which it imputes, and [`SimulatedMissingValue`](@ref),
which it simulates. Used wherever the data of a session is read for them.
"""
const LatentValueMarker = Union{ImputedMissingValue,SimulatedMissingValue}

"""
    UnimputedMissingValue()

Stand-in for an action or an observation that happened on a timestep but isn't in the data,
and which fitting doesn't impute, as one entry of a column or a `NamedTuple`, such as
`(; reward = UnimputedMissingValue())`.

Nothing is sampled or scored for it, and the models receive it as it is: a cognitive model
as its observation, or as its previous action on the next timestep, and an environment model
as the action it responds to. A model which is fitted to such data must handle it, as it
does the other subtypes of [`AbstractNoValue`](@ref). Useful for a session without an
environment model whose data lacks some observations, and for missing actions which
shouldn't become latent variables. A [`SessionInfo`](@ref) puts it in place of the missing
observations with `impute_missing_observations = false`, and of the missing actions with
`impute_missing_actions = false`.
"""
struct UnimputedMissingValue <: AbstractNoValue end

## Types for the columns of the data which can hold a marker ##

"""
    MarkerInData

The markers that a column of the data of a session keeps as a status of the timestep, in a
[`DataColumn`](@ref), and not among its values: [`ImputedMissingValue`](@ref),
[`SimulatedMissingValue`](@ref), [`UnimputedMissingValue`](@ref) and [`NoValue`](@ref).
"""
const MarkerInData = Union{
    ImputedMissingValue,SimulatedMissingValue,UnimputedMissingValue,NoValue
}

"""
    ValueStatus

What a column of the data of a session has for one timestep, in a [`DataColumn`](@ref):
`VALUE_IN_DATA` for a value in the data, `VALUE_TO_IMPUTE` for
[`ImputedMissingValue`](@ref), `VALUE_TO_SIMULATE` for [`SimulatedMissingValue`](@ref),
`VALUE_NOT_IMPUTED` for [`UnimputedMissingValue`](@ref) and `VALUE_NOT_GIVEN` for
[`NoValue`](@ref).
"""
@enum ValueStatus::UInt8 begin
    VALUE_IN_DATA
    VALUE_TO_IMPUTE
    VALUE_TO_SIMULATE
    VALUE_NOT_IMPUTED
    VALUE_NOT_GIVEN
end

#A model whose statements depend on a status that is only known while it runs has variables that the compiler can't tell beforehand, and an evaluation that collects them, such as a sample from the prior, then looks up what to call. So the status that a session reads has in its type which values its column can hold that are sampled: a column that can hold none samples nothing, and one that can only hold values to impute has no variable for a simulated value, which the compiler then knows
"""
    RowValueStatus{L}(value_status)

The status of what a fitted session reads from a column of data on one timestep, from
[`row_value_status`](@ref): `value_status`, the [`ValueStatus`](@ref) of the timestep, with
`L`, the union of the markers of a value to sample that the column can hold, of
[`ImputedMissingValue`](@ref) and [`SimulatedMissingValue`](@ref), as
[`latent_markers_in`](@ref) gives it, which is `Union{}` for a column whose values are never
sampled.
"""
struct RowValueStatus{L}
    value_status::ValueStatus
end

#The values are kept apart from the markers, so that the vector of values has one type, where a vector with the markers among its values has a Union of them as its element type, and a row of several such columns one type for each combination of markers
"""
    DataColumn{T,M}(values, statuses)

A column of the data of a session that can hold a marker: the observations or the actions of
one name, with one entry for each timestep, as a [`SessionInfo`](@ref) keeps them. It is a
vector whose entry is the value in the data on that timestep, or the marker that the data
has for it, so it reads as the column it was made from: `column[2]` can be `true` or
`ImputedMissingValue()`. `T` is the type of its values, and `M` the union of the markers it
can hold, of [`ImputedMissingValue`](@ref), [`SimulatedMissingValue`](@ref),
[`UnimputedMissingValue`](@ref) and [`NoValue`](@ref), so its element type is
`Union{T,M}`. A column that can't hold a marker stays the vector it is.

`values` is a `Vector{T}` with the value of each timestep, and `statuses` a vector with the
[`CognitiveModeling.ValueStatus`](@ref) of each timestep, which says whether the value is
in the data or which marker stands in its place. On a timestep with a marker, `values` has a
filler, a copy of the first value in the data, which keeps the vector of one type and is
never taken for a value. A column without any value in the data has no `values`. Indexing
with several timesteps, as in `column[2:3]`, gives a `DataColumn` of them. A column can't be
changed in place: give a session other data with [`condition_sessions`](@ref), or make it
again.

# Examples
```jldoctest
julia> struct Counter <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Counter) = ModelAttributes(; parameters = :probability, states = :n_timesteps, inputs = :reward, outputs = :choice);

julia> session_info = SessionInfo(Counter(), [1.0, 0.0, 1.0], [true, missing, false]; who_starts = EnvironmentStarts(), impute_missing_actions = true);

julia> column = session_info.actions.choice
3-element CognitiveModeling.DataColumn{Bool, ImputedMissingValue}:
  true
      ImputedMissingValue()
 false

julia> column.values, column.statuses
(Bool[1, 1, 0], CognitiveModeling.ValueStatus[CognitiveModeling.VALUE_IN_DATA, CognitiveModeling.VALUE_TO_IMPUTE, CognitiveModeling.VALUE_IN_DATA])
```
"""
struct DataColumn{T,M} <: AbstractVector{Union{T,M}}
    values::Vector{T}
    statuses::Vector{ValueStatus}

    #Only takes values for every timestep, or none at all, and statuses that fit the column: that of a value in the data only when there are values, and those of the markers it can hold, so that a filler is never taken for a value, and a value that isn't there is never read
    function DataColumn{T,M}(values::Vector{T}, statuses::Vector{ValueStatus}) where {T,M}
        if !isempty(values) && length(values) != length(statuses)
            throw(
                DimensionMismatch(
                    "A DataColumn has a value and a status for each timestep, or no values at all, but it was given $(length(values)) values and $(length(statuses)) statuses.",
                ),
            )
        end
        for (t, status) in enumerate(statuses)
            fits = if status === VALUE_IN_DATA
                !isempty(values)
            else
                marker_of_status(status) isa M
            end
            fits || throw(
                ArgumentError(
                    "Timestep $t of the column has the status $status, but the column has $(isempty(values) ? "no values" : "values of type $T") and can hold the markers $M.",
                ),
            )
        end
        return new{T,M}(values, statuses)
    end
end

#A column has an entry for each timestep, which its statuses always have
Base.size(column::DataColumn) = size(column.statuses)
Base.IndexStyle(::Type{<:DataColumn}) = IndexLinear()

#The entry of a timestep is its value when the data has one, and otherwise the marker that its status stands for
Base.@propagate_inbounds function Base.getindex(
    column::DataColumn{T,M}, t::Integer
) where {T,M}
    status = column.statuses[t]
    status === VALUE_IN_DATA && return column.values[t]
    return marker_of_status(status)::M
end

#Several timesteps of a column are a column of the same type, with the fillers they had, so that the sessions of a table, which are its rows, keep one type and have a filler also where a session has no value of its own
function Base.getindex(column::DataColumn{T,M}, timesteps::AbstractVector) where {T,M}
    indices = only(to_indices(column, (timesteps,)))
    values = isempty(column.values) ? T[] : column.values[indices]
    return DataColumn{T,M}(values, column.statuses[indices])
end

## Types for how a session is set up, which are the same whatever it is fitted with ##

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

#A full model reads the table of its sessions once, when its parts are prepared, and runs the sessions without it
"""
    LeftOutTable()

Marker in the field `table` of a [`MultipleSessionsInfo`](@ref) whose sessions were split
from a table that isn't kept with them: the sessions of a [`PreparedFullModel`](@ref), which
an inference backend's full model runs. They keep the settings that read the table, so that
another table can be read in the same way, and reading a column of theirs with
[`CognitiveModeling.session_column_values`](@ref) is an error which says where a model reads
its columns instead.
"""
struct LeftOutTable end

#The variables of a session are named after its number: its imputed values under sessions[3], and its value of a parameter in the third place of the variable with every session. The sessions of another table than a model was made with keep the numbers that they have in the model, so that a chain of the model has the values of each session under the names that the session has in the copy, whichever sessions that table has and in whichever order
"""
    OwnSessionNumbers()

The numbers of the sessions of a [`MultipleSessionsInfo`](@ref) that are numbered as they
come, the first as 1, which they are unless they were read from another table than their
model was made with. See [`PreviousModelSessionNumbers`](@ref).
"""
struct OwnSessionNumbers end

"""
    PreviousModelSessionNumbers(numbers, session_ids_of_previous_model)

The numbers that the sessions of a [`MultipleSessionsInfo`](@ref) have in a model, when
they were read from another table than the model was made with, by
[`condition_sessions`](@ref). `numbers` has the number of each session: that of the session
of the model with its data identifier, or a number above those of the model for a session
that the model doesn't have. `session_ids_of_previous_model` has the data identifiers of the
sessions of the model, in their order, which a session of yet another table is found among.

The variables of a session are named after its number, so a session keeps, in a copy of
the model for another table, the names that a chain of the model has its values under, and
a session that the model doesn't have has names that no chain of the model has.
"""
struct PreviousModelSessionNumbers{Tsession_ids<:AbstractVector}
    numbers::Vector{Int}
    session_ids_of_previous_model::Tsession_ids

    #Only takes numbers that differ, since two sessions with one number would share their variables
    function PreviousModelSessionNumbers(
        numbers::AbstractVector{Int}, session_ids_of_previous_model::AbstractVector
    )
        if !allunique(numbers) || any(<(1), numbers)
            throw(
                ArgumentError(
                    "The numbers of the sessions must be positive and differ, but they are $numbers.",
                ),
            )
        end
        return new{typeof(session_ids_of_previous_model)}(
            Vector{Int}(numbers), session_ids_of_previous_model
        )
    end
end

"""
    SessionAndTimestepNumbers(session_numbers, timesteps)

The numbers that values which are of a timestep of a session each are named after, such as
the measurements that a [`RegressionDownstreamModel`](@ref) samples: the number of the
session of each value, `session_numbers`, as [`CognitiveModeling.session_number`](@ref)
gives it, and the number of its timestep, `timesteps`, both in the order of the values. A
value is then named like `sessions[3].timesteps[2]`, as what a session samples on a
timestep is.
"""
struct SessionAndTimestepNumbers
    session_numbers::Vector{Int}
    timesteps::Vector{Int}

    #Only takes a session and a timestep for each value
    function SessionAndTimestepNumbers(
        session_numbers::AbstractVector{<:Integer}, timesteps::AbstractVector{<:Integer}
    )
        if length(session_numbers) != length(timesteps)
            throw(
                ArgumentError(
                    "Each value has the number of a session and of a timestep, but $(length(session_numbers)) sessions and $(length(timesteps)) timesteps were given.",
                ),
            )
        end
        return new(Vector{Int}(session_numbers), Vector{Int}(timesteps))
    end
end

"""
    MultipleSessionsInfo(cognitive_model, table; observation_columns, action_columns,
                         session_columns, <keyword arguments>)
    MultipleSessionsInfo(sessions, session_ids; table=nothing, session_rows=nothing,
                         column_settings=nothing, session_numbers=OwnSessionNumbers())

Multiple behavioral sessions in a generative model that are fitted together, as a vector of
[`SessionInfo`](@ref) with a data identifier for each, which an inference backend's models
of several sessions take.

The first form splits a table into sessions. `table` is a `NamedTuple` with one vector for
each column, or any other table that Tables.jl can read, such as a `DataFrame` or a
`CSV.File`, whose columns are read when Tables.jl is loaded, as it is with DataFrames.jl and
CSV.jl. The values of a column that stand for a missing observation or action become
[`ImputedMissingValue`](@ref), as for [`SessionInfo`](@ref): by default those that are
`missing`. As for [`SessionInfo`](@ref), a session includes its environment where an
observation, or an action that the environment receives, is `ImputedMissingValue()`, where
`save_environment_trajectories` saves anything, and in an inference backend's full model
that estimates the environment's parameters, unless `include_environment` says otherwise.
The table is kept in the field `table`, without being copied, with the rows of each session
in `session_rows`, so that a parameter model can read the columns it needs, such as those
that a [`HierarchicalGroupedParameters`](@ref) groups the sessions by, and the predictors of
a [`HierarchicalRegressionParameters`](@ref). The keyword arguments that say how the table
is read, `observation_columns`, `action_columns`, `session_columns`, `timestep_sizes`,
`missing_observation_values`, `missing_action_values`, `impute_missing_observations` and
`impute_missing_actions`, are kept in a `NamedTuple` in the field `column_settings`, so that
[`condition_sessions`](@ref) reads another table in the same way. An
inference backend's full model reads the table when its parts are prepared, and runs the
sessions without it: the sessions of its [`PreparedFullModel`](@ref) have
[`LeftOutTable`](@ref) in the field `table`, no `session_rows`, and the column settings.
The field `session_numbers` has the numbers that the variables of the sessions are named
after: [`OwnSessionNumbers`](@ref) for sessions numbered as they come, and a
[`PreviousModelSessionNumbers`](@ref) for the sessions that `condition_sessions` read from
another table than their model was made with, which keep their numbers of the model.

    MultipleSessionsInfo(sessions_info; save_cognitive_trajectories,
                         save_environment_trajectories)

The same sessions with other `SaveTrajectories` for every one, see [`SessionInfo`](@ref).

# Arguments
- `cognitive_model::AbstractTimestepModel`: the cognitive model, usually an
  [`AbstractCognitiveModel`](@ref).
- `table`: the data of every session, in columns with one entry for each timestep, such as
  `(; id = ["S1", "S1", "S2", "S2"], reward = [1.0, 0.0, 1.0, 1.0], choice = [true, false, true, true])`,
  or a `DataFrame` with those columns.

# Keyword arguments
- `observation_columns`: the columns with the observations. When the model has only one kind
  of observation in its attributes, a single name, such as `:outcome`, is its column,
  whatever the observation is called. Several observations are given in a tuple, each as the
  name in the model's attributes when the column is named the same, or as a pair from the
  column's name to the model's, as in a [`NameMap`](@ref), such as
  `(:outcome => :reward, :cue)`, so that one model fits tables with other names. A single
  name among the actions in the model's attributes is an error, since the two keyword
  arguments may then be swapped. An observation or action whose value is composed from
  several columns is specified by how to build it from the columns, followed by the model's
  name: a `Tuple` of column names for a `Tuple` in each row,
  `(:choicecol, :rtcol) => :ssm_action`, a `NamedTuple` of column names for a `NamedTuple`,
  `(; choice = :choicecol, rt = :rtcol) => :ssm_action`, or a `Tuple` of column names and a
  function of their values, which needs parentheses around it,
  `(:choicecol, :rtcol) => ((choice, rt) -> [choice, rt]) => :ssm_action`. When the model
  has only one kind of them in its attributes, the name can be left out of the last two, as
  in `(; choice = :choicecol, rt = :rtcol)`. A missing value in any of the columns makes the
  whole value missing.
- `action_columns`: the columns with the actions, in the same forms.
- `session_columns`: the column or columns which separate sessions, such as `:id` or
  `(:id, :block)`. A session is every row with one combination of their values, in the
  order of the first row of each. The data identifier of a session is its value in a single
  column, or a `NamedTuple` of its values in several.
- `timestep_sizes=1`: how much time each timestep covers, as one size for all, or the name
  of a column with the size of each timestep.
- `missing_observation_values=(missing,)`, `missing_action_values=(missing,)`,
  `impute_missing_observations=nothing` and `impute_missing_actions=nothing`: the values in
  the columns which stand for a missing observation or action, and whether those are
  imputed, as for [`SessionInfo`](@ref), with one warning for the whole table when they are
  imputed by default. They are marked in the whole table before it is split, so that
  the columns of every session have the same element types, and the values are checked
  against the domains of the model's inputs and outputs there, so that a value outside its
  domain is an `ArgumentError` that names its row of the table.
- The other keyword arguments of [`SessionInfo`](@ref), which every session gets.

The second form takes sessions that are already prepared. They have no table, unless it is
given as `table`, with the rows of each session in it as `session_rows`, a vector of
vectors of row numbers, and no column settings, unless they are given as `column_settings`.
Each argument is kept in a field of the same name.

Each session is identified in three ways: by its order, its index in `sessions`, which the
models of several sessions number it by and [`CognitiveModeling.session_index`](@ref) finds;
by its data identifier, the value of its session column, or a `NamedTuple` of the values
when there are several, as in `session_ids`; and by its symbol name, a `Symbol` made from
the data identifier by [`CognitiveModeling.session_id_to_symbol`](@ref), such as `S1` or
`id_S1__block_2`, which the chains of a fit name its entries after.

In the REPL, the sessions show a summary on one line each: how many there are, and the
models and the names in the data of the first.

# Examples
```jldoctest multiple_sessions_info
julia> struct Counter <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Counter) = ModelAttributes(; parameters = :probability, states = :n_timesteps, inputs = :reward, outputs = :choice);

julia> table = (; id = ["S1", "S1", "S2", "S2", "S2"], outcome = [1.0, 0.0, 1.0, 1.0, 0.0], choice = [true, false, true, missing, false]);

julia> sessions_info = MultipleSessionsInfo(Counter(), table; observation_columns = :outcome => :reward, action_columns = :choice, session_columns = :id, who_starts = EnvironmentStarts(), impute_missing_actions = true)
MultipleSessionsInfo
Sessions: 2
Cognitive model: Counter
Environment: none
Observations: reward
Actions: choice

julia> sessions_info.session_ids
2-element Vector{String}:
 "S1"
 "S2"

julia> sessions_info.sessions[2].actions
(choice = Union{ImputedMissingValue, Bool}[true, ImputedMissingValue(), false],)
```

A `DataFrame` is given in the same way:

```jldoctest multiple_sessions_info
julia> using DataFrames

julia> data = DataFrame(id = ["S1", "S1", "S2", "S2"], reward = [1.0, 0.0, 1.0, 1.0], choice = [true, missing, false, true]);

julia> sessions_info = MultipleSessionsInfo(Counter(), data; observation_columns = :reward, action_columns = :choice, session_columns = :id, who_starts = EnvironmentStarts(), impute_missing_actions = true);

julia> sessions_info.sessions[1].actions
(choice = Union{ImputedMissingValue, Bool}[true, ImputedMissingValue()],)
```
"""
struct MultipleSessionsInfo{
    Tsessions<:AbstractVector{<:SessionInfo},
    Tsession_ids<:AbstractVector,
    Ttable<:Union{Nothing,NamedTuple,LeftOutTable},
    Tcolumn_settings<:Union{Nothing,NamedTuple},
    Tsession_numbers<:Union{OwnSessionNumbers,PreviousModelSessionNumbers},
}
    sessions::Tsessions
    session_ids::Tsession_ids
    #Typed by the table itself: Reactant.jl can't compile a function which holds an object with a field declared as NamedTuple, which the sessions are for an inference backend that compiles its models with it
    table::Ttable
    session_rows::Union{Nothing,Vector{Vector{Int}}}
    #Typed by the settings themselves, for the same reason
    column_settings::Tcolumn_settings
    #Typed by which numbers they are, so that the compiler knows whether the sessions are numbered as they come, which they are in every fit
    session_numbers::Tsession_numbers

    #Only takes sessions of one type, with a data identifier for each, the rows of each in the table when there is one, and a number for each when they have those of a model
    function MultipleSessionsInfo(
        sessions::AbstractVector{<:SessionInfo},
        session_ids::AbstractVector;
        table::Union{Nothing,NamedTuple,LeftOutTable}=nothing,
        session_rows::Union{Nothing,AbstractVector{<:AbstractVector{Int}}}=nothing,
        column_settings::Union{Nothing,NamedTuple}=nothing,
        session_numbers::Union{OwnSessionNumbers,PreviousModelSessionNumbers}=OwnSessionNumbers(),
    )
        isempty(sessions) && throw(ArgumentError("There must be at least one session."))
        if session_numbers isa PreviousModelSessionNumbers &&
            length(session_numbers.numbers) != length(sessions)
            throw(
                DimensionMismatch(
                    "There are $(length(sessions)) sessions and numbers for $(length(session_numbers.numbers)), but there must be a number for each session.",
                ),
            )
        end
        if length(sessions) != length(session_ids)
            throw(
                DimensionMismatch(
                    "There are $(length(sessions)) sessions and $(length(session_ids)) data identifiers, but there must be one data identifier for each session.",
                ),
            )
        end
        if (table isa NamedTuple) != (session_rows !== nothing)
            throw(
                ArgumentError(
                    "A table must come with the rows of each session in it, as session_rows, and the rows with the table.",
                ),
            )
        end
        if session_rows !== nothing && length(session_rows) != length(sessions)
            throw(
                DimensionMismatch(
                    "There are $(length(sessions)) sessions and rows for $(length(session_rows)), but there must be rows for each session.",
                ),
            )
        end
        check_unique_session_symbol_names(session_ids)

        #The types of the rows of the data are those of every session together, so that sessions with the same columns have one type
        sessions = with_row_types_of_all(sessions)
        if !isconcretetype(eltype(sessions))
            throw(
                ArgumentError(
                    "The sessions must all have the same type, but the vector has element type $(eltype(sessions)). They have one type when they share the cognitive model, the environment and the settings, and their columns have the same element types.",
                ),
            )
        end
        session_rows = session_rows === nothing ? nothing : map(Vector{Int}, session_rows)
        return new{
            typeof(sessions),
            typeof(session_ids),
            typeof(table),
            typeof(column_settings),
            typeof(session_numbers),
        }(
            sessions, session_ids, table, session_rows, column_settings, session_numbers
        )
    end
end

#Splits a table into sessions by the values of the session columns, and prepares each of them in the same way
function MultipleSessionsInfo(
    cognitive_model::AbstractTimestepModel,
    table;
    observation_columns,
    action_columns,
    session_columns,
    timestep_sizes=1,
    missing_observation_values=(missing,),
    missing_action_values=(missing,),
    impute_missing_observations::Union{Nothing,Bool}=nothing,
    impute_missing_actions::Union{Nothing,Bool}=nothing,
    keywords...,
)

    #Check what can be checked of the cognitive model alone, before the table is read
    check_model(cognitive_model)

    #A table of another kind, such as a DataFrame, is read as a NamedTuple of its columns
    table = column_table(table)

    #The columns of each kind, from the names the model uses to the names in the table
    observation_column_map = column_map(
        observation_columns, cognitive_model, ObservationKind()
    )
    action_column_map = column_map(action_columns, cognitive_model, ActionKind())
    id_columns = as_tuple(session_columns)::Tuple{Vararg{Symbol}}
    check_table(
        table,
        (
            Iterators.flatten(map(columns_used, values(observation_column_map)))...,
            Iterators.flatten(map(columns_used, values(action_column_map)))...,
            id_columns...,
            (timestep_sizes isa Symbol ? (timestep_sizes,) : ())...,
        ),
    )

    #The rows of each session, and its data identifier
    sessions_rows = rows_per_session(table, id_columns)

    #The columns of the observations and of the actions are built once for the whole table, with the missing values replaced by their marker, so that every session gets the same element types
    observation_columns_of_table = build_columns(
        table,
        observation_column_map,
        as_tuple(missing_observation_values),
        impute_missing_observations !== false,
    )
    action_columns_of_table = build_columns(
        table,
        action_column_map,
        as_tuple(missing_action_values),
        impute_missing_actions !== false,
    )

    #The values are checked against the domains of the model's inputs and outputs for the whole table, so that an error names the row of the table
    check_data_in_domains(
        cognitive_model, observation_columns_of_table, action_columns_of_table, true
    )

    #Each session is prepared from its rows of those columns, in which the missing values are marked already, so it is told what was done with them, and the table warns for all of them at once
    sessions = map(sessions_rows) do (_, rows)
        return prepare_session(
            cognitive_model,
            select_rows(observation_columns_of_table, rows),
            select_rows(action_columns_of_table, rows);
            timestep_sizes=select_timestep_sizes(table, timestep_sizes, rows),
            missing_observation_values=(),
            missing_action_values=(),
            impute_missing_observations=impute_missing_observations !== false,
            impute_missing_actions=impute_missing_actions !== false,
            keywords...,
        )
    end
    session_ids = map(first, sessions_rows)

    #Imputing is the default, and every imputed value is a variable that a fit samples, so a table that wasn't told whether to impute says how many values of how many sessions it imputes, once for the whole table
    rows_of_sessions = map(last, sessions_rows)
    if impute_missing_observations === nothing
        warn_of_imputed_values(
            imputed_in_sessions(observation_columns_of_table, rows_of_sessions),
            ObservationKind(),
        )
    end
    if impute_missing_actions === nothing
        warn_of_imputed_values(
            imputed_in_sessions(action_columns_of_table, rows_of_sessions), ActionKind()
        )
    end

    #The table is kept with the rows of each session, so that a parameter model can read the columns it needs, and the settings which read it, so that another table can be read in the same way. Whether missing values are imputed is kept as what was done, so that another table is read in that way without the warning
    column_settings = (;
        observation_columns,
        action_columns,
        session_columns,
        timestep_sizes,
        missing_observation_values,
        missing_action_values,
        impute_missing_observations=impute_missing_observations !== false,
        impute_missing_actions=impute_missing_actions !== false,
    )
    return MultipleSessionsInfo(
        sessions, session_ids; table, session_rows=rows_of_sessions, column_settings
    )
end

#The same sessions with other SaveTrajectories
function MultipleSessionsInfo(sessions_info::MultipleSessionsInfo; keywords...)
    return with_sessions(
        sessions_info,
        map(session -> SessionInfo(session; keywords...), sessions_info.sessions),
    )
end

"""
    with_sessions(sessions_info, sessions; session_rows=sessions_info.session_rows)

Return a copy of `sessions_info`, a [`MultipleSessionsInfo`](@ref), with `sessions` in place
of its sessions, and its data identifiers, its table, the rows of each session in it, its
column settings and the numbers of its sessions kept, unless other rows are given as
`session_rows`. Used wherever the sessions are prepared again, such as by
[`decondition_sessions`](@ref).
"""
function with_sessions(
    sessions_info::MultipleSessionsInfo,
    sessions::AbstractVector{<:SessionInfo};
    session_rows=sessions_info.session_rows,
)
    return MultipleSessionsInfo(
        sessions,
        sessions_info.session_ids;
        table=sessions_info.table,
        session_rows,
        sessions_info.column_settings,
        sessions_info.session_numbers,
    )
end

"""
    without_sessions(sessions_info, left_out)

Return a [`MultipleSessionsInfo`](@ref) with the sessions of `sessions_info` but those at
the places in `left_out`: each with its data identifier and, when the sessions have a table,
its rows in it, with the table and the column settings as they are, and with the numbers of
the sessions that are left, from [`numbers_of_kept`](@ref). Used by
[`without_sessions_left_out`](@ref).
"""
function without_sessions(
    sessions_info::MultipleSessionsInfo, left_out::AbstractVector{Int}
)
    kept = setdiff(eachindex(sessions_info.sessions), left_out)
    session_rows = sessions_info.session_rows
    return MultipleSessionsInfo(
        sessions_info.sessions[kept],
        sessions_info.session_ids[kept];
        table=sessions_info.table,
        session_rows=session_rows === nothing ? nothing : session_rows[kept],
        sessions_info.column_settings,
        session_numbers=numbers_of_kept(sessions_info.session_numbers, kept),
    )
end

"""
    numbers_of_kept(session_numbers, kept)

Return the numbers of the sessions that are left of sessions with `session_numbers`, when
only those at the places in `kept` are: sessions numbered as they come are numbered as they
come again, and sessions with the numbers of a model keep theirs. Used by
[`without_sessions`](@ref).
"""
numbers_of_kept(session_numbers::OwnSessionNumbers, kept) = session_numbers
function numbers_of_kept(session_numbers::PreviousModelSessionNumbers, kept)
    return PreviousModelSessionNumbers(
        session_numbers.numbers[kept], session_numbers.session_ids_of_previous_model
    )
end

"""
    without_table(sessions_info)

Return a copy of `sessions_info`, a [`MultipleSessionsInfo`](@ref), without the table that
its sessions were split from and the rows of each session in it, with [`LeftOutTable`](@ref)
in the place of the table, and with its sessions, its data identifiers, its column settings
and the numbers of its sessions kept. Sessions without a table are returned as they are.
Used by [`PreparedFullModel`](@ref), whose sessions an inference backend's full model runs.
"""
function without_table(sessions_info::MultipleSessionsInfo)
    sessions_info.table isa NamedTuple || return sessions_info
    return MultipleSessionsInfo(
        sessions_info.sessions,
        sessions_info.session_ids;
        table=LeftOutTable(),
        session_rows=nothing,
        sessions_info.column_settings,
        sessions_info.session_numbers,
    )
end

## Types for what gives the parameters of the sessions in a full model ##

"""
    AbstractParametersModel

Supertype for parameter models: the part of a full model, the model that an inference
backend fits to several sessions, which gives or estimates the parameters of every session,
for the cognitive model and for the environment model, whose parameters are named with the
prefix `environment__`, as in `environment__reward_probability`. The package comes with
[`NoParameters`](@ref), [`FixedParameters`](@ref), [`SessionwiseFixedParameters`](@ref),
[`IdenticalParameters`](@ref), [`IndependentParameters`](@ref),
[`HierarchicalGroupedParameters`](@ref) and [`HierarchicalRegressionParameters`](@ref), and
[`CompositeParameters`](@ref) combines several, each giving some of the parameters.

# Implementation
Create a subtype, and for each inference backend it is used with, add a method of that
backend's function for parameter models, as the backend's documentation describes, whose
model returns a [`ParametersModelOutput`](@ref). A method of
[`CognitiveModeling.parameter_names`](@ref) lets the parameters it gives be checked before a
fit, and a method of [`CognitiveModeling.prepare_parameters_model`](@ref) lets it work out
once, before the backend's model is made, what doesn't change between evaluations. A model
which only gives values, and estimates nothing, adds a method of
[`CognitiveModeling.estimates_parameters`](@ref).
"""
abstract type AbstractParametersModel end

"""
    ParametersModelOutput(parameters::NamedTuple; additional_output=(;))

What a parameter model returns in a full model: the parameters of every session, and
anything else that it computes. It keeps the parameters of the cognitive model under
`cognitive_parameters`, those of the environment model under `environment_parameters`,
under their names without the prefix `environment__`, and the rest under
`additional_output`. The sessions get the parameters, and the downstream model of the full
model gets the whole output, which the full model returns as `parameters_model_output`.

# Arguments
- `parameters::NamedTuple`: the parameters of every session, with one entry for each
  parameter, named as the model names it, a parameter of the environment model with the
  prefix `environment__`, and a vector in each with one value for every session, in the
  order of the sessions. A parameter model that gives no parameters gives an empty
  `NamedTuple`, `(;)`.
- `additional_output=(;)`: anything else that the parameter model computes, in a
  `NamedTuple` with a name for each value, such as the predictions of a regression.
  [`sampled_parameters_model`](@ref) gives its entries for every sample of a fit. A
  parameter model that computes nothing else leaves the default, which is empty.

# Examples
```jldoctest
julia> output = ParametersModelOutput((;
           learning_rate = [0.1, 0.2], environment__reward_probability = [0.7, 0.8]
       ));

julia> output.cognitive_parameters
(learning_rate = [0.1, 0.2],)

julia> output.environment_parameters
(reward_probability = [0.7, 0.8],)

julia> output.additional_output
NamedTuple()

julia> ParametersModelOutput(
           (; learning_rate = [0.1, 0.2]); additional_output = (; mean_learning_rate = 0.15)
       ).additional_output
(mean_learning_rate = 0.15,)
```
"""
struct ParametersModelOutput{
    Tcognitive_parameters<:NamedTuple,
    Tenvironment_parameters<:NamedTuple,
    Tadditional_output<:NamedTuple,
}
    cognitive_parameters::Tcognitive_parameters
    environment_parameters::Tenvironment_parameters
    additional_output::Tadditional_output

    #Takes the parameters of both models in one NamedTuple, as a parameter model names them, each with a vector of values, and splits them into those of the cognitive model and those of the environment, which is decided when the code is compiled
    function ParametersModelOutput(parameters::NamedTuple; additional_output=(;))
        check_parameters_are_vectors(parameters)
        check_additional_output_has_names(additional_output)
        parameters_of_models = split_parameters_of_models(parameters)
        return new{
            typeof(parameters_of_models.cognitive_parameters),
            typeof(parameters_of_models.environment_parameters),
            typeof(additional_output),
        }(
            parameters_of_models.cognitive_parameters,
            parameters_of_models.environment_parameters,
            additional_output,
        )
    end

    #Takes the parameters as they are kept, already split, for what several parameter models gave together
    function ParametersModelOutput(
        cognitive_parameters::NamedTuple,
        environment_parameters::NamedTuple,
        additional_output::NamedTuple,
    )
        return new{
            typeof(cognitive_parameters),
            typeof(environment_parameters),
            typeof(additional_output),
        }(
            cognitive_parameters, environment_parameters, additional_output
        )
    end
end

## Types for what runs after the sessions in a full model ##

"""
    AbstractDownstreamModel

Supertype for downstream models: the final submodel of a full model, which is run after the
sessions with the trajectories they saved, such as for correlations with other kinds of
data, or a regression of a measurement on a state. [`NoDownstreamModel`](@ref) is the
default.

# Implementation
Create a subtype, and for each inference backend it is used with, add a method of that
backend's function for downstream models, as the backend's documentation describes. A
method of [`CognitiveModeling.trajectories_to_save`](@ref) says which trajectories of the
sessions it reads, so that a full model makes its sessions save them, and a method of
[`CognitiveModeling.prepare_downstream_model`](@ref) reads what it needs from the table of
the sessions when a full model is prepared.
"""
abstract type AbstractDownstreamModel end

"""
    NoDownstreamModel()

The `downstream_model` of a full model that has no third part, so that nothing runs after
the sessions. This is the default.
"""
struct NoDownstreamModel <: AbstractDownstreamModel end

## The parts of a full model, prepared for an inference backend ##

#The table is read when the parts are prepared, and isn't among what the model then holds: nothing that the model runs can read a value of the table that no longer fits its sessions, and an inference backend doesn't carry columns that nothing reads through every evaluation and every gradient
"""
    PreparedFullModel(sessions_info, parameters_model, downstream_model,
                      unprepared_parameters_model, unprepared_downstream_model)

The parts of a full model as [`prepare_full_model`](@ref) prepares them, which an inference
backend's full model takes as one argument, such as [`turing_full_model`](@ref). Each
argument is kept in a field of the same name:

- `sessions_info`: the [`MultipleSessionsInfo`](@ref) of the sessions as the full model runs
  them, without the table they were split from, as [`without_table`](@ref) leaves it out.
  The parameter model and the downstream model are given these sessions while the full
  model runs.
- `parameters_model`: the parameter model prepared for the sessions, by
  [`CognitiveModeling.prepare_parameters_model`](@ref), with what it reads from the table.
- `downstream_model`: the downstream model prepared for the sessions, by
  [`CognitiveModeling.prepare_downstream_model`](@ref), with what it reads from the table.
- `unprepared_parameters_model` and `unprepared_downstream_model`: the two models as they
  were before they were prepared, which [`prepare_full_model_again`](@ref) prepares for the
  sessions of another table.

The table is read once, when the two models are prepared, so a parameter model or a
downstream model of one's own reads the columns it needs in its method of
`prepare_parameters_model` or `prepare_downstream_model`, and keeps their values.
"""
struct PreparedFullModel{
    Tsessions_info<:MultipleSessionsInfo,
    Tparameters_model,
    Tdownstream_model,
    Tunprepared_parameters_model,
    Tunprepared_downstream_model,
}
    sessions_info::Tsessions_info
    parameters_model::Tparameters_model
    downstream_model::Tdownstream_model
    unprepared_parameters_model::Tunprepared_parameters_model
    unprepared_downstream_model::Tunprepared_downstream_model

    #The sessions are kept without their table
    function PreparedFullModel(
        sessions_info::MultipleSessionsInfo,
        parameters_model,
        downstream_model,
        unprepared_parameters_model,
        unprepared_downstream_model,
    )
        sessions_without_table = without_table(sessions_info)
        return new{
            typeof(sessions_without_table),
            typeof(parameters_model),
            typeof(downstream_model),
            typeof(unprepared_parameters_model),
            typeof(unprepared_downstream_model),
        }(
            sessions_without_table,
            parameters_model,
            downstream_model,
            unprepared_parameters_model,
            unprepared_downstream_model,
        )
    end
end

## Types for how the models of several sessions run ##

"""
    SerialSessions()

The default `parallelization` of an inference backend's models of several sessions: the
sessions run one after the other. See [`ParallelSessions`](@ref) for the other choice.
"""
struct SerialSessions end

"""
    ParallelSessions()

Given as `parallelization` to an inference backend's model of several sessions, it spreads
the sessions over the threads Julia was started with, as `Threads.@threads` does. What the
model then needs, which automatic differentiation packages work with it and how much faster
it is are described in the documentation of each inference backend.
"""
struct ParallelSessions end
