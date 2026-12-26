### THE VARYING EFFECTS THAT ARE CORRELATED ACROSS THE REGRESSIONS ###

"""
    varying_effects_names(regressions)

Return the names of the [`VaryingEffects`](@ref) of `regressions`, a `NamedTuple` of
[`Regression`](@ref)s, each once, in the order in which they come first. Used by
[`check_correlation_priors`](@ref) and [`build_correlated_varying_effects`](@ref).
"""
function varying_effects_names(regressions::NamedTuple)
    names = Symbol[]
    for regression in values(regressions)
        for term in values(regression.terms)
            term isa VaryingEffects && !(term.name in names) && push!(names, term.name)
        end
    end
    return Tuple(names)
end

"""
    check_correlation_priors(correlation_priors, regressions)

Throw an informative error if `correlation_priors`, the priors of correlations given to a
[`HierarchicalRegressionParameters`](@ref), names anything but the
[`VaryingEffects`](@ref) of `regressions`, its regressions. Used by the constructor of
`HierarchicalRegressionParameters`.
"""
function check_correlation_priors(correlation_priors::NamedTuple, regressions::NamedTuple)
    names = varying_effects_names(regressions)
    for name in keys(correlation_priors)
        if !(name in names)
            throw(
                ArgumentError(
                    "correlation_priors gives a prior to the correlations of the varying effects $name, but the regressions have no varying effects of that name. Their varying effects are named $names.",
                ),
            )
        end
    end
    return nothing
end

"""
    build_correlated_varying_effects(parameters_model, designs, model_name)

Return the correlated [`VaryingEffects`](@ref) of `parameters_model`, a
[`HierarchicalRegressionParameters`](@ref), whose regressions have the designs `designs`,
each under its name, as [`flatten_regressions`](@ref) names them, as a `NamedTuple` with
those of each name that are correlated under the name, as [`build_correlated_block`](@ref)
gives them. `model_name` is what the errors call the model that has the regressions. Used by
[`prepare_regressions`](@ref) and [`prepare_regressions_of_measurements`](@ref).
"""
function build_correlated_varying_effects(
    parameters_model::HierarchicalRegressionParameters,
    designs::NamedTuple,
    model_name::String,
)
    (; regressions, places) = flatten_regressions(parameters_model.parameters)
    names = varying_effects_names(regressions)
    blocks = map(
        name -> build_correlated_block(
            name,
            regressions,
            places,
            designs,
            parameters_model.correlation_priors,
            parameters_model.default_priors.correlation,
            model_name,
        ),
        names,
    )
    correlated = Tuple(i for i in eachindex(blocks) if blocks[i] !== nothing)
    return NamedTuple{map(i -> names[i], correlated)}(map(i -> blocks[i], correlated))
end

"""
    build_correlated_block(name, regressions, places, designs, correlation_priors,
                           default_prior, model_name)

Return the correlated [`VaryingEffects`](@ref) named `name` in `regressions`, whose places
among the parameters are in `places` and whose designs are in `designs`, each under its
name, as [`flatten_regressions`](@ref) gives them, as
[`HierarchicalRegressionParameters`](@ref) keeps them in its field `correlations`, or
`nothing` when they are independent. Their prior is the one `correlation_priors` gives under
`name`, or else `default_prior`, and `nothing` makes them independent, as do centered
varying effects, and those with one coefficient, unless `correlation_priors` gives them a
prior, which is an error then. A prior that isn't given, for varying effects whose
coefficients can be correlated, is an error, as is a difference between the varying effects
of one name in their columns, their groups or whether they are centered. `model_name` is
what the errors call the model that has the regressions. Used by
[`build_correlated_varying_effects`](@ref).
"""
function build_correlated_block(
    name::Symbol,
    regressions::NamedTuple,
    places::NamedTuple,
    designs::NamedTuple,
    correlation_priors::NamedTuple,
    default_prior,
    model_name::String,
)
    #The regressions that have varying effects of this name, with them and their designs
    regression_names = Tuple(
        regression_name for (regression_name, regression) in pairs(regressions) if
        get(regression.terms, name, nothing) isa VaryingEffects
    )
    varying_effects = map(
        regression_name ->
            getproperty(getproperty(regressions, regression_name).terms, name),
        regression_names,
    )
    varying_designs = map(
        regression_name ->
            getproperty(getproperty(designs, regression_name).varying_effects, name),
        regression_names,
    )

    #The prior given under their name, or the default one, and nothing for independent deviations
    explicit = haskey(correlation_priors, name)
    prior = explicit ? getproperty(correlation_priors, name) : default_prior
    prior === nothing && return nothing

    #Centered varying effects aren't correlated, and all those of one name are centered or none
    centered = map(effects -> effects.centered, varying_effects)
    if any(centered)
        if !all(centered)
            throw(
                ArgumentError(
                    "The varying effects $name are centered in the regressions of $(join(regression_names[collect(centered)], ", ")) and not in those of $(join(regression_names[.!collect(centered)], ", ")), so their deviations can't be correlated. Give them the same centered, or give correlation_priors = (; $name = nothing) for independent deviations.",
                ),
            )
        end
        if explicit
            throw(
                ArgumentError(
                    "correlation_priors gives the varying effects $name the prior $(repr(prior)), but they are centered, and the deviations of centered varying effects aren't correlated. Give them centered = false to correlate their deviations.",
                ),
            )
        end
        return nothing
    end

    #The coefficients of each regression, in the order of the regressions, which are the rows and the columns of the correlation matrix. Their names are the names of a NamedTuple without values, so that an inference backend knows them when it compiles its model
    coefficients_of_regressions = NamedTuple{regression_names}(
        map(design -> map(Returns(nothing), design.coefficient_sd_priors), varying_designs)
    )
    coefficient_paths = Tuple(
        (regression_name, coefficient) for regression_name in regression_names for
        coefficient in keys(getproperty(coefficients_of_regressions, regression_name))
    )
    n_coefficients = length(coefficient_paths)
    description = join(
        (
            "$regression_name.$coefficient" for
            (regression_name, coefficient) in coefficient_paths
        ),
        ", ",
    )
    if n_coefficients < 2
        explicit || return nothing
        throw(
            ArgumentError(
                "correlation_priors gives the varying effects $name the prior $(repr(prior)), but they have one coefficient, $description, so there is nothing to correlate.",
            ),
        )
    end
    if prior isa CorrelationPriorNotGiven
        throw(
            ArgumentError(
                "The varying effects $name have the coefficients $description, whose deviations can be correlated, but no prior of their correlations is given. Give the $model_name default_priors = DefaultRegressionPriors(; correlation = LKJCholeskyPrior(1.0)) for all varying effects, or correlation_priors = (; $name = LKJCholeskyPrior(1.0)) for these, or nothing in either for independent deviations.",
            ),
        )
    end

    #The varying effects of one name are over the same columns and in the same groups, which have a correlation matrix each
    for (effects, regression_name) in zip(varying_effects, regression_names)
        if effects.columns != first(varying_effects).columns
            throw(
                ArgumentError(
                    "The varying effects $name are over $(describe_columns(first(varying_effects).columns)) in the regression of $(first(regression_names)) and over $(describe_columns(effects.columns)) in that of $regression_name, but correlated varying effects of one name must be over the same columns. Give them names of their own to keep them apart.",
                ),
            )
        end
        if effects.group_by != first(varying_effects).group_by
            throw(
                ArgumentError(
                    "The varying effects $name are $(describe_grouping(first(varying_effects).group_by)) in the regression of $(first(regression_names)) and $(describe_grouping(effects.group_by)) in that of $regression_name, but correlated varying effects of one name must be grouped alike, with a correlation matrix for each group. Give them names of their own to keep them apart.",
                ),
            )
        end
    end

    #The rows of each regression's coefficients
    ends = cumsum(map(length, values(coefficients_of_regressions)))
    starts = ends .- map(length, values(coefficients_of_regressions)) .+ 1
    rows = NamedTuple{regression_names}(
        map((first_row, last_row) -> first_row:last_row, starts, ends)
    )
    #The prior of each group's correlation matrix under the symbol name of the group, when the levels are grouped
    levels = first(varying_designs).levels
    return (;
        prior=priors_of_groups(prior, levels.groups),
        n_coefficients,
        coefficient_paths,
        coefficients_of_regressions,
        places_of_regressions=map(
            regression_name -> getproperty(places, regression_name), regression_names
        ),
        rows,
        levels,
    )
end

"""
    describe_grouping(group_by)

Return how varying effects are grouped by the columns in `group_by`, a tuple of names, as
text, such as `"grouped by the column site"`, or `"not grouped"` without columns, for the
errors. Used by [`build_correlated_block`](@ref).
"""
describe_grouping(::Tuple{}) = "not grouped"
function describe_grouping(group_by::Tuple{Vararg{Symbol}})
    return "grouped by $(describe_columns(group_by))"
end

"""
    with_correlated_rows(designs, correlations)

Return `designs`, the designs of the regressions of a
[`HierarchicalRegressionParameters`](@ref), with the rows of the coefficients of the
correlated varying effects of each regression among those of their name in `correlations`,
as [`build_correlated_varying_effects`](@ref) gives them, under `correlated_rows`, which is
`nothing` for independent varying effects. Used by [`prepare_regressions`](@ref) and
[`prepare_regressions_of_measurements`](@ref).
"""
function with_correlated_rows(designs::NamedTuple, correlations::NamedTuple)
    regression_names = keys(designs)
    return NamedTuple{regression_names}(
        map(regression_names, values(designs)) do regression_name, design
            names = keys(design.varying_effects)
            varying_effects = NamedTuple{names}(
                map(names, values(design.varying_effects)) do name, varying_design
                    rows = if haskey(correlations, name)
                        getproperty(getproperty(correlations, name).rows, regression_name)
                    else
                        nothing
                    end
                    return merge(varying_design, (; correlated_rows=rows))
                end,
            )
            return merge(design, (; varying_effects))
        end,
    )
end
