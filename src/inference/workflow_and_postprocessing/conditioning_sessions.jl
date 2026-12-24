## Sessions whose data is simulated instead of fitted to, and the other way round ##

"""
    decondition_sessions(session_info)
    decondition_sessions(sessions_info)
    decondition_sessions(model)

Return a copy of a [`SessionInfo`](@ref), or of every session in a
[`MultipleSessionsInfo`](@ref), where every action is [`SimulatedMissingValue`](@ref), and
every observation too when the session has an environment model that it can include, so that
an inference backend's model of the copy simulates them instead of fitting to them. Given an
inference backend's model of fitted sessions, return a copy of the model whose sessions are
deconditioned, which is otherwise the same. An inference backend names the variables of such
sessions apart from those of fitted ones, so that everything within them is drawn again.
This can be used for predictive checks: evaluating the model of the copy with the samples of
a fit to the sessions, or sampling it from its prior, simulates each session again, with the
same number of timesteps at most, the same settings and the same environment, and
[`condition_sessions`](@ref) puts simulated values back in the data. The observations of a
session without an environment stay those in the data, as for an experiment whose
observations are fixed in advance. Every action is simulated, whatever it was in the data,
also one that was [`UnimputedMissingValue`](@ref) or [`NoValue`](@ref). The copy checks the
[`stopping_criterion`](@ref) of the models before every timestep, as every session does, and
has no data that a criterion met earlier would contradict, so that it can end before the
data did, as a simulation does.

The models of the sessions take their data as arguments, and not as observed variables,
since the data does more than give values to score: the models receive it on each timestep,
it decides how many timesteps a session has, what is imputed and whether the environment
runs, and it is checked against the models before a fit. An inference backend's own way of
deconditioning, which frees observed variables, therefore leaves the data as it is, and
this function turns the data into variables that the model samples, so that the backend's
own functions can simulate it.

# Examples
```jldoctest
julia> struct Counter <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Counter) = ModelAttributes(; parameters = :probability, states = :n_timesteps, inputs = :reward, outputs = :choice);

julia> session_info = SessionInfo(Counter(), [1.0, 0.0, 1.0], [true, false, true]; who_starts = EnvironmentStarts());

julia> decondition_sessions(session_info).actions
(choice = [SimulatedMissingValue(), SimulatedMissingValue(), SimulatedMissingValue()],)
```
"""
function decondition_sessions(session_info::SessionInfo)

    #Every action is simulated, and every observation too when there is an environment to give them
    actions = map(
        column -> fill(SimulatedMissingValue(), length(column)), session_info.actions
    )
    observations =
        if has_environment(session_info) && session_info.include_environment !== false
            map(
                column -> fill(SimulatedMissingValue(), length(column)),
                session_info.observations,
            )
        else
            session_info.observations
        end

    return with_data(session_info, observations, actions)
end

function decondition_sessions(sessions_info::MultipleSessionsInfo)
    return with_sessions(sessions_info, map(decondition_sessions, sessions_info.sessions))
end

"""
    condition_sessions(model, values)
    condition_sessions(model, table)
    condition_sessions(model, observations, actions; timestep_sizes=...)

Return a copy of `model`, an inference backend's model of fitted sessions, whose sessions
have `values` as data, and which is otherwise the same. Each action or observation that is
[`SimulatedMissingValue`](@ref) or [`ImputedMissingValue`](@ref) in the data of the
sessions, so that the model samples it as a variable, is the value that `values` has for
that variable, if it has one. A value of any other variable, such as a parameter, is an
error. This can be used for parameter recovery: a draw from the prior of the model that
[`decondition_sessions`](@ref) gives has parameters and data simulated with them, and the
copy is fitted to that data as to data in a table.

Each session of the copy ends after its last timestep with data: the timesteps after it,
where every action and observation would be sampled, are left out, as when a simulation that
a model stopped is fitted from a table with the timesteps it had. A session that gets no
value at all keeps its timesteps. The copy checks the [`stopping_criterion`](@ref) of the
models before every timestep, as every session does, so that a criterion met before its last
value gives the parameters a log density of `-Inf`, as for [`SessionInfo`](@ref).

An inference backend's own way of conditioning gives the variables values while they stay
variables, which the model looks up by name on every evaluation. This function puts the
values in the data instead, so that the copy is the model that the same data in a table
gives: as fast to evaluate, checked in the same way, with an error for a value that has no
place in the data, and with each session ending after its last value.

The second form gives the sessions of `model`, several of them, the data in `table`, read
with the column settings that the sessions were made with, from the `column_settings` of
their [`MultipleSessionsInfo`](@ref), and with their other settings. The table must have the
same sessions, with the same data identifiers in the same order, and a session can have
other timesteps. The parameter model of a full model is prepared again for the table, so
that its predictors and the groups of its sessions are those of the table, which must have
every column that the parameter model reads. Other levels of its categorical predictors or
of its varying effects than those of the table that the model was made with are an error,
and so are other groups, and the same ones in another order. The third form gives a single
session `observations` and `actions`, in the forms that [`SessionInfo`](@ref) takes them,
with the session's sizes of timesteps unless others are given as `timestep_sizes`. In both,
the values that stand for a missing one, by default `missing`, become
[`ImputedMissingValue`](@ref), as when the sessions were made. The same forms take a
`MultipleSessionsInfo` or a `SessionInfo` in place of `model`, and return the sessions with
the data. A table which isn't a `NamedTuple` of columns needs Tables.jl to be loaded.

Each inference backend has a method for its own models, which needs its package to be
loaded. Its documentation describes how the variables of the sessions are named, and in
which collections the values can be given.
"""
function condition_sessions end

#Reads the table with the settings that read the sessions' own, and checks that it has the same sessions, since the parameter model of a full model is prepared for them
function condition_sessions(sessions_info::MultipleSessionsInfo, table)
    #The settings that read the sessions' table
    column_settings = sessions_info.column_settings
    if column_settings === nothing
        throw(
            ArgumentError(
                "The sessions were given already prepared, without the column settings that read them from a table, so another table can't be read in the same way. Make the sessions from a table with MultipleSessionsInfo(cognitive_model, table; observation_columns, action_columns, session_columns), or give MultipleSessionsInfo their column_settings.",
            ),
        )
    end

    #Read the table with them, and with the other settings of the sessions
    first_session = first(sessions_info.sessions)
    conditioned = MultipleSessionsInfo(
        first_session.cognitive_model,
        table;
        session_settings(first_session)...,
        column_settings...,
    )

    #The table must have the same sessions, in the same order
    if !isequal(conditioned.session_ids, sessions_info.session_ids)
        throw(
            ArgumentError(
                "The table has the sessions $(first(conditioned.session_ids, 5)), but the model has $(first(sessions_info.session_ids, 5)), and condition_sessions gives the same sessions other data, in the same order, since what the model was prepared with for each session must still fit. For other sessions, make the model again with them.",
            ),
        )
    end
    return conditioned
end

#Prepares the session again with the new data, where the values that stand for a missing one are marked as when a session is made
function condition_sessions(
    session_info::SessionInfo,
    observations,
    actions;
    timestep_sizes=session_info.timestep_sizes,
)
    return with_data(
        session_info,
        observations,
        actions;
        timestep_sizes,
        missing_observation_values=(missing,),
        missing_action_values=(missing,),
    )
end
