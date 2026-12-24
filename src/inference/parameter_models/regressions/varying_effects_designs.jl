## The design of varying effects: their levels, their groups and their correlations ##

"""
    build_varying_effects_design(units, varying_effects, regression_name, design_of_fit)

Return the design of `varying_effects`, a [`VaryingEffects`](@ref) of the regression named
`regression_name`, for the units in `units`, as [`HierarchicalRegressionParameters`](@ref)
describes it: the prior of the standard deviation of the deviations of each coefficient of
their terms, with the prior under the symbol name of each group when the levels are
grouped, the values that the deviations are multiplied by, from
[`build_coefficients`](@ref), the reference levels and the levels of their predictors,
whether they are centered, and the levels of the units, from
[`find_varying_effects_levels`](@ref). The values of a coefficient other than the intercept
must differ between the units of some level, or it is an error.

For the sessions of another table than the model was made with, `design_of_fit` is the
design that the varying effects have in the model, for the sessions that it was made with,
whose levels and groups, and the levels of whose predictors, are kept, with the levels that
it doesn't have after them. The values of a coefficient needn't differ within a level then,
since its deviations were estimated from the sessions of the fit. Used by
[`build_regression_design`](@ref).
"""
function build_varying_effects_design(
    units::RegressionUnits,
    varying_effects::VaryingEffects,
    regression_name::Symbol,
    design_of_fit,
)
    description = "the varying effects $(varying_effects.name) of $regression_name"

    #The level of every unit, and the group of every level when the standard deviations differ between groups
    levels = find_varying_effects_levels(
        units,
        varying_effects,
        regression_name,
        design_of_fit === nothing ? nothing : design_of_fit.levels,
    )

    #The coefficients of the terms, whose deviations are multiplied by their values for each unit
    coefficients = build_coefficients(
        units,
        varying_effects.terms,
        regression_name,
        description,
        predictor_levels_from_design(design_of_fit),
    )

    #The deviations are estimated from these units only when the model is made with them, and not for the sessions of another table
    if design_of_fit === nothing
        intercept_names = Tuple(
            term.name for term in values(varying_effects.terms) if term isa Intercept
        )

        #A varying slope needs values that differ between the units of some level
        for (name, column) in pairs(coefficients.columns)
            name in intercept_names && continue

            #What the sessions give when the model runs differs between the units of a level
            column isa AbstractVector || continue
            check_varies_within_levels(
                units, column, levels.level_of_each_unit, name, description
            )
        end
    end

    #With groups, the standard deviation of each coefficient has its prior under the symbol name of each group
    coefficient_sd_priors = map(
        prior -> priors_of_groups(prior, levels.groups), coefficients.priors
    )

    return (;
        coefficient_sd_priors,
        design_columns=coefficients.columns,
        reference_levels=coefficients.reference_levels,
        levels_of_predictors=coefficients.levels_of_predictors,
        levels,
        centered=varying_effects.centered,
        correlated_rows=nothing,
    )
end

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

"""
    priors_of_groups(prior, groups)

Return the prior of a parameter of a group: `prior` itself without groups, where `groups`
is `nothing`, and otherwise a `NamedTuple` with `prior` under the symbol name of each group
in `groups`, as [`group_units`](@ref) and [`find_groups_of_levels`](@ref) give them.
Used by [`build_varying_effects_design`](@ref), for the standard deviations of varying
effects, by [`build_correlated_block`](@ref), for the correlation matrices of correlated
varying effects, and by [`prepare_parameters_model`](@ref) for the group-level parameters of
a [`HierarchicalGroupedParameters`](@ref).
"""
priors_of_groups(prior, ::Nothing) = prior
function priors_of_groups(prior, groups::NamedTuple)
    group_names = Tuple(groups.group_symbol_names)
    return NamedTuple{group_names}(ntuple(_ -> prior, length(group_names)))
end

"""
    check_varies_within_levels(units, column, level_of_each_unit, coefficient_name,
                               description)

Throw an informative error if the values in `column`, which the deviations of the varying
slope `coefficient_name` of `description`, such as
`"the varying effects participant of learning_rate"`, are multiplied by, are the same for
all the units of each level, where `level_of_each_unit` has the level of every unit in
`units`. Used by [`build_varying_effects_design`](@ref).
"""
function check_varies_within_levels(
    units::RegressionUnits,
    column::AbstractVector,
    level_of_each_unit::AbstractVector,
    coefficient_name::Symbol,
    description::String,
)
    varies = any(unique(level_of_each_unit)) do level
        values_of_level = column[level_of_each_unit .== level]
        return any(!isequal(first(values_of_level)), values_of_level)
    end
    varies && return nothing
    return throw(
        ArgumentError(
            "The varying slope $coefficient_name of $description has one value in all the $(unit_names(units).several) of each level, so it can't be told apart from a varying intercept. A varying slope needs values that differ between the $(unit_names(units).several) of a level, such as a condition that changes within a participant.",
        ),
    )
end

"""
    find_varying_effects_levels(units, varying_effects, regression_name, levels_of_fit)

Return the levels of `varying_effects`, a [`VaryingEffects`](@ref) of the regression named
`regression_name`, as a `NamedTuple` with the level of every unit in `units`,
`level_of_each_unit`, the number of levels, `n_levels`, the symbol name of each level,
`level_symbol_names`, `groups`, from [`find_groups_of_levels`](@ref), and `new_levels`,
which is `nothing`. The levels are the values of a single column, or the combinations of
the values of several, numbered in the order of their first unit.

For the sessions of another table than the model was made with, `levels_of_fit` has the
levels that the varying effects have in the model, for the sessions that it was made with,
which are kept with their groups, and `new_levels` has the levels of the units that aren't
among them, as [`find_levels_among_those_of_fit`](@ref) returns them. Used by
[`build_varying_effects_design`](@ref).
"""
function find_varying_effects_levels(
    units::RegressionUnits,
    varying_effects::VaryingEffects,
    regression_name::Symbol,
    levels_of_fit,
)
    reader = "$(units.model_name) has varying effects of $regression_name for each value of"
    description = "the varying effects $(varying_effects.name) of $regression_name"

    #The levels of the fit are kept for the sessions of another table, with the group of each, and the levels that the model doesn't have come after them
    if levels_of_fit !== nothing
        return find_levels_among_those_of_fit(
            units, varying_effects, levels_of_fit, reader, description
        )
    end

    #The levels are found as groups of units are: by the values of their columns, numbered in the order of their first unit
    levels = group_units(units, varying_effects.columns, reader)
    level_of_each_unit = levels.group_of_each_unit
    n_levels = levels.n_groups
    level_symbol_names = levels.group_symbol_names

    #The group of every level, when the levels are grouped
    groups = find_groups_of_levels(
        units, varying_effects.group_by, level_of_each_unit, level_symbol_names, description
    )
    return (; level_of_each_unit, n_levels, level_symbol_names, groups, new_levels=nothing)
end

#A level that the model doesn't have, such as a new participant, has no deviations estimated for it. It is numbered after the levels of the model, and an inference backend samples its deviations as variables of their own, which a chain of the model has no values for: they are then drawn from the distribution of the deviations of the levels, with the standard deviation that each sample has, as for a new level
"""
    find_levels_among_those_of_fit(units, varying_effects, levels_of_fit, reader,
                                   description)

Return the levels of `varying_effects` for the units in `units`, those of another table
than the model was made with, as [`find_varying_effects_levels`](@ref) returns them, with
the levels that the varying effects have in the model, in `levels_of_fit`, kept with their
groups: a unit of one of them has its number, by the symbol name of its level. A level that
the model doesn't have gets a number after those of the model, in the order of its first
unit, and `new_levels` has those levels: how many they are, `n_levels`, their symbol names,
`level_symbol_names`, and their `groups`, from [`find_groups_of_new_levels`](@ref). Without
such levels `new_levels` is `nothing`. A level of the model whose units are in another
group than in the model is an error, from
[`check_groups_of_levels_are_of_fit`](@ref). `reader` starts the errors of reading the
columns, and `description` says what is grouped, such as
`"the varying effects participant of learning_rate"`. Used by
[`find_varying_effects_levels`](@ref).
"""
function find_levels_among_those_of_fit(
    units::RegressionUnits,
    varying_effects::VaryingEffects,
    levels_of_fit::NamedTuple,
    reader::String,
    description::String,
)
    #The level of every unit by its symbol name, which the levels of the model are found by
    symbol_name_of_each_unit = map(
        session_id_to_symbol,
        read_level_of_each_unit(units, varying_effects.columns, reader),
    )

    #A level of the model keeps its number, and the others are numbered after those, in the order of their first unit
    symbol_names_of_fit = levels_of_fit.level_symbol_names
    new_level_symbol_names = unique(
        filter(!in(symbol_names_of_fit), symbol_name_of_each_unit)
    )
    symbol_names = vcat(symbol_names_of_fit, new_level_symbol_names)
    level_of_each_unit = map(
        symbol_name -> something(findfirst(==(symbol_name), symbol_names)),
        symbol_name_of_each_unit,
    )

    #A level of the model keeps its group, and a level that the model doesn't have is in one of the model's groups
    check_groups_of_levels_are_of_fit(
        units, varying_effects.group_by, level_of_each_unit, levels_of_fit, description
    )
    new_levels = if isempty(new_level_symbol_names)
        nothing
    else
        (;
            n_levels=length(new_level_symbol_names),
            level_symbol_names=new_level_symbol_names,
            groups=find_groups_of_new_levels(
                units,
                varying_effects.group_by,
                level_of_each_unit,
                levels_of_fit,
                new_level_symbol_names,
                description,
            ),
        )
    end
    return (;
        level_of_each_unit,
        n_levels=levels_of_fit.n_levels,
        level_symbol_names=symbol_names_of_fit,
        groups=levels_of_fit.groups,
        new_levels,
    )
end

"""
    find_groups_of_new_levels(units, group_by, level_of_each_unit, levels_of_fit,
                              new_level_symbol_names, description)

Return the groups of the levels of varying effects that the model doesn't have, whose symbol
names are in `new_level_symbol_names`, by the values of the columns in `group_by`, among the
groups that the levels have in the model, in `levels_of_fit`: a `NamedTuple` with the group
of each of those levels, `group_of_each_level`, and the number of groups and their symbol
names as the model has them, `n_groups` and `group_symbol_names`. Without columns it returns
`nothing`. `level_of_each_unit` has the level of every unit in `units`, where those levels
are numbered after the levels of the model. A level whose units are in more than one group
is an error, and so is a level in a group that the model doesn't have. `description` says
what is grouped, for the errors, such as
`"the varying effects participant of learning_rate"`. Used by
[`find_levels_among_those_of_fit`](@ref).
"""
function find_groups_of_new_levels(
    units::RegressionUnits,
    ::Tuple{},
    level_of_each_unit,
    levels_of_fit::NamedTuple,
    new_level_symbol_names,
    description::String,
)
    return nothing
end
function find_groups_of_new_levels(
    units::RegressionUnits,
    group_by::Tuple{Vararg{Symbol}},
    level_of_each_unit,
    levels_of_fit::NamedTuple,
    new_level_symbol_names,
    description::String,
)
    groups_of_fit = levels_of_fit.groups
    group_of_units = map(
        session_id_to_symbol,
        read_level_of_each_unit(
            units, group_by, "$(units.model_name) groups $description by"
        ),
    )
    group_of_each_level = map(eachindex(new_level_symbol_names)) do index
        level_symbol_name = new_level_symbol_names[index]

        #The units of one level are all in one group
        groups_of_level = unique(
            group_of_units[level_of_each_unit .== levels_of_fit.n_levels + index]
        )
        if length(groups_of_level) != 1
            throw(
                ArgumentError(
                    "$(units.model_name) groups $description by $group_by, but the $(unit_names(units).several) of $level_symbol_name are in the groups $(join(groups_of_level, ", ")). The $(unit_names(units).several) of one level of varying effects must all be in one group.",
                ),
            )
        end

        #The group is one of the model's, whose standard deviation the deviations of the level are drawn with
        group = findfirst(==(only(groups_of_level)), groups_of_fit.group_symbol_names)
        if group === nothing
            throw(
                ArgumentError(
                    "$(units.model_name) groups $description by $group_by, and the table has $level_symbol_name, which the model doesn't have, in the group $(only(groups_of_level)), which isn't among the groups of the model: $(join(groups_of_fit.group_symbol_names, ", ")), those of the table that the model was made with. The deviations of a level that the model doesn't have are drawn with the standard deviation of its group, and the model has none for another group.",
                ),
            )
        end
        return group
    end
    return (;
        group_of_each_level,
        n_groups=groups_of_fit.n_groups,
        group_symbol_names=groups_of_fit.group_symbol_names,
    )
end

"""
    groups_of_every_level(levels)

Return the groups of every level of varying effects in `levels`, as
[`find_varying_effects_levels`](@ref) returns them: their `groups` as they are for the
sessions that a model was made with, and for the sessions of another table with levels that
the model doesn't have, in `new_levels`, with the group of each of those after the groups
of the model's levels. Without groups it is `nothing`. Used by the models of an inference
backend, where the deviations of the levels that the model doesn't have come after those of
the model's levels.
"""
function groups_of_every_level(levels::NamedTuple)
    return groups_of_every_level(levels.groups, levels.new_levels)
end
groups_of_every_level(groups, ::Nothing) = groups
groups_of_every_level(::Nothing, ::NamedTuple) = nothing
function groups_of_every_level(groups::NamedTuple, new_levels::NamedTuple)
    return (;
        group_of_each_level=vcat(
            groups.group_of_each_level, new_levels.groups.group_of_each_level
        ),
        groups.n_groups,
        groups.group_symbol_names,
    )
end

"""
    inform_of_new_levels(designs)

Give an info message which names the levels that the model doesn't have, for the varying
effects with such levels in `designs`, the designs of the regressions of a
[`HierarchicalRegressionParameters`](@ref) for the sessions of another table than the model
was made with, once for the same levels of varying effects of one name. Used by
[`prepare_regressions`](@ref) and [`prepare_regressions_of_measurements`](@ref).
"""
function inform_of_new_levels(designs::NamedTuple)
    named_before = Tuple{Symbol,Vector{Symbol}}[]
    for design in values(designs), (name, varying) in pairs(design.varying_effects)
        new_levels = varying.levels.new_levels
        new_levels === nothing && continue
        (name, new_levels.level_symbol_names) in named_before && continue
        push!(named_before, (name, new_levels.level_symbol_names))

        #The levels are named, since a misspelled value makes one
        level_names = describe_first_few(new_levels.level_symbol_names)
        @info "The table has $(new_levels.n_levels) level$(new_levels.n_levels == 1 ? "" : "s") of the varying effects $name that the model doesn't have: $level_names. Nothing was estimated for a level that the model doesn't have, so its deviations are drawn for it from the distribution of the deviations of the levels, with the standard deviations that each sample has, as for a new level."
    end
    return nothing
end

"""
    check_groups_of_levels_are_of_fit(units, group_by, level_of_each_unit,
                                      levels_of_fit, description)

Throw an `ArgumentError` if a unit in `units`, the units of another table than the model
was made with, is in another group than its level of varying effects has in the model: its
group by the columns in `group_by` against the group of its level in `levels_of_fit`, the
levels that the varying effects have in the model, by their symbol names.
`level_of_each_unit` has the level of every unit, and a unit of a level that the model
doesn't have, whose number is after those of the model's levels, isn't checked. `description` says what is grouped, such as
`"the varying effects participant of learning_rate"`. Without columns to group by there is
nothing to check. Used by [`find_levels_among_those_of_fit`](@ref).
"""
function check_groups_of_levels_are_of_fit(
    units::RegressionUnits,
    ::Tuple{},
    level_of_each_unit,
    levels_of_fit::NamedTuple,
    description::String,
)
    return nothing
end
function check_groups_of_levels_are_of_fit(
    units::RegressionUnits,
    group_by::Tuple{Vararg{Symbol}},
    level_of_each_unit,
    levels_of_fit::NamedTuple,
    description::String,
)
    groups_of_fit = levels_of_fit.groups
    group_of_units = read_level_of_each_unit(
        units, group_by, "$(units.model_name) groups $description by"
    )
    for (group, level) in zip(group_of_units, level_of_each_unit)
        #A level that the model doesn't have has no group in the model
        level > levels_of_fit.n_levels && continue
        group_of_fit = groups_of_fit.group_symbol_names[groups_of_fit.group_of_each_level[level]]
        session_id_to_symbol(group) === group_of_fit && continue
        throw(
            ArgumentError(
                "$(units.model_name) groups $description by $group_by, and the table has a $(unit_names(units).one) of $(levels_of_fit.level_symbol_names[level]) in the group $(session_id_to_symbol(group)), but in the model $(levels_of_fit.level_symbol_names[level]) is in the group $group_of_fit, as in the table that the model was made with. The standard deviation of the deviations of a level is that of its group, so a level keeps its group.",
            ),
        )
    end
    return nothing
end

"""
    find_groups_of_levels(units, group_by, level_of_each_unit,
                          level_symbol_names, description)

Return the groups of the levels of varying effects by the values of the columns in
`group_by`, a tuple of names, so that each group has a standard deviation of its own: a
`NamedTuple` with the group of every level, `group_of_each_level`, the number of groups,
`n_groups`, and the symbol name of each group, `group_symbol_names`, as
[`group_units`](@ref) gives them for the units in `units`. Without columns it returns
`nothing`, for one standard deviation. A level whose units are in more than one group is an
error.
`description` says what is grouped, for the errors, such as
`"the varying effects participant of learning_rate"`. Used by
[`find_varying_effects_levels`](@ref).
"""
function find_groups_of_levels(
    units::RegressionUnits,
    ::Tuple{},
    level_of_each_unit,
    level_symbol_names,
    description::String,
)
    return nothing
end
function find_groups_of_levels(
    units::RegressionUnits,
    group_by::Tuple{Vararg{Symbol}},
    level_of_each_unit,
    level_symbol_names,
    description::String,
)
    groups = group_units(units, group_by, "$(units.model_name) groups $description by")

    #The group of a level is the group of its units, which must all be in one
    group_of_each_level = map(eachindex(level_symbol_names)) do level
        groups_of_level = unique(groups.group_of_each_unit[level_of_each_unit .== level])
        if length(groups_of_level) != 1
            throw(
                ArgumentError(
                    "$(units.model_name) groups $description by $group_by, but the $(unit_names(units).several) of $(level_symbol_names[level]) are in the groups $(join(groups.group_symbol_names[groups_of_level], ", ")). The $(unit_names(units).several) of one level of varying effects must all be in one group.",
                ),
            )
        end
        return only(groups_of_level)
    end
    return (;
        group_of_each_level,
        n_groups=groups.n_groups,
        group_symbol_names=groups.group_symbol_names,
    )
end
