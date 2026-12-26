### READING WHAT THE SESSIONS GIVE WHEN THE MODEL RUNS ###

"""
    fill_designs(downstream_model, parameters_model_output, saved_trajectories)

Return the designs of the regressions of `downstream_model`, a prepared
[`RegressionDownstreamModel`](@ref), under their names, with the columns that the sessions
give read from `parameters_model_output` and `saved_trajectories`, for the units of each
regression, by [`fill_design`](@ref). Used by the model that an inference backend makes of
the downstream model, on every evaluation.
"""
function fill_designs(
    downstream_model::PreparedRegressionDownstreamModel,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
)
    return map(
        (design, units) -> fill_design(
            design,
            parameters_model_output,
            saved_trajectories,
            units.session_of_each_unit,
            units.timestep_of_each_unit,
        ),
        downstream_model.regressions.designs,
        downstream_model.units,
    )
end

"""
    fill_design(design, parameters_model_output, saved_trajectories, session_of_each_unit,
                timestep_of_each_unit)

Return `design`, the design of a regression, with every column that the sessions give read
by [`fill_design_columns`](@ref): the columns of its coefficients, and those of the
coefficients of its varying effects. Used by [`fill_designs`](@ref).
"""
function fill_design(
    design::NamedTuple,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
)
    fill_columns(columns) = fill_design_columns(
        columns,
        parameters_model_output,
        saved_trajectories,
        session_of_each_unit,
        timestep_of_each_unit,
    )
    varying_effects = map(
        varying_design -> merge(
            varying_design,
            (; design_columns=fill_columns(varying_design.design_columns)),
        ),
        design.varying_effects,
    )
    return merge(
        design, (; design_columns=fill_columns(design.design_columns), varying_effects)
    )
end
