### THE SESSIONS WITHOUT A PREDICTOR ###

#A regression needs the value of every column that it reads in every session. A session without one is an error, or is left out of the full model when the parameter model says so, as a regression of data leaves out the rows with a missing predictor
"""
    columns_read_by(term)

Return the names of the columns of the table that `term`, a term of a
[`Regression`](@ref), reads, in a tuple: the columns of a
[`ContinuousPredictor`](@ref) and of a [`CategoricalPredictor`](@ref), those of the
predictors that an [`Interaction`](@ref) was given themselves, and for
[`VaryingEffects`](@ref) the columns of their levels, those that they are grouped by and
those of their terms. A predictor given by its name is a term of its own, and an
[`Intercept`](@ref) reads no column. Used by [`columns_read_by_regressions`](@ref).
"""
columns_read_by(::Intercept) = ()
columns_read_by(::Symbol) = ()
columns_read_by(term::ContinuousPredictor) = term.columns
columns_read_by(term::CategoricalPredictor) = term.columns
function columns_read_by(term::Interaction)
    return Tuple(Iterators.flatten(map(columns_read_by, term.predictors)))
end
function columns_read_by(term::VaryingEffects)
    columns_of_terms = Iterators.flatten(map(columns_read_by, values(term.terms)))
    return (term.columns..., term.group_by..., columns_of_terms...)
end

"""
    columns_read_by_regressions(parameters_model)

Return the names of the columns that the regressions of `parameters_model`, a
[`HierarchicalRegressionParameters`](@ref), read from the table of the sessions, as their
predictors and as the levels and the groups of their varying effects, each once, in the
order in which the regressions read them. The data of a [`DistributionFamily`](@ref) isn't
among them, since a session without it has its value sampled. Used by
[`sessions_without_predictors`](@ref).
"""
function columns_read_by_regressions(parameters_model::HierarchicalRegressionParameters)
    (; regressions) = flatten_regressions(parameters_model.parameters)
    columns = Symbol[]
    for regression in values(regressions), term in values(regression.terms)
        for column in columns_read_by(term)
            column in columns || push!(columns, column)
        end
    end
    return columns
end

"""
    sessions_without_predictors(parameters_model, sessions_info)

Return the columns that the regressions of `parameters_model`, a
[`HierarchicalRegressionParameters`](@ref), read in which a session of `sessions_info` has
no value, each as a pair of its name and the numbers of the sessions without one, in the
order of [`columns_read_by_regressions`](@ref). A session has no value of a column when the
column is `missing` in every one of its rows. Sessions without a table, and a column that
the table doesn't have, are left for the errors of the functions that read the columns.
Used by [`sessions_to_leave_out`](@ref) and [`check_predictors_of_every_session`](@ref).
"""
function sessions_without_predictors(
    parameters_model::HierarchicalRegressionParameters, sessions_info::MultipleSessionsInfo
)
    sessions_of_columns = Pair{Symbol,Vector{Int}}[]
    table = sessions_info.table
    table isa NamedTuple || return sessions_of_columns
    for column in columns_read_by_regressions(parameters_model)
        haskey(table, column) || continue
        values_of_sessions = session_column_values(sessions_info, column)
        without_value = findall(values -> all(ismissing, values), values_of_sessions)
        isempty(without_value) || push!(sessions_of_columns, column => without_value)
    end
    return sessions_of_columns
end

"""
    describe_sessions_without_predictors(sessions_of_columns, sessions_info)

Return a description of `sessions_of_columns`, the columns in which sessions of
`sessions_info` have no value, from [`sessions_without_predictors`](@ref): each column with
the data identifiers of its sessions, of which the first few are named, as in
`age in the sessions "a" and "c"; site in the session "b"`. Used by
[`sessions_to_leave_out`](@ref).
"""
function describe_sessions_without_predictors(
    sessions_of_columns::Vector{Pair{Symbol,Vector{Int}}},
    sessions_info::MultipleSessionsInfo,
)
    descriptions = map(sessions_of_columns) do (column, sessions)
        identifiers = describe_first_few(map(repr, sessions_info.session_ids[sessions]))
        return "$column in the session$(length(sessions) == 1 ? "" : "s") $identifiers"
    end
    return join(descriptions, "; ")
end

#The sessions without a predictor are left out of the full model unless the flag is false, as it is by default: with a warning that names them when the flag is nothing, since data that isn't used should be seen to be left out, and without it when the flag is true, which says that it is meant
function sessions_to_leave_out(
    parameters_model::HierarchicalRegressionParameters, sessions_info::MultipleSessionsInfo
)
    drop_missing_predictor_rows = parameters_model.drop_missing_predictor_rows
    drop_missing_predictor_rows === false && return Int[]
    sessions_of_columns = sessions_without_predictors(parameters_model, sessions_info)
    isempty(sessions_of_columns) && return Int[]
    left_out = sort!(unique(Iterators.flatten(map(last, sessions_of_columns))))
    if drop_missing_predictor_rows === nothing
        @warn "HierarchicalRegressionParameters leaves $(length(left_out)) of the $(n_sessions(sessions_info)) sessions out of the full model, since they have no value of a column that its regressions read: $(describe_sessions_without_predictors(sessions_of_columns, sessions_info)). Set drop_missing_predictor_rows = true to leave them out without this warning, or false to make a session without a predictor an error."
    end
    return left_out
end

"""
    check_predictors_of_every_session(parameters_model, sessions_info)

Throw an `ArgumentError` if a session of `sessions_info` has no value of a column that the
regressions of `parameters_model`, a [`HierarchicalRegressionParameters`](@ref), read, as
[`sessions_without_predictors`](@ref) finds them. The error names the first such column, how
many sessions have no value of it, and the first of them. Used by
[`prepare_regressions`](@ref).
"""
function check_predictors_of_every_session(
    parameters_model::HierarchicalRegressionParameters, sessions_info::MultipleSessionsInfo
)
    sessions_of_columns = sessions_without_predictors(parameters_model, sessions_info)
    isempty(sessions_of_columns) && return nothing
    column, sessions = first(sessions_of_columns)
    return throw(
        ArgumentError(
            "HierarchicalRegressionParameters reads the column $column, which is missing in $(length(sessions)) of the $(n_sessions(sessions_info)) sessions, the first of them $(repr(sessions_info.session_ids[first(sessions)])). A regression needs the value of every column that it reads in every session. With drop_missing_predictor_rows = true, a full model leaves the sessions without one out, and with nothing it leaves them out with a warning that names them.",
        ),
    )
end
