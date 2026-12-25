### TYPES FOR SEVERAL SESSIONS, THE NUMBERS OF THEIR SESSIONS AND THEIR TABLE ###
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
