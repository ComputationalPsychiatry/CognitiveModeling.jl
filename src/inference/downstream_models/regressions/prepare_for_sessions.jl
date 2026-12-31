### THE TRAJECTORIES THAT ITS REGRESSIONS READ ###

#The sessions save what the predictors of the regressions read of them, so that the model has it when it runs: of the cognitive model, and the states of the environment model, which a session then runs
function trajectories_to_save(
    downstream_model::RegressionDownstreamModel, sessions_info::MultipleSessionsInfo
)
    names_from_sessions = names_given_by_sessions(sessions_info)
    names_read = columns_read_by_regressions(downstream_model.regressions)
    return (;
        save_cognitive_trajectories=SaveTrajectories(;
            states=Tuple(name for name in names_read if name in names_from_sessions.states),
            inputs=Tuple(
                name for name in names_read if name in names_from_sessions.observations
            ),
            outputs=Tuple(
                name for name in names_read if name in names_from_sessions.actions
            ),
            save_initial_timestep=false,
        ),
        save_environment_trajectories=save_environment_states_read(
            names_from_sessions, names_read
        ),
    )
end

### PREPARING IT FOR THE SESSIONS ###

#Its variables are the coefficients of its regressions, which aren't those of a session, and the measurements that it samples, which are named after the number of their session, so it takes the sessions of a new table
supports_new_tables(::RegressionDownstreamModel) = true

#The design of every regression is built once, when the full model is prepared, for the timesteps that have its measurement, which the family of the regression is given as its data
function prepare_downstream_model(
    downstream_model::RegressionDownstreamModel, sessions_info::MultipleSessionsInfo
)
    return prepare_regressions_of_measurements(downstream_model, sessions_info, nothing)
end

#For the sessions of a new table, the design of every regression keeps the levels that it has in the model, of its categorical predictors and of its varying effects, so that the rows get the coefficients and the deviations that were estimated for their levels
function prepare_downstream_model(
    downstream_model::RegressionDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    previous_model::RegressionDownstreamModel,
)
    #The levels to keep are in the designs that the model was prepared with
    designs_of_previous_model = previous_model.regressions.designs
    if designs_of_previous_model === nothing
        throw(
            ArgumentError(
                "A RegressionDownstreamModel is prepared for the sessions of a new table with the model as it was prepared for the sessions of the first, whose levels it keeps, but it was given one that wasn't prepared, which has no designs.",
            ),
        )
    end
    return prepare_regressions_of_measurements(
        downstream_model, sessions_info, designs_of_previous_model
    )
end

"""
    prepare_regressions_of_measurements(downstream_model, sessions_info,
                                        designs_of_previous_model)

Return `downstream_model`, a [`RegressionDownstreamModel`](@ref), prepared for the sessions
in `sessions_info`: with the measurement of every regression in its family and the units
that it has a row for, from [`units_and_family_of_regression`](@ref), the design of every
regression for those units, from [`build_regression_design`](@ref), the correlated varying
effects, and the session and the timestep of each row of each regression, where a regression
with a row for each session has `nothing` for the timesteps. `designs_of_previous_model` is
`nothing`, or, for the sessions of a new table, a `NamedTuple` with the design that each
regression has in the model under its name, whose levels the designs keep. Used by
[`prepare_downstream_model`](@ref).
"""
function prepare_regressions_of_measurements(
    downstream_model::RegressionDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    designs_of_previous_model::Union{Nothing,NamedTuple},
)
    kept_regressions = downstream_model.regressions
    names_from_sessions = names_given_by_sessions(sessions_info)
    regressions = kept_regressions.parameters
    regression_names = keys(regressions)

    #The units that each regression has a row for, and its family with the values of its measurement
    units_and_families = map(regression_names, values(regressions)) do name, regression
        return units_and_family_of_regression(
            downstream_model, sessions_info, name, regression, names_from_sessions
        )
    end
    units_of_regressions = map(of_regression -> of_regression.units, units_and_families)

    #The design of each regression for its units, and the varying effects that are correlated between the regressions
    designs = NamedTuple{regression_names}(
        map(
            units_of_regressions, values(regressions), regression_names
        ) do units, regression, name
            design_of_previous_model = if designs_of_previous_model === nothing
                nothing
            else
                getproperty(designs_of_previous_model, name)
            end
            return build_regression_design(
                units, regression, name, design_of_previous_model
            )
        end,
    )
    designs_of_previous_model === nothing || inform_of_new_levels(designs)
    correlations = build_correlated_varying_effects(
        kept_regressions, designs, NAME_OF_REGRESSION_DOWNSTREAM_MODEL
    )
    check_same_levels_of_correlated_effects(designs, correlations)

    #Each regression with the values of its measurement in its family
    regressions_with_measurements = NamedTuple{regression_names}(
        map(
            (regression, of_regression) -> Regression(regression, of_regression.family),
            values(regressions),
            units_and_families,
        ),
    )

    #The model with its prepared regressions, and the session and the timestep of each row of each regression
    prepared_regressions = HierarchicalRegressionParameters(
        kept_regressions,
        regressions_with_measurements,
        with_correlated_rows(designs, correlations),
        correlations,
    )
    rows_of_regressions = NamedTuple{regression_names}(
        map(
            units -> (;
                session_of_each_unit=units.session_of_each_unit,
                timestep_of_each_unit=timesteps_of_units(units),
            ),
            units_of_regressions,
        ),
    )
    return RegressionDownstreamModel(
        downstream_model, prepared_regressions, rows_of_regressions
    )
end

"""
    units_and_family_of_regression(downstream_model, sessions_info, name, regression,
                                   names_from_sessions)

Return the units that `regression`, the [`Regression`](@ref) of the measurement `name` of
`downstream_model`, a [`RegressionDownstreamModel`](@ref), has a row for, as `units`, and
its [`DistributionFamily`](@ref) with the values of the measurement, as `family`. The units
are the timesteps or the sessions in `sessions_info` that have the measurement, or every
one when the missing ones are sampled, from [`read_measurement`](@ref), without those that
have no value of a predictor, from [`leave_out_units_without_predictors`](@ref).
`names_from_sessions` has the names of what the sessions give the model. Used by
[`prepare_regressions_of_measurements`](@ref).
"""
function units_and_family_of_regression(
    downstream_model::RegressionDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    name::Symbol,
    regression::Regression,
    names_from_sessions::NamedTuple,
)
    every_unit = every_unit_of_regression(
        sessions_info, name in downstream_model.names_per_session, names_from_sessions
    )
    measurement = read_measurement(
        every_unit,
        regression.transformation,
        name,
        downstream_model.impute_missing_data,
        "its regression",
    )

    #The places, among every unit, of the units that the regression has a row for
    units_of_regression = leave_out_units_without_predictors(
        every_unit,
        measurement.units_of_regression,
        regression,
        name,
        downstream_model.regressions.drop_missing_predictor_rows,
    )
    units = select_units(every_unit, units_of_regression)
    family = family_with_measurement(
        regression.transformation, measurement, units, units_of_regression
    )
    return (; units, family)
end

"""
    every_unit_of_regression(sessions_info, has_row_per_session, names_from_sessions)

Return the units that a regression of a [`RegressionDownstreamModel`](@ref) can have a row
for: every session in `sessions_info` when `has_row_per_session` is `true`, as
[`SessionsAsUnits`](@ref), and every timestep of every session otherwise, as
[`TimestepsAsUnits`](@ref), with `names_from_sessions`, the names of what the sessions give
the model. Used by [`units_and_family_of_regression`](@ref).
"""
function every_unit_of_regression(
    sessions_info::MultipleSessionsInfo,
    has_row_per_session::Bool,
    names_from_sessions::NamedTuple,
)
    if has_row_per_session
        return SessionsAsUnits(
            sessions_info, NAME_OF_REGRESSION_DOWNSTREAM_MODEL; names_from_sessions
        )
    end
    return TimestepsAsUnits(
        sessions_info, NAME_OF_REGRESSION_DOWNSTREAM_MODEL; names_from_sessions
    )
end

"""
    timesteps_of_units(units)

Return the number of the timestep of each unit in `units`, the units of a regression, or
`nothing` for units that are sessions. Used by
[`prepare_regressions_of_measurements`](@ref).
"""
timesteps_of_units(::SessionsAsUnits) = nothing
timesteps_of_units(units::TimestepsAsUnits) = units.timestep_of_each_unit

#The correlated standard normal values of varying effects have a column for each level, which the regressions that share them read by the numbers of their levels. The levels of each regression are those of its own rows, so they are the same only when the regressions have rows of the same levels
"""
    check_same_levels_of_correlated_effects(designs, correlations)

Throw an `ArgumentError` if varying effects that are correlated between regressions, in
`correlations`, as [`build_correlated_varying_effects`](@ref) gives them, don't have the
same levels in the designs of those regressions, in `designs`, which can happen when a level
has rows with one measurement and none with another. Used by
[`prepare_regressions_of_measurements`](@ref).
"""
function check_same_levels_of_correlated_effects(
    designs::NamedTuple, correlations::NamedTuple
)
    for (name, correlation) in pairs(correlations)
        regression_names = keys(correlation.coefficients_of_regressions)

        #The levels of the model, and after them those that only a new table has
        levels_of_regressions = map(regression_names) do regression_name
            varying_effects = getproperty(designs, regression_name).varying_effects
            levels = getproperty(varying_effects, name).levels
            new_levels = levels.new_levels
            new_levels === nothing && return levels.level_symbol_names
            return vcat(levels.level_symbol_names, new_levels.level_symbol_names)
        end
        allequal(levels_of_regressions) && continue
        throw(
            ArgumentError(
                "The varying effects $name are correlated between the regressions of $(join(regression_names, ", ")) in a RegressionDownstreamModel, but they don't have the same levels in each, since a level has rows with one of the measurements and none with another. Give correlation_priors = (; $name = nothing) for independent deviations.",
            ),
        )
    end
    return nothing
end
