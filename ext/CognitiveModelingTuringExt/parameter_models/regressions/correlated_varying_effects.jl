### CORRELATED VARYING EFFECTS ###

"""
    correlation_blocks_with_distributions(correlations)

Return the correlated varying effects of each name in `correlations`, the field of a
[`HierarchicalRegressionParameters`](@ref) that was prepared for the sessions, in the form
that the Turing.jl models take, as [`correlation_block_with_distribution`](@ref) makes it,
in a `NamedTuple` under their names. Used by `turing_parameters_model` of a
`HierarchicalRegressionParameters` and `turing_downstream_model` of a
`RegressionDownstreamModel`.
"""
function correlation_blocks_with_distributions(correlations::NamedTuple)
    return NamedTuple{keys(correlations)}(
        map(correlation_block_with_distribution, keys(correlations), values(correlations))
    )
end

"""
    correlation_block_with_distribution(name, block)

Return `block`, the correlated varying effects `name` of a
[`HierarchicalRegressionParameters`](@ref), as its field `correlations` has them, in the
form that the Turing.jl models take, a `NamedTuple` with:
- `distribution`: the distribution of their correlation matrix, which
  [`distribution_of_correlations`](@ref) makes of their prior.
- `coefficients_of_regressions`: the names of the coefficients of each regression, as they
  are.
- `names_of_regressions`: the name that the variables of each regression are under, from
  [`variable_name_of_place`](@ref).
- `levels`: their levels, as they are.

Used by [`correlation_blocks_with_distributions`](@ref).
"""
function correlation_block_with_distribution(name::Symbol, block::NamedTuple)
    return (;
        distribution=distribution_of_correlations(
            block.prior,
            block.levels.groups,
            block.n_coefficients,
            block.coefficient_paths,
            name,
        ),
        coefficients_of_regressions=values(block.coefficients_of_regressions),
        names_of_regressions=map(variable_name_of_place, block.places_of_regressions),
        levels=block.levels,
    )
end

"""
    distribution_of_correlations(prior, groups, n_coefficients, coefficient_paths, name)

Return the distribution that the correlation matrix of the varying effects `name` is sampled
from: what [`lkj_cholesky_of_prior`](@ref) makes of `prior`, and when the levels are
grouped, in `groups`, a product of what it makes of the prior of each group, which `prior`
then has under the symbol name of the group. Used by
[`correlation_block_with_distribution`](@ref).
"""
function distribution_of_correlations(
    prior, ::Nothing, n_coefficients::Integer, coefficient_paths, name::Symbol
)
    return lkj_cholesky_of_prior(prior, n_coefficients, coefficient_paths, name)
end
function distribution_of_correlations(
    priors::NamedTuple,
    ::NamedTuple,
    n_coefficients::Integer,
    coefficient_paths,
    name::Symbol,
)
    return product_distribution(
        map(
            prior -> lkj_cholesky_of_prior(prior, n_coefficients, coefficient_paths, name),
            priors,
        ),
    )
end

"""
    lkj_cholesky_of_prior(prior, n_coefficients, coefficient_paths, name)

Return the distribution of the correlation matrix of the varying effects `name`, which have
`n_coefficients` coefficients, of the parameters and with the names in `coefficient_paths`:
`LKJCholesky` of Distributions.jl for an [`LKJCholeskyPrior`](@ref), with its shape, and an
`LKJCholesky` as it is, which must have one row for each coefficient. Any other prior is an
error. Used by [`distribution_of_correlations`](@ref).
"""
function lkj_cholesky_of_prior(
    prior::LKJCholeskyPrior, n_coefficients::Integer, coefficient_paths, name::Symbol
)
    return LKJCholesky(n_coefficients, prior.eta)
end
function lkj_cholesky_of_prior(
    prior::LKJCholesky, n_coefficients::Integer, coefficient_paths, name::Symbol
)
    if first(size(prior)) != n_coefficients
        throw(
            ArgumentError(
                "The varying effects $name have the $n_coefficients coefficients $(describe_coefficient_paths(coefficient_paths)), but the prior of their correlations is an LKJCholesky of size $(first(size(prior))). Give it one of size $n_coefficients, or an LKJCholeskyPrior, which takes the number of coefficients from the model.",
            ),
        )
    end
    return prior
end
function lkj_cholesky_of_prior(
    prior, n_coefficients::Integer, coefficient_paths, name::Symbol
)
    return throw(
        ArgumentError(
            "The prior of the correlations of the varying effects $name is $(repr(prior)), but the Turing.jl extension takes an LKJCholeskyPrior, or an LKJCholesky with a row for each coefficient.",
        ),
    )
end

"""
    describe_coefficient_paths(coefficient_paths)

Return the parameters and the names of the coefficients in `coefficient_paths` as text, such
as `learning_rate.intercept, inverse_temperature.intercept`, for the errors. Used by
[`lkj_cholesky_of_prior`](@ref).
"""
function describe_coefficient_paths(coefficient_paths)
    return join(
        ("$parameter.$coefficient" for (parameter, coefficient) in coefficient_paths), ", "
    )
end

"""
    turing_correlated_varying_effects(correlation_blocks)

Turing.jl model which samples the correlated varying effects of each name in
`correlation_blocks`, as [`correlation_blocks_with_distributions`](@ref) makes them: the
correlation
matrix as a variable named like `varying_effects.participant.correlation`, from
[`turing_correlation_matrix`](@ref), and a standard normal value of each coefficient for
every level, under the name the coefficient's variable has without correlations, such as
`learning_rate.participant.intercept.deviation_z`, from
[`turing_standard_normals_of_regressions`](@ref). It returns, under the name of the varying
effects, the standard normal values correlated by [`correlate_standard_normals`](@ref), a
matrix with a row for each coefficient and a column for each level, in a `NamedTuple`. Each
name has statements of its own, in a method for each number of names up to
[`MOST_CORRELATED_WRITTEN_OUT`](@ref), and with more names the first is taken off until
that many are left. Used by [`turing_regressions_of_parameters`](@ref) and
[`turing_regressions_of_measurements`](@ref).
"""
Turing.@model function turing_correlated_varying_effects(
    correlation_blocks::NamedTuple{names}
) where {names}
    name = first(names)
    block = first(correlation_blocks)
    correlation ~ to_submodel(
        prefix(
            prefix(turing_correlation_matrix(block.distribution), VarName{name}()),
            @varname(varying_effects),
        ),
        false,
    )
    standard_normals ~ to_submodel(
        turing_standard_normals_of_regressions(
            block.coefficients_of_regressions,
            block.names_of_regressions,
            Val(name),
            block.levels,
        ),
        false,
    )
    values = correlate_standard_normals(
        standard_normals, correlation, groups_of_every_level(block.levels)
    )
    other_values ~
    to_submodel(turing_correlated_varying_effects(Base.tail(correlation_blocks)), false)
    return merge(NamedTuple{(name,)}((values,)), other_values)
end

Turing.@model function turing_correlated_varying_effects(correlation_blocks::NamedTuple{()})
    return (;)
end

"""
    turing_correlation_matrix(distribution)

Turing.jl model which samples the correlation matrix of correlated varying effects from
`distribution`, as the variable `correlation`, and returns it: the Cholesky factor of the
matrix, or one for each group in a `NamedTuple`. Used by
[`turing_correlated_varying_effects`](@ref).
"""
Turing.@model function turing_correlation_matrix(distribution)
    correlation ~ distribution
    return correlation
end

"""
    turing_standard_normals_of_regressions(coefficients_of_regressions,
                                           names_of_regressions, Val(name), levels)
    turing_standard_normals_of_coefficients(coefficients, levels)

Turing.jl models which sample a standard normal value of each coefficient of the correlated
varying effects `name` for every level in `levels`, one regression at a time from
`coefficients_of_regressions`, a tuple with the names of the coefficients of each
regression as the names of a `NamedTuple`, and one coefficient at a time, as the variable
`deviation_z` under the names of the regression, the varying effects and the coefficient, as
in `learning_rate.participant.intercept.deviation_z`, from
[`turing_standard_normals`](@ref). `names_of_regressions` has the name that the variables
of each regression are under, a `VarName` from [`variable_name_of_place`](@ref), in a tuple.
They return the values of each coefficient in a tuple, in the order of the regressions and
their coefficients. Each regression and each coefficient has a statement of its own, in a
method for each number of them up to [`MOST_CORRELATED_WRITTEN_OUT`](@ref), and with more
the first is taken off until that many are left. Used by
[`turing_correlated_varying_effects`](@ref).
"""
Turing.@model function turing_standard_normals_of_regressions(
    coefficients_of_regressions::Tuple, names_of_regressions::Tuple, ::Val{name}, levels
) where {name}
    values_of_regression ~ to_submodel(
        prefix(
            prefix(
                turing_standard_normals_of_coefficients(
                    first(coefficients_of_regressions), levels
                ),
                VarName{name}(),
            ),
            first(names_of_regressions),
        ),
        false,
    )
    other_values ~ to_submodel(
        turing_standard_normals_of_regressions(
            Base.tail(coefficients_of_regressions),
            Base.tail(names_of_regressions),
            Val(name),
            levels,
        ),
        false,
    )
    return (values_of_regression..., other_values...)
end

Turing.@model function turing_standard_normals_of_regressions(
    coefficients_of_regressions::Tuple{}, names_of_regressions::Tuple{}, ::Val, levels
)
    return ()
end

#The standard normal values of the coefficients of one regression, see turing_standard_normals_of_regressions
Turing.@model function turing_standard_normals_of_coefficients(
    coefficients::NamedTuple{coefficient_names}, levels
) where {coefficient_names}
    coefficient_name = first(coefficient_names)
    values_of_coefficient ~
    to_submodel(prefix(turing_standard_normals(levels), VarName{coefficient_name}()), false)
    other_values ~ to_submodel(
        turing_standard_normals_of_coefficients(Base.tail(coefficients), levels), false
    )
    return (values_of_coefficient, other_values...)
end

Turing.@model function turing_standard_normals_of_coefficients(
    coefficients::NamedTuple{()}, levels
)
    return ()
end

"""
    MOST_CORRELATED_WRITTEN_OUT

The largest number of names of correlated varying effects, of regressions with coefficients
of one name, and of coefficients of one regression, for which
[`turing_correlated_varying_effects`](@ref),
[`turing_standard_normals_of_regressions`](@ref) and
`turing_standard_normals_of_coefficients` have a method with a statement for each.
"""
const MOST_CORRELATED_WRITTEN_OUT = 16

#A Turing.jl model which calls itself, as the three above do for what comes after the first, hides the types of what it returns from the compiler. The regressions, which take the correlated values, were then called without their types known, on every evaluation. So the three have a method for each number up to MOST_CORRELATED_WRITTEN_OUT, made here, in which each name, each regression and each coefficient has a statement of its own
for n_written_out in 1:MOST_CORRELATED_WRITTEN_OUT
    indices = 1:n_written_out
    correlations = [Symbol(:correlation_, index) for index in indices]
    standard_normals = [Symbol(:standard_normals_, index) for index in indices]
    values_of_each = [Symbol(:values_, index) for index in indices]

    @eval Turing.@model function turing_correlated_varying_effects(
        correlation_blocks::NamedTuple{names,<:NTuple{$n_written_out,Any}}
    ) where {names}

        #The correlation matrix of the varying effects of each name, under varying_effects and the name
        $(
            [
                :(
                    $(correlations[index]) ~ to_submodel(
                        prefix(
                            prefix(
                                turing_correlation_matrix(
                                    correlation_blocks[$index].distribution
                                ),
                                VarName{names[$index]}(),
                            ),
                            @varname(varying_effects),
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )

        #A standard normal value of each of their coefficients for every level, under the names of the coefficients' variables
        $(
            [
                :(
                    $(standard_normals[index]) ~ to_submodel(
                        turing_standard_normals_of_regressions(
                            correlation_blocks[$index].coefficients_of_regressions,
                            correlation_blocks[$index].names_of_regressions,
                            Val(names[$index]),
                            correlation_blocks[$index].levels,
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )

        #The correlated values of each name, under the name
        return NamedTuple{names}((
            $(
                [
                    :(correlate_standard_normals(
                        $(standard_normals[index]),
                        $(correlations[index]),
                        groups_of_every_level(correlation_blocks[$index].levels),
                    )) for index in indices
                ]...
            ),
        ))
    end

    @eval Turing.@model function turing_standard_normals_of_regressions(
        coefficients_of_regressions::NTuple{$n_written_out,Any},
        names_of_regressions::NTuple{$n_written_out,Any},
        ::Val{name},
        levels,
    ) where {name}

        #The values of the coefficients of each regression, under the names of the regression and of the varying effects
        $(
            [
                :(
                    $(values_of_each[index]) ~ to_submodel(
                        prefix(
                            prefix(
                                turing_standard_normals_of_coefficients(
                                    coefficients_of_regressions[$index], levels
                                ),
                                VarName{name}(),
                            ),
                            names_of_regressions[$index],
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )
        return ($([:($(values_of_each[index])...) for index in indices]...),)
    end

    @eval Turing.@model function turing_standard_normals_of_coefficients(
        coefficients::NamedTuple{coefficient_names,<:NTuple{$n_written_out,Any}}, levels
    ) where {coefficient_names}

        #The values of each coefficient, under the name of the coefficient
        $(
            [
                :(
                    $(values_of_each[index]) ~ to_submodel(
                        prefix(
                            turing_standard_normals(levels),
                            VarName{coefficient_names[$index]}(),
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )
        return ($(values_of_each...),)
    end
end

"""
    turing_standard_normals(levels)

Turing.jl model which samples a standard normal value for every level in `levels`, the
levels of varying effects, as the variable `deviation_z`, and returns them. For the sessions
of another table with levels that the model doesn't have, in the `new_levels` of `levels`,
the values of those levels are a variable of their own, `deviation_z_of_new_levels`, and
come after those of the model's levels. Used by
[`turing_standard_normals_of_regressions`](@ref).
"""
Turing.@model function turing_standard_normals(levels)
    deviation_z ~ filldist(Normal(), levels.n_levels)
    new_levels = levels.new_levels
    if new_levels === nothing
        return deviation_z
    end

    #A chain of the model has no values for the levels that the model doesn't have, so theirs are a variable of their own, which is sampled
    deviation_z_of_new_levels ~ filldist(Normal(), new_levels.n_levels)
    return vcat(deviation_z, deviation_z_of_new_levels)
end

"""
    correlate_standard_normals(standard_normals, correlation, groups)

Return the correlated standard normal values of the coefficients of correlated varying
effects, a matrix with a row for each coefficient and a column for each level: the Cholesky
factor of `correlation`, the correlation matrix, times the standard normal values in
`standard_normals`, a vector for each coefficient. When the levels are grouped, in `groups`,
`correlation` has a Cholesky factor for each group, which multiplies the values of the
levels of the group. Used by [`turing_correlated_varying_effects`](@ref).
"""
function correlate_standard_normals(standard_normals::Tuple, correlation, ::Nothing)
    return correlation.L * stack(standard_normals; dims=1)
end
function correlate_standard_normals(
    standard_normals::Tuple, correlations::NamedTuple, groups::NamedTuple
)
    standard_normal_matrix = stack(standard_normals; dims=1)
    factors = map(correlation -> correlation.L, values(correlations))
    columns = map(eachindex(groups.group_of_each_level)) do level
        return factors[groups.group_of_each_level[level]] * standard_normal_matrix[:, level]
    end
    return stack(columns)
end
