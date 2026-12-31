### THE DESIGN OF A REGRESSION: ITS COEFFICIENTS AND THEIR VALUES FOR EVERY UNIT ###

"""
    build_regression_design(units, regression, regression_name,
                            design_of_previous_model=nothing)

Return the design of the regression named `regression_name` for the units in `units`, which
each have a row of the design: the sessions, for the regression of a parameter, as
[`SessionsAsUnits`](@ref) has them, or the timesteps of the sessions, for a regression of
data, as [`TimestepsAsUnits`](@ref) has them. It is what
[`HierarchicalRegressionParameters`](@ref) keeps in its field `designs`: the prior and the
values of each coefficient of the intercept, the predictors and the interactions, from
[`build_coefficients`](@ref), and the design of the varying effects of each column, from
[`build_varying_effects_design`](@ref).

For the sessions of a new table, `design_of_previous_model` is the design that the
regression has in the model, for the sessions that it was made with. The design then keeps
the levels of its categorical predictors, with their reference levels, and the levels and
the groups of its varying effects, so that it has the same coefficients and deviations: the
units can have fewer of them, in any order. A level of a categorical predictor or a group
that `design_of_previous_model` doesn't have is an error, and a level of varying effects
that it doesn't have comes after its levels, as
[`find_levels_among_those_of_previous_model`](@ref) describes. Used by
[`prepare_regressions`](@ref) and [`prepare_regressions_of_measurements`](@ref).
"""
function build_regression_design(
    units::RegressionUnits,
    regression::Regression,
    regression_name::Symbol,
    design_of_previous_model=nothing,
)

    #The coefficients of the intercept, the predictors and the interactions, with the values that each is multiplied by
    non_varying_terms = select_terms(term -> !(term isa VaryingEffects), regression.terms)
    coefficients = build_coefficients(
        units,
        non_varying_terms,
        regression_name,
        "the regression of $regression_name",
        predictor_levels_from_design(design_of_previous_model),
    )

    #The level of every unit for the varying effects of each column, and the values that their deviations are multiplied by
    varying_effects = select_terms(term -> term isa VaryingEffects, regression.terms)
    names_of_varying_effects = keys(varying_effects)
    varying_effects_designs = NamedTuple{names_of_varying_effects}(
        map(names_of_varying_effects) do name
            design_of_previous_model_of_column = if design_of_previous_model === nothing
                nothing
            else
                getproperty(design_of_previous_model.varying_effects, name)
            end
            return build_varying_effects_design(
                units,
                getproperty(varying_effects, name),
                regression_name,
                design_of_previous_model_of_column,
            )
        end,
    )

    return (;
        coefficient_priors=coefficients.priors,
        design_columns=coefficients.columns,
        reference_levels=coefficients.reference_levels,
        levels_of_predictors=coefficients.levels_of_predictors,
        varying_effects=varying_effects_designs,
    )
end

"""
    select_terms(predicate, terms)

Return the terms in `terms`, a `NamedTuple` with each term under its name, for which
`predicate` is `true`, in a `NamedTuple` of the same form. Used by
[`build_regression_design`](@ref).
"""
function select_terms(predicate, terms::NamedTuple)
    names = Tuple(name for (name, term) in pairs(terms) if predicate(term))
    return NamedTuple{names}(map(name -> getproperty(terms, name), names))
end

#A design built for the sessions of a new table keeps the levels and the reference levels that the fit found for its categorical predictors, so that the coefficients of the levels are those of the fit, whichever levels that table has and in whichever order
"""
    predictor_levels_from_design(design_of_previous_model)

Return what a design keeps of `design_of_previous_model`, the design of a regression or of
its varying effects for the sessions that the model was made with, for its categorical
predictors: their levels, `levels_of_predictors`, and their `reference_levels`, in a
`NamedTuple`, or `nothing` when `design_of_previous_model` is `nothing`, for the design of
those sessions themselves. Used by [`build_regression_design`](@ref) and
[`build_varying_effects_design`](@ref).
"""
predictor_levels_from_design(::Nothing) = nothing
function predictor_levels_from_design(design_of_previous_model::NamedTuple)
    return (;
        levels_of_predictors=design_of_previous_model.levels_of_predictors,
        reference_levels=design_of_previous_model.reference_levels,
    )
end

"""
    predictor_levels_of_term(predictor_levels_of_previous_model, name, term)

Return what `term`, a term named `name`, keeps of `predictor_levels_of_previous_model`, the
levels and the reference levels of the fit from [`predictor_levels_from_design`](@ref): for
a [`CategoricalPredictor`](@ref) its `levels` and its `reference_level`, for an
[`Interaction`](@ref) those of the categorical predictors that it was given themselves,
under their names, and `nothing` for any other term, and when
`predictor_levels_of_previous_model` is `nothing`. Used by [`build_coefficients`](@ref) and
[`columns_of_interaction_predictor`](@ref).
"""
predictor_levels_of_term(::Nothing, ::Symbol, term) = nothing
function predictor_levels_of_term(
    predictor_levels_of_previous_model::NamedTuple, ::Symbol, term
)
    return nothing
end
function predictor_levels_of_term(
    predictor_levels_of_previous_model::NamedTuple, name::Symbol, ::CategoricalPredictor
)
    return (;
        levels=getproperty(predictor_levels_of_previous_model.levels_of_predictors, name),
        reference_level=getproperty(
            predictor_levels_of_previous_model.reference_levels, name
        ),
    )
end
function predictor_levels_of_term(
    predictor_levels_of_previous_model::NamedTuple, name::Symbol, ::Interaction
)
    return (;
        levels_of_predictors=get(
            predictor_levels_of_previous_model.levels_of_predictors, name, (;)
        ),
        reference_levels=get(
            predictor_levels_of_previous_model.reference_levels, name, (;)
        ),
    )
end

"""
    build_coefficients(units, terms, regression_name, description,
                       predictor_levels_of_previous_model)

Return the coefficients of `terms`, a `NamedTuple` with an intercept, predictors and
interactions of `description`, such as `"the regression of learning_rate"`, for the units in
`units`, as a `NamedTuple` with the prior of each coefficient, `priors`, and the values it
is multiplied by for every unit, `columns`, both under the name of the coefficient and in
the order of the terms, and with the reference level of each categorical predictor,
`reference_levels`, and its levels in their order, `levels_of_predictors`, under the names
of the predictors, and those of the categorical predictors that an interaction was given
themselves in a `NamedTuple` under the name of the interaction. The coefficients of each
term come from [`build_term_columns`](@ref) and [`build_interaction_columns`](@ref), and
must have names of their own. For the sessions of a new table,
`predictor_levels_of_previous_model` has the levels and the reference levels of the fit,
from [`predictor_levels_from_design`](@ref), which the categorical predictors keep. Used by
[`build_regression_design`](@ref) and [`build_varying_effects_design`](@ref).
"""
function build_coefficients(
    units::RegressionUnits,
    terms::NamedTuple,
    regression_name::Symbol,
    description::String,
    predictor_levels_of_previous_model,
)

    #The intercept and the predictors first, since an interaction multiplies the columns of predictors
    coefficients_of_predictors = Dict{Symbol,Any}()
    for (name, term) in pairs(terms)
        term isa Interaction && continue
        coefficients_of_predictors[name] = build_term_columns(
            units,
            term,
            regression_name,
            predictor_levels_of_term(predictor_levels_of_previous_model, name, term),
        )
    end

    #Then every term's coefficients in the order of the terms, each with the prior of its term
    coefficient_names = Symbol[]
    coefficient_priors = Any[]
    coefficient_columns = Any[]
    reference_levels = Pair{Symbol,Any}[]
    levels_of_predictors = Pair{Symbol,Any}[]
    for (name, term) in pairs(terms)
        coefficients_of_term = if term isa Interaction
            build_interaction_columns(
                units,
                term,
                coefficients_of_predictors,
                regression_name,
                description,
                predictor_levels_of_term(predictor_levels_of_previous_model, name, term),
            )
        else
            coefficients_of_predictors[name]
        end
        append!(coefficient_names, coefficients_of_term.names)
        append!(coefficient_columns, coefficients_of_term.columns)
        append!(coefficient_priors, fill(term.prior, length(coefficients_of_term.names)))
        if term isa CategoricalPredictor
            push!(reference_levels, name => coefficients_of_term.reference_level)
            push!(levels_of_predictors, name => coefficients_of_term.levels)
        elseif term isa Interaction && !isempty(coefficients_of_term.reference_levels)
            push!(reference_levels, name => coefficients_of_term.reference_levels)
            push!(levels_of_predictors, name => coefficients_of_term.levels_of_predictors)
        end
    end

    #Every coefficient needs a name of its own, which it is named by
    check_unique_coefficient_names(coefficient_names, description)
    names = Tuple(coefficient_names)
    return (;
        priors=NamedTuple{names}(Tuple(coefficient_priors)),
        columns=NamedTuple{names}(Tuple(coefficient_columns)),
        reference_levels=(; reference_levels...),
        levels_of_predictors=(; levels_of_predictors...),
    )
end

"""
    check_unique_coefficient_names(coefficient_names, description)

Throw an informative error if two coefficients in `coefficient_names`, the names of the
coefficients of `description`, such as `"the regression of learning_rate"`, are the same.
Used by [`build_coefficients`](@ref).
"""
function check_unique_coefficient_names(coefficient_names, description::String)
    allunique(coefficient_names) && return nothing
    repeated_names = unique(
        name for name in coefficient_names if count(==(name), coefficient_names) > 1
    )
    return throw(
        ArgumentError(
            "The coefficients of $description must each have a name of their own, but more than one is named $(join(repeated_names, ", ")). The coefficient of a level of a categorical predictor is named after the predictor and the level, as in diagnosis_clinical.",
        ),
    )
end

"""
    build_term_columns(units, term, regression_name, predictor_in_fit)

Return the coefficients of `term`, an [`Intercept`](@ref) or a predictor in the regression
named `regression_name`, for the units in `units`, as a `NamedTuple` with the name of each
coefficient, `names`, and the values it is multiplied by for every unit, `columns`: 1 for
the intercept, the values of a continuous predictor, and the columns of the levels of a
categorical predictor, from [`build_coding_columns`](@ref), with its `reference_level` and
its `levels`. For the sessions of a new table, `predictor_in_fit` has the levels and the
reference level that a categorical predictor keeps, from [`predictor_levels_of_term`](@ref).
Used by [`build_coefficients`](@ref).
"""
function build_term_columns(
    units::RegressionUnits, term::Intercept, regression_name::Symbol, predictor_in_fit
)
    return (; names=[term.name], columns=[ones(n_units(units))])
end
function build_term_columns(
    units::RegressionUnits,
    term::ContinuousPredictor,
    regression_name::Symbol,
    predictor_in_fit,
)
    values = read_predictor_values(units, term, regression_name)
    return (; names=[term.name], columns=[values])
end
function build_term_columns(
    units::RegressionUnits,
    term::CategoricalPredictor,
    regression_name::Symbol,
    predictor_in_fit,
)
    return build_coding_columns(units, term, regression_name, predictor_in_fit)
end

"""
    read_predictor_values(units, predictor, regression_name)

Return the value of `predictor`, a [`ContinuousPredictor`](@ref), for every unit in `units`,
as a vector of `Float64`, for the regression named `regression_name`: the values of its
column, or what its function makes of the values of its columns, after they went through
the predictor's preprocessing, with [`preprocess_column`](@ref). A value that isn't a number
is an error. A predictor with a column that the sessions give has its values when the model
runs: it is returned as a [`FunctionOfColumns`](@ref) of its columns with its
preprocessing. Used by [`build_term_columns`](@ref).
"""
function read_predictor_values(
    units::RegressionUnits, predictor::ContinuousPredictor, regression_name::Symbol
)
    columns = predictor.columns
    reader = "$(units.model_name) predicts $regression_name from"

    #Each column as the sessions give it when the model runs, or with its values in the table
    read_columns = map(columns) do column
        from_sessions = column_from_sessions(units, column, reader)
        from_sessions === nothing || return from_sessions
        return read_one_value_of_each_unit(units, column, reader)
    end

    #A predictor that the sessions give has its values when the model runs, which its preprocessing makes its column of, with the values of its columns as they are
    if any(column -> column isa ColumnFromSessions, read_columns)
        return FunctionOfColumns(read_columns, predictor.preprocessing, predictor.name)
    end
    values = preprocess_column(units, predictor, read_columns, regression_name)
    for value in values
        if !(value isa Real)
            throw(
                ArgumentError(
                    "$(units.model_name) predicts $regression_name from $(describe_columns(columns)) as a continuous predictor, but it has the value $(repr(value))$(describe_preprocessed(predictor)), which isn't a number. Give it as a CategoricalPredictor instead.",
                ),
            )
        end
    end
    return Float64[value for value in values]
end

"""
    preprocess_column(units, predictor, column, regression_name)

Return what the preprocessing of `predictor`, a [`ContinuousPredictor`](@ref) or a
[`CategoricalPredictor`](@ref) in the regression named `regression_name`, makes of `column`,
a vector with its value or its level for every unit in `units`, or, for a continuous
predictor, of its columns in a tuple, with a vector for each. It is an error when the
function doesn't return a vector with an element for each unit. Used by
[`read_predictor_values`](@ref) and [`build_coding_columns`](@ref).
"""
function preprocess_column(
    units::RegressionUnits,
    predictor::Union{ContinuousPredictor,CategoricalPredictor},
    column::AbstractVector,
    regression_name::Symbol,
)
    return preprocess_column(units, predictor, (column,), regression_name)
end
function preprocess_column(
    units::RegressionUnits,
    predictor::Union{ContinuousPredictor,CategoricalPredictor},
    columns::Tuple{AbstractVector,Vararg{AbstractVector}},
    regression_name::Symbol,
)
    preprocessed = predictor.preprocessing(columns...)
    n_values = length(first(columns))
    if !(preprocessed isa AbstractVector) || length(preprocessed) != n_values
        taken = if length(columns) == 1
            "a vector with the value of each of the $n_values $(unit_names(units).several)"
        else
            "$(length(columns)) vectors, one for each column, with the value of each of the $n_values $(unit_names(units).several)"
        end
        throw(
            ArgumentError(
                "The preprocessing of the predictor $(predictor.name) of $regression_name takes $taken and must return a vector with one for each of them, but it returned $(summary(preprocessed)).",
            ),
        )
    end
    return preprocessed
end

"""
    describe_preprocessed(predictor)

Return `" after its preprocessing"` for a predictor with a preprocessing of its own, and an
empty string for one without, for the errors about the values of its column. Used by
[`read_predictor_values`](@ref) and [`build_coding_columns`](@ref).
"""
function describe_preprocessed(predictor::Union{ContinuousPredictor,CategoricalPredictor})
    return predictor.preprocessing === identity ? "" : " after its preprocessing"
end

"""
    build_coding_columns(units, predictor, regression_name, predictor_in_fit)

Return the coefficients of `predictor`, a [`CategoricalPredictor`](@ref) in the regression
named `regression_name`, for the units in `units`, in a `NamedTuple` with `names`,
`columns`, `reference_level` and `levels`: for each level other than the reference level, or
for every level with the coding `:full_dummy`, in the order of the levels, the name of its
coefficient, from [`coefficient_name_of_level`](@ref), and a vector with 1 for the units of
that level and 0 for the others, and every level in that order. The levels are those that
the predictor was given, among which the level of every unit must be, as
[`check_units_have_given_levels`](@ref) checks, with a warning from
[`warn_of_levels_without_units`](@ref) for a level that no unit has, or the values of the
columns in the order of their first unit: the values of a single column, or the
`NamedTuple`s of the values of several, after they went through the predictor's
preprocessing, with [`preprocess_column`](@ref). With the coding `:effects`, the units of
the reference level have -1 in every column. The reference level is the predictor's, or the
first level, and `nothing` with the coding `:full_dummy`. With one level only, it warns that
the predictor has no coefficient, or with the coding `:full_dummy` one that can't be told
apart from an intercept. A reference level that isn't one of the levels is an error, which
lists them.

For the sessions of a new table, `predictor_in_fit` has the `levels` and the
`reference_level` that the predictor has in the model, for the sessions that it was made
with. They are kept, so that the coefficients are those of the fit: the units can have fewer
levels, also one only, in any order, and a level that isn't among them is an error.

A predictor with a column that the sessions give when the model runs, a state, an
observation, an action or a parameter of the cognitive model, or a state or a parameter of
the environment model, has the coefficients that [`coding_columns_from_sessions`](@ref)
returns. Used by [`build_term_columns`](@ref).
"""
function build_coding_columns(
    units::RegressionUnits,
    predictor::CategoricalPredictor,
    regression_name::Symbol,
    predictor_in_fit,
)
    columns = predictor.columns
    reader = "$(units.model_name) predicts $regression_name from"

    #A predictor with a column that the sessions give has its values when the model runs, and its levels as they are given or from the cognitive model
    from_sessions = map(column -> column_from_sessions(units, column, reader), columns)
    if any(!isnothing, from_sessions)
        return coding_columns_from_sessions(
            units, predictor, from_sessions, regression_name, predictor_in_fit
        )
    end
    level_of_each_unit = preprocess_column(
        units, predictor, read_level_of_each_unit(units, columns, reader), regression_name
    )

    #The levels and the reference level of the fit are kept for the sessions of a new table, which must have no level beside them
    if predictor_in_fit !== nothing
        check_levels_are_of_previous_model(
            units, level_of_each_unit, predictor_in_fit.levels, predictor, regression_name
        )
        return coding_columns_of_levels(
            predictor,
            level_of_each_unit,
            predictor_in_fit.levels,
            predictor_in_fit.reference_level,
        )
    end

    #The levels are those that are given, among which the level of every unit must be, or the values of the columns, in the order of their first unit
    levels = if predictor.levels === nothing
        unique(level_of_each_unit)
    else
        check_units_have_given_levels(units, level_of_each_unit, predictor, regression_name)
        collect(predictor.levels)
    end

    #With one level there is no difference between levels to estimate. The model can still be fitted, so it is a warning that says what the predictor then is
    if length(levels) < 2
        @warn "$(units.model_name) predicts $regression_name from $(describe_columns(columns)) as a categorical predictor, but every $(unit_names(units).one) has the value $(repr(only(levels)))$(describe_preprocessed(predictor)), so $(consequence_of_one_level(units, predictor))."
    end

    #Every level has a coefficient with the coding full_dummy, and otherwise every level but the reference level, which is the one that is given or the first level
    reference_level = reference_level_of(predictor, levels)

    #A reference level that no unit has can't be what the other levels are compared with. Another level as the reference would change what the coefficients mean, so it is an error, which lists the levels to choose from, as for a misspelled level
    if reference_level !== nothing && !any(isequal(reference_level), levels)
        throw(
            ArgumentError(
                "The reference level of the categorical predictor $(predictor.name) of $regression_name is $(repr(reference_level)), which isn't a value of $(describe_columns(columns))$(describe_preprocessed(predictor)). Its values are $levels: give one of them as reference_level.",
            ),
        )
    end

    #A given level that no unit has keeps its coefficient, so that the predictor has the same coefficients in every table that it is given, such as the parts of the data that are fitted apart, and a warning says that the data say nothing about it
    if predictor.levels !== nothing
        warn_of_levels_without_units(
            units, level_of_each_unit, predictor, regression_name, reference_level
        )
    end
    return coding_columns_of_levels(predictor, level_of_each_unit, levels, reference_level)
end

"""
    check_units_have_given_levels(units, level_of_each_unit, predictor, regression_name)

Throw an `ArgumentError` if a level in `level_of_each_unit`, the level of every unit in
`units` for `predictor`, a [`CategoricalPredictor`](@ref) in the regression named
`regression_name` that was given its levels, isn't among them. Used by
[`build_coding_columns`](@ref).
"""
function check_units_have_given_levels(
    units::RegressionUnits,
    level_of_each_unit::AbstractVector,
    predictor::CategoricalPredictor,
    regression_name::Symbol,
)
    given_levels = predictor.levels
    for (unit, level) in enumerate(level_of_each_unit)
        any(isequal(level), given_levels) && continue
        throw(
            ArgumentError(
                "The categorical predictor $(predictor.name) of $regression_name was given the levels $given_levels, but $(describe_unit(units, unit)) has the value $(repr(level)) in $(describe_columns(predictor.columns))$(describe_preprocessed(predictor)), which isn't one of them. Give every level that the predictor has in its levels.",
            ),
        )
    end

    return nothing
end

"""
    warn_of_levels_without_units(units, level_of_each_unit, predictor, regression_name,
                                 reference_level)

Warn when a level that `predictor`, a [`CategoricalPredictor`](@ref) in the regression named
`regression_name`, was given is the level of no unit in `units`, whose levels are in
`level_of_each_unit`: the warning names those levels, and says that the coefficient of each,
if it has one, is informed only by its prior, and that the intercept is informed only by the
priors as well when one of them is `reference_level` or the coding is `:effects`. Used by
[`build_coding_columns`](@ref).
"""
function warn_of_levels_without_units(
    units::RegressionUnits,
    level_of_each_unit::AbstractVector,
    predictor::CategoricalPredictor,
    regression_name::Symbol,
    reference_level,
)
    without_units = filter(
        level -> !any(isequal(level), level_of_each_unit), collect(predictor.levels)
    )
    isempty(without_units) && return nothing
    message = "The categorical predictor $(predictor.name) of $regression_name was given the levels $(predictor.levels), but no $(unit_names(units).one) has $(join(map(repr, without_units), ", ", " or ")) in $(describe_columns(predictor.columns))$(describe_preprocessed(predictor))"

    #The levels with a coefficient of their own, which only its prior informs: every level but the reference level, which has none
    with_coefficients = filter(level -> !isequal(level, reference_level), without_units)
    message *= if isempty(with_coefficients)
        "."
    elseif length(with_coefficients) == 1
        ", so the data say nothing about the coefficient of $(repr(only(with_coefficients))), which only its prior informs."
    else
        ", so the data say nothing about the coefficients of $(join(map(repr, with_coefficients), ", ", " and ")), which only their priors inform."
    end

    #The intercept is the mean of every level with the coding effects, and that of the reference level otherwise, so the data inform it only together with the coefficients when a level that it depends on has no unit
    if predictor.coding === :effects
        message *= " With the coding :effects, the intercept is the mean of every level, so the data don't determine it: they inform it only together with the coefficients, the priors decide the rest, and the posterior is harder to sample."
    elseif reference_level !== nothing && any(isequal(reference_level), without_units)
        message *= " $(repr(reference_level)) is the reference level, so the data don't determine the intercept: they inform it only together with each coefficient, the priors decide the rest, and the posterior is harder to sample. A reference level that the $(unit_names(units).several) have, given as reference_level, avoids that."
    end
    @warn message
    return nothing
end

"""
    check_levels_are_of_previous_model(units, level_of_each_unit, levels_in_fit, predictor,
                            regression_name)

Throw an `ArgumentError` if a level in `level_of_each_unit`, the level of every unit in
`units`, the units of a new table, for `predictor`, a [`CategoricalPredictor`](@ref) in the
regression named `regression_name`, isn't among `levels_in_fit`, the levels that the
predictor has in the model. Used by [`build_coding_columns`](@ref).
"""
function check_levels_are_of_previous_model(
    units::RegressionUnits,
    level_of_each_unit::AbstractVector,
    levels_in_fit::AbstractVector,
    predictor::CategoricalPredictor,
    regression_name::Symbol,
)
    for level in level_of_each_unit
        any(isequal(level), levels_in_fit) && continue
        throw(
            ArgumentError(
                "The table has the value $(repr(level)) in $(describe_columns(predictor.columns))$(describe_preprocessed(predictor)), which isn't a level of the categorical predictor $(predictor.name) of $regression_name in the model. Its levels are $levels_in_fit, those of the table that the model was made with, and each has the coefficient that was estimated for it, so a $(unit_names(units).one) of another level has none.",
            ),
        )
    end
    return nothing
end

"""
    coding_columns_of_levels(predictor, level_of_each_unit, levels, reference_level)

Return the coefficients of `predictor`, a [`CategoricalPredictor`](@ref), for units with the
levels in `level_of_each_unit`, as [`build_coding_columns`](@ref) returns them: for each of
`levels` other than `reference_level`, or for every one when it is `nothing`, the name of
its coefficient and its column, with `reference_level` and `levels`. Used by
[`build_coding_columns`](@ref).
"""
function coding_columns_of_levels(
    predictor::CategoricalPredictor,
    level_of_each_unit::AbstractVector,
    levels::AbstractVector,
    reference_level,
)
    levels_with_coefficients = levels_with_a_coefficient(levels, reference_level)

    #Each of these levels has a column with 1 for its units, and with -1 for the units of the reference level with effects coding, so that the coefficients sum to zero
    value_of_reference_level = coding_of_reference_level(predictor)
    coding_columns = map(levels_with_coefficients) do level
        return map(level_of_each_unit) do level_of_unit
            return coding_value(
                level_of_unit, level, reference_level, value_of_reference_level
            )
        end
    end

    names = map(
        level -> coefficient_name_of_level(predictor, level), levels_with_coefficients
    )
    return (; names, columns=coding_columns, reference_level, levels)
end

#A level of one column is named after the predictor and its value, and a level of several columns by its symbol name, which has the names of the columns
"""
    coefficient_name_of_level(predictor, level)

Return the name of the coefficient of `level`, a level of `predictor`, a
[`CategoricalPredictor`](@ref): for a predictor of one column, the name of the predictor and
the symbol name of the level, made as [`session_id_to_symbol`](@ref) makes that of a
session, as in `diagnosis_clinical`, and for a predictor of several columns, the symbol name
of the level alone, as in `diagnosis_clinical__site_2` for the `NamedTuple` of the values of
the columns `diagnosis` and `site`. Used by [`coding_columns_of_levels`](@ref) and
[`coding_columns_from_sessions`](@ref).
"""
function coefficient_name_of_level(predictor::CategoricalPredictor, level)
    length(predictor.columns) == 1 || return session_id_to_symbol(level)
    return Symbol(predictor.name, "_", session_id_to_symbol(level))
end

"""
    consequence_of_one_level(units, predictor)

Return what follows for `predictor`, a [`CategoricalPredictor`](@ref) of a regression with
the units in `units`, from having one level only, as text for the warnings: no coefficient,
or with the coding `:full_dummy` one that can't be told apart from an intercept. Used by
[`build_coding_columns`](@ref) and [`coding_columns_from_sessions`](@ref).
"""
function consequence_of_one_level(units::RegressionUnits, predictor::CategoricalPredictor)
    if predictor.coding === :full_dummy
        return "its one coefficient is the same in every $(unit_names(units).one), and can't be told apart from an intercept if the regression has one"
    end
    return "there is no difference between levels to estimate, and the predictor has no coefficient"
end

"""
    reference_level_of(predictor, levels)

Return the reference level of `predictor`, a [`CategoricalPredictor`](@ref) with the levels
`levels`, in their order: `nothing` with the coding `:full_dummy`, where every level has a
coefficient, and otherwise the one that the predictor was given, or the first level. Used by
[`build_coding_columns`](@ref) and [`coding_columns_from_sessions`](@ref).
"""
function reference_level_of(predictor::CategoricalPredictor, levels)
    predictor.coding === :full_dummy && return nothing
    predictor.reference_level === nothing && return first(levels)
    return predictor.reference_level
end

"""
    levels_with_a_coefficient(levels, reference_level)

Return the levels among `levels` that have a coefficient: every one but `reference_level`,
or every one when it is `nothing`. Used by [`coding_columns_of_levels`](@ref) and
[`coding_columns_from_sessions`](@ref).
"""
function levels_with_a_coefficient(levels, reference_level)
    reference_level === nothing && return levels
    return filter(!isequal(reference_level), levels)
end

"""
    coding_of_reference_level(predictor)
    coding_value(level_of_unit, level, reference_level, value_of_reference_level)

Return what the columns of `predictor`, a [`CategoricalPredictor`](@ref), have for a unit of
the reference level, -1 with the coding `:effects` and 0 otherwise, and what the column of
the coefficient of `level` has for a unit whose level is `level_of_unit`: 1 for `level`,
`value_of_reference_level` for `reference_level`, which is `nothing` when every level has a
coefficient, and 0 for any other. Used by [`coding_columns_of_levels`](@ref),
[`coding_columns_from_sessions`](@ref) and [`CodingOfLevel`](@ref).
"""
function coding_of_reference_level(predictor::CategoricalPredictor)
    return predictor.coding === :effects ? -1.0 : 0.0
end
function coding_value(level_of_unit, level, reference_level, value_of_reference_level)
    isequal(level_of_unit, level) && return 1.0
    if reference_level !== nothing && isequal(level_of_unit, reference_level)
        return value_of_reference_level
    end
    return 0.0
end

"""
    coding_columns_from_sessions(units, predictor, from_sessions, regression_name,
                                   predictor_in_fit)

Return the coefficients of `predictor`, a [`CategoricalPredictor`](@ref) in the regression
named `regression_name` with a column that the sessions of `units` give when the model runs,
as [`build_coding_columns`](@ref) returns those of the columns of the table. `from_sessions`
has a [`ColumnFromSessions`](@ref) for each column that the sessions give, and `nothing` for
each column of the table. Its levels are those that the predictor was given, in their order,
or the possible values that the model of its column gives it, from
[`levels_from_domain`](@ref), and the first is the reference level unless the predictor has
one. A predictor with a preprocessing, or of several columns, needs its levels, since its
values are only known when the model runs, and the levels given to a predictor of a column
whose possible values its model gives must be those, as
[`check_given_levels_are_possible_values`](@ref) checks. Each coefficient has a column that
a [`CodingOfLevel`](@ref) makes of the values of the predictor's columns when the model
runs, as the function of a [`FunctionOfColumns`](@ref). A state, an observation or an action
in a regression with a row for each session, where it is a vector over the timesteps, is an
error. For the sessions of a new table, `predictor_in_fit` has the `levels` and the
`reference_level` of the model. Used by [`build_coding_columns`](@ref).
"""
function coding_columns_from_sessions(
    units::RegressionUnits,
    predictor::CategoricalPredictor,
    from_sessions::Tuple,
    regression_name::Symbol,
    predictor_in_fit,
)
    reader = "$(units.model_name) predicts $regression_name from"
    columns = predictor.columns

    #In a regression with a row for each session, what the sessions give a categorical predictor is a parameter, which has one value in a session
    for (column, given_by_sessions) in zip(columns, from_sessions)
        given_by_sessions === nothing && continue
        kind = given_by_sessions.kind
        if units isa SessionsAsUnits && !is_parameter_kind(kind)
            throw(
                ArgumentError(
                    "$reader $column as a categorical predictor, but $column is $(describe_kind_of_model(kind)), which has a value on every timestep of a session, where the regression has a row for each session. A categorical predictor that the sessions give is a parameter in such a regression.",
                ),
            )
        end
    end

    #Whether the levels are the possible values that the environment model gives, for the error about a value that isn't one of them
    levels_of_environment = false
    if predictor_in_fit !== nothing
        #The levels and the reference level of the model are kept for the sessions of a new table
        levels = predictor_in_fit.levels
        reference_level = predictor_in_fit.reference_level
    elseif predictor.levels !== nothing
        #Levels that are given are the levels, and the first is the reference level unless another is given
        check_given_levels_are_possible_values(
            units, predictor, from_sessions, regression_name
        )
        levels = collect(predictor.levels)
        if length(levels) < 2
            @warn "$reader $(join(columns, ", ", " and ")) as a categorical predictor with the one level $(repr(only(levels))), so $(consequence_of_one_level(units, predictor))."
        end
        reference_level = reference_level_of(predictor, levels)
    else
        #Otherwise they are the possible values that the model of the column gives it, which a preprocessing makes other levels of, and which leave the levels of several columns open
        column, given_by_sessions = first(
            (column, given_by_sessions) for
            (column, given_by_sessions) in zip(columns, from_sessions) if
            given_by_sessions !== nothing
        )
        kind = given_by_sessions.kind
        if length(columns) > 1
            throw(
                ArgumentError(
                    "$reader $(join(columns, ", ", " and ")) as a categorical predictor, but $column is $(describe_kind_of_model(kind)), whose values are only known when the model runs, so the levels of the predictor aren't known when the model is made. Give them as levels: a tuple of the NamedTuples of the values of the columns that the predictor can have, or of the values that its preprocessing can return.",
                ),
            )
        end
        if predictor.preprocessing !== identity
            throw(
                ArgumentError(
                    "$reader $column as a categorical predictor with a preprocessing, but $column is $(describe_kind_of_model(kind)), whose values are only known when the model runs, so the levels that the preprocessing makes of them aren't known when the model is made. Give them as levels: a tuple of the values that the preprocessing can return, such as levels = (\"low\", \"high\").",
                ),
            )
        end
        levels = levels_from_domain(units, kind, column, reader)
        levels_of_environment = kind isa OfEnvironment
        if length(levels) < 2
            @warn "$reader $column as a categorical predictor, but $(describe_model_of_kind(kind)) gives it one possible value, $(repr(only(levels))), so $(consequence_of_one_level(units, predictor))."
        end
        reference_level = reference_level_of(predictor, levels)
        if reference_level !== nothing && !any(isequal(reference_level), levels)
            throw(
                ArgumentError(
                    "The reference level of the categorical predictor $(predictor.name) of $regression_name is $(repr(reference_level)), which isn't one of the possible values that $(describe_model_of_kind(kind)) gives $column. Its possible values are $levels: give one of them as reference_level.",
                ),
            )
        end
    end

    #A predictor of several columns reads those of the table beside those that the sessions give
    parts = map(columns, from_sessions) do column, given_by_sessions
        given_by_sessions === nothing || return given_by_sessions
        return read_one_value_of_each_unit(units, column, reader)
    end

    #Each level other than the reference level has a column, which is made of the values of the sessions when the model runs
    levels_with_coefficients = levels_with_a_coefficient(levels, reference_level)
    value_of_reference_level = coding_of_reference_level(predictor)
    every_level = Tuple(levels)
    levels_are_given = predictor.levels !== nothing
    coding_columns = map(enumerate(levels_with_coefficients)) do (index, level)

        #The column of the first coefficient checks the values of the sessions for all of them
        coding = CodingOfLevel(
            length(columns) == 1 ? nothing : columns,
            predictor.name,
            level,
            reference_level,
            value_of_reference_level,
            every_level,
            index == 1,
            levels_are_given,
            levels_of_environment,
            predictor.preprocessing,
        )
        return FunctionOfColumns(parts, coding, coefficient_name_of_level(predictor, level))
    end
    names = map(
        level -> coefficient_name_of_level(predictor, level), levels_with_coefficients
    )
    return (; names, columns=coding_columns, reference_level, levels)
end

"""
    check_given_levels_are_possible_values(units, predictor, from_sessions,
                                           regression_name)

Throw an `ArgumentError` if the levels given to `predictor`, a
[`CategoricalPredictor`](@ref) in the regression named `regression_name`, of one column that
the sessions of `units` give when the model runs, as the [`ColumnFromSessions`](@ref) in
`from_sessions` says, aren't the possible values that the model of the column gives it, the
cognitive model or the environment model, in any order. A predictor with a preprocessing or
of several columns, and a column without possible values, pass. Used by
[`coding_columns_from_sessions`](@ref).
"""
function check_given_levels_are_possible_values(
    units::RegressionUnits,
    predictor::CategoricalPredictor,
    from_sessions::Tuple,
    regression_name::Symbol,
)
    length(from_sessions) == 1 && predictor.preprocessing === identity || return nothing
    column = only(predictor.columns)
    kind = only(from_sessions).kind
    model = model_of_kind(kind, first(units.sessions_info.sessions))
    domain = get(domains_of_kind(kind, model), name_in_model(kind, column), nothing)
    (domain === nothing || domain.possible_values === nothing) && return nothing

    #The levels are then the possible values, which they can put in another order
    possible_values = Tuple(domain.possible_values)
    given_levels = predictor.levels
    is_possible_value(level) = any(isequal(level), possible_values)
    is_given_level(value) = any(isequal(value), given_levels)
    all(is_possible_value, given_levels) &&
        all(is_given_level, possible_values) &&
        return nothing
    return throw(
        ArgumentError(
            "The categorical predictor $(predictor.name) of $regression_name was given the levels $given_levels, but $(describe_model_of_kind(kind)) gives $column, $(describe_kind_with_article(kind)), the possible values $possible_values, which are the values that it can have. Give those as its levels, in any order.",
        ),
    )
end

"""
    build_interaction_columns(units, interaction, coefficients_of_predictors,
                              regression_name, description,
                              predictor_levels_of_previous_model)

Return the coefficients of `interaction`, an [`Interaction`](@ref) of `description`, such as
`"the regression of learning_rate"`, as [`build_term_columns`](@ref) returns those of a
predictor: one for each combination of one coefficient of each of its predictors, named
after the coefficients it multiplies joined by `_by_`, with the product of their columns.
The coefficients of each predictor come from [`columns_of_interaction_predictor`](@ref). The
combinations are in the order of the coefficients of the first predictor, then of the
second, and so on. The reference levels of the categorical predictors that the interaction
was given themselves are returned as `reference_levels`, and their levels as
`levels_of_predictors`, under their names. A column that is zero for every unit is an error,
since no unit informs its coefficient. For the sessions of a new table,
`predictor_levels_of_previous_model` has the levels and the reference levels that those
predictors keep, from [`predictor_levels_of_term`](@ref), and a column that is zero for
every unit is fine, since its coefficient was estimated from the sessions of the fit. Used
by [`build_coefficients`](@ref).
"""
function build_interaction_columns(
    units::RegressionUnits,
    interaction::Interaction,
    coefficients_of_predictors::AbstractDict,
    regression_name::Symbol,
    description::String,
    predictor_levels_of_previous_model,
)
    coefficients_of_each_predictor = map(
        predictor -> columns_of_interaction_predictor(
            units,
            predictor,
            coefficients_of_predictors,
            regression_name,
            predictor_levels_of_previous_model,
        ),
        interaction.predictors,
    )

    #One coefficient for each combination of one coefficient of each predictor, with the coefficients of the first predictor changing slowest
    ranges_of_coefficients = map(
        coefficients -> eachindex(coefficients.names), coefficients_of_each_predictor
    )
    names = Symbol[]
    columns = Any[]
    for reversed_indices in Iterators.product(reverse(ranges_of_coefficients)...)
        indices = reverse(reversed_indices)
        name = Symbol(
            join(
                map(
                    (coefficients, index) -> coefficients.names[index],
                    coefficients_of_each_predictor,
                    indices,
                ),
                "_by_",
            ),
        )
        column = product_of_columns(
            map(
                (coefficients, index) -> coefficients.columns[index],
                coefficients_of_each_predictor,
                indices,
            ),
            name,
        )

        #A coefficient whose column is zero for every unit can't be estimated, which a column that the sessions give only shows when the model runs
        if predictor_levels_of_previous_model === nothing &&
            column isa AbstractVector &&
            all(iszero, column)
            throw(
                ArgumentError(
                    "The coefficient $name of the interaction $(interaction.name) of $description is multiplied by zero in every $(unit_names(units).one), such as when no $(unit_names(units).one) has that combination of levels, so it can't be estimated.",
                ),
            )
        end
        push!(names, name)
        push!(columns, column)
    end

    #The reference levels and the levels of the categorical predictors that the interaction was given themselves, which aren't terms
    reference_levels = Pair{Symbol,Any}[]
    levels_of_predictors = Pair{Symbol,Any}[]
    for (predictor, coefficients_of_predictor) in
        zip(interaction.predictors, coefficients_of_each_predictor)
        predictor isa CategoricalPredictor || continue
        push!(reference_levels, predictor.name => coefficients_of_predictor.reference_level)
        push!(levels_of_predictors, predictor.name => coefficients_of_predictor.levels)
    end
    return (;
        names,
        columns,
        reference_levels=(; reference_levels...),
        levels_of_predictors=(; levels_of_predictors...),
    )
end

"""
    columns_of_interaction_predictor(units, predictor, coefficients_of_predictors,
                                     regression_name, predictor_levels_of_previous_model)

Return the coefficients of `predictor`, a predictor of an [`Interaction`](@ref), as
[`build_term_columns`](@ref) returns them: those in `coefficients_of_predictors` under its
name for a predictor given by its name, which is a term of its own, and those that
`build_term_columns` builds for a predictor that the interaction was given itself, which
keeps its levels and its reference level in `predictor_levels_of_previous_model`, those of
the interaction's own predictors from [`predictor_levels_of_term`](@ref), for the sessions
of a new table. Used by [`build_interaction_columns`](@ref).
"""
function columns_of_interaction_predictor(
    units::RegressionUnits,
    name::Symbol,
    coefficients_of_predictors::AbstractDict,
    regression_name::Symbol,
    predictor_levels_of_previous_model,
)
    return coefficients_of_predictors[name]
end
function columns_of_interaction_predictor(
    units::RegressionUnits,
    predictor::Union{ContinuousPredictor,CategoricalPredictor},
    coefficients_of_predictors::AbstractDict,
    regression_name::Symbol,
    predictor_levels_of_previous_model,
)
    return build_term_columns(
        units,
        predictor,
        regression_name,
        predictor_levels_of_term(
            predictor_levels_of_previous_model, predictor.name, predictor
        ),
    )
end
