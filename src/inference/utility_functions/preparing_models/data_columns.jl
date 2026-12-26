### COLUMNS OF DATA WITH A STATUS FOR EACH TIMESTEP ###

"""
    status_of_value(value)

Return the [`ValueStatus`](@ref) that an entry of a column of data has in a
[`DataColumn`](@ref): the status of the marker that `value` is, of [`MarkerInData`](@ref),
and `VALUE_IN_DATA` for anything else. Used by [`as_data_column`](@ref),
[`row_value_status`](@ref) and [`status_at`](@ref).
"""
status_of_value(value) = VALUE_IN_DATA
status_of_value(::ImputedMissingValue) = VALUE_TO_IMPUTE
status_of_value(::SimulatedMissingValue) = VALUE_TO_SIMULATE
status_of_value(::UnimputedMissingValue) = VALUE_NOT_IMPUTED
status_of_value(::NoValue) = VALUE_NOT_GIVEN

"""
    marker_of_status(status)

Return the marker that `status`, a [`ValueStatus`](@ref), stands for, of
[`MarkerInData`](@ref). The status of a value in the data stands for none, and is an error.
Used by a [`DataColumn`](@ref), for its entry on a timestep without a value in the data.
"""
function marker_of_status(status::ValueStatus)
    status === VALUE_TO_IMPUTE && return ImputedMissingValue()
    status === VALUE_TO_SIMULATE && return SimulatedMissingValue()
    status === VALUE_NOT_IMPUTED && return UnimputedMissingValue()
    status === VALUE_NOT_GIVEN && return NoValue()
    return throw(ArgumentError("The status of a value in the data stands for no marker."))
end

"""
    marker_types_in(element_type)

Return the union of the types of [`MarkerInData`](@ref) that a column with `element_type`
can hold, which is `Union{}` when it can hold none. Used by [`as_data_column`](@ref).
"""
function marker_types_in(element_type::Type)
    return Union{filter(type -> type<:MarkerInData, Base.uniontypes(element_type))...}
end

"""
    value_types_in(element_type)

Return the union of the types that a column with `element_type` can hold beside those of
[`MarkerInData`](@ref), which is `Union{}` when it can only hold markers. Used by
[`as_data_column`](@ref).
"""
function value_types_in(element_type::Type)
    return Union{filter(type -> !(type<:MarkerInData), Base.uniontypes(element_type))...}
end

#The column's type follows its element type, not its entries, so that every session of a table gets the same one, and the filler is taken from the column as it is given, which is the whole table when a table is read
"""
    as_data_column(column)

Return `column`, a vector with the observations or the actions of one name, as a
[`DataColumn`](@ref) when its element type can hold a marker of [`MarkerInData`](@ref),
whether it holds one or not, and `column` itself otherwise, or when it is a `DataColumn`
already. The values are the entries that aren't such markers, with the first of them as the
filler on the timesteps with a marker, and no values at all when every entry is a marker.
Used by [`mark_missing_values`](@ref), [`build_column`](@ref) and
[`prepare_session`](@ref).
"""
as_data_column(column::DataColumn) = column
function as_data_column(column::AbstractVector)
    #A column whose element type has no marker stays as it is
    M = marker_types_in(eltype(column))
    M === Union{} && return column
    T = value_types_in(eltype(column))

    #The status of each timestep. A marker whose type the element type only holds through a supertype, such as a NoValue in a column that holds any AbstractNoValue, stays among the values
    statuses = ValueStatus[
        entry isa M ? status_of_value(entry) : VALUE_IN_DATA for entry in column
    ]

    #A column without any value in the data has no values
    first_timestep_with_value = findfirst(==(VALUE_IN_DATA), statuses)
    first_timestep_with_value === nothing && return DataColumn{T,M}(T[], statuses)

    #The value of each timestep, with the first value in the data as the filler where there is a marker
    filler = column[first_timestep_with_value]
    values = Vector{T}(undef, length(column))
    for t in eachindex(statuses)
        values[t] = statuses[t] === VALUE_IN_DATA ? column[t] : filler
    end
    return DataColumn{T,M}(values, statuses)
end
