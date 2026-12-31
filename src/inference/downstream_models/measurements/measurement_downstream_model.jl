### A DOWNSTREAM MODEL THAT SCORES MEASURED VALUES AROUND WHAT THE SESSIONS DID ###

"""
    NAME_OF_MEASUREMENT_DOWNSTREAM_MODEL

The name that the errors of the functions which a [`MeasurementDownstreamModel`](@ref)
shares with [`RegressionDownstreamModel`](@ref) call the model.
"""
const NAME_OF_MEASUREMENT_DOWNSTREAM_MODEL = "MeasurementDownstreamModel"

"""
    Measurement(measured, family; column)

One measurement of a [`MeasurementDownstreamModel`](@ref): a column of the table whose
values were measured, with noise, of something that the sessions did, and the distribution
of a measured value given what was measured.

# Arguments
- `measured::Symbol`: what was measured, named as the cognitive model names it: an action
  that it gave on the timestep, an observation that it received on it, which is an output
  of the environment, or a state after the timestep. A state of the environment model
  after the timestep is named with the prefix `environment__`, as in
  `:environment__ball_position`.
- `family::DistributionFamily`: the distribution of a measured value, with
  [`RegressionOutcome`](@ref) in the place of the parameter that `measured` gives, and a
  prior for each of the others, as in
  `DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1)))` for a
  normal distribution around what was measured. A value of the column that is one of its
  `missing_data_values` is missing.

# Keyword arguments
- `column::Symbol`: the column of the table that has the measured values, one for each
  timestep. The measurement is named after it.

The arguments are kept in the fields `measured`, `family` and `column`.

# Examples
```jldoctest
julia> using CognitiveModeling: Measurement

julia> using Distributions: Normal, Exponential

julia> measurement = Measurement(
           :landing,
           DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1)));
           column = :filmed_landing,
       );

julia> measurement.measured, measurement.column
(:landing, :filmed_landing)
```
"""
struct Measurement{Tfamily<:DistributionFamily}
    measured::Symbol
    family::Tfamily
    column::Symbol

    #Checks that the measured values are named by the column alone
    function Measurement(measured::Symbol, family::DistributionFamily; column=nothing)
        if !(column isa Symbol)
            throw(
                ArgumentError(
                    "A Measurement needs the column of the table that has the measured values, as in Measurement(:$measured, family; column = :filmed_$measured), but it was given column = $(repr(column)).",
                ),
            )
        end
        if family.data !== nothing
            throw(
                ArgumentError(
                    "The measured values of a Measurement are those of its column, $column, but its DistributionFamily has data of its own, $(describe_measurement(family.data)). Give the family without data.",
                ),
            )
        end
        return new{typeof(family)}(measured, family, column)
    end

    #The same measurement with its family prepared for the sessions, which has the values of the column
    function Measurement(measurement::Measurement, prepared_family::DistributionFamily)
        return new{typeof(prepared_family)}(
            measurement.measured, prepared_family, measurement.column
        )
    end
end

#Informative error for anything else, such as a distribution that isn't in a family
function Measurement(measured, family; column=nothing)
    return throw(
        ArgumentError(
            "A Measurement takes what was measured, as a Symbol, and the distribution of a measured value, as a DistributionFamily, such as Measurement(:landing, DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))); column = :filmed_landing), but it was given $(repr(measured)) and a $(nameof(typeof(family))).",
        ),
    )
end

#The measured values are scored with the family of a regression of data, whose outcome is here what was measured itself, so the model shares what reads the column, marks its missing values and samples them with RegressionDownstreamModel
"""
    MeasurementDownstreamModel(measurements...; impute_missing_data=nothing)

A downstream model for values in the data that were measured, with noise, of what the
sessions did, such as where a camera saw a dart land. Each
[`Measurement`](@ref CognitiveModeling.Measurement) names what was measured, the column
with the measured values, and the distribution of a measured value around what was
measured, whose other parameters, such as the size of the noise, are fitted with the
parameters of the sessions.

What was measured is then not itself in the data. An action or an observation that is
missing on a timestep is sampled by the session, as [`SessionInfo`](@ref) describes, so one
that was never recorded is a column in which every value is missing, and the measured
values inform what is sampled. A cognitive model that gives the action as a
[`Deterministic`](@ref) samples nothing for it. A measured value that is missing, one of
the family's `missing_data_values`, by default `missing`, has no row, with a warning unless
`impute_missing_data` is `false`, and is sampled when it is `true`.

When a state of the environment model is measured, the sessions of the full model include
their environment and save the state, as [`SessionInfo`](@ref) describes for sessions that
save the trajectories of their environment, also when no value of the data is missing. The
environment model then needs its parameters.

The variables of each measurement are named under the name of its column, and the full
model has them under `downstream_model`, as in `downstream_model.filmed_landing.family.sd`.
The model returns the values of each measurement under the name of its column, for the
timesteps that have a row, in the order of the sessions and of their timesteps. It takes
the sessions of a new table, from [`condition_sessions`](@ref).

# Keyword arguments
- `impute_missing_data=nothing`: whether a timestep whose measured value is missing has a
  row, with the value sampled from the family, in a variable of its own which is named
  after its session and its timestep, as in
  `downstream_model.filmed_landing.sessions[3].timesteps[2].imputed`. With `true`, every
  timestep has a row, and the measured values of a new table are predicted by giving the
  table with the column missing, as [`sampled_downstream_values`](@ref) describes. With
  `false`, a timestep without a measured value has no row, and by default it has none
  either, with a warning that says how many timesteps have none.

# Examples
```jldoctest
julia> using CognitiveModeling: Measurement

julia> using Distributions: Normal, Exponential

julia> downstream_model = MeasurementDownstreamModel(
           Measurement(
               :landing,
               DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1)));
               column = :filmed_landing,
           ),
       );

julia> keys(downstream_model.measurements)
(:filmed_landing,)
```
"""
struct MeasurementDownstreamModel{
    Tmeasurements<:NamedTuple,
    Tsources<:Union{Nothing,NamedTuple},
    Tunits<:Union{Nothing,NamedTuple},
} <: AbstractDownstreamModel
    #The measurements, each under the name of its column. Once the model is prepared, the family of each has the values of its column
    measurements::Tmeasurements
    impute_missing_data::Union{Nothing,Bool}
    #For each measurement, how what was measured is read from what the sessions give when the model runs. It is nothing until the model is prepared
    measured_from_sessions::Tsources
    #For each measurement, the session and the timestep of each of its rows. It is nothing until the model is prepared
    units::Tunits

    #Checks that there is a measurement, and that each column has one, and keeps each under the name of its column
    function MeasurementDownstreamModel(
        measurements::Measurement...; impute_missing_data::Union{Nothing,Bool}=nothing
    )
        if isempty(measurements)
            throw(
                ArgumentError(
                    "A MeasurementDownstreamModel needs a measurement, such as Measurement(:landing, DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))); column = :filmed_landing).",
                ),
            )
        end
        columns = map(measurement -> measurement.column, measurements)
        repeated_columns = unique(
            column for column in columns if count(==(column), columns) > 1
        )
        if !isempty(repeated_columns)
            throw(
                ArgumentError(
                    "MeasurementDownstreamModel was given more than one measurement in the column $(join(repeated_columns, ", ", " and ")). Each column has one measurement.",
                ),
            )
        end
        named_measurements = NamedTuple{columns}(measurements)
        return new{typeof(named_measurements),Nothing,Nothing}(
            named_measurements, impute_missing_data, nothing, nothing
        )
    end

    #The same model prepared for the sessions: its measurements with the values of their columns, how each reads what was measured, and the session and the timestep of each of its rows
    function MeasurementDownstreamModel(
        downstream_model::MeasurementDownstreamModel,
        prepared_measurements::NamedTuple,
        measured_from_sessions::NamedTuple,
        units::NamedTuple,
    )
        return new{
            typeof(prepared_measurements),typeof(measured_from_sessions),typeof(units)
        }(
            prepared_measurements,
            downstream_model.impute_missing_data,
            measured_from_sessions,
            units,
        )
    end
end

#Informative error for anything that isn't a Measurement
function MeasurementDownstreamModel(measurements...; impute_missing_data=nothing)
    not_measurements = filter(given -> !(given isa Measurement), measurements)
    return throw(
        ArgumentError(
            "A MeasurementDownstreamModel takes Measurements, such as Measurement(:landing, DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1))); column = :filmed_landing), but it was given a $(nameof(typeof(first(not_measurements)))).",
        ),
    )
end

"""
    PreparedMeasurementDownstreamModel

A [`MeasurementDownstreamModel`](@ref) that was prepared for the sessions, whose families
have the values of their columns, and which has how each measurement reads what was
measured, and the session and the timestep of each of its rows. The functions that run the
model take it.
"""
const PreparedMeasurementDownstreamModel = MeasurementDownstreamModel{
    <:NamedTuple,<:NamedTuple,<:NamedTuple
}

"""
    UnpreparedMeasurementDownstreamModel

A [`MeasurementDownstreamModel`](@ref) as it is made, before it is prepared for the
sessions, without the rows of its measurements. The functions that run the model refuse it.
"""
const UnpreparedMeasurementDownstreamModel = MeasurementDownstreamModel{
    <:NamedTuple,Nothing,Nothing
}
