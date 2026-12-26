### TYPES FOR THE COLUMNS OF THE DATA WHICH CAN HOLD A MARKER ###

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
