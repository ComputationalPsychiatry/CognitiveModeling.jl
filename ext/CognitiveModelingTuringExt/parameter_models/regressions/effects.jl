### THE EFFECTS OF THE COEFFICIENTS AND OF THE VARYING EFFECTS ###

"""
    add_up_non_varying_effects(coefficients, design_columns, n_units)

Return the sum of the effects of the non-varying coefficients in `coefficients`, a
`NamedTuple`: each coefficient times the design column of the same name in
`design_columns`, as a vector with a value for each of the `n_units` units of the
regression. Used by [`turing_hierarchical_regression_parameter`](@ref).
"""
function add_up_non_varying_effects(
    coefficients::NamedTuple, design_columns::NamedTuple{names}, n_units
) where {names}

    #The coefficients in the order of the design columns
    ordered_coefficients = values(NamedTuple{names}(coefficients))
    effects = map(
        (coefficient, column) -> coefficient .* column,
        ordered_coefficients,
        values(design_columns),
    )
    return foldl(.+, effects; init=zeros(n_units))
end

"""
    varying_coefficients_submodels(designs, correlated)

Return a tuple with the submodel of the varying effects of each name in `designs`, which
has the design of the varying effects of each name, in their order:
[`turing_regression_varying_coefficients`](@ref) with the submodels that
[`deviations_submodels`](@ref) makes of their coefficients, with its variables under the
name of the varying effects. Correlated varying effects get their rows of the correlated
standard normal values in `correlated`. Used by
[`turing_hierarchical_regression_parameter`](@ref), whose
[`turing_regression_varying_effects`](@ref) runs them.
"""
function varying_coefficients_submodels(designs::NamedTuple, correlated::NamedTuple)
    return map(
        (design, name) -> submodel_under_name(
            turing_regression_varying_coefficients(
                deviations_submodels(
                    design.coefficient_sd_priors,
                    design.levels,
                    design.centered,
                    correlated_values_of(correlated, name, design.correlated_rows),
                ),
            ),
            name,
        ),
        values(designs),
        names_as_types(designs),
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_regression_varying_effects(varying_effects_submodels, designs)

Turing.jl model which goes through the varying effects of a regression one name at a time:
it runs the first of `varying_effects_submodels`, a tuple with the submodel of the varying
effects of each name, as [`varying_coefficients_submodels`](@ref) makes them, which samples
the deviations of their varying coefficients, adds up their effects with
[`add_up_varying_effects`](@ref) and the first of `designs`, a tuple with the design of the
varying effects of each name, and calls itself for those after it. It returns the sum of
the effects of all varying effects on every unit of the regression, as a vector with a
value for every unit, or zero without varying effects. Used by
[`turing_hierarchical_regression_parameter`](@ref).
"""
Turing.@model function turing_regression_varying_effects(
    varying_effects_submodels::Tuple, designs::Tuple
)

    #The deviations of the varying coefficients of the first varying effects, and their effects on every unit
    design = first(designs)
    returned_values ~ first(varying_effects_submodels)
    effects = add_up_varying_effects(
        returned_values, design.design_columns, design.levels.level_of_each_unit
    )

    #The effects of the varying effects after the first, from this model again
    returned_values ~ to_submodel(
        turing_regression_varying_effects(
            Base.tail(varying_effects_submodels), Base.tail(designs)
        ),
        false,
    )
    return effects .+ returned_values
end

Turing.@model function turing_regression_varying_effects(
    varying_effects_submodels::Tuple{}, designs::Tuple{}
)
    return 0.0
end

"""
    correlated_values_of(correlated, Val(name), correlated_rows)

Return the rows `correlated_rows` of the correlated standard normal values of the varying
effects `name` in `correlated`, a matrix with a row for each of the regression's
coefficients of them and a column for each level, or `nothing` for independent varying
effects, whose `correlated_rows` are `nothing`. Used by
[`varying_coefficients_submodels`](@ref).
"""
correlated_values_of(correlated::NamedTuple, ::Val, ::Nothing) = nothing
function correlated_values_of(
    correlated::NamedTuple, ::Val{name}, correlated_rows::UnitRange
) where {name}
    return getfield(correlated, name)[correlated_rows, :]
end

"""
    add_up_varying_effects(deviations, design_columns, level_of_each_unit)

Return the sum of the effects of the varying coefficients of the varying effects of one
name: for every unit of the regression, a session or a timestep, the deviation of the
unit's level, in
`level_of_each_unit`, times the unit's value in the coefficient's design column in
`design_columns`, added up over the coefficients, as a vector with a value for every unit.
`deviations` has the deviations of each coefficient, a vector with a value for each level,
in the order of `design_columns`. Used by [`turing_regression_varying_effects`](@ref).
"""
function add_up_varying_effects(
    deviations::Tuple, design_columns::NamedTuple, level_of_each_unit
)
    effects = map(
        (deviations_of_levels, column) ->
            deviations_of_levels[level_of_each_unit] .* column,
        deviations,
        values(design_columns),
    )
    return foldl(.+, effects; init=0.0)
end

"""
    deviations_submodels(coefficient_sd_priors, levels, centered, correlated_values)

Return a tuple with the submodel of each varying coefficient of the varying effects of one
name, in the order of `coefficient_sd_priors`, the prior of the standard deviation of the
deviations of each coefficient under its name: [`turing_regression_deviations`](@ref) with that prior,
with its variables under the name of the coefficient. `levels` has the number of levels and
their groups, and `centered` says how the deviations are sampled. `correlated_values` has
the correlated standard normal values of the coefficients, a row for each, in their order,
of which each coefficient gets its row, when the varying effects are correlated, and is
`nothing` otherwise. Used by [`varying_coefficients_submodels`](@ref), whose
[`turing_regression_varying_coefficients`](@ref) runs them.
"""
function deviations_submodels(
    coefficient_sd_priors::NamedTuple{names}, levels, centered, correlated_values
) where {names}
    return map(
        (sd_prior, name, row) -> submodel_under_name(
            turing_regression_deviations(
                sd_prior, levels, centered, row_of(correlated_values, row)
            ),
            name,
        ),
        values(coefficient_sd_priors),
        names_as_types(coefficient_sd_priors),
        ntuple(identity, Val(length(names))),
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_regression_varying_coefficients(deviations_submodels)

Turing.jl model which samples the deviations of the varying coefficients of the varying
effects of one name, one coefficient at a time: it runs the first of
`deviations_submodels`, a tuple with the submodel of each coefficient, as [`deviations_submodels`](@ref) makes them, and calls
itself for those after it. It returns the deviations of each coefficient, a vector with a
value for each level, in a tuple in the order of the coefficients, which is empty without
coefficients. Used by [`varying_coefficients_submodels`](@ref).
"""
Turing.@model function turing_regression_varying_coefficients(deviations_submodels::Tuple)

    #The deviations of the first coefficient
    returned_values ~ first(deviations_submodels)
    deviations_of_first = returned_values

    #Those of the coefficients after the first, from this model again
    returned_values ~ to_submodel(
        turing_regression_varying_coefficients(Base.tail(deviations_submodels)), false
    )
    return (deviations_of_first, returned_values...)
end

Turing.@model function turing_regression_varying_coefficients(deviations_submodels::Tuple{})
    return ()
end

"""
    row_of(correlated_values, row)

Return row number `row` of `correlated_values`, the correlated standard normal values of the
coefficients of varying effects, a row for each coefficient, or `nothing` for independent
varying effects, whose values are `nothing`. Used by [`deviations_submodels`](@ref).
"""
row_of(::Nothing, row) = nothing
row_of(correlated_values::AbstractMatrix, row) = correlated_values[row, :]

"""
    turing_regression_deviations(sd_prior, levels, centered, correlated_row)

Turing.jl model which samples the deviations of one varying coefficient, one for each
level, and returns them. Their standard deviation is the variable `sd`, so that under the
prefixes of the parameter, the varying effects and the coefficient it is named like
`learning_rate.participant.intercept.sd`: one value with `sd_prior` as its prior, or, when
the levels are grouped, a value for each group under its symbol name, such as
`learning_rate.participant.intercept.sd.clinical`, with `sd_prior` a `NamedTuple` with the
prior of each group. Centered, when `centered` is `true`, the deviations are the variable
`deviation`, named like `learning_rate.participant.intercept.deviation`, from normal
distributions around zero. Non-centered, a standard normal value is sampled for each level
as the variable `deviation_z`, named like `learning_rate.participant.intercept.deviation_z`,
and the deviation is that value times the standard deviation. When the varying effects are
correlated, `correlated_row` has the coefficient's correlated standard normal values, which
the standard deviation scales, and is `nothing` otherwise. `levels` has the number of levels
and their groups.

For the sessions of another table with levels that the model doesn't have, in the
`new_levels` of `levels`, the deviations of those levels are sampled in the same way as
variables of their own, `deviation_of_new_levels` and `deviation_z_of_new_levels`, and come
after those of the model's levels in what is returned. Used by
[`deviations_submodels`](@ref).
"""
Turing.@model function turing_regression_deviations(
    sd_prior, levels, centered, correlated_row
)

    #Sample the standard deviation, one value, or one for each group when the levels are grouped
    sd ~ standard_deviation_distribution(sd_prior)

    #Correlated, the deviation of every level is its correlated standard normal value, which the standard deviation of its group scales. The correlated values have the levels that the model doesn't have after its own, so the groups are those of every level
    if correlated_row !== nothing
        return standard_deviation_of_levels(sd, groups_of_every_level(levels)) .*
               correlated_row
    end

    #Otherwise sample the deviation of every level from a normal distribution around zero, with the standard deviation of its group, or non-centered, as a standard normal value which the standard deviation scales
    sd_of_levels = standard_deviation_of_levels(sd, levels.groups)
    new_levels = levels.new_levels
    if centered
        deviation ~ deviation_distribution(sd_of_levels, levels.n_levels)
        if new_levels === nothing
            return deviation
        end

        #A chain of the model has no values for the levels that the model doesn't have, so their deviations are variables of their own, which are sampled from this distribution with the standard deviation of each sample
        deviation_of_new_levels ~ deviation_distribution(
            standard_deviation_of_levels(sd, new_levels.groups), new_levels.n_levels
        )
        return vcat(deviation, deviation_of_new_levels)
    else
        deviation_z ~ filldist(Normal(), levels.n_levels)
        if new_levels === nothing
            return sd_of_levels .* deviation_z
        end

        #The same for their standard normal values
        deviation_z_of_new_levels ~ filldist(Normal(), new_levels.n_levels)
        return vcat(
            sd_of_levels .* deviation_z,
            standard_deviation_of_levels(sd, new_levels.groups) .*
            deviation_z_of_new_levels,
        )
    end
end

"""
    standard_deviation_distribution(sd_prior)
    standard_deviation_of_levels(sd, groups)

Return the distribution of the standard deviation of the deviations of one varying
coefficient: `sd_prior` itself, or, when it is a `NamedTuple` with the prior of each group,
a product of them. And return the standard deviation of every level: `sd` itself without
groups, where `groups` is `nothing`, or else the value of every level's group. Used by
[`turing_regression_deviations`](@ref).
"""
standard_deviation_distribution(sd_prior) = sd_prior
standard_deviation_distribution(sd_prior::NamedTuple) = product_distribution(sd_prior)
standard_deviation_of_levels(sd, ::Nothing) = sd
function standard_deviation_of_levels(sd::NamedTuple, groups::NamedTuple)

    #The value of each group as a vector, to look up the group of every level
    sd_of_groups = collect(values(sd))
    return sd_of_groups[groups.group_of_each_level]
end

"""
    deviation_distribution(sd_of_levels, n_levels)

Return the distribution of the deviations of `n_levels` levels of varying effects: normal
distributions around zero with the standard deviation `sd_of_levels`, which is one value for
every level, or a vector with the value of each. Used by
[`turing_regression_deviations`](@ref).
"""
deviation_distribution(sd::Real, n_levels) = filldist(Normal(0, sd), n_levels)
function deviation_distribution(sd_of_levels::AbstractVector, n_levels)
    return arraydist(map(sd -> Normal(0, sd), sd_of_levels))
end
