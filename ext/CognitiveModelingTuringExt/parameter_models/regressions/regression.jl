### THE REGRESSION OF ONE PARAMETER ###

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_hierarchical_regression_parameters(parameter_submodels, names)

Turing.jl model which gives one parameter at a time: it runs the first of
`parameter_submodels`, a tuple with the submodel of each parameter, as
[`parameter_regression_submodels`](@ref) makes them, and calls itself for those after it. It
returns the parameters in a `NamedTuple`, each as a vector with a value for every session,
under its name in `names`, a tuple with the name of each parameter as a `Val`, as
[`names_as_types`](@ref) gives them. Used by [`turing_regression_parameters_model`](@ref).
"""
Turing.@model function turing_hierarchical_regression_parameters(
    parameter_submodels::Tuple, names::Tuple{Val{name},Vararg}
) where {name}

    #The value of the first parameter for every session, under its name
    returned_values ~ first(parameter_submodels)
    first_parameter = NamedTuple{(name,)}((returned_values,))

    #The parameters after the first, from this model again
    returned_values ~ to_submodel(
        turing_hierarchical_regression_parameters(
            Base.tail(parameter_submodels), Base.tail(names)
        ),
        false,
    )
    return merge(first_parameter, returned_values)
end

Turing.@model function turing_hierarchical_regression_parameters(
    parameter_submodels::Tuple{}, names::Tuple{}
)
    return (;)
end

"""
    turing_hierarchical_regression_parameter(parameter_regression, design, correlated,
                                             n_sessions)

Turing.jl model which gives one parameter to every session, as `parameter_regression`, a
[`Regression`](@ref), says. It samples the non-varying coefficients of the
intercept, the predictors and the interactions as one variable `coef`, a `NamedTuple` with
each under its name, so that under the parameter's prefix one is named like
`learning_rate.coef.age`, and adds up their effects with [`add_up_effects`](@ref). It
samples the deviations of the varying coefficients and adds up their effects with
[`turing_regression_varying_effects`](@ref), with the correlated standard normal values in
`correlated` for the correlated varying effects. The sum of the effects on every session is
the outcome of the regression, which [`turing_regression_transformation`](@ref) gives the
values of the sessions from, and it returns those. `design` has the design columns and the
levels of the regression, for each of `n_sessions` sessions. Used by
[`parameter_regression_submodels`](@ref).
"""
Turing.@model function turing_hierarchical_regression_parameter(
    parameter_regression, design, correlated, n_sessions
)

    #Sample the non-varying coefficients, as one variable named coef, and add up their effects on every session, which are zero without coefficients
    coefficient_priors = design.coefficient_priors
    if isempty(coefficient_priors)
        non_varying_effects = zeros(n_sessions)
    else
        coef ~ product_distribution(coefficient_priors)
        non_varying_effects = add_up_effects(coef, design.design_columns, n_sessions)
    end

    #Sample the deviations of the varying coefficients of each grouping column, and add up their effects on every session
    designs_of_varying_effects = design.varying_effects
    varying_effects ~ to_submodel(
        turing_regression_varying_effects(
            varying_coefficients_submodels(designs_of_varying_effects, correlated),
            values(designs_of_varying_effects),
        ),
        false,
    )

    #The sum of the effects on every session is the outcome of the regression, which the transformation gives the values of the sessions from
    outcomes = non_varying_effects .+ varying_effects
    parameter_values ~ to_submodel(
        turing_regression_transformation(parameter_regression.transformation, outcomes),
        false,
    )
    return parameter_values
end
