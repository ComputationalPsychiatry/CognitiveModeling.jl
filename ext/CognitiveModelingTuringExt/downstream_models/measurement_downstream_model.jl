### THE DOWNSTREAM MODEL THAT SCORES MEASURED VALUES AROUND WHAT THE SESSIONS DID ###

#Each measurement runs as the family of a regression of data does, with the same models, and what was measured in the place of the outcome of the regression: the other parameters of the family are sampled once, the measured values that the column has are scored, and those that it doesn't have are sampled one by one. One measurement runs at a time, with its variables under the name of its column
function CognitiveModeling.turing_downstream_model(
    downstream_model::PreparedMeasurementDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    measurements = downstream_model.measurements
    return turing_hierarchical_regression_parameters(
        measurement_submodels(
            measurements,
            read_measured_values(
                downstream_model, parameters_model_output, saved_trajectories
            ),
        ),
        names_as_types(measurements),
    )
end

#One that wasn't prepared is an error when its model is made, since it has no rows
function CognitiveModeling.turing_downstream_model(
    ::UnpreparedMeasurementDownstreamModel,
    ::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    return throw(
        ArgumentError(
            "A MeasurementDownstreamModel must be prepared for the sessions with CognitiveModeling.prepare_downstream_model(downstream_model, sessions_info) before turing_downstream_model makes its Turing.jl model, as full_model does.",
        ),
    )
end

"""
    measurement_submodels(measurements, measured_values)

Return a tuple with the submodel of each measurement in `measurements`, the
[`CognitiveModeling.Measurement`](@ref)s of a prepared
[`MeasurementDownstreamModel`](@ref), in their order: the model that
[`turing_regression_transformation`](@ref) makes of its family, with what was measured on
the timestep of each of its rows, from `measured_values`, in the place of the outcomes of a
regression, and with its variables under the name of its column. Used by
`turing_downstream_model` of a `MeasurementDownstreamModel`, whose
[`turing_hierarchical_regression_parameters`](@ref) runs them.
"""
function measurement_submodels(measurements::NamedTuple, measured_values::NamedTuple)
    return map(
        (measurement, values_of_measured, name) -> submodel_under_place(
            turing_regression_transformation(measurement.family, values_of_measured),
            (name,),
        ),
        values(measurements),
        values(measured_values),
        names_as_types(measurements),
    )
end
