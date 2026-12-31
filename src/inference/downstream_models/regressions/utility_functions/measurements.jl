### THE MEASUREMENT OF A REGRESSION OF A DOWNSTREAM MODEL ###

"""
    read_measurement(every_unit, family, name, impute_missing_data, left_out_of)

Return the measurement `name` of a downstream model, a [`RegressionDownstreamModel`](@ref)
or a [`MeasurementDownstreamModel`](@ref), whose distribution `family` gives, a
[`DistributionFamily`](@ref), from the table of the sessions, in a `NamedTuple`: what it is
read from, `data`, its value for every unit in `every_unit`, every timestep of every
session or every session, with [`ImputedValue`](@ref) in the place of a value that is
missing, `marked_values`, and the units that the measurement can have a row for,
`units_of_regression`. The measurement is the column named `name`, or the column or the
vector that the family has as its `data`, and a value that is one of the family's
`missing_data_values` is missing. When `impute_missing_data` is `true`, the measurement can
have a row for every unit. Otherwise it can have one for the units with a value, with a
warning that says how many units have none when `impute_missing_data` is `nothing`, and a
measurement without a value for any unit is an error. The messages name the model as
`every_unit` names it, and `left_out_of` says what the units without a value are left out
of, such as `"its regression"`. Used by [`units_and_family_of_regression`](@ref) and
[`prepare_measurement`](@ref).
"""
function read_measurement(
    every_unit::RegressionUnits,
    family::DistributionFamily,
    name::Symbol,
    impute_missing_data::Union{Nothing,Bool},
    left_out_of::String,
)
    model_name = every_unit.model_name
    data = family.data === nothing ? name : family.data
    values = values_of_measurement(every_unit, data, name, family.missing_data_values)

    #The values that stand for a missing one are marked as those of the actions of a session are
    marked_values = mark_missing_values(values, family.missing_data_values, true)

    #The units without a value have theirs sampled, or have no row in the regression, with a warning by default, since a missing measurement can be meant or a mistake in the data
    if impute_missing_data === true
        return (; data, marked_values, units_of_regression=collect(eachindex(values)))
    end
    units_with_value = findall(value -> !(value isa ImputedValue), marked_values)
    if isempty(units_with_value)
        throw(
            ArgumentError(
                "$model_name reads the measurement $name from $(describe_measurement(data)), which has no value for any $(unit_names(every_unit).one). With impute_missing_data = true, the model samples the measurement of every $(unit_names(every_unit).one) without one, as a prediction of it.",
            ),
        )
    end
    n_without_value = length(values) - length(units_with_value)
    if impute_missing_data === nothing && n_without_value > 0
        @warn "$model_name has no value of the measurement $name, from $(describe_measurement(data)), for $n_without_value of the $(length(values)) $(unit_names(every_unit).several), which are left out of $left_out_of. Set impute_missing_data = false to leave them out without this warning, or true to sample the measurement of each of them."
    end
    return (; data, marked_values, units_of_regression=units_with_value)
end

"""
    values_of_measurement(every_unit, data, name, missing_data_values)

Return the value of the measurement `name` for every unit in `every_unit`, every timestep of
every session or every session, where a missing value is allowed: the values of the column
`data` in the rows of the timesteps, or the one value that it has in each session, from
[`read_one_value_of_each_session`](@ref), or the vector `data` itself, which must have a
value for each unit. A column that the table doesn't have is an error, which says how a
table without the measurement is given, with `missing_data_values`, the values that stand
for a missing one. Used by [`read_measurement`](@ref).
"""
function values_of_measurement(
    every_unit::RegressionUnits, column::Symbol, name::Symbol, missing_data_values::Tuple
)
    sessions_info = every_unit.sessions_info
    table = sessions_info.table
    (; one) = unit_names(every_unit)
    if table isa NamedTuple && !haskey(table, column)
        throw(
            ArgumentError(
                "$(every_unit.model_name) reads the measurement $name from the column $column, which the table that the sessions were split from doesn't have: its columns are $(keys(table)). A table that the measurement is predicted for has the column with a value that stands for a missing one in every row, one of $(missing_data_values), and a model with impute_missing_data = true samples the measurement of every $one.",
            ),
        )
    end
    return values_of_column_for_units(every_unit, column, name)
end
function values_of_measurement(
    every_unit::RegressionUnits,
    values::AbstractVector,
    name::Symbol,
    missing_data_values::Tuple,
)
    if length(values) != n_units(every_unit)
        (; one, several) = unit_names(every_unit)
        throw(
            ArgumentError(
                "$(every_unit.model_name) was given the measurement $name as a vector of $(length(values)) values, but there are $(n_units(every_unit)) $several. The data of a DistributionFamily in a $(every_unit.model_name) has the value of every $one, in the order of the sessions.",
            ),
        )
    end
    return values
end

"""
    values_of_column_for_units(every_unit, column, name)

Return the value of `column`, the column of the table that the measurement `name` of a
[`RegressionDownstreamModel`](@ref) is read from, for every unit in `every_unit`, where a
missing value is allowed: the value in the row of each timestep, or the one value that the
column has in each session, from [`read_one_value_of_each_session`](@ref). Used by
[`values_of_measurement`](@ref).
"""
function values_of_column_for_units(
    every_unit::TimestepsAsUnits, column::Symbol, name::Symbol
)
    values_of_sessions = session_column_values(every_unit.sessions_info, column)
    return map(
        (session, timestep) -> values_of_sessions[session][timestep],
        every_unit.session_of_each_unit,
        every_unit.timestep_of_each_unit,
    )
end
function values_of_column_for_units(
    every_unit::SessionsAsUnits, column::Symbol, name::Symbol
)
    return read_one_value_of_each_session(
        every_unit.sessions_info,
        column,
        "$(every_unit.model_name) reads the measurement $name of each session from";
        missing_allowed=true,
        sessions=every_unit.session_of_each_unit,
    )
end

"""
    describe_measurement(data)

Return what `data`, the data of the family of a regression in a
[`RegressionDownstreamModel`](@ref), is, for the errors: the column of its name, or a vector
of values. Used by [`read_measurement`](@ref).
"""
describe_measurement(column::Symbol) = "the column $column"
describe_measurement(::AbstractVector) = "a vector of values"

"""
    family_with_measurement(family, measurement, units, units_of_regression)

Return `family`, the [`DistributionFamily`](@ref) of a regression in a
[`RegressionDownstreamModel`](@ref), with the values of `measurement`, as
[`read_measurement`](@ref) read it, for `units`, the units that the regression has a row
for, whose places among every unit are `units_of_regression`: its data values, with
[`ImputedValue`](@ref) for a value that is missing, which the family samples. The
family names the values that it samples after the numbers that
[`numbers_of_units`](@ref) gives the units. Used by
[`units_and_family_of_regression`](@ref).
"""
function family_with_measurement(
    family::DistributionFamily,
    measurement::NamedTuple,
    units::RegressionUnits,
    units_of_regression::Vector{Int},
)

    #The family is made again with what the measurement is read from as its data, since a family without data takes no values
    family_with_data = DistributionFamily(
        family.distribution,
        family.distribution_parameters;
        data=measurement.data,
        missing_data_values=family.missing_data_values,
    )

    #The values that it samples are named after the session and the timestep of each unit
    family_with_numbers = DistributionFamily(family_with_data, numbers_of_units(units))

    #The values of the units, which the family keeps as a vector of them when none is missing
    values_of_units = measurement.marked_values[units_of_regression]
    return DistributionFamily(family_with_numbers, values_of_units)
end

#The values that a family samples are named after the number that the session of each has in the model, which a copy of the model for a new table keeps, and after its timestep
"""
    numbers_of_units(units)

Return the numbers that the values which a [`DistributionFamily`](@ref) samples for `units`,
the units of a regression in a [`RegressionDownstreamModel`](@ref), are named after: for
sessions, a [`PreviousModelSessionNumbers`](@ref) with the number that each has in the
model, from [`CognitiveModeling.session_number`](@ref), and for timesteps, a
[`SessionAndTimestepNumbers`](@ref) with the number of the session and of the timestep of
each. Used by [`family_with_measurement`](@ref).
"""
function numbers_of_units(units::SessionsAsUnits)
    sessions_info = units.sessions_info
    return PreviousModelSessionNumbers(
        map(session -> session_number(sessions_info, session), units.session_of_each_unit),
        session_ids_of_previous_model(sessions_info),
    )
end
function numbers_of_units(units::TimestepsAsUnits)
    sessions_info = units.sessions_info
    return SessionAndTimestepNumbers(
        map(session -> session_number(sessions_info, session), units.session_of_each_unit),
        units.timestep_of_each_unit,
    )
end
