## The regression of one parameter ##

"""
    Regression(terms...; transformation=identity,
               default_priors=DefaultRegressionPriors(),
               default_settings=DefaultRegressionSettings(), name=nothing)
    Regression(formula, terms...; categorical_predictors=(), priors=(;),
               transformation=identity,
               default_priors=DefaultRegressionPriors(),
               default_settings=DefaultRegressionSettings())

How one parameter of a [`HierarchicalRegressionParameters`](@ref) is given to every
session: by a regression on columns of the table that the sessions were split from, whose
`terms` are an [`Intercept`](@ref), [`ContinuousPredictor`](@ref)s,
[`CategoricalPredictor`](@ref)s, [`Interaction`](@ref)s and [`VaryingEffects`](@ref). The
outcome of the regression for a session is the sum of each coefficient of the intercept, the
predictors and the interactions times its value in the session, and of the deviations of the
session's levels of the varying effects, each times its value in the session, and
`transformation` gives the value of the parameter from it. Each session must have one value
of every column that is used, which isn't missing. The second form writes the terms as a
formula, see below.

`Regression` is public, but not exported: bring it in with
`using CognitiveModeling: Regression`, or write `CognitiveModeling.Regression`.

A regression commonly has varying effects whose levels are the sessions, over the column or
columns that identify them, such as `VaryingEffects(:id, Intercept(Exponential(1)))`, which
give each session a value of its own. Without them, sessions with the same values in every
column that is used have the same value of the parameter.

Every term has a name of its own, which its coefficients or its variables are named after.
A term is named after its column or columns, and an interaction after its predictors, unless
it is given another name.

# Keyword arguments
- `transformation=identity`: how the values of the sessions are given from the outcomes of
  the regression. It is one of three kinds:
  - A function, which is applied to the outcome of each session on its own, such as `exp`
    for a parameter that must be positive or `logistic` for one between 0 and 1, as an
    inverse link function does in a regression.
  - A [`DistributionFamily`](@ref), which samples the value of each session from a
    distribution with the outcome as one of its parameters, as in a generalized linear
    model, such as `DistributionFamily(BernoulliLogit)`. The values of the sessions are then
    variables of their own. A discrete parameter needs one, since an outcome is never
    discrete.
  - A [`RegressionSubmodel`](@ref), a model of the inference backend which takes the
    outcomes of all sessions and gives the value of each.
- `default_priors=DefaultRegressionPriors()`: the priors of the terms that are given
  without one, by their kind, as a [`DefaultRegressionPriors`](@ref). Where it gives
  `nothing`, those of the [`HierarchicalRegressionParameters`](@ref) are used.
- `default_settings=DefaultRegressionSettings()`: the coding of the categorical predictors
  and whether varying effects are centered, for the terms that are given without them, as a
  [`DefaultRegressionSettings`](@ref). Where it gives `nothing`, those of the
  `HierarchicalRegressionParameters` are used.
- `name=nothing`: the name of the parameter, which a
  [`HierarchicalRegressionParameters`](@ref) checks against the name the regression is given
  under, or `nothing` for no check. A formula gives it. Several names, in a tuple or a
  vector such as `(:left, :right)`, stand for a regression of each with the same terms,
  default priors and settings, and with the same transformation, unless `transformation` is
  a `NamedTuple` with that of each, such as `(; left = logistic, right = exp)`.

The terms are kept in the field `terms`, as a `NamedTuple` with each term under its name. A
[`HierarchicalRegressionParameters`](@ref) gives those without a prior the default prior of
their kind, and those without a coding or a choice of centering the default settings, which
are its own where `default_priors` and `default_settings` give `nothing`. The
transformation, the name and the default priors and settings are kept in fields of the same
name.

# Formulas
With StatsModels.jl loaded, the terms can be written as a `@formula`, in the syntax of
MixedModels.jl, such as
`@formula(learning_rate ~ 1 + age + diagnosis + (1 + condition | participant))`. Its
left-hand side is the name of the parameter, or the names of several joined by `+`, as in
`@formula(left + right ~ 1 + age)`. Its `~` joins the name to the terms, and doesn't mean
that the value of a session is sampled around its outcome, as data are around the
predictions of a regression of data: unless `transformation` is a
[`DistributionFamily`](@ref), the value of a session is what the transformation gives from
its outcome, as from a distribution with all of its mass there, a Dirac delta, so the
sessions differ only as far as their predictors and their varying effects do. An intercept
is included unless the formula has `0 +`, and the same holds within varying effects. Columns
joined by `&` are an `Interaction`, and `a * b` gives `a`, `b` and their interaction. A
column of an interaction that isn't a term of its own in the same sum is given to the
`Interaction` itself, so that `age & diagnosis` on its own is the interaction without the
main effects. `(terms | columns)` are `VaryingEffects` over `columns`, or over the
combinations of the values of several columns joined by `&`, as in
`(1 | participant & block)`, whose deviations are correlated with those of all varying
effects of the same name, as [`HierarchicalRegressionParameters`](@ref) describes, where
MixedModels.jl correlates those within one bar. Terms that a formula can't express, such as
`VaryingEffects` with `group_by`, are given after the formula.

A function of a column, such as `log(age)` or `age^2`, is a `ContinuousPredictor` of that
column whose `preprocessing` applies the function to the value of each session, as
StatsModels.jl applies it to each row, and a function of several columns, such as
`weight / height^2`, is one of those columns. It is named after what is written: the names
of its functions, its columns and its numbers, joined by underscores, with `plus`, `minus`,
`times`, `over` and `power` for the arithmetic operators, as in `log_age`, `age_power_2`,
`age_minus_30_over_10` for `(age - 30) / 10` and `weight_over_height_power_2`, and it can be
part of an interaction and of varying effects, as in `log(age) & diagnosis`. A function with
anything else in it, such as a comparison or a function without a name, has no name of this
kind and is an error: it is given after the formula, as a `ContinuousPredictor` with a
`name` and a `preprocessing`. So are a function of the values of all sessions together, such
as one that standardizes them, and a function of a column that is a categorical predictor,
which is the `preprocessing` of its `CategoricalPredictor`.

A column is a `ContinuousPredictor`, unless `categorical_predictors` has it, which makes it
a `CategoricalPredictor`. `categorical_predictors` takes the name of a column, such as
`:diagnosis`, or a tuple of names, such as `(:diagnosis, :site)`. A column that is named has
the default coding, and the level of the first session as its reference level, where
StatsModels.jl takes the first level in sorted order. In the place of a name, a
[`CategoricalPredictor`](@ref) gives the coding or the reference level of its column, such
as `CategoricalPredictor(:diagnosis; coding = :effects, reference_level = "control")`. It
reads one column and is named after it, and its prior is given in `priors`, as those of the
other terms are. A column is the same predictor wherever the formula has it: as a term of
its own, in an interaction and in varying effects.

Each term is named as the term of its kind is named, and `priors` gives the priors of terms
by those names, such as
`(; age = Normal(0, 0.05), age_by_diagnosis = Normal(0, 0.5), participant = (; intercept = Exponential(0.5)))`,
with the name of an interaction joining those of its predictors by `_by_`, and with a
`NamedTuple` for the terms of varying effects. The other terms have the default priors.

# Examples
```jldoctest
julia> using CognitiveModeling: Regression

julia> using Distributions: Normal, Exponential

julia> default_priors = DefaultRegressionPriors(; intercept = Normal(0, 1), continuous_predictor = Normal(0, 0.5), categorical_predictor = Normal(0, 1), interaction = Normal(0, 0.5), varying_intercept = Exponential(1));

julia> learning_rate = Regression(Intercept(), ContinuousPredictor(:age), CategoricalPredictor(:diagnosis), Interaction((:age, :diagnosis)), VaryingEffects(:participant, Intercept()); default_priors);

julia> keys(learning_rate.terms)
(:intercept, :age, :diagnosis, :age_by_diagnosis, :participant)
```

Parameters whose values are sampled from a distribution: one that is `true` in a session
with log odds that depend on the age, a count whose expected value is the exponential of the
outcome, one around the outcome with a standard deviation that is sampled too, and one
between 0 and 1, around the logistic of the outcome:
```julia
terms = (Intercept(Normal(0, 1)), ContinuousPredictor(:age, Normal(0, 0.5)))

uses_rewards = Regression(
    terms...; transformation = DistributionFamily(BernoulliLogit)
)

planning_steps = Regression(
    terms...; transformation = DistributionFamily(outcome -> Poisson(exp(outcome)))
)

bias = Regression(
    terms...;
    transformation = DistributionFamily(
        Normal, (; mean = RegressionOutcome(), sd = Exponential(1))
    ),
)

learning_rate = Regression(
    terms...;
    transformation = DistributionFamily(
        #A Beta distribution with a mean and a precision, where logistic(-mean) is 1 - logistic(mean)
        (mean, precision) -> Beta(logistic(mean) * precision, logistic(-mean) * precision),
        (; mean = RegressionOutcome(), precision = Gamma(2, 10)),
    ),
)
```

A regression written as a formula, with varying intercepts of the participants whose
standard deviations differ between diagnoses, which a formula can't express, after it:
```julia
using StatsModels

learning_rate = Regression(
    @formula(learning_rate ~ 1 + age + diagnosis + age & diagnosis),
    VaryingEffects(:participant, Intercept(); group_by = :diagnosis);
    categorical_predictors = CategoricalPredictor(:diagnosis; reference_level = "control"),
    priors = (; age = Normal(0, 0.05), age_by_diagnosis = Normal(0, 0.5)),
    default_priors,
)
```
"""
struct Regression{
    Tterms<:NamedTuple,
    Ttransformation,
    Tname<:Union{Nothing,Symbol,Tuple{Vararg{Symbol}}},
    Tdefault_priors<:DefaultRegressionPriors,
    Tdefault_settings<:DefaultRegressionSettings,
}
    terms::Tterms
    transformation::Ttransformation
    name::Tname
    default_priors::Tdefault_priors
    default_settings::Tdefault_settings

    #Checks the terms and keeps them under their names, with the default priors and settings, which the HierarchicalRegressionParameters gives the terms without them
    function Regression(
        terms...;
        transformation=identity,
        default_priors::DefaultRegressionPriors=DefaultRegressionPriors(),
        default_settings::DefaultRegressionSettings=DefaultRegressionSettings(),
        name::Union{Nothing,Symbol,Tuple{Vararg{Symbol}},AbstractVector{Symbol}}=nothing,
    )

        #A regression needs terms
        if isempty(terms)
            throw(
                ArgumentError(
                    "A Regression takes the terms of the regression, such as Regression(Intercept(Normal(0, 1)), VaryingEffects(:participant, Intercept(Exponential(1)))), but it was given none.",
                ),
            )
        end

        #Every term needs a name of its own
        terms_by_name = collect_terms_by_name(terms, "a Regression")

        #The coefficients are named coef under the parameter's name, so varying effects can't take that name
        if haskey(terms_by_name, :coef) && terms_by_name.coef isa VaryingEffects
            throw(
                ArgumentError(
                    "VaryingEffects of a Regression can't be named coef, which is the name of the coefficients of the regression. Give them another name, as in VaryingEffects(:coef, Intercept(Exponential(1)); name = :by_coef).",
                ),
            )
        end

        #Several names are kept as a tuple, and a NamedTuple of transformations has one for each of them
        kept_name = name isa AbstractVector ? Tuple(name) : name
        check_names_of_regression(kept_name, transformation)

        #The variables of the transformation are named under the parameter's name too, so varying effects can't take those names either
        foreach(
            each -> check_no_varying_effects_named_as(terms_by_name, each),
            transformation isa NamedTuple ? values(transformation) : (transformation,),
        )
        return new{
            typeof(terms_by_name),
            typeof(transformation),
            typeof(kept_name),
            typeof(default_priors),
            typeof(default_settings),
        }(
            terms_by_name, transformation, kept_name, default_priors, default_settings
        )
    end

    #The same regression with another transformation, its DistributionFamily with the values that it is conditioned on
    function Regression(
        parameter_regression::Regression, transformation::DistributionFamily
    )
        return new{
            typeof(parameter_regression.terms),
            typeof(transformation),
            typeof(parameter_regression.name),
            typeof(parameter_regression.default_priors),
            typeof(parameter_regression.default_settings),
        }(
            parameter_regression.terms,
            transformation,
            parameter_regression.name,
            parameter_regression.default_priors,
            parameter_regression.default_settings,
        )
    end

    #The same regression with other terms, those that the HierarchicalRegressionParameters gave their default priors and settings
    function Regression(parameter_regression::Regression, terms::NamedTuple)
        return new{
            typeof(terms),
            typeof(parameter_regression.transformation),
            typeof(parameter_regression.name),
            typeof(parameter_regression.default_priors),
            typeof(parameter_regression.default_settings),
        }(
            terms,
            parameter_regression.transformation,
            parameter_regression.name,
            parameter_regression.default_priors,
            parameter_regression.default_settings,
        )
    end
end

"""
    names_of_variables(transformation)

Return the names that the variables of `transformation`, the transformation of a
[`Regression`](@ref) or a [`CombinedRegressions`](@ref), have under the name of
the parameter, as a `NamedTuple` with what each is the name of, such as
`"the values of the sessions"`, for the errors: those of a [`DistributionFamily`](@ref) and
of a [`RegressionSubmodel`](@ref), and none for a function. Used by
[`check_no_varying_effects_named_as`](@ref) and [`check_can_be_combined`](@ref).
"""
names_of_variables(transformation) = (;)
function names_of_variables(::DistributionFamily)
    return (;
        sessions="the values of the sessions",
        family="the other parameters of its distribution",
    )
end
names_of_variables(::RegressionSubmodel) = (; submodel="the variables of its submodel")

"""
    check_no_varying_effects_named_as(terms_by_name, transformation)

Throw an informative error if `terms_by_name`, the terms of a
[`Regression`](@ref) under their names, has [`VaryingEffects`](@ref) with a name
that variables of `transformation`, its transformation, have under the parameter's name, as
[`names_of_variables`](@ref) gives them. Used by the constructor of `Regression`.
"""
function check_no_varying_effects_named_as(terms_by_name::NamedTuple, transformation)
    for (name, named_so) in pairs(names_of_variables(transformation))
        haskey(terms_by_name, name) || continue
        getproperty(terms_by_name, name) isa VaryingEffects || continue
        throw(
            ArgumentError(
                "VaryingEffects of a Regression whose transformation is a $(nameof(typeof(transformation))) can't be named $name, which is the name of $named_so. Give them another name, as in VaryingEffects(:id, Intercept(Exponential(1)); name = :by_session).",
            ),
        )
    end
    return nothing
end

"""
    check_names_of_regression(name, transformation)

Throw an informative error if `name`, what the keyword argument `name` of a
[`Regression`](@ref) was given, is an empty tuple or has a name twice, or if
`transformation`, its transformation, is a `NamedTuple` that doesn't have one for each of
several names. Used by the constructor of `Regression`.
"""
function check_names_of_regression(name::Union{Nothing,Symbol}, transformation)
    transformation isa NamedTuple || return nothing
    return throw(
        ArgumentError(
            "The transformation of a Regression is a NamedTuple with $(keys(transformation)), which gives each of several parameters its own, but the regression has $(name === nothing ? "no name" : "the one name $name"). Several names are given as in name = (:left, :right), or by a formula as in @formula(left + right ~ 1 + age).",
        ),
    )
end
function check_names_of_regression(names::Tuple{Vararg{Symbol}}, transformation)
    if isempty(names) || !allunique(names)
        throw(
            ArgumentError(
                "The names of a Regression are one or more different names, such as name = (:left, :right), but it was given $names.",
            ),
        )
    end
    if transformation isa NamedTuple && Set(keys(transformation)) != Set(names)
        throw(
            ArgumentError(
                "The transformation of a Regression is a NamedTuple with $(keys(transformation)), but the regression is of the parameters $names. A NamedTuple of transformations has one for each of them.",
            ),
        )
    end
    return nothing
end

"""
    split_by_name(parameter_regression)

Return the regressions that `parameter_regression`, a [`Regression`](@ref) with
several names, stands for, in a `NamedTuple` with each under its name: the same regression
with one name, and with its transformation, or the one under its name in a `NamedTuple` of
transformations. Used by the constructors of [`CombinedRegressions`](@ref) and
[`HierarchicalRegressionParameters`](@ref).
"""
function split_by_name(parameter_regression::Regression)
    (; terms, transformation, default_priors, default_settings) = parameter_regression
    names = parameter_regression.name

    #The transformation of each name, its own or the same for all
    transformations = if transformation isa NamedTuple
        map(name -> getproperty(transformation, name), names)
    else
        map(Returns(transformation), names)
    end
    regressions = map(
        (name, transformation_of_name) -> Regression(
            values(terms)...;
            transformation=transformation_of_name,
            default_priors,
            default_settings,
            name,
        ),
        names,
        transformations,
    )
    return NamedTuple{names}(regressions)
end
