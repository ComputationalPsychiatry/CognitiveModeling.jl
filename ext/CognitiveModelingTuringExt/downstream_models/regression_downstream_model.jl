### THE DOWNSTREAM MODEL THAT REGRESSES DATA ON WHAT THE SESSIONS DID ###

#The regressions run as those of HierarchicalRegressionParameters do, with the same models: the correlated varying effects first, and then one regression at a time, with its variables under its name. Before that, the designs get the columns that the sessions give, read from what they gave on this evaluation, and each regression has its own number of rows, the timesteps with its measurement
function CognitiveModeling.turing_downstream_model(
    downstream_model::PreparedRegressionDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)

    #The regressions are kept in a HierarchicalRegressionParameters, which has them under parameters and their correlated varying effects under correlations
    kept_regressions = downstream_model.regressions
    return turing_regressions_of_measurements(
        kept_regressions.parameters,
        fill_designs(downstream_model, parameters_model_output, saved_trajectories),
        correlation_blocks_with_distributions(kept_regressions.correlations),
        downstream_model.units,
    )
end

#One that wasn't prepared is an error when its model is made, since it has no designs
function CognitiveModeling.turing_downstream_model(
    ::UnpreparedRegressionDownstreamModel,
    ::MultipleSessionsInfo,
    parameters_model_output,
    saved_trajectories,
)
    return throw(
        ArgumentError(
            "A RegressionDownstreamModel must be prepared for the sessions with CognitiveModeling.prepare_downstream_model(downstream_model, sessions_info) before turing_downstream_model makes its Turing.jl model, as full_model does.",
        ),
    )
end

#The correlated varying effects are sampled first, since several regressions can share them
"""
    turing_regressions_of_measurements(regressions, designs, correlation_blocks, units)

Turing.jl model of a [`RegressionDownstreamModel`](@ref): it samples the correlated varying
effects first, with [`turing_correlated_varying_effects`](@ref), and then runs one
regression at a time from `regressions`, the [`Regression`](@ref) of each measurement, with
[`turing_hierarchical_regression_parameters`](@ref). The measurements are the data of the
distribution families of the regressions. It returns the values of each measurement under
its name. `designs` has the design of each regression, with every column as a vector of
values, `correlation_blocks` the correlated varying effects of each name, as
[`correlation_blocks_with_distributions`](@ref) makes them, and `units` the session and the
timestep of each row of each regression, without the timesteps for a regression with a row
for each session. Used by `turing_downstream_model` of a `RegressionDownstreamModel`.
"""
Turing.@model function turing_regressions_of_measurements(
    regressions::NamedTuple,
    designs::NamedTuple,
    correlation_blocks::NamedTuple,
    units::NamedTuple,
)
    correlated ~ to_submodel(turing_correlated_varying_effects(correlation_blocks), false)
    values ~ to_submodel(
        turing_hierarchical_regression_parameters(
            measurement_regression_submodels(regressions, designs, correlated, units),
            names_as_types(regressions),
        ),
        false,
    )
    return values
end

"""
    measurement_regression_submodels(regressions, designs, correlated, units)

Return a tuple with the submodel of each regression in `regressions`, the
[`Regression`](@ref) of each measurement of a [`RegressionDownstreamModel`](@ref), in their
order, as [`submodel_of_parameter`](@ref) makes it with its design in `designs`, for the
number of rows that the regression has in `units`. `correlated` has the correlated standard
normal values of the correlated varying effects of each name. Used by
[`turing_regressions_of_measurements`](@ref).
"""
function measurement_regression_submodels(
    regressions::NamedTuple, designs::NamedTuple, correlated::NamedTuple, units::NamedTuple
)
    return map(
        (regression, design, units_of_regression, name) -> submodel_of_parameter(
            regression,
            design,
            correlated,
            length(units_of_regression.session_of_each_unit),
            name,
        ),
        values(regressions),
        values(designs),
        values(units),
        names_as_types(regressions),
    )
end
