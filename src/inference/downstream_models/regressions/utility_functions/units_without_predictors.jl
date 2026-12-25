### THE UNITS OF A REGRESSION THAT HAVE NO VALUE OF A PREDICTOR ###

#A regression needs a value of every predictor in every row. A row without one is left out of the regression, as a regression of data leaves out the rows with a missing predictor: by default with a warning that says how many are, without it when the model says that it is meant, and an error when the model says so
"""
    leave_out_units_without_predictors(every_unit, units_of_regression, regression, name,
                                       drop_missing_predictor_rows)

Return those of `units_of_regression`, the units in `every_unit` that `regression`, the
regression of the measurement `name` in a [`RegressionDownstreamModel`](@ref), can have a
row for, which have a value of everything that the regression reads, as
[`units_without_predictors`](@ref) finds the others. The units without one are left out,
with a warning when `drop_missing_predictor_rows` is `nothing`, and it is an error when none
is left. When it is `false`, a unit without one is an error, which names what is missing, in
how many units, and the first of them. Used by [`units_and_family_of_regression`](@ref).
"""
function leave_out_units_without_predictors(
    every_unit::RegressionUnits,
    units_of_regression::Vector{Int},
    regression::Regression,
    name::Symbol,
    drop_missing_predictor_rows::Union{Nothing,Bool},
)
    units_of_predictors = units_without_predictors(
        every_unit, units_of_regression, regression
    )
    isempty(units_of_predictors) && return units_of_regression
    n_units_of_regression = length(units_of_regression)
    (; one, several) = unit_names(every_unit)
    if drop_missing_predictor_rows === false
        described, units = first(units_of_predictors)
        throw(
            ArgumentError(
                "RegressionDownstreamModel predicts $name from $described, which is missing in $(length(units)) of the $n_units_of_regression $several that the regression has a row for, the first of them $(describe_unit(every_unit, first(units))). A regression needs a value of every predictor in every row, and drop_missing_predictor_rows is false. With true, or by default with a warning, the rows without one are left out of the regression.",
            ),
        )
    end

    #The units that have every predictor are kept, in their order
    left_out = unique(Iterators.flatten(map(last, units_of_predictors)))
    kept = setdiff(units_of_regression, left_out)
    if isempty(kept)
        throw(
            ArgumentError(
                "RegressionDownstreamModel has no row left for the regression of $name: each of its $n_units_of_regression $several is left out, since it has no value of a predictor.",
            ),
        )
    end
    described_predictors = join(
        (
            "$described in $(length(units)) $(length(units) == 1 ? one : several)" for
            (described, units) in units_of_predictors
        ),
        "; ",
    )
    if drop_missing_predictor_rows === nothing
        @warn "RegressionDownstreamModel leaves $(length(left_out)) of the $n_units_of_regression $several out of the regression of $name, since they have no value of a predictor: $described_predictors. Set drop_missing_predictor_rows = true to leave them out without this warning, or false to make a missing predictor an error."
    end
    return kept
end

"""
    units_without_predictors(every_unit, units_of_regression, regression)

Return what `regression`, a regression of a [`RegressionDownstreamModel`](@ref), reads that
has no value for some of `units_of_regression`, the units in `every_unit` that the
regression can have a row for, each as a pair of a description of it and the units without
a value, in the order in which the regression reads them, where
[`units_without_value`](@ref) finds the units. A name that is neither a column nor given by
the sessions is left for the errors of the functions that build the design. Used by
[`leave_out_units_without_predictors`](@ref).
"""
function units_without_predictors(
    every_unit::RegressionUnits, units_of_regression::Vector{Int}, regression::Regression
)
    units_of_predictors = Pair{String,Vector{Int}}[]

    #The names that the regression reads, each once, in the order in which it reads them
    names_read = Symbol[]
    for term in values(regression.terms), column in columns_read_by(term)
        column in names_read || push!(names_read, column)
    end
    for column in names_read
        without_value = units_without_value(every_unit, units_of_regression, column)
        without_value === nothing && continue
        described, units = without_value
        isempty(units) || push!(units_of_predictors, described => units)
    end
    return units_of_predictors
end

"""
    units_without_value(every_unit, units_of_regression, name)

Return a description of `name`, something that a regression of a
[`RegressionDownstreamModel`](@ref) reads, and those of `units_of_regression`, units in
`every_unit`, that have no value of it, or `nothing` when it always has a value or isn't
checked. A column of the table has no value for a timestep in whose row it is `missing`,
and for a session in whose every row it is, and is described as `"the column age"`. An
observation or an action of the sessions has no value on a timestep where it is missing and
isn't imputed, and is described as `"the observation reward"`. For a session it is a vector
with the value of every timestep, which isn't checked, and a parameter and a state always
have a value. Used by [`units_without_predictors`](@ref).
"""
function units_without_value(
    every_unit::RegressionUnits, units_of_regression::Vector{Int}, name::Symbol
)
    sessions_info = every_unit.sessions_info
    kind = kind_of_session_name(every_unit.names_from_sessions, name)
    if kind === nothing
        #A name that the table doesn't have either, and sessions without a table, are errors of the functions that build the design
        table = sessions_info.table
        table isa NamedTuple && haskey(table, name) || return nothing
        values_of_sessions = session_column_values(sessions_info, name)
        is_missing = map(
            unit -> has_no_value_in_column(every_unit, unit, values_of_sessions),
            units_of_regression,
        )
        return "the column $name" => units_of_regression[is_missing]
    end
    kind isa Union{ObservationKind,ActionKind} || return nothing
    every_unit isa TimestepsAsUnits || return nothing
    is_missing = map(units_of_regression) do unit
        session = every_unit.session_of_each_unit[unit]
        timestep = every_unit.timestep_of_each_unit[unit]
        data = data_of_kind(kind, sessions_info.sessions[session])
        return getproperty(data, name)[timestep] isa UnimputedMissingValue
    end
    return "$(describe_kind_with_the(kind)) $name" => units_of_regression[is_missing]
end

"""
    has_no_value_in_column(every_unit, unit, values_of_sessions)

Return whether the unit at the place `unit` among `every_unit`, the units that a regression
can have a row for, has no value of a column of the table, whose values in the rows of each
session are in `values_of_sessions`: for a timestep, whether the column is `missing` in its
row, and for a session, whether it is in every row of the session. Used by
[`units_without_value`](@ref).
"""
function has_no_value_in_column(
    every_unit::TimestepsAsUnits, unit::Integer, values_of_sessions::AbstractVector
)
    session = every_unit.session_of_each_unit[unit]
    return ismissing(values_of_sessions[session][every_unit.timestep_of_each_unit[unit]])
end
function has_no_value_in_column(
    every_unit::SessionsAsUnits, unit::Integer, values_of_sessions::AbstractVector
)
    return all(ismissing, values_of_sessions[every_unit.session_of_each_unit[unit]])
end
