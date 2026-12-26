### READING THE COLUMNS THAT A PARAMETER MODEL OR A DOWNSTREAM MODEL USES ###

"""
    read_one_value_of_each_session(sessions_info, column, reader; missing_allowed=false,
                                   sessions=eachindex(sessions_info.sessions))

Return the value of `column` in every session of `sessions_info`, as a vector in the order
of the sessions, from the table that the sessions were split from, or in those whose numbers
are in `sessions`, in that order. A session with more than one value in the column, or with
a missing one unless `missing_allowed` is `true`, is an error, which starts with `reader`, a
description of what reads the column, such as
`"HierarchicalGroupedParameters groups learning_rate by"`. Used by
[`read_level_of_each_session`](@ref), by [`read_one_value_of_each_unit`](@ref), for the
predictors of a regression, by [`read_data_values`](@ref), for the data of a
[`DistributionFamily`](@ref), where a value can be missing, and by
[`values_of_column_for_units`](@ref), for the measurement of a downstream model.
"""
function read_one_value_of_each_session(
    sessions_info::MultipleSessionsInfo,
    column::Symbol,
    reader::String;
    missing_allowed::Bool=false,
    sessions=eachindex(sessions_info.sessions),
)
    values_of_sessions = session_column_values(sessions_info, column)
    return map(sessions) do i
        values_of_session = unique(values_of_sessions[i])
        if length(values_of_session) != 1 ||
            (!missing_allowed && ismissing(only(values_of_session)))
            throw(
                ArgumentError(
                    "$reader the column $column, which has the values $(values_of_session) in the session $(repr(sessions_info.session_ids[i])). Each session must have one value of every column that is read for the sessions.",
                ),
            )
        end
        return only(values_of_session)
    end
end

"""
    read_level_of_each_session(sessions_info, columns, reader)

Return the level of every session of `sessions_info` in the columns in `columns`, a tuple of
names, as a vector in the order of the sessions: its value of a single column, or a
`NamedTuple` of its values of several. Each value is read with
[`read_one_value_of_each_session`](@ref), whose errors start with `reader`. Used by
[`group_sessions`](@ref).
"""
function read_level_of_each_session(
    sessions_info::MultipleSessionsInfo, columns::Tuple{Vararg{Symbol}}, reader::String
)

    #The value of each column in each session, which must be one value
    values_of_columns = map(
        column -> read_one_value_of_each_session(sessions_info, column, reader), columns
    )

    #The level of a session is its value of a single column, or the NamedTuple of its values of several
    return map(eachindex(sessions_info.sessions)) do i
        values = map(values_of_column -> values_of_column[i], values_of_columns)
        return length(columns) == 1 ? only(values) : NamedTuple{columns}(values)
    end
end

"""
    group_sessions(sessions_info, group_by, reader)

Return the groups of the sessions in `sessions_info` by the values of the columns in
`group_by`, a tuple of names: a `NamedTuple` with the group of every session,
`group_of_each_session`, the number of groups, `n_groups`, and the symbol name of each
group, `group_symbol_names`, made from its values as [`session_id_to_symbol`](@ref) makes
the symbol name of a session from its data identifier. Groups are numbered in the order of
their first session, and with no columns every session is in one group. A session with more
than one value, or a missing value, in one of the columns is an error, which starts with
`reader`, as for [`read_level_of_each_session`](@ref). Used by
[`prepare_parameters_model`](@ref), for the groups of a
[`HierarchicalGroupedParameters`](@ref).
"""
function group_sessions(sessions_info::MultipleSessionsInfo, ::Tuple{}, ::String)
    return (;
        group_of_each_session=fill(1, n_sessions(sessions_info)),
        n_groups=1,
        group_symbol_names=[:all_sessions],
    )
end

function group_sessions(
    sessions_info::MultipleSessionsInfo, group_by::Tuple{Vararg{Symbol}}, reader::String
)

    #The group of a session is its level in the columns: its value of a single column, or the NamedTuple of its values of several
    group_of_sessions = read_level_of_each_session(sessions_info, group_by, reader)

    #Groups are numbered in the order of their first session
    groups = unique(group_of_sessions)
    return (;
        group_of_each_session=[
            findfirst(isequal(group), groups) for group in group_of_sessions
        ],
        n_groups=length(groups),
        group_symbol_names=map(session_id_to_symbol, groups),
    )
end

#For the sessions of another table than a model was made with, the groups and the levels of the fit are kept, so that what was estimated for each of them is what the sessions of that group or level get, whichever groups that table has and in whichever order
"""
    group_sessions(sessions_info, group_by, reader, groups_of_previous_model, description)

Return the groups of the sessions in `sessions_info`, the sessions of another table than a
model was made with, among `groups_of_previous_model`, the groups that the sessions of that
table have by the columns in `group_by`, as the method above returns them: the group of
every session among them, by its symbol name, with their number and their symbol names as
they are. The sessions can be in fewer groups, in any order. A session in a group that isn't
among them is an error, which names what is grouped as `description`, such as
`"the varying effects participant of learning_rate"`. Used by
[`prepare_parameters_model`](@ref) for the sessions of another table.
"""
function group_sessions(
    sessions_info::MultipleSessionsInfo,
    ::Tuple{},
    reader::String,
    groups_of_previous_model::NamedTuple,
    description::String,
)
    return group_sessions(sessions_info, (), reader)
end
function group_sessions(
    sessions_info::MultipleSessionsInfo,
    group_by::Tuple{Vararg{Symbol}},
    reader::String,
    groups_of_previous_model::NamedTuple,
    description::String,
)
    symbol_names_of_previous_model = groups_of_previous_model.group_symbol_names
    group_of_each_session = map(
        read_level_of_each_session(sessions_info, group_by, reader)
    ) do group
        index = findfirst(==(session_id_to_symbol(group)), symbol_names_of_previous_model)
        if index === nothing
            throw(
                ArgumentError(
                    "The table has the value $(repr(group)) in $(describe_columns(group_by)), which isn't among $description in the model: $(join(symbol_names_of_previous_model, ", ")), those of the table that the model was made with. What the model estimated belongs to each of them, so a session of another one has nothing estimated for it.",
                ),
            )
        end
        return index
    end
    return (;
        group_of_each_session,
        n_groups=groups_of_previous_model.n_groups,
        group_symbol_names=symbol_names_of_previous_model,
    )
end

### THE PRIORS OF GROUPS, AND COLUMNS IN MESSAGES ###

"""
    priors_of_groups(prior, groups)

Return the prior of a parameter of a group: `prior` itself without groups, where `groups`
is `nothing`, and otherwise a `NamedTuple` with `prior` under the symbol name of each group
in `groups`, as [`group_units`](@ref) and [`find_groups_of_levels`](@ref) give them.
Used by [`build_varying_effects_design`](@ref), for the standard deviations of varying
effects, by [`build_correlated_block`](@ref), for the correlation matrices of correlated
varying effects, and by [`prepare_parameters_model`](@ref) for the group-level parameters of
a [`HierarchicalGroupedParameters`](@ref).
"""
priors_of_groups(prior, ::Nothing) = prior
function priors_of_groups(prior, groups::NamedTuple)
    group_names = Tuple(groups.group_symbol_names)
    return NamedTuple{group_names}(ntuple(_ -> prior, length(group_names)))
end

"""
    describe_columns(columns)

Return how `columns`, a tuple of names, is named in an error message: as `the column age`
for one, and as `the columns (:diagnosis, :site)` for several. Used by the errors and the
warnings about the columns of a predictor, of varying effects and of groups.
"""
describe_columns(columns::Tuple{Symbol}) = "the column $(only(columns))"
describe_columns(columns::Tuple{Vararg{Symbol}}) = "the columns $columns"
