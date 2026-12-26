### THE REGRESSION OF A PARAMETER WRITTEN AS A FORMULA ###

#Translates a formula into the terms of a Regression, which is named by the left-hand side, or has several names when it is a sum of names, with the columns that are categorical predictors as categorical_predictors names them or gives them, and the priors of the terms by their names. Terms that a formula can't express are given after it
function CognitiveModeling.Regression(
    formula::FormulaTerm,
    terms...;
    categorical_predictors=(),
    priors::NamedTuple=(;),
    transformation=identity,
    default_priors::DefaultRegressionPriors=DefaultRegressionPriors(),
    default_settings::DefaultRegressionSettings=DefaultRegressionSettings(),
)
    #The left-hand side names the parameter, or several
    name = read_parameter_names(formula.lhs)
    description = "the formula of $(name isa Symbol ? name : join(name, ", ", " and "))"

    #The categorical predictors under the names of their columns, which must be predictors of the formula
    right_hand_side = as_tuple_of_terms(formula.rhs)
    predictors_by_column = read_categorical_predictors(categorical_predictors, description)
    check_names_predictors(predictors_by_column, right_hand_side, description)

    #Each term of the right-hand side as a term of the regression, with an intercept unless 0 leaves it out
    formula_terms = translate_terms(right_hand_side, predictors_by_column, description)

    #The terms named in the priors get those priors, and the others keep the default priors of their kinds
    check_prior_names(priors, formula_terms, description)
    formula_terms_with_priors = map(term -> with_named_prior(term, priors), formula_terms)

    return Regression(
        formula_terms_with_priors...,
        terms...;
        transformation,
        default_priors,
        default_settings,
        name,
    )
end

### READING THE FORMULA ###

"""
    read_parameter_names(left_hand_side)

Return the name of the parameter that a formula is the regression of, which is its
left-hand side, such as `learning_rate` in `@formula(learning_rate ~ 1 + age)`, or a tuple
with the names of several joined by `+`, as in `@formula(left + right ~ 1 + age)`. Anything
else is an error. Used by the formula form of `Regression`.
"""
read_parameter_names(left_hand_side::Term) = left_hand_side.sym
function read_parameter_names(left_hand_side::Tuple{Vararg{Term}})
    return map(term -> term.sym, left_hand_side)
end
function read_parameter_names(left_hand_side)
    return throw(
        ArgumentError(
            "The left-hand side of the formula of a Regression is the name of the parameter, as in @formula(learning_rate ~ 1 + age), or the names of several joined by +, as in @formula(left + right ~ 1 + age), but it is $(describe_left_hand_side(left_hand_side)).",
        ),
    )
end

"""
    describe_left_hand_side(left_hand_side)

Return the left-hand side of a formula as text, with the terms of a tuple joined by `+`,
for the error of `read_parameter_names`. Used by `read_parameter_names`.
"""
describe_left_hand_side(left_hand_side) = string(left_hand_side)
describe_left_hand_side(terms::Tuple) = join(terms, " + ")

"""
    as_tuple_of_terms(terms)

Return the terms of a sum in a formula as a tuple: the right-hand side of a formula, which
is a tuple of terms or one term, or the terms of varying effects, which are a sum, as in
`1 + condition` of `(1 + condition | participant)`, or one term. Used by the formula form
of `Regression` and by `translate_term`.
"""
as_tuple_of_terms(terms::Tuple) = terms
as_tuple_of_terms(sum::FunctionTerm{typeof(+)}) = Tuple(sum.args)
as_tuple_of_terms(term) = (term,)

"""
    translate_terms(formula_terms, predictors_by_column, description)

Return the terms of a regression that `formula_terms`, a tuple of the terms of a sum in a
formula, are, with an [`Intercept`](@ref) first unless the sum has `0` or `-1`, as
`translate_term` translates each, with the names of the predictors that are terms of their
own in the sum, for its interactions. Used by the formula form of `Regression`, and
by `translate_term` for the terms of varying effects.
"""
function translate_terms(
    formula_terms::Tuple, predictors_by_column::NamedTuple, description::String
)
    intercept = includes_intercept(formula_terms, description) ? (Intercept(),) : ()

    #The predictors that are terms of their own in the sum, by the names of their terms: the columns, and the functions of a column
    names_with_terms = Tuple(
        name_of_predictor(term) for term in formula_terms if is_predictor(term)
    )
    others = Tuple(
        translate_term(term, predictors_by_column, description, names_with_terms) for
        term in formula_terms if !(term isa ConstantTerm)
    )
    return (intercept..., others...)
end

"""
    includes_intercept(formula_terms, description)

Return whether a sum in a formula, a tuple of its terms, includes an intercept: unless it
has the constant `0` or `-1`, as in `0 + age`. A constant other than these and `1` is an
error. Used by `translate_terms`.
"""
function includes_intercept(formula_terms::Tuple, description::String)
    for term in formula_terms
        term isa ConstantTerm || continue
        if !(term.n in (-1, 0, 1))
            throw(
                ArgumentError(
                    "The sum of $description has the constant $(term.n), but a constant in a formula is 1 for an intercept, or 0 or -1 for none, as in @formula(learning_rate ~ 0 + age).",
                ),
            )
        end
    end
    return !any(term -> term isa ConstantTerm && term.n in (-1, 0), formula_terms)
end

"""
    translate_term(term, predictors_by_column, description, names_with_terms)

Return the term of a regression that `term`, a term of a formula other than a constant, is:
a column is a [`ContinuousPredictor`](@ref), or the [`CategoricalPredictor`](@ref) that
`predictors_by_column` has under its name, as `predictor_of_column` decides, a function of
a column, such as `log(age)`, is the `ContinuousPredictor` that `predictor_of_function`
makes, predictors joined by `&` are an [`Interaction`](@ref), whose predictors
`predictor_in_interaction` gives by their names or themselves, and `(terms | columns)` are
[`VaryingEffects`](@ref) over `columns`, with an intercept unless `terms` has `0`. Anything
else is an error. `description` says which formula the term is in, for the errors, and
`names_with_terms` has the names of the predictors that are terms of their own in the same
sum. Used by `translate_terms`.
"""
function translate_term(
    term::Term,
    predictors_by_column::NamedTuple,
    description::String,
    names_with_terms::Tuple,
)
    return predictor_of_column(term.sym, predictors_by_column)
end

#A function of a column is a continuous predictor of that column, whose values go through the function
function translate_term(
    term::FunctionTerm,
    predictors_by_column::NamedTuple,
    description::String,
    names_with_terms::Tuple,
)
    return predictor_of_function(term, predictors_by_column, description)
end

#An interaction is an InteractionTerm, and within a call, as in varying effects, a call of &
function translate_term(
    interaction::InteractionTerm,
    predictors_by_column::NamedTuple,
    description::String,
    names_with_terms::Tuple,
)
    return Interaction(
        map(
            part -> predictor_in_interaction(
                part, names_with_terms, predictors_by_column, description
            ),
            interaction.terms,
        ),
    )
end
function translate_term(
    interaction::FunctionTerm{typeof(&)},
    predictors_by_column::NamedTuple,
    description::String,
    names_with_terms::Tuple,
)
    return Interaction(
        Tuple(
            predictor_in_interaction(
                part, names_with_terms, predictors_by_column, description
            ) for part in interaction.args
        ),
    )
end

#Varying effects are written as in MixedModels.jl, with the terms whose coefficients vary before the bar and the columns whose levels they vary between after it
function translate_term(
    varying::FunctionTerm{typeof(|)},
    predictors_by_column::NamedTuple,
    description::String,
    names_with_terms::Tuple,
)
    terms_side, columns_side = varying.args
    columns = read_varying_effects_columns(columns_side, description)
    varying_terms = translate_terms(
        as_tuple_of_terms(terms_side),
        predictors_by_column,
        "the varying effects over $(join(columns, " & ")) in $description",
    )
    return VaryingEffects(columns, varying_terms...)
end

#Anything else isn't a term of a regression
function translate_term(
    term, predictors_by_column::NamedTuple, description::String, names_with_terms::Tuple
)
    return throw(
        ArgumentError(
            "The term $term of $description isn't a term of a Regression. A formula has columns, functions of a column as in log(age), interactions as in diagnosis & condition, and varying effects as in (1 + condition | participant).",
        ),
    )
end

"""
    predictor_in_interaction(part, names_with_terms, predictors_by_column, description)

Return how `part` of an interaction in a formula, a column or a function of a column, is
given to the [`Interaction`](@ref): by the name of its predictor when it is a term of its
own in the same sum, whose names are in `names_with_terms`, and otherwise as the predictor
itself, as `predictor_of_column` or `predictor_of_function` makes it, so that the
interaction comes without the main effect of that predictor. Anything else is an error,
which names the formula as `description`. Used by `translate_term`.
"""
function predictor_in_interaction(
    column::Term,
    names_with_terms::Tuple,
    predictors_by_column::NamedTuple,
    description::String,
)
    column.sym in names_with_terms && return column.sym
    return predictor_of_column(column.sym, predictors_by_column)
end
function predictor_in_interaction(
    part::FunctionTerm,
    names_with_terms::Tuple,
    predictors_by_column::NamedTuple,
    description::String,
)
    is_predictor(part) || throw_not_in_interaction(part, description)
    name = name_of_predictor(part)
    name in names_with_terms && return name
    return predictor_of_function(part, predictors_by_column, description)
end
function predictor_in_interaction(
    part, names_with_terms::Tuple, predictors_by_column::NamedTuple, description::String
)
    return throw_not_in_interaction(part, description)
end

"""
    throw_not_in_interaction(part, description)

Throw the error for `part` of an interaction in the formula of `description` that is
neither a column nor a function of a column. Used by `predictor_in_interaction`.
"""
function throw_not_in_interaction(part, description::String)
    return throw(
        ArgumentError(
            "An interaction in $description multiplies columns, as in diagnosis & condition, and functions of a column, as in log(age) & condition, but it has $part.",
        ),
    )
end

"""
    read_varying_effects_columns(term, description)

Return the columns of varying effects in a formula, which are one column, as in
`(1 | participant)`, or several joined by `&`, as in `(1 | participant & block)`, whose
levels are the combinations of their values. Anything else is an error. Used by
`translate_term`.
"""
read_varying_effects_columns(term::Term, description::String) = (term.sym,)
function read_varying_effects_columns(columns::FunctionTerm{typeof(&)}, description::String)
    all(part -> part isa Term, columns.args) ||
        throw_varying_effects_columns(columns, description)
    return Tuple(part.sym for part in columns.args)
end
function read_varying_effects_columns(term, description::String)
    return throw_varying_effects_columns(term, description)
end

"""
    throw_varying_effects_columns(term, description)

Throw the error for `term`, what varying effects in the formula of `description` are over,
when it is neither a column nor columns joined by `&`. Used by
`read_varying_effects_columns`.
"""
function throw_varying_effects_columns(term, description::String)
    return throw(
        ArgumentError(
            "The varying effects of $description are over $term, but varying effects are over a column, as in (1 | participant), or over the combinations of the values of several, as in (1 | participant & block).",
        ),
    )
end

### FUNCTIONS OF A COLUMN ###

#StatsModels.jl applies a function in a formula to the values of each row. A regression of the package has a value of each session, so the function is applied to the value of each session, as the preprocessing of a continuous predictor
"""
    is_predictor(term)

Return whether `term`, a term of a formula, is a predictor on its own: a column, or a
function of a column, which is every call but those of `&` and `|`, and of `+` for a sum.
Used by `translate_terms` and `predictor_in_interaction`.
"""
is_predictor(term) = false
is_predictor(term::Term) = true
is_predictor(term::FunctionTerm) = true
is_predictor(term::FunctionTerm{typeof(&)}) = false
is_predictor(term::FunctionTerm{typeof(|)}) = false
is_predictor(term::FunctionTerm{typeof(+)}) = false

#The names of terms name variables and are the keys of priors, so a function is named after what is written only where that gives a name which says what it is: functions that have a name and arithmetic, of the column and numbers. A comparison would lose its operator, and a function without a name has none to give, so those are named by the user, in a predictor given after the formula
"""
    name_of_predictor(term)

Return the name of the predictor that `term` of a formula is: the name of a column, and for
a function of a column what is written, as [`name_parts_of`](@ref) reads it, joined by
underscores: the names of the functions, the column and the numbers, with `plus`, `minus`,
`times`, `over` and `power` for `+`, `-`, `*`, `/` and `^`, as in `log_age` for `log(age)`,
`age_power_2` for `age^2` and `age_minus_30_over_10` for `(age - 30) / 10`. A function with
anything else in it, such as a comparison or a function without a name, is an error, which
says to give the predictor after the formula with a name of its own. Used by
`translate_terms`, `predictor_in_interaction` and `predictor_of_function`.
"""
name_of_predictor(term::Term) = term.sym
function name_of_predictor(term::FunctionTerm)
    parts = name_parts_of(term.exorig)
    if parts === nothing
        throw(
            ArgumentError(
                "The term $term of a formula has no name to give its predictor. A function in a formula is named after what is written when it is made of functions that have a name, the operators +, -, *, / and ^, a column and numbers, as log(age) is named log_age and age^2 is named age_power_2. Give this predictor after the formula instead, with a name of its own, as in ContinuousPredictor(:age; name = :is_adult, preprocessing = ages -> ages .>= 18).",
            ),
        )
    end
    return Symbol(join(parts, "_"))
end

"""
    OPERATOR_WORDS

The word that each arithmetic operator has in the name of a function of a column in a
formula, under the operator. Used by [`name_parts_of`](@ref).
"""
const OPERATOR_WORDS = Dict(
    :+ => "plus", :- => "minus", :* => "times", :/ => "over", :^ => "power"
)

"""
    name_parts_of(expression)

Return the parts of the name of `expression`, a function of a column as it is written in a
formula, or a part of it, in a vector of strings: the name of a column, a number with an
underscore for its point and `minus` before a negative one, and for a call the name of the
function followed by the parts of its arguments, or for an arithmetic operator its word in
[`OPERATOR_WORDS`](@ref) between the parts of its arguments, and before those of a single
one. It returns `nothing` for anything else, such as a comparison, a function without a
name or a broadcast call, which has no name of this kind. Used by `name_of_predictor`.
"""
name_parts_of(column::Symbol) = [string(column)]
function name_parts_of(number::Real)
    written = replace(string(abs(number)), "." => "_")
    return number < 0 ? ["minus", written] : [written]
end
function name_parts_of(expression::Expr)
    expression.head === :call || return nothing
    called = first(expression.args)
    parts_of_arguments = map(name_parts_of, expression.args[2:end])
    any(isnothing, parts_of_arguments) && return nothing

    #An arithmetic operator has its word between its arguments, or before a single one
    if haskey(OPERATOR_WORDS, called)
        word = OPERATOR_WORDS[called]
        length(parts_of_arguments) == 1 && return vcat(word, only(parts_of_arguments))
        return reduce((left, right) -> vcat(left, word, right), parts_of_arguments)
    end

    #Any other function has its name before its arguments
    name = name_of_called_function(called)
    name === nothing && return nothing
    return reduce(vcat, parts_of_arguments; init=[name])
end
name_parts_of(expression) = nothing

"""
    name_of_called_function(called)

Return the name of `called`, what a call in a formula calls, as a string: a name itself,
such as `log`, or the last part of a name within a module, such as `logistic` for
`LogExpFunctions.logistic`. It returns `nothing` for anything else, such as an operator
other than the arithmetic ones or a function without a name. Used by
[`name_parts_of`](@ref).
"""
function name_of_called_function(called::Symbol)
    return Base.isidentifier(called) ? string(called) : nothing
end
function name_of_called_function(called::Expr)
    is_name_in_module =
        called.head === :. &&
        length(called.args) == 2 &&
        called.args[2] isa QuoteNode &&
        called.args[2].value isa Symbol
    is_name_in_module || return nothing
    return name_of_called_function(called.args[2].value)
end
name_of_called_function(called) = nothing

"""
    predictor_of_function(term, predictors_by_column, description)

Return the [`ContinuousPredictor`](@ref) that `term`, a function of columns in a formula,
is: one of its column, or of its several columns, named as `name_of_predictor` names it,
whose `preprocessing` gives the value of the function for each session, with
`apply_function`. A function of no column, or of a column that `predictors_by_column` has as
a categorical predictor, is an error, which names the formula as `description`. Used by
`translate_term` and `predictor_in_interaction`.
"""
function predictor_of_function(
    term::FunctionTerm, predictors_by_column::NamedTuple, description::String
)
    columns = Tuple(columns_in_function(term))
    if isempty(columns)
        throw(
            ArgumentError(
                "The term $term of $description is a function of no column, but a function in a formula is a function of one column or of several, such as log(age), which is applied to their values in each session.",
            ),
        )
    end
    for column in columns
        haskey(predictors_by_column, column) || continue
        throw(
            ArgumentError(
                "The term $term of $description is a function of the column $column, which categorical_predictors has as a categorical predictor, but a function in a formula gives the values of a continuous predictor. For a categorical predictor whose levels go through a function, write the column itself in the formula, and give categorical_predictors a CategoricalPredictor with the function as its preprocessing, which takes the levels of all sessions, as in CategoricalPredictor(:$column; preprocessing = levels -> uppercase.(levels)).",
            ),
        )
    end

    #A function of one column takes its values, and one of several takes those of each, under the names of the columns
    if length(columns) == 1
        return ContinuousPredictor(
            only(columns);
            name=name_of_predictor(term),
            preprocessing=values -> apply_function(term, values),
        )
    end
    return ContinuousPredictor(
        columns;
        name=name_of_predictor(term),
        preprocessing=(values...) -> apply_function(term, NamedTuple{columns}(values)),
    )
end

"""
    columns_in_function(term)

Return the names of the columns in `term`, a function in a formula, as a vector without
repeats: those of its arguments, and of the functions among them. Used by
`predictor_of_function`.
"""
columns_in_function(term::Term) = [term.sym]
columns_in_function(term) = Symbol[]
function columns_in_function(term::FunctionTerm)
    return unique(Iterators.flatten(map(columns_in_function, term.args)))
end

"""
    apply_function(term, values)

Return the value of `term`, a function of columns in a formula, for each of `values`, the
values of its column, or a `NamedTuple` with those of each of its several columns under
their names, as StatsModels.jl applies a function to each row: the function is broadcast
over its arguments, where a column is its values, a constant is itself, and a function
among them is applied in the same way. Used by the `preprocessing` that
`predictor_of_function` gives a predictor.
"""
apply_function(term::Term, values) = values
apply_function(term::Term, values::NamedTuple) = getproperty(values, term.sym)
apply_function(term::ConstantTerm, values) = term.n
function apply_function(term::FunctionTerm, values)
    return broadcast(
        term.f, map(argument -> apply_function(argument, values), term.args)...
    )
end
function apply_function(term, values)
    return throw(
        ArgumentError(
            "A function of a column in a formula takes the column, constants and other functions of them, but it has $term.",
        ),
    )
end

### THE KINDS OF THE PREDICTORS ###

"""
    read_categorical_predictors(categorical_predictors, description)

Return the categorical predictors of a formula as a `NamedTuple` with the
[`CategoricalPredictor`](@ref) of each under the name of its column, from what the keyword
argument `categorical_predictors` was given: the name of a column or a
`CategoricalPredictor`, or a tuple or a vector of them, each read by
`as_categorical_predictor`. A column that is given twice is an error. `description` says
which formula it is, for the errors. Used by the formula form of `Regression`.
"""
function read_categorical_predictors(categorical_predictors, description::String)
    predictors = map(
        entry -> as_categorical_predictor(entry, description),
        as_tuple(categorical_predictors),
    )
    columns = map(predictor -> only(predictor.columns), predictors)
    for column in columns
        if count(==(column), columns) > 1
            throw(
                ArgumentError(
                    "categorical_predictors of $description gives the column $column more than once.",
                ),
            )
        end
    end
    return NamedTuple{columns}(predictors)
end

#A term of a formula is named after its column, and the same column can be a term of its own, part of an interaction and a varying slope, each with a prior of its own under its name in priors. So a predictor given here says how its column is coded and nothing else
"""
    as_categorical_predictor(entry, description)

Return the [`CategoricalPredictor`](@ref) that `entry` of the keyword argument
`categorical_predictors` of a formula is: for the name of a column, one with the default
coding and reference level, and a `CategoricalPredictor` itself, which gives the coding or
the reference level of its column. A `CategoricalPredictor` of several columns, with
another name than its column or with a prior is an error, and so is anything else. Used by
`read_categorical_predictors`.
"""
as_categorical_predictor(column::Symbol, description::String) = CategoricalPredictor(column)
function as_categorical_predictor(predictor::CategoricalPredictor, description::String)
    columns = predictor.columns
    if length(columns) != 1
        throw(
            ArgumentError(
                "categorical_predictors of $description has a CategoricalPredictor of the columns $columns, but a predictor of a formula reads one column. A predictor whose levels are the combinations of the values of several columns is given after the formula, as a term.",
            ),
        )
    end
    column = only(columns)
    if predictor.name !== column
        throw(
            ArgumentError(
                "categorical_predictors of $description has a CategoricalPredictor of the column $column that is named $(predictor.name), but a term of a formula is named after its column. A predictor with another name is given after the formula, as a term.",
            ),
        )
    end
    if predictor.prior !== nothing
        throw(
            ArgumentError(
                "categorical_predictors of $description has a CategoricalPredictor of the column $column with the prior $(predictor.prior), but the priors of the terms of a formula are given in priors, under the names of the terms, such as priors = (; $column = Normal(0, 1)).",
            ),
        )
    end
    return predictor
end
function as_categorical_predictor(entry, description::String)
    return throw(
        ArgumentError(
            "categorical_predictors of $description takes the names of the columns that are categorical predictors, such as (:diagnosis, :site), with a CategoricalPredictor in the place of a name to give its coding or its reference level, such as CategoricalPredictor(:diagnosis; reference_level = \"control\"), but it was given $(repr(entry)).",
        ),
    )
end

"""
    predictor_of_column(column, predictors_by_column)

Return the predictor that `column` of a formula is: the [`CategoricalPredictor`](@ref) that
`predictors_by_column` has under its name, as `read_categorical_predictors` made it from
the keyword argument `categorical_predictors`, and a [`ContinuousPredictor`](@ref)
otherwise. Used by `translate_term` and `predictor_in_interaction`.
"""
function predictor_of_column(column::Symbol, predictors_by_column::NamedTuple)
    if haskey(predictors_by_column, column)
        return getproperty(predictors_by_column, column)
    end
    return ContinuousPredictor(column)
end

"""
    check_names_predictors(predictors_by_column, formula_terms, description)

Throw an informative error if `predictors_by_column`, the categorical predictors that the
keyword argument `categorical_predictors` gives under the names of their columns, has
something that isn't a column of a predictor in `formula_terms`, the terms of the
right-hand side of a formula, as when the name is misspelled: a column that is a term of
its own, of an interaction or of varying effects. Used by the formula form of
`Regression`.
"""
function check_names_predictors(
    predictors_by_column::NamedTuple, formula_terms::Tuple, description::String
)
    columns = columns_of_predictors(formula_terms)
    for column in keys(predictors_by_column)
        if !(column in columns)
            throw(
                ArgumentError(
                    "categorical_predictors names $column, which isn't a predictor of $description. Its predictors are $(Tuple(columns)).",
                ),
            )
        end
    end
    return nothing
end

"""
    columns_of_predictors(formula_terms)

Return the columns that are predictors in `formula_terms`, the terms of a sum in a formula,
as a vector of names without repeats: a column that is a term of its own, those of an
interaction, those in the terms of varying effects, and those within a function of a column,
so that a categorical predictor's column within a function gets the error of
`predictor_of_function`, which says what to do. Used by `check_names_predictors`.
"""
function columns_of_predictors(formula_terms::Tuple)
    columns = Symbol[]
    for term in formula_terms
        if term isa Term
            push!(columns, term.sym)
        elseif term isa InteractionTerm
            append!(columns, columns_of_predictors(Tuple(term.terms)))
        elseif term isa FunctionTerm{typeof(&)}
            append!(columns, columns_of_predictors(Tuple(term.args)))
        elseif term isa FunctionTerm{typeof(|)}
            append!(columns, columns_of_predictors(as_tuple_of_terms(first(term.args))))
        elseif term isa FunctionTerm
            append!(columns, columns_in_function(term))
        end
    end
    return unique(columns)
end

### THE PRIORS OF THE TERMS BY THEIR NAMES ###

"""
    check_prior_names(priors, formula_terms, description)

Throw an informative error if `priors` names something that isn't a term in `formula_terms`,
the terms of a regression from a formula, or gives varying effects anything but a
`NamedTuple` with priors for their terms. Used by the formula form of `Regression`.
"""
function check_prior_names(priors::NamedTuple, formula_terms::Tuple, description::String)
    term_names = map(term -> term.name, formula_terms)
    for (name, prior) in pairs(priors)
        index = findfirst(==(name), term_names)
        if index === nothing
            throw(
                ArgumentError(
                    "The priors of $description name $name, which isn't one of its terms, $term_names. A term of a formula is named as the term of its kind is named, such as diagnosis_by_condition for diagnosis & condition, log_age for log(age), and participant for (1 | participant).",
                ),
            )
        end
        term = formula_terms[index]
        term isa VaryingEffects || continue
        if !(prior isa NamedTuple)
            throw(
                ArgumentError(
                    "The priors of $description give the varying effects $name $(repr(prior)), but varying effects take a NamedTuple with the priors of the standard deviations of their terms, such as (; intercept = Exponential(1)).",
                ),
            )
        end
        for varying_name in keys(prior)
            if !haskey(term.terms, varying_name)
                throw(
                    ArgumentError(
                        "The priors of the varying effects $name of $description name $varying_name, which isn't one of their terms, $(keys(term.terms)).",
                    ),
                )
            end
        end
    end
    return nothing
end

"""
    with_named_prior(term, priors)

Return `term`, a term of a regression from a formula, with the prior that `priors` gives it
under its name, or as it is when `priors` doesn't name it. [`VaryingEffects`](@ref) take a
`NamedTuple` with the priors of the standard deviations of their terms under the names of
their terms. Used by the formula form of `Regression`.
"""
function with_named_prior(term, priors::NamedTuple)
    haskey(priors, term.name) || return term
    return with_prior(term, getproperty(priors, term.name))
end
function with_named_prior(varying_effects::VaryingEffects, priors::NamedTuple)
    haskey(priors, varying_effects.name) || return varying_effects
    priors_of_terms = getproperty(priors, varying_effects.name)
    terms = map(
        term -> with_named_prior(term, priors_of_terms), values(varying_effects.terms)
    )
    return VaryingEffects(
        varying_effects.columns,
        terms...;
        group_by=varying_effects.group_by,
        centered=varying_effects.centered,
        name=varying_effects.name,
    )
end
