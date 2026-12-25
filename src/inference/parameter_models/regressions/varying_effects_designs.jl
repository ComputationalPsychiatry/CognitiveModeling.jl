### THE DESIGN OF VARYING EFFECTS: THEIR LEVELS AND THEIR GROUPS ###

"""
    build_varying_effects_design(units, varying_effects, regression_name,
                                 design_of_previous_model)

Return the design of `varying_effects`, a [`VaryingEffects`](@ref) of the regression named
`regression_name`, for the units in `units`, as [`HierarchicalRegressionParameters`](@ref)
describes it: the prior of the standard deviation of the deviations of each coefficient of
their terms, with the prior under the symbol name of each group when the levels are
grouped, the values that the deviations are multiplied by, from
[`build_coefficients`](@ref), the reference levels and the levels of their predictors,
whether they are centered, and the levels of the units, from
[`find_varying_effects_levels`](@ref). The values of a coefficient other than the intercept
must differ between the units of some level, or it is an error.

For the sessions of another table than the model was made with, `design_of_previous_model`
is the design that the varying effects have in the model, for the sessions that it was made
with, whose levels and groups, and the levels of whose predictors, are kept, with the levels
that it doesn't have after them. The values of a coefficient needn't differ within a level
then, since its deviations were estimated from the sessions of the fit. Used by
[`build_regression_design`](@ref).
"""
function build_varying_effects_design(
    units::RegressionUnits,
    varying_effects::VaryingEffects,
    regression_name::Symbol,
    design_of_previous_model,
)
    description = "the varying effects $(varying_effects.name) of $regression_name"

    #The level of every unit, and the group of every level when the standard deviations differ between groups
    levels = find_varying_effects_levels(
        units,
        varying_effects,
        regression_name,
        design_of_previous_model === nothing ? nothing : design_of_previous_model.levels,
    )

    #The coefficients of the terms, whose deviations are multiplied by their values for each unit
    coefficients = build_coefficients(
        units,
        varying_effects.terms,
        regression_name,
        description,
        predictor_levels_from_design(design_of_previous_model),
    )

    #The deviations are estimated from these units only when the model is made with them, and not for the sessions of another table
    if design_of_previous_model === nothing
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
    find_varying_effects_levels(units, varying_effects, regression_name,
                                levels_of_previous_model)

Return the levels of `varying_effects`, a [`VaryingEffects`](@ref) of the regression named
`regression_name`, as a `NamedTuple` with the level of every unit in `units`,
`level_of_each_unit`, the number of levels, `n_levels`, the symbol name of each level,
`level_symbol_names`, `groups`, from [`find_groups_of_levels`](@ref), and `new_levels`,
which is `nothing`. The levels are the values of a single column, or the combinations of
the values of several, numbered in the order of their first unit.

For the sessions of another table than the model was made with, `levels_of_previous_model`
has the levels that the varying effects have in the model, for the sessions that it was made
with, which are kept with their groups, and `new_levels` has the levels of the units that
aren't among them, as [`find_levels_among_those_of_previous_model`](@ref) returns them. Used
by [`build_varying_effects_design`](@ref).
"""
function find_varying_effects_levels(
    units::RegressionUnits,
    varying_effects::VaryingEffects,
    regression_name::Symbol,
    levels_of_previous_model,
)
    reader = "$(units.model_name) has varying effects of $regression_name for each value of"
    description = "the varying effects $(varying_effects.name) of $regression_name"

    #The levels of the fit are kept for the sessions of another table, with the group of each, and the levels that the model doesn't have come after them
    if levels_of_previous_model !== nothing
        return find_levels_among_those_of_previous_model(
            units, varying_effects, levels_of_previous_model, reader, description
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

### THE LEVELS FOR THE SESSIONS OF ANOTHER TABLE ###

#A level that the model doesn't have, such as a new participant, has no deviations estimated for it. It is numbered after the levels of the model, and an inference backend samples its deviations as variables of their own, which a chain of the model has no values for: they are then sampled from the distribution of the deviations of the levels, with the standard deviation that each sample has, as for a new level
"""
    find_levels_among_those_of_previous_model(units, varying_effects,
                                              levels_of_previous_model, reader, description)

Return the levels of `varying_effects` for the units in `units`, those of another table than
the model was made with, as [`find_varying_effects_levels`](@ref) returns them, with the
levels that the varying effects have in the model, in `levels_of_previous_model`, kept with
their groups: a unit of one of them has its number, by the symbol name of its level. A level
that the model doesn't have gets a number after those of the model, in the order of its
first unit, and `new_levels` has those levels: how many they are, `n_levels`, their symbol
names, `level_symbol_names`, and their `groups`, from [`find_groups_of_new_levels`](@ref).
Without such levels `new_levels` is `nothing`. A level of the model whose units are in
another group than in the model is an error, from
[`check_groups_of_levels_are_of_previous_model`](@ref). `reader` starts the errors of
reading the columns, and `description` says what is grouped, such as
`"the varying effects participant of learning_rate"`. Used by
[`find_varying_effects_levels`](@ref).
"""
function find_levels_among_those_of_previous_model(
    units::RegressionUnits,
    varying_effects::VaryingEffects,
    levels_of_previous_model::NamedTuple,
    reader::String,
    description::String,
)
    #The level of every unit by its symbol name, which the levels of the model are found by
    symbol_name_of_each_unit = map(
        session_id_to_symbol,
        read_level_of_each_unit(units, varying_effects.columns, reader),
    )

    #A level of the model keeps its number, and the others are numbered after those, in the order of their first unit
    symbol_names_of_previous_model = levels_of_previous_model.level_symbol_names
    new_level_symbol_names = unique(
        filter(!in(symbol_names_of_previous_model), symbol_name_of_each_unit)
    )
    symbol_names = vcat(symbol_names_of_previous_model, new_level_symbol_names)
    level_of_each_unit = map(
        symbol_name -> something(findfirst(==(symbol_name), symbol_names)),
        symbol_name_of_each_unit,
    )

    #A level of the model keeps its group, and a level that the model doesn't have is in one of the model's groups
    check_groups_of_levels_are_of_previous_model(
        units,
        varying_effects.group_by,
        level_of_each_unit,
        levels_of_previous_model,
        description,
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
                levels_of_previous_model,
                new_level_symbol_names,
                description,
            ),
        )
    end
    return (;
        level_of_each_unit,
        n_levels=levels_of_previous_model.n_levels,
        level_symbol_names=symbol_names_of_previous_model,
        groups=levels_of_previous_model.groups,
        new_levels,
    )
end

"""
    check_groups_of_levels_are_of_previous_model(units, group_by, level_of_each_unit,
                                      levels_of_previous_model, description)

Throw an `ArgumentError` if a unit in `units`, the units of another table than the model was
made with, is in another group than its level of varying effects has in the model: its group
by the columns in `group_by` against the group of its level in `levels_of_previous_model`,
the levels that the varying effects have in the model, by their symbol names.
`level_of_each_unit` has the level of every unit, and a unit of a level that the model
doesn't have, whose number is after those of the model's levels, isn't checked.
`description` says what is grouped, such as
`"the varying effects participant of learning_rate"`. Without columns to group by there is
nothing to check. Used by [`find_levels_among_those_of_previous_model`](@ref).
"""
function check_groups_of_levels_are_of_previous_model(
    units::RegressionUnits,
    ::Tuple{},
    level_of_each_unit,
    levels_of_previous_model::NamedTuple,
    description::String,
)
    return nothing
end
function check_groups_of_levels_are_of_previous_model(
    units::RegressionUnits,
    group_by::Tuple{Vararg{Symbol}},
    level_of_each_unit,
    levels_of_previous_model::NamedTuple,
    description::String,
)
    groups_of_previous_model = levels_of_previous_model.groups
    group_of_units = read_level_of_each_unit(
        units, group_by, "$(units.model_name) groups $description by"
    )
    for (group, level) in zip(group_of_units, level_of_each_unit)
        #A level that the model doesn't have has no group in the model
        level > levels_of_previous_model.n_levels && continue
        group_of_previous_model = groups_of_previous_model.group_symbol_names[groups_of_previous_model.group_of_each_level[level]]
        session_id_to_symbol(group) === group_of_previous_model && continue
        throw(
            ArgumentError(
                "$(units.model_name) groups $description by $group_by, and the table has a $(unit_names(units).one) of $(levels_of_previous_model.level_symbol_names[level]) in the group $(session_id_to_symbol(group)), but in the model $(levels_of_previous_model.level_symbol_names[level]) is in the group $group_of_previous_model, as in the table that the model was made with. The standard deviation of the deviations of a level is that of its group, so a level keeps its group.",
            ),
        )
    end
    return nothing
end

"""
    find_groups_of_new_levels(units, group_by, level_of_each_unit, levels_of_previous_model,
                              new_level_symbol_names, description)

Return the groups of the levels of varying effects that the model doesn't have, whose symbol
names are in `new_level_symbol_names`, by the values of the columns in `group_by`, among the
groups that the levels have in the model, in `levels_of_previous_model`: a `NamedTuple` with
the group of each of those levels, `group_of_each_level`, and the number of groups and their
symbol names as the model has them, `n_groups` and `group_symbol_names`. Without columns it
returns `nothing`. `level_of_each_unit` has the level of every unit in `units`, where those
levels are numbered after the levels of the model. A level whose units are in more than one
group is an error, and so is a level in a group that the model doesn't have. `description`
says what is grouped, for the errors, such as
`"the varying effects participant of learning_rate"`. Used by
[`find_levels_among_those_of_previous_model`](@ref).
"""
function find_groups_of_new_levels(
    units::RegressionUnits,
    ::Tuple{},
    level_of_each_unit,
    levels_of_previous_model::NamedTuple,
    new_level_symbol_names,
    description::String,
)
    return nothing
end
function find_groups_of_new_levels(
    units::RegressionUnits,
    group_by::Tuple{Vararg{Symbol}},
    level_of_each_unit,
    levels_of_previous_model::NamedTuple,
    new_level_symbol_names,
    description::String,
)
    groups_of_previous_model = levels_of_previous_model.groups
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
            group_of_units[level_of_each_unit .== levels_of_previous_model.n_levels + index]
        )
        if length(groups_of_level) != 1
            throw(
                ArgumentError(
                    "$(units.model_name) groups $description by $group_by, but the $(unit_names(units).several) of $level_symbol_name are in the groups $(join(groups_of_level, ", ")). The $(unit_names(units).several) of one level of varying effects must all be in one group.",
                ),
            )
        end

        #The group is one of the model's, whose standard deviation the deviations of the level are sampled with
        group = findfirst(
            ==(only(groups_of_level)), groups_of_previous_model.group_symbol_names
        )
        if group === nothing
            throw(
                ArgumentError(
                    "$(units.model_name) groups $description by $group_by, and the table has $level_symbol_name, which the model doesn't have, in the group $(only(groups_of_level)), which isn't among the groups of the model: $(join(groups_of_previous_model.group_symbol_names, ", ")), those of the table that the model was made with. The deviations of a level that the model doesn't have are sampled with the standard deviation of its group, and the model has none for another group.",
                ),
            )
        end
        return group
    end
    return (;
        group_of_each_level,
        n_groups=groups_of_previous_model.n_groups,
        group_symbol_names=groups_of_previous_model.group_symbol_names,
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
        @info "The table has $(new_levels.n_levels) level$(new_levels.n_levels == 1 ? "" : "s") of the varying effects $name that the model doesn't have: $level_names. Nothing was estimated for a level that the model doesn't have, so its deviations are sampled for it from the distribution of the deviations of the levels, with the standard deviations that each sample has, as for a new level."
    end
    return nothing
end
