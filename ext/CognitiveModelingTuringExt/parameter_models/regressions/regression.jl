### THE REGRESSION OF ONE PARAMETER ###

"""
    turing_hierarchical_regression_parameter(parameter_regression, design, correlated,
                                             n_units)

Turing.jl model which gives one parameter to every session, as `parameter_regression`, a
[`Regression`](@ref), says, or one measurement of a downstream model to every row of it:
the units of the regression. It samples the non-varying coefficients of the intercept, the
predictors and the interactions as one variable `coef`, a `NamedTuple` with each under its
name, so that under the parameter's prefix one is named like `learning_rate.coef.age`, and
adds up their effects with [`add_up_non_varying_effects`](@ref). It samples the deviations
of the varying coefficients and adds up their effects with
[`turing_regression_varying_effects`](@ref), with the correlated standard normal values in
`correlated` for the correlated varying effects. The sum of the effects on every unit is
the outcome of the regression, which [`turing_regression_transformation`](@ref) gives the
values of the units from, and it returns those. `design` has the design columns and the
levels of the regression, for each of `n_units` units. Used by
[`submodel_of_parameter`](@ref).
"""
Turing.@model function turing_hierarchical_regression_parameter(
    parameter_regression, design, correlated, n_units
)

    #Sample the non-varying coefficients, as one variable named coef, and add up their effects on every unit, which are zero without coefficients
    coefficient_priors = design.coefficient_priors
    if isempty(coefficient_priors)
        non_varying_effects = zeros(n_units)
    else
        coef ~ product_distribution(coefficient_priors)
        non_varying_effects = add_up_non_varying_effects(
            coef, design.design_columns, n_units
        )
    end

    #Sample the deviations of the varying coefficients of the varying effects of each name, and add up their effects on every unit
    designs_of_varying_effects = design.varying_effects
    varying_effects ~ to_submodel(
        turing_regression_varying_effects(
            varying_coefficients_submodels(designs_of_varying_effects, correlated),
            values(designs_of_varying_effects),
        ),
        false,
    )

    #The sum of the effects on every unit is the outcome of the regression, which the transformation gives the values of the units from
    outcomes = non_varying_effects .+ varying_effects
    parameter_values ~ to_submodel(
        turing_regression_transformation(parameter_regression.transformation, outcomes),
        false,
    )
    return parameter_values
end
