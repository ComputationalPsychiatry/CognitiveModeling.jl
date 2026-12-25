## Each parameter given by a regression on columns of the sessions' table ##

"""
    AbstractRegressionTerm

Supertype of the terms of a [`Regression`](@ref): [`Intercept`](@ref),
[`ContinuousPredictor`](@ref), [`CategoricalPredictor`](@ref), [`Interaction`](@ref) and
[`VaryingEffects`](@ref). Each has its name in the field `name`, and each but
`VaryingEffects` has its prior in the field `prior`.
"""
abstract type AbstractRegressionTerm end

"""
    Intercept(prior=nothing; name=:intercept)

The intercept of a [`Regression`](@ref): a coefficient that every session has, with
`prior` as its prior, such as `Normal(0, 1)`, or with `nothing` the regression's default
prior for an intercept, from its [`DefaultRegressionPriors`](@ref). In
[`VaryingEffects`](@ref) it is a varying intercept, a deviation for each level, and `prior`
is the prior of the standard deviation of the deviations, such as `Exponential(1)`. Its
coefficient is named `name`. Each argument is kept in a field of the same name.

# Examples
```jldoctest
julia> using Distributions: Normal

julia> Intercept(Normal(0, 1)).name
:intercept
```
"""
struct Intercept{Tprior} <: AbstractRegressionTerm
    prior::Tprior
    name::Symbol

    #Takes the prior, and the name, which is intercept unless another is given
    function Intercept(prior=nothing; name::Symbol=:intercept)
        return new{typeof(prior)}(prior, name)
    end
end

"""
    ContinuousPredictor(column, prior=nothing; name=column, preprocessing=identity)

A continuous predictor of a [`Regression`](@ref): a coefficient which is multiplied
by the value of `column` in each session, a column of the table that the sessions were split
from whose values are numbers, with `prior` as its prior, such as `Normal(0, 0.5)`, or with
`nothing` the regression's default prior for a continuous predictor, from its
[`DefaultRegressionPriors`](@ref). In [`VaryingEffects`](@ref) it is a varying slope, a
deviation of the coefficient for each level, and `prior` is the prior of the standard
deviation of the deviations. The predictor and its coefficient are named `name`.

`preprocessing` is a function that the values of the column go through before they are
used. It takes the column, a vector with the value of each session in the order of the
sessions, and returns the vector to use in its place, with a number for each session, such
as `ages -> (ages .- mean(ages)) ./ std(ages)`, which standardizes them.

Each argument is kept in a field of the same name.

# Examples
```jldoctest
julia> using Distributions: Normal

julia> ContinuousPredictor(:age, Normal(0, 0.5); name = :years).column
:age

julia> in_decades = ContinuousPredictor(:age; preprocessing = ages -> ages ./ 10);

julia> in_decades.preprocessing([30, 40])
2-element Vector{Float64}:
 3.0
 4.0
```
"""
struct ContinuousPredictor{Tprior,Tpreprocessing} <: AbstractRegressionTerm
    column::Symbol
    prior::Tprior
    name::Symbol
    preprocessing::Tpreprocessing

    #Takes one column, the prior and the function that its values go through, and is named after the column unless another name is given
    function ContinuousPredictor(
        column::Symbol, prior=nothing; name::Symbol=column, preprocessing=identity
    )
        return new{typeof(prior),typeof(preprocessing)}(column, prior, name, preprocessing)
    end
end

#A continuous predictor reads one column, and the product of several is an interaction
function ContinuousPredictor(columns, prior=nothing; keyword_arguments...)
    return throw(
        ArgumentError(
            "A ContinuousPredictor reads one column, given as a Symbol such as :age, but it was given $(repr(columns)).",
        ),
    )
end

"""
    CategoricalPredictor(columns, prior=nothing; reference_level=nothing, coding=nothing,
                         name, preprocessing=identity)

A categorical predictor of a [`Regression`](@ref): a coefficient for each level
other than the reference level, or for every level with the coding `:full_dummy`, with
`prior` as its prior, such as `Normal(0, 1)`, or with `nothing` the regression's default
prior for a categorical predictor, from its [`DefaultRegressionPriors`](@ref). Its levels
are the values of `columns`, a column of the table that the sessions were split from, or the
combinations of the values of several columns given as a tuple. In [`VaryingEffects`](@ref)
it gives varying slopes, a deviation of each coefficient for each level of the varying
effects, and `prior` is the prior of the standard deviation of the deviations.

# Keyword arguments
- `reference_level=nothing`: the reference level, such as `"control"`, or a `NamedTuple` of
  values for several columns, such as `(; diagnosis = "control", site = 1)`. With `nothing`,
  it is the level of the first session, as it is, with a warning, when no session has the
  level that is given. The coding `:full_dummy` has no reference level.
- `coding=nothing`: how the coefficients are coded, `:dummy`, `:effects` or `:full_dummy`,
  or with `nothing` the regression's default coding, from its
  [`DefaultRegressionSettings`](@ref), which is `:dummy` unless another is given. With
  `:dummy`, each is the difference between a level and the reference level, such as the
  difference between a clinical and a non-clinical group. With `:effects`, each is the
  difference between a level and the mean of the levels, and the difference of the reference
  level is minus the sum of the others, which gives the reference level a wider prior than
  the others when there are three levels or more. With `:full_dummy`, every level has a
  coefficient, which is added for the sessions of that level. Without an
  [`Intercept`](@ref), each is the value of its level, and every level has the same prior.
  With an `Intercept`, or another predictor coded this way, only the priors tell their
  coefficients apart.
- `name`: the name of the predictor, which is the name of its column, or the names of its
  columns joined by two underscores, as in `diagnosis__site`. The coefficient of a level of
  one column is named after the predictor and the level, such as `diagnosis_clinical`, and
  that of a level of several columns after the level alone, by its symbol name, made as
  [`session_id_to_symbol`](@ref) makes that of a session, such as
  `diagnosis_clinical__site_2`.
- `preprocessing=identity`: a function that the levels go through before they are used. It
  takes a vector with the level of each session in the order of the sessions, its value of
  one column or a `NamedTuple` of its values of several, and returns the vector to use in
  its place, with a level for each session, such as
  `sites -> ifelse.(sites .== 1, "main site", "other sites")`, which puts levels together.
  The reference level is one of the levels that it returns.

Each argument is kept in a field of the same name, with `columns` as a tuple of names.

# Examples
```jldoctest
julia> using Distributions: Normal

julia> CategoricalPredictor((:diagnosis, :site), Normal(0, 1); coding = :effects).name
:diagnosis__site
```
"""
struct CategoricalPredictor{
    Tcolumns<:Tuple{Vararg{Symbol}},Tprior,Treference_level,Tpreprocessing
} <: AbstractRegressionTerm
    columns::Tcolumns
    prior::Tprior
    reference_level::Treference_level
    coding::Union{Nothing,Symbol}
    name::Symbol
    preprocessing::Tpreprocessing

    #Takes one column or several, the prior and the settings, checks the coding when it is given, and is named after the columns unless another name is given
    function CategoricalPredictor(
        columns,
        prior=nothing;
        reference_level=nothing,
        coding::Union{Nothing,Symbol}=nothing,
        name::Union{Nothing,Symbol}=nothing,
        preprocessing=identity,
    )
        columns_tuple = as_tuple(columns)::Tuple{Vararg{Symbol}}
        check_has_columns(columns_tuple, "A CategoricalPredictor")
        coding === nothing || check_coding(coding, "a CategoricalPredictor")

        #With a coefficient for every level, there is no reference level
        if coding === :full_dummy && reference_level !== nothing
            throw(
                ArgumentError(
                    "A CategoricalPredictor with the coding :full_dummy has a coefficient for every level and no reference level, but it was given the reference level $(repr(reference_level)).",
                ),
            )
        end
        predictor_name = something(name, name_of_columns(columns_tuple))
        return new{
            typeof(columns_tuple),
            typeof(prior),
            typeof(reference_level),
            typeof(preprocessing),
        }(
            columns_tuple, prior, reference_level, coding, predictor_name, preprocessing
        )
    end
end

"""
    check_coding(coding, description)

Throw an informative error if `coding`, the coding of the levels of a categorical predictor
given to `description`, such as `"a CategoricalPredictor"`, isn't `:dummy`, `:effects` or
`:full_dummy`. Used by the constructors of [`CategoricalPredictor`](@ref) and
[`DefaultRegressionSettings`](@ref).
"""
function check_coding(coding::Symbol, description::String)
    coding in (:dummy, :effects, :full_dummy) && return nothing
    return throw(
        ArgumentError(
            "The coding of $description is :dummy, where each coefficient is the difference between a level and the reference level, :effects, where each is the difference between a level and the mean of the levels, or :full_dummy, where every level has a coefficient, but it was given $(repr(coding)).",
        ),
    )
end

"""
    Interaction(predictors, prior=nothing; name)

An interaction of the predictors in `predictors`, a tuple of two or more
[`ContinuousPredictor`](@ref)s or [`CategoricalPredictor`](@ref)s of the same
[`Regression`](@ref) or [`VaryingEffects`](@ref), each given by its name or itself.
A predictor given by its name, such as `:age`, is a term there itself, with coefficients of
its own, which are its main effect. A predictor given itself, such as
`ContinuousPredictor(:age)`, is part of the interaction only, which then comes without that
main effect: it has no coefficients of its own, so it is given without a prior, and a
categorical one has a coding and a reference level of its own. With
`Interaction((ContinuousPredictor(:age), CategoricalPredictor(:diagnosis; coding = :full_dummy)))`,
each diagnosis has its own slope of the age.

The interaction has a coefficient for each combination of one coefficient of each
predictor, which is multiplied by the product of their values, as the predictors give them
after coding the levels, with `prior` as its prior, such as `Normal(0, 0.5)`, or with
`nothing` the regression's default prior for an interaction, from its
[`DefaultRegressionPriors`](@ref). Two continuous predictors give one coefficient, a
continuous and a categorical predictor one for each coefficient of the categorical
predictor, and two categorical predictors one for each combination of their coefficients.
In `VaryingEffects` it gives varying slopes, and `prior` is the prior of the standard
deviation of their deviations.

The interaction is named `name`. By default, that is the names of its predictors joined by
`_by_`, as in `diagnosis_by_condition`. Each of its coefficients is named after the
coefficients it multiplies, joined by `_by_`, such as
`diagnosis_clinical_by_condition_punishment`, whatever the interaction itself is named. Each
argument is kept in a field of the same name, with `predictors` as a tuple.

# Examples
```jldoctest
julia> using Distributions: Normal

julia> Interaction((:diagnosis, :condition), Normal(0, 0.5)).name
:diagnosis_by_condition

julia> Interaction((ContinuousPredictor(:age), :diagnosis), Normal(0, 0.5)).name
:age_by_diagnosis
```
"""
struct Interaction{Tpredictors<:Tuple,Tprior} <: AbstractRegressionTerm
    predictors::Tpredictors
    prior::Tprior
    name::Symbol

    #Takes two or more different predictors, each by its name or itself, and the prior, and is named after the predictors unless another name is given
    function Interaction(predictors, prior=nothing; name::Union{Nothing,Symbol}=nothing)
        predictors_tuple = as_tuple(predictors)
        are_predictors = all(
            predictor ->
                predictor isa Union{Symbol,ContinuousPredictor,CategoricalPredictor},
            predictors_tuple,
        )
        if !are_predictors ||
            length(predictors_tuple) < 2 ||
            !allunique(map(name_of_predictor, predictors_tuple))
            throw(
                ArgumentError(
                    "An Interaction multiplies two or more different predictors, each given by its name or itself, such as Interaction((:diagnosis, :condition), Normal(0, 0.5)), but it was given $(repr(predictors)).",
                ),
            )
        end

        #A predictor that is given itself has no coefficients of its own, and so no prior
        foreach(check_has_no_prior_of_its_own, predictors_tuple)
        interaction_name = something(
            name, Symbol(join(map(name_of_predictor, predictors_tuple), "_by_"))
        )
        return new{typeof(predictors_tuple),typeof(prior)}(
            predictors_tuple, prior, interaction_name
        )
    end
end

"""
    name_of_predictor(predictor)

Return the name of `predictor`, a predictor given to an [`Interaction`](@ref): the name
itself for one given by its name, and the name of a [`ContinuousPredictor`](@ref) or a
[`CategoricalPredictor`](@ref) that is given itself. Used by the constructor of
`Interaction`.
"""
name_of_predictor(name::Symbol) = name
function name_of_predictor(predictor::Union{ContinuousPredictor,CategoricalPredictor})
    return predictor.name
end

"""
    check_has_no_prior_of_its_own(predictor)

Throw an informative error if `predictor`, a predictor given to an [`Interaction`](@ref)
itself, has a prior, since it has no coefficients of its own there. A predictor given by its
name passes. Used by the constructor of `Interaction`.
"""
check_has_no_prior_of_its_own(name::Symbol) = nothing
function check_has_no_prior_of_its_own(
    predictor::Union{ContinuousPredictor,CategoricalPredictor}
)
    predictor.prior === nothing && return nothing
    return throw(
        ArgumentError(
            "The predictor $(predictor.name) was given to an Interaction with the prior $(repr(predictor.prior)), but a predictor that is given to an interaction itself has no coefficients of its own, and so no prior. The prior of the interaction comes after its predictors, as in Interaction((ContinuousPredictor(:age), :diagnosis), Normal(0, 0.5)).",
        ),
    )
end

"""
    VaryingEffects(columns, terms...; group_by=nothing, centered=nothing, name)

Effects of a [`Regression`](@ref) that vary between the levels of `columns`, such
as between participants: for each level, a deviation of each coefficient of its `terms`,
from a normal distribution around zero whose standard deviation has the term's prior as its
prior. Varying effects are also called random effects, and the other terms of a regression
fixed effects. The levels are the values of `columns`, a column of the table that the
sessions were split from, or the combinations of the values of several columns given as a
tuple. The terms are an [`Intercept`](@ref), for a varying intercept, and
[`ContinuousPredictor`](@ref)s, [`CategoricalPredictor`](@ref)s and [`Interaction`](@ref)s,
for varying slopes, as in the examples below. A term without a prior has the regression's
default prior for a varying intercept or a varying slope, from its
[`DefaultRegressionPriors`](@ref). Each coefficient has a standard deviation of its own. A
varying slope needs values that differ between the sessions of a level, such as a condition
that changes between the blocks of a participant, and a predictor that an interaction in
varying effects names is a term of the same varying effects. The deviations of the
coefficients of varying effects of one name are correlated with each other, also across the
regressions of different parameters, as [`HierarchicalRegressionParameters`](@ref)
describes.

# Keyword arguments
- `group_by=nothing`: a column of the table that the sessions were split from, or a tuple of
  columns, whose values group the levels, so that each group has a standard deviation of
  its own, such as `:diagnosis` for a clinical and a non-clinical group of participants. The
  sessions of one level must all be in one group. With `nothing`, the levels share one
  standard deviation.
- `centered=nothing`: whether each deviation is sampled from the normal distribution
  directly, with `true`, or non-centered, as a standard normal value which the standard
  deviation scales, with `false`, or with `nothing` as the regression's
  [`DefaultRegressionSettings`](@ref) say, which is `false` unless they say otherwise. The
  non-centered form usually samples better when the data informs each deviation little.
- `name`: the name of the varying effects, which their variables are named under: the name
  of their column, or the names of their columns joined by two underscores, as in
  `id__block`.

Each argument is kept in a field of the same name, with `columns` and `group_by` as tuples
of names, `group_by` being empty without groups, and `terms` as a `NamedTuple` with each
term under its name.

# Examples
```jldoctest
julia> using Distributions: Exponential

julia> by_participant = VaryingEffects(:participant, Intercept(Exponential(1)), ContinuousPredictor(:time, Exponential(0.5)); group_by = :diagnosis);

julia> keys(by_participant.terms), by_participant.group_by
((:intercept, :time), (:diagnosis,))

julia> VaryingEffects((:id, :block), Intercept(Exponential(1))).name
:id__block
```
"""
struct VaryingEffects{
    Tcolumns<:Tuple{Vararg{Symbol}},
    Tterms<:NamedTuple,
    Tgroup_by<:Tuple{Vararg{Symbol}},
    Tcentered<:Union{Nothing,Bool},
} <: AbstractRegressionTerm
    columns::Tcolumns
    terms::Tterms
    group_by::Tgroup_by
    #The choice as it was given, nothing or a Bool, of a type of its own, so that the field has a concrete type, as the
    #choices of a SessionInfo have: Enzyme kills the process when it differentiates a function that returns a struct
    #with a field of a Union type which Julia stores inline, such as Union{Nothing,Bool}, see Enzyme.jl issue 3476
    centered::Tcentered
    name::Symbol

    #Checks its terms, which take the priors of their standard deviations, keeps them under their names, and is named after its columns unless another name is given
    function VaryingEffects(
        columns,
        terms...;
        group_by=nothing,
        centered::Union{Nothing,Bool}=nothing,
        name::Union{Nothing,Symbol}=nothing,
    )
        columns_tuple = as_tuple(columns)::Tuple{Vararg{Symbol}}
        check_has_columns(columns_tuple, "VaryingEffects")
        varying_effects_name = something(name, name_of_columns(columns_tuple))
        description = "the varying effects $varying_effects_name"

        #They need terms, which can't be varying effects themselves
        if isempty(terms)
            throw(
                ArgumentError(
                    "The varying effects $varying_effects_name have no terms. VaryingEffects takes the terms whose coefficients deviate for each level, such as VaryingEffects(:participant, Intercept(Exponential(1))).",
                ),
            )
        end
        if any(term -> term isa VaryingEffects, terms)
            throw(
                ArgumentError(
                    "The varying effects $varying_effects_name have VaryingEffects among their terms, but the terms of varying effects are an Intercept, ContinuousPredictors, CategoricalPredictors and Interactions.",
                ),
            )
        end
        terms_by_name = collect_terms_by_name(terms, description)
        columns_to_group_by =
            group_by === nothing ? () : as_tuple(group_by)::Tuple{Vararg{Symbol}}
        #The choice of centering is kept with its own type, Nothing or Bool, with a branch for each, so that the type is
        #known in each branch
        if centered === nothing
            return new{
                typeof(columns_tuple),
                typeof(terms_by_name),
                typeof(columns_to_group_by),
                Nothing,
            }(
                columns_tuple,
                terms_by_name,
                columns_to_group_by,
                nothing,
                varying_effects_name,
            )
        else
            return new{
                typeof(columns_tuple),typeof(terms_by_name),typeof(columns_to_group_by),Bool
            }(
                columns_tuple,
                terms_by_name,
                columns_to_group_by,
                centered,
                varying_effects_name,
            )
        end
    end
end

"""
    LKJCholeskyPrior(eta)

The prior of the correlations between the deviations of the coefficients of
[`VaryingEffects`](@ref) of one name in a [`HierarchicalRegressionParameters`](@ref): an
LKJ distribution with the shape `eta` over their correlation matrix, sampled as the
matrix's Cholesky factor, with a row and a column for each coefficient, which the model
counts when it is prepared for the sessions. Each inference backend makes a distribution of
its own from it, such as `LKJCholesky` of Distributions.jl. It is given in the
`correlation_priors` of a `HierarchicalRegressionParameters`, or as the default prior
`correlation` of a [`DefaultRegressionPriors`](@ref). `eta` is kept in a field of the same
name, and must be positive.

With `eta = 1`, every correlation matrix is equally likely, as with the default prior of
brms. For two coefficients, this is flat, a uniform prior of their correlation between -1
and 1, but with more coefficients, each correlation's prior narrows around 0. A larger
`eta` makes weak correlations more likely, and a smaller one strong correlations. Since the
data of a study often say little about the correlations, a weakly informative prior, such as
`eta = 2`, often samples better than `eta = 1`, and is often the better choice.

# Examples
```jldoctest
julia> LKJCholeskyPrior(2.0).eta
2.0
```
"""
struct LKJCholeskyPrior{Teta<:Real}
    eta::Teta

    #Takes the shape, which must be positive
    function LKJCholeskyPrior(eta::Real)
        if !(eta > 0)
            throw(
                ArgumentError(
                    "The shape eta of an LKJCholeskyPrior must be positive, but it is $eta."
                ),
            )
        end
        return new{typeof(eta)}(eta)
    end
end

"""
    CorrelationPriorNotGiven()

The marker of a [`DefaultRegressionPriors`](@ref) that isn't given a default prior of
correlations, `correlation`, which differs from `nothing`, which is given for independent
varying effects. Used by `DefaultRegressionPriors` and
[`build_correlated_varying_effects`](@ref).
"""
struct CorrelationPriorNotGiven end

"""
    DefaultRegressionPriors(; intercept=nothing, continuous_predictor=nothing,
                            categorical_predictor=nothing, interaction=nothing,
                            varying_intercept=nothing, varying_slope=nothing,
                            correlation)

The priors of the terms of a regression that are given without one, by their kind:
`intercept` for an [`Intercept`](@ref), `continuous_predictor` for a
[`ContinuousPredictor`](@ref), `categorical_predictor` for a [`CategoricalPredictor`](@ref)
and `interaction` for an [`Interaction`](@ref), and for the terms of
[`VaryingEffects`](@ref) the priors of the standard deviations of their deviations,
`varying_intercept` for an `Intercept` and `varying_slope` for a predictor or an
interaction. A [`HierarchicalRegressionParameters`](@ref) takes them for the regressions of
all its parameters, and a [`Regression`](@ref) for its own terms, which then have
its default priors where it gives one, and those of the `HierarchicalRegressionParameters`
where it gives `nothing`. A term without a prior of its own or a default one is an error.
Each prior is kept in a field of the same name.

`correlation` is the default prior of the correlations between the deviations of the
coefficients of `VaryingEffects` of one name, across the regressions of all parameters, as
`HierarchicalRegressionParameters` describes: an [`LKJCholeskyPrior`](@ref), a distribution
that the inference backend takes, or `nothing` for independent deviations. Unless it is
given, varying effects whose coefficients can be correlated need a prior of their own in the
`correlation_priors` of the `HierarchicalRegressionParameters`. Correlations span the
regressions, so only the default priors of the `HierarchicalRegressionParameters` can give
it, and those of a `Regression` that give it are an error.

# Examples
```jldoctest
julia> using CognitiveModeling: Regression

julia> using Distributions: Normal, Exponential

julia> learning_rate = Regression(Intercept(Normal(0, 1)), ContinuousPredictor(:age), VaryingEffects(:participant, Intercept()); default_priors = DefaultRegressionPriors(; continuous_predictor = Normal(0, 0.5)));

julia> parameters_model = HierarchicalRegressionParameters((; learning_rate); default_priors = DefaultRegressionPriors(; continuous_predictor = Normal(0, 1), varying_intercept = Exponential(1)));

julia> terms = parameters_model.parameters.learning_rate.terms;

julia> terms.age.prior == Normal(0, 0.5), terms.participant.terms.intercept.prior == Exponential(1)
(true, true)
```
"""
struct DefaultRegressionPriors{
    Tintercept,
    Tcontinuous_predictor,
    Tcategorical_predictor,
    Tinteraction,
    Tvarying_intercept,
    Tvarying_slope,
    Tcorrelation,
}
    intercept::Tintercept
    continuous_predictor::Tcontinuous_predictor
    categorical_predictor::Tcategorical_predictor
    interaction::Tinteraction
    varying_intercept::Tvarying_intercept
    varying_slope::Tvarying_slope
    correlation::Tcorrelation

    #Takes the prior of each kind of term, with no prior for a kind that isn't given one, and the default prior of correlations, which is marked as not given unless it is
    function DefaultRegressionPriors(;
        intercept=nothing,
        continuous_predictor=nothing,
        categorical_predictor=nothing,
        interaction=nothing,
        varying_intercept=nothing,
        varying_slope=nothing,
        correlation=CorrelationPriorNotGiven(),
    )
        return new{
            typeof(intercept),
            typeof(continuous_predictor),
            typeof(categorical_predictor),
            typeof(interaction),
            typeof(varying_intercept),
            typeof(varying_slope),
            typeof(correlation),
        }(
            intercept,
            continuous_predictor,
            categorical_predictor,
            interaction,
            varying_intercept,
            varying_slope,
            correlation,
        )
    end
end

"""
    DefaultRegressionSettings(; coding=nothing, centered=nothing)

The settings of the terms of a regression that are given without them: `coding`, the coding
of the levels of a [`CategoricalPredictor`](@ref), which is `:dummy`, `:effects` or
`:full_dummy`, and `centered`, whether the deviations of [`VaryingEffects`](@ref) are
sampled from their normal distribution directly. A
[`HierarchicalRegressionParameters`](@ref) takes them for the regressions of all its
parameters, and a [`Regression`](@ref) for its own terms, which then have its
settings where it gives one, and those of the `HierarchicalRegressionParameters` where it
gives `nothing`. A setting that neither gives is `:dummy` for the coding and `false` for
`centered`. A term's own setting is used when it has one. Each setting is kept in a field of
the same name.

# Examples
```jldoctest
julia> using CognitiveModeling: Regression

julia> using Distributions: Normal, Exponential

julia> learning_rate = Regression(Intercept(Normal(0, 1)), CategoricalPredictor(:diagnosis, Normal(0, 1)), VaryingEffects(:participant, Intercept(Exponential(1))); default_settings = DefaultRegressionSettings(; centered = true));

julia> parameters_model = HierarchicalRegressionParameters((; learning_rate); default_settings = DefaultRegressionSettings(; coding = :effects));

julia> terms = parameters_model.parameters.learning_rate.terms;

julia> terms.diagnosis.coding, terms.participant.centered
(:effects, true)
```
"""
struct DefaultRegressionSettings{
    Tcoding<:Union{Nothing,Symbol},Tcentered<:Union{Nothing,Bool}
}
    coding::Tcoding
    centered::Tcentered

    #Takes the coding of categorical predictors and whether varying effects are centered, with nothing for a setting that isn't given, and checks a coding that is. The keyword form below calls this one, whose types are known in each method
    function DefaultRegressionSettings(
        coding::Tcoding, centered::Tcentered
    ) where {Tcoding<:Union{Nothing,Symbol},Tcentered<:Union{Nothing,Bool}}
        coding === nothing || check_coding(coding, "a DefaultRegressionSettings")
        return new{Tcoding,Tcentered}(coding, centered)
    end
end
function DefaultRegressionSettings(;
    coding::Union{Nothing,Symbol}=nothing, centered::Union{Nothing,Bool}=nothing
)
    return DefaultRegressionSettings(coding, centered)
end

"""
    RegressionOutcome()

The marker for the outcome of the regression, which is the sum of the effects of its terms
for each session, or the values of several regressions in a [`CombinedRegressions`](@ref),
among the parameters of the distribution of a [`DistributionFamily`](@ref): it stands in
the place of the prior of the parameter that the regression gives.
"""
struct RegressionOutcome end

"""
    DistributionFamily(distribution,
                       distribution_parameters=(; outcome=RegressionOutcome());
                       data=nothing, missing_data_values=(missing,))

The `transformation` of a [`Regression`](@ref) or a [`CombinedRegressions`](@ref)
which samples the value of each session from a distribution, with one of its parameters
given by the regression, as in a generalized linear model, or with several regressions as
its parameters, as in a distributional regression.

# Arguments
- `distribution`: the distribution, as a function of its parameters, such as `Normal`,
  `OrderedLogistic` or
  `(mean, dispersion) -> NegativeBinomial(dispersion, dispersion / (dispersion + mean))`. A
  function that the outcome of the regression goes through first is part of it, as in
  `outcome -> Poisson(exp(outcome))`. With a `CombinedRegressions`, the outcome has the
  values of all its regressions, as in `outcomes -> Normal(outcomes.mean, outcomes.sd)`.
- `distribution_parameters::NamedTuple`: the parameters of the distribution, in the order
  in which it takes them, as the priors of a [`HierarchicalParameter`](@ref) are, with
  [`RegressionOutcome`](@ref) for the one that the regression gives and a prior for each of
  the others, such as `(; mean = RegressionOutcome(), sd = Exponential(1))`. Each of the
  others is sampled once, for every session, and their names name their variables. When it
  isn't given, the outcome of the regression is the only parameter of the distribution, as
  for `BernoulliLogit`.

# Keyword arguments
- `data=nothing`: the data that the distribution is fitted to, for a parameter whose value
  was measured in the sessions: the name of a column of the table that the sessions were
  split from, which has one value in each session, or a vector with the value of each
  session, in the order of the sessions. The value of a session is then its value there, in
  the place of a sampled one, and the distribution gives the density of the values, as the
  likelihood of a regression of data does.
- `missing_data_values=(missing,)`: the values in `data` that stand for a missing one, a
  value or a tuple of values, as `missing_action_values` of [`SessionInfo`](@ref) gives
  those of the actions. A session whose value is missing has it sampled from the
  distribution, as every session has without data, in a variable of its own which is named
  after the number of the session, such as `learning_rate.sessions[3].imputed`. It has no
  effect without `data`.

The distribution is kept in the field `distribution`, inside a function which makes it when
it is given as a type, and the parameters in `distribution_parameters`. The field `priors`
has the priors among the parameters, without the outcome of the regression. From a
distribution of vectors or matrices, such as `Dirichlet` or `MvNormal`, each session gets
one. The data is kept in `data` as it was given, and the values that stand for a missing
one in `missing_data_values`, as a tuple. The values of the sessions that the family is
prepared for are in `data_values`, which is `nothing` before that, with
[`ImputedMissingValue`](@ref) for a session whose value is missing. Beside them it keeps
the values of the sessions that have one in `values_in_data`, and the numbers of the
sessions with a value and of those without one in `sessions_with_data` and
`sessions_without_data`, which are `nothing` before it is prepared too.

# Examples
```jldoctest
julia> using Distributions: Normal, Exponential

julia> family = DistributionFamily(Normal, (; mean = RegressionOutcome(), sd = Exponential(1)));

julia> keys(family.priors)
(:sd,)
```
"""
struct DistributionFamily{
    Tdistribution,
    Tdistribution_parameters<:NamedTuple,
    Tpriors<:NamedTuple,
    Tdata<:Union{Nothing,Symbol,AbstractVector},
    Tmissing_data_values<:Tuple,
    Tdata_values<:Union{Nothing,AbstractVector},
    Tvalues_in_data<:Union{Nothing,AbstractVector},
    Tsessions<:Union{Nothing,Vector{Int}},
    Tsession_numbers<:Union{OwnSessionNumbers,SessionNumbersOfModel},
}
    distribution::Tdistribution
    distribution_parameters::Tdistribution_parameters
    priors::Tpriors
    data::Tdata
    missing_data_values::Tmissing_data_values
    data_values::Tdata_values
    values_in_data::Tvalues_in_data
    sessions_with_data::Tsessions
    sessions_without_data::Tsessions
    #The numbers that the values it samples for the sessions are named after, which are those of the sessions it is prepared for
    session_numbers::Tsession_numbers

    #Checks that one parameter is the outcome of the regression, and keeps the priors of the others on their own, in their order, and the data that the family is fitted to
    function DistributionFamily(
        distribution,
        distribution_parameters=(; outcome=RegressionOutcome());
        data=nothing,
        missing_data_values=(missing,),
    )

        #The data are the values of a column, or come in a vector
        if !(data isa Union{Nothing,Symbol,AbstractVector})
            throw(
                ArgumentError(
                    "The data of a DistributionFamily is a column of the sessions' table, given by its name, as in data = :measured_bias, or a vector with the value of each session, but it was given data = $(repr(data)).",
                ),
            )
        end
        missing_values = as_tuple(missing_data_values)

        #The parameters of the distribution must be given in a NamedTuple
        if !(distribution_parameters isa NamedTuple) || isempty(distribution_parameters)
            throw(
                ArgumentError(
                    "A DistributionFamily takes the parameters of its distribution in a NamedTuple, in the order in which the distribution takes them, with RegressionOutcome() for the one that the regression gives and a prior for each of the others, such as (; mean = RegressionOutcome(), sd = Exponential(1)), but it was given $(repr(distribution_parameters)).",
                ),
            )
        end

        #The regression gives one of them
        outcome_names = Tuple(
            name for (name, parameter) in pairs(distribution_parameters) if
            parameter isa RegressionOutcome
        )
        if length(outcome_names) != 1
            throw(
                ArgumentError(
                    "A DistributionFamily has RegressionOutcome() in the place of the one parameter of its distribution that the regression gives, as in (; mean = RegressionOutcome(), sd = Exponential(1)), but it has it for $(isempty(outcome_names) ? "none" : join(outcome_names, " and ")) of $(keys(distribution_parameters)).",
                ),
            )
        end

        #The priors of the parameters that are sampled, in the order of the distribution
        prior_names = Tuple(
            name for (name, parameter) in pairs(distribution_parameters) if
            !(parameter isa RegressionOutcome)
        )
        priors = NamedTuple{prior_names}(distribution_parameters)

        #A distribution given as a type, such as Normal, is kept inside a function which has the type in its own type. A type on its own is only known to be a type when a model is compiled, so that the method to call is looked up on every call, which is slower
        kept_distribution = if distribution isa Type
            ConstructorOf{distribution}()
        else
            distribution
        end
        return new{
            typeof(kept_distribution),
            typeof(distribution_parameters),
            typeof(priors),
            typeof(data),
            typeof(missing_values),
            Nothing,
            Nothing,
            Nothing,
            OwnSessionNumbers,
        }(
            kept_distribution,
            distribution_parameters,
            priors,
            data,
            missing_values,
            nothing,
            nothing,
            nothing,
            nothing,
            OwnSessionNumbers(),
        )
    end

    #The same family with the values of the sessions that it is prepared for, in which those that stand for a missing one are marked: all of them, those of the sessions that have one, and the numbers of the sessions with and without one
    function DistributionFamily(
        family::DistributionFamily{
            Tdistribution,
            Tdistribution_parameters,
            Tpriors,
            Tdata,
            Tmissing_data_values,
            <:Any,
            <:Any,
            <:Any,
            Tsession_numbers,
        },
        data_values::AbstractVector,
    ) where {
        Tdistribution,
        Tdistribution_parameters,
        Tpriors,
        Tdata<:Union{Symbol,AbstractVector},
        Tmissing_data_values,
        Tsession_numbers,
    }
        sessions_without_data = findall(
            session -> data_values[session] isa ImputedMissingValue, eachindex(data_values)
        )
        sessions_with_data = setdiff(eachindex(data_values), sessions_without_data)

        #When every session has a value, the values are a vector of them, and otherwise the values of the sessions that have one are kept beside all of them
        if isempty(sessions_without_data)
            kept_values = data_values isa DataColumn ? data_values.values : data_values
            values_in_data = kept_values
        else
            kept_values = data_values
            values_in_data = map(session -> data_values[session], sessions_with_data)
        end
        return new{
            Tdistribution,
            Tdistribution_parameters,
            Tpriors,
            Tdata,
            Tmissing_data_values,
            typeof(kept_values),
            typeof(values_in_data),
            Vector{Int},
            Tsession_numbers,
        }(
            family.distribution,
            family.distribution_parameters,
            family.priors,
            family.data,
            family.missing_data_values,
            kept_values,
            values_in_data,
            sessions_with_data,
            sessions_without_data,
            family.session_numbers,
        )
    end

    #The same family for sessions that were read from another table than their model was made with, with the numbers that they have in the model
    function DistributionFamily(
        family::DistributionFamily{
            Tdistribution,
            Tdistribution_parameters,
            Tpriors,
            Tdata,
            Tmissing_data_values,
            Tdata_values,
            Tvalues_in_data,
            Tsessions,
        },
        session_numbers::SessionNumbersOfModel,
    ) where {
        Tdistribution,
        Tdistribution_parameters,
        Tpriors,
        Tdata,
        Tmissing_data_values,
        Tdata_values,
        Tvalues_in_data,
        Tsessions,
    }
        return new{
            Tdistribution,
            Tdistribution_parameters,
            Tpriors,
            Tdata,
            Tmissing_data_values,
            Tdata_values,
            Tvalues_in_data,
            Tsessions,
            typeof(session_numbers),
        }(
            family.distribution,
            family.distribution_parameters,
            family.priors,
            family.data,
            family.missing_data_values,
            family.data_values,
            family.values_in_data,
            family.sessions_with_data,
            family.sessions_without_data,
            session_numbers,
        )
    end
end

"""
    RegressionSubmodel(submodel)

The `transformation` of a [`Regression`](@ref) or a [`CombinedRegressions`](@ref)
which gives the values of all sessions with a model of the inference backend. `submodel` is
a function which takes the outcomes of the regression, a vector with one for each session,
and returns a model that returns a vector with the value of each session. The outcome of a
session is what a function would get: the sum of the effects on it, or the values of the
regressions of a `CombinedRegressions` for it. Useful for values that are sampled in
another way than from a [`DistributionFamily`](@ref), and for a function of the outcomes of
all sessions, as a model that samples nothing.

The function is kept in the field `submodel`, which the variables of the model are named
under, as in `bias.submodel.sd`.

# Examples
```julia
using Turing
using Statistics: mean

#The value of each session from a normal distribution around its outcome, sampled non-centered
@model function normal_around_outcomes(outcomes)
    sd ~ Exponential(1)
    deviation_z ~ filldist(Normal(), length(outcomes))
    return outcomes .+ sd .* deviation_z
end
RegressionSubmodel(normal_around_outcomes)

#The difference between the outcome of each session and the mean of all sessions
@model function difference_from_mean(outcomes)
    return outcomes .- mean(outcomes)
end
RegressionSubmodel(difference_from_mean)
```
"""
struct RegressionSubmodel{Tsubmodel}
    submodel::Tsubmodel
end

"""
    build_family_distribution(family, regression_outcome, sampled_values)

Return the distribution that the value of one session is sampled from: the distribution of
`family`, a [`DistributionFamily`](@ref), with `regression_outcome`, the outcome of the
regression for the session, in the place of [`RegressionOutcome`](@ref), and
`sampled_values`, the values of the other parameters in the order of their priors, as a
`NamedTuple` or a tuple, in the places of their priors, as
[`merge_family_arguments`](@ref) arranges them. Used by the models of the inference
backends.
"""
function build_family_distribution(
    family::DistributionFamily, regression_outcome, sampled_values
)
    return family.distribution(
        merge_family_arguments(
            values(family.distribution_parameters),
            regression_outcome,
            values(sampled_values),
        )...,
    )
end

"""
    merge_family_arguments(distribution_parameters, regression_outcome, sampled_values)

Return the arguments of the distribution of a [`DistributionFamily`](@ref), as a tuple in
the order of `distribution_parameters`, a tuple of its parameters: `regression_outcome` in
the place of [`RegressionOutcome`](@ref), and the next of `sampled_values`, a tuple, in the
place of each prior. Used by [`build_family_distribution`](@ref).
"""
merge_family_arguments(::Tuple{}, regression_outcome, ::Tuple{}) = ()

#Each call takes the first of the parameters and calls itself with the remaining ones, so that the compiler knows the type of every argument
function merge_family_arguments(
    distribution_parameters::Tuple{RegressionOutcome,Vararg{Any}},
    regression_outcome,
    sampled_values::Tuple,
)
    return (
        regression_outcome,
        merge_family_arguments(
            Base.tail(distribution_parameters), regression_outcome, sampled_values
        )...,
    )
end
function merge_family_arguments(
    distribution_parameters::Tuple, regression_outcome, sampled_values::Tuple
)
    return (
        first(sampled_values),
        merge_family_arguments(
            Base.tail(distribution_parameters),
            regression_outcome,
            Base.tail(sampled_values),
        )...,
    )
end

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
StatsModels.jl applies it to each row. It is named after what is written: the names of its
functions, the column and its numbers, joined by underscores, with `plus`, `minus`, `times`,
`over` and `power` for the arithmetic operators, as in `log_age`, `age_power_2` and
`age_minus_30_over_10` for `(age - 30) / 10`, and it can be part of an interaction and of
varying effects, as in `log(age) & diagnosis`. A function with anything else in it, such as
a comparison or a function without a name, has no name of this kind and is an error: it is
given after the formula, as a `ContinuousPredictor` with a `name` and a `preprocessing`. So
are a function of the values of all sessions together, such as one that standardizes them,
and a function of a column that is a categorical predictor, which is the `preprocessing` of
its `CategoricalPredictor`. A predictor made from several columns is a column of the table.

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

#Which form a combination has is in its type, so that the values of a session are put together in it without a branch when a model runs
"""
    ArrayForm(dimensions)

The form of a [`CombinedRegressions`](@ref) whose regressions were given in an array of the
size `dimensions`, a tuple with the length of each of its dimensions: the values that the
regressions give one session are put together in an array of that size. Kept in the field
`form` of the combination.
"""
struct ArrayForm{Tdimensions<:Tuple{Vararg{Int}}}
    dimensions::Tdimensions
end

"""
    TupleForm()

The form of a [`CombinedRegressions`](@ref) whose regressions were given in a `Tuple`: the
values that the regressions give one session are put together in a `Tuple`. Kept in the
field `form` of the combination.
"""
struct TupleForm end

"""
    NamedTupleForm()

The form of a [`CombinedRegressions`](@ref) whose regressions were given in a `NamedTuple`:
the values that the regressions give one session are put together in a `NamedTuple`, each
under the name of its regression. Kept in the field `form` of the combination.
"""
struct NamedTupleForm end

"""
    form_of_regressions(regressions)

Return the form that `regressions`, the regressions that a [`CombinedRegressions`](@ref) is
given, are in: an [`ArrayForm`](@ref) with the size of an array, a [`TupleForm`](@ref) for a
`Tuple` and a [`NamedTupleForm`](@ref) for a `NamedTuple`. Used by the constructor of
`CombinedRegressions`.
"""
form_of_regressions(regressions::AbstractArray) = ArrayForm(size(regressions))
form_of_regressions(::Tuple) = TupleForm()
form_of_regressions(::NamedTuple) = NamedTupleForm()

"""
    CombinedRegressions(regressions; transformation=identity, name=nothing)

One parameter of a [`HierarchicalRegressionParameters`](@ref) that several regressions give
to every session together, such as a vector of expected rewards with a regression for each
option, a matrix of the probabilities of moving from each state to each other, the
probabilities of several strategies, or a number which is sampled from a distribution whose
mean and standard deviation have a regression each.

`regressions` has a [`Regression`](@ref) for each part, in an array, such as a
vector or a matrix, a `Tuple` or a `NamedTuple`. Each gives a value for every session, with a
transformation of its own. The values of one session are put together in the form that the
regressions are given in, an array of the same size, a `Tuple` or a `NamedTuple`, and are
the outcome that `transformation` gives the value of the parameter from. Regressions with
the same terms can be given as one `Regression` with several names, which stands
for a `NamedTuple` of them.

An array, a `Tuple`, a `NamedTuple` or a `Regression` with several names that a
`HierarchicalRegressionParameters` is given for a parameter is combined without a
transformation.

# Keyword arguments
- `transformation=identity`: how the values of the sessions are given from the values of the
  regressions, as for a `Regression`: a function of those of one session, such as
  `softmax`, a [`DistributionFamily`](@ref), whose [`RegressionOutcome`](@ref) is those of
  one session, or a [`RegressionSubmodel`](@ref), which takes a vector with those of each
  session.
- `name=nothing`: the name of the parameter, which a `HierarchicalRegressionParameters`
  needs when it isn't given under one, and checks otherwise. Regressions in an array or a
  `Tuple` that have a name give it, and each regression in a `NamedTuple` has the name it is
  given under.

The variables of each regression are named under the parameter and the name of the
regression, as in `bias.mean.coef`, or under `regressions` and its index in an array or a
`Tuple`, as in `expected_rewards.regressions[1].coef` and
`transition_probabilities.regressions[2, 1].coef`, also those of its own transformation,
such as `expected_rewards.regressions[1].sessions`. Those of the transformation of the
combination are named as for a `Regression`, such as `bias.sessions` with a
`DistributionFamily` and `bias.submodel.sd` with a `RegressionSubmodel`, so a regression in
a `NamedTuple` can't have one of these names then. Varying effects of one name are
correlated across the regressions of a parameter, as across parameters.

The regressions are kept in the field `regressions`, as a `Tuple` when they are given in an
array, and the form that they are given in is kept in the field `form`: an `ArrayForm` with
the size of the array in its field `dimensions`, a `TupleForm` or a `NamedTupleForm`. The
transformation and the name are kept in fields of the same name.

# Examples
```julia
using LogExpFunctions: softmax

terms = (Intercept(Normal(0, 1)), ContinuousPredictor(:age, Normal(0, 0.5)))

#A vector with the expected reward of each of three options
expected_rewards = CombinedRegressions(fill(Regression(terms...), 3))

#The probabilities of moving from each of two states to each, from a matrix of regressions, with a softmax over each row
transition_probabilities = CombinedRegressions(
    fill(Regression(terms...), 2, 2);
    transformation = outcomes -> stack(softmax.(eachrow(outcomes)); dims = 1),
)

#The probabilities of three strategies, which a regression for all but the first gives
strategy_probabilities = CombinedRegressions(
    fill(Regression(terms...), 2);
    transformation = outcomes -> softmax([0.0; outcomes]),
)

#A bias from a normal distribution, whose mean depends on the age and whose standard deviation on the diagnosis
bias = CombinedRegressions(
    (;
        mean = Regression(terms...),
        sd = Regression(
            Intercept(Normal(0, 1)), CategoricalPredictor(:diagnosis, Normal(0, 1));
            transformation = exp,
        ),
    );
    transformation = DistributionFamily(outcomes -> Normal(outcomes.mean, outcomes.sd)),
)
```
"""
struct CombinedRegressions{
    Tform<:Union{ArrayForm,TupleForm,NamedTupleForm},
    Tregressions<:Union{Tuple,NamedTuple},
    Ttransformation,
    Tname<:Union{Nothing,Symbol},
}
    regressions::Tregressions
    transformation::Ttransformation
    name::Tname
    form::Tform

    #Takes the regressions in an array, a Tuple or a NamedTuple, which is the form that the values of a session are put together in, and keeps those of an array in a tuple, in the order of the array's elements, with its size, so that the type of each is known when a model is compiled
    function CombinedRegressions(
        regressions::Union{AbstractArray,Tuple,NamedTuple};
        transformation=identity,
        name::Union{Nothing,Symbol}=nothing,
    )
        kept_regressions = regressions isa AbstractArray ? Tuple(regressions) : regressions
        check_can_be_combined(kept_regressions, transformation)
        kept_name = name_of_combination(kept_regressions, name)
        form = form_of_regressions(regressions)
        return new{
            typeof(form),typeof(kept_regressions),typeof(transformation),typeof(kept_name)
        }(
            kept_regressions, transformation, kept_name, form
        )
    end

    #The same combination of other regressions in the same form, those that the HierarchicalRegressionParameters gave their default priors and settings
    function CombinedRegressions(
        combined_regressions::CombinedRegressions{Tform,<:Any,Ttransformation,Tname},
        regressions::Tregressions,
    ) where {Tform,Ttransformation,Tname,Tregressions<:Union{Tuple,NamedTuple}}
        return new{Tform,Tregressions,Ttransformation,Tname}(
            regressions,
            combined_regressions.transformation,
            combined_regressions.name,
            combined_regressions.form,
        )
    end

    #The same combination of other regressions with another transformation, its DistributionFamily with the values that it is conditioned on
    function CombinedRegressions(
        combined_regressions::CombinedRegressions{Tform,<:Any,<:Any,Tname},
        regressions::Tregressions,
        transformation::Ttransformation,
    ) where {
        Tform,
        Tname,
        Tregressions<:Union{Tuple,NamedTuple},
        Ttransformation<:DistributionFamily,
    }
        return new{Tform,Tregressions,Ttransformation,Tname}(
            regressions,
            transformation,
            combined_regressions.name,
            combined_regressions.form,
        )
    end
end

#A regression with several names stands for a NamedTuple of regressions
function CombinedRegressions(parameter_regression::Regression; keyword_arguments...)
    if !(parameter_regression.name isa Tuple)
        throw(
            ArgumentError(
                "CombinedRegressions was given one Regression, which it only takes with several names, as in name = (:left, :right) or @formula(left + right ~ 1 + age). A single regression gives its parameter itself.",
            ),
        )
    end
    return CombinedRegressions(split_by_name(parameter_regression); keyword_arguments...)
end

"""
    check_can_be_combined(regressions, transformation)

Throw an informative error if `regressions`, those that a [`CombinedRegressions`](@ref) was
given, in a tuple or a `NamedTuple`, are none, or include anything but a
[`Regression`](@ref) with one name at most, if one in a `NamedTuple` has another
name than the one it is given under, or the name of a variable of `transformation`, the
transformation of the combination, as [`names_of_variables`](@ref) gives them, or if that is
a `NamedTuple`. Used by the constructor of `CombinedRegressions`.
"""
function check_can_be_combined(regressions::Union{Tuple,NamedTuple}, transformation)

    #It needs regressions, with one name each at most, since a regression with several names is a combination itself
    can_be_part(regression) = regression isa Regression && !(regression.name isa Tuple)
    if isempty(regressions) || !all(can_be_part, values(regressions))
        throw(
            ArgumentError(
                "CombinedRegressions takes a Regression for each part, with one name at most, in an array, a Tuple or a NamedTuple, such as (; left = Regression(Intercept(Normal(0, 1))), right = Regression(Intercept(Normal(0, 1)))), but it was given $(describe_parts(regressions)).",
            ),
        )
    end

    #Each regression has its own transformation, and the combination one for their values together
    if transformation isa NamedTuple
        throw(
            ArgumentError(
                "The transformation of a CombinedRegressions is a NamedTuple with $(keys(transformation)), but it takes the values of all its regressions for a session together, such as softmax. The transformation of each regression is given to its Regression.",
            ),
        )
    end
    regressions isa NamedTuple || return nothing

    #A regression in a NamedTuple is named there, and the names of the transformation's variables are taken
    taken_names = names_of_variables(transformation)
    for (name, regression) in pairs(regressions)
        if !(regression.name === nothing || regression.name === name)
            throw(
                ArgumentError(
                    "CombinedRegressions was given the regression of $(regression.name) under the name $name. The name of a Regression, which the left-hand side of its formula gives, must be the name it is given under.",
                ),
            )
        end
        if haskey(taken_names, name)
            throw(
                ArgumentError(
                    "A regression of a CombinedRegressions whose transformation is a $(nameof(typeof(transformation))) can't be named $name, which is the name of $(getproperty(taken_names, name)). Give it another name.",
                ),
            )
        end
    end
    return nothing
end

"""
    describe_parts(parts)
    describe_part(part)

Return what `parts`, the parts that a [`CombinedRegressions`](@ref) was given, are, or what
one of them is, as text such as `"a Regression and a value of type Int64"`, and
`"none"` without any, for the errors. Used by [`check_can_be_combined`](@ref).
"""
function describe_parts(parts::Union{Tuple,NamedTuple})
    isempty(parts) && return "none"
    return join(map(describe_part, values(parts)), ", ", " and ")
end
function describe_part(part::Regression)
    part.name isa Tuple || return "a Regression"
    return "a Regression with the names $(part.name)"
end
describe_part(part) = "a value of type $(nameof(typeof(part)))"

"""
    name_of_combination(regressions, name)

Return the name of the parameter that a [`CombinedRegressions`](@ref) of `regressions`
gives: `name`, what it was given, or the name of its regressions when they are in an array
or a tuple and have one, which must then be the same, and `nothing` without either. Used by the
constructor of `CombinedRegressions`.
"""
name_of_combination(regressions::NamedTuple, name::Union{Nothing,Symbol}) = name
function name_of_combination(regressions::Tuple, name::Union{Nothing,Symbol})
    names_of_parts = map(regression -> regression.name, regressions)
    names = unique(filter(!isnothing, [name, names_of_parts...]))
    if length(names) > 1
        throw(
            ArgumentError(
                "The regressions of a CombinedRegressions in an array or a Tuple have the name of the parameter that they give together, but the names given are $(join(names, ", ", " and ")). Regressions with names of their own are given in a NamedTuple.",
            ),
        )
    end
    return isempty(names) ? nothing : only(names)
end

"""
    collect_values(combined_regressions, values_of_regressions)

Return the values that the regressions of `combined_regressions`, a
[`CombinedRegressions`](@ref), gave one session, `values_of_regressions`, a tuple in their
order, in the form that the regressions were given in: an array of the same size, the tuple
itself, or a `NamedTuple` with each under the name of its regression. Used by the models of
the inference backends.
"""
function collect_values(
    combined_regressions::CombinedRegressions{<:ArrayForm}, values_of_regressions::Tuple
)
    return reshape([values_of_regressions...], combined_regressions.form.dimensions)
end
function collect_values(::CombinedRegressions{TupleForm}, values_of_regressions::Tuple)
    return values_of_regressions
end
function collect_values(
    ::CombinedRegressions{NamedTupleForm,<:NamedTuple{names}}, values_of_regressions::Tuple
) where {names}
    return NamedTuple{names}(values_of_regressions)
end

"""
    HierarchicalRegressionParameters(parameters; default_priors=DefaultRegressionPriors(),
                                     default_settings=DefaultRegressionSettings(),
                                     correlation_priors=(;),
                                     drop_missing_predictor_rows=false)
    HierarchicalRegressionParameters(regressions...; <keyword arguments>)

The parameter model of a full model which gives each parameter of every session by a
regression on columns of the table that the sessions were split from, such as the age and
the diagnosis of a participant, with varying effects, which are also called random effects.
`parameters` is a `NamedTuple` with a [`Regression`](@ref) for each parameter that
is fitted, which has the terms of its regression and their priors, or with the several
regressions that give the parameter together, as a [`CombinedRegressions`](@ref), or in an
array, a `Tuple` or a `NamedTuple` for one without a transformation. The second form takes
regressions that have a name, such as those written as a formula, whose left-hand side is
the name of the parameter. Useful for estimating the effect of a predictor on a parameter,
or the difference between groups, together with the parameters of the sessions.

# Keyword arguments
- `default_priors=DefaultRegressionPriors()`: the priors of the terms of every regression
  that are given without one, by their kind, as a [`DefaultRegressionPriors`](@ref). The
  default priors of a `Regression` are used instead, where it gives them.
- `default_settings=DefaultRegressionSettings()`: the coding of the categorical predictors
  and whether varying effects are centered, for the terms of every regression that are
  given without them, as a [`DefaultRegressionSettings`](@ref). The default settings of a
  `Regression` are used instead, where it gives them.
- `correlation_priors::NamedTuple=(;)`: the prior of the correlations between the deviations
  of the varying effects of each name, under the name, such as
  `(; participant = LKJCholeskyPrior(2.0), session = nothing)`: an
  [`LKJCholeskyPrior`](@ref), a distribution that the inference backend takes, or `nothing`
  for independent deviations. Varying effects whose name it doesn't give have the default
  prior `correlation` of `default_priors`.
- `drop_missing_predictor_rows::Bool=false`: whether a full model leaves out the sessions
  without a value of a column that the regressions read, as described below.

# Sessions without a predictor
A regression needs the value of every column that it reads in every session: its predictors,
and the columns of the levels and the groups of its varying effects. A session has no value
of a column when the column is `missing` in every one of its rows. By default that is an
error, which names the column, how many sessions have no value of it, and the first of them.
With `drop_missing_predictor_rows = true`, a full model leaves those sessions out before
anything is prepared for them, as a regression of data leaves out the rows with a missing
predictor, and says which with an info message. The sessions that are left are numbered in
their own order, and keep their data identifiers. The data of a
[`DistributionFamily`](@ref) isn't a predictor: a session without it has its value sampled.

# Correlated varying effects
The deviations of the coefficients of [`VaryingEffects`](@ref) of one name, such as
`participant`, are correlated with each other across the regressions of all parameters:
intercepts with slopes, and the varying effects of one parameter with those of another.
Their correlation matrix has the prior that `correlation_priors` gives under their name, or
else the default prior of correlations in `default_priors`, and varying effects whose
coefficients can be correlated need one of them, as every coefficient needs a prior. An
[`LKJCholeskyPrior`](@ref) with `eta = 1`, the default of brms, makes every correlation
matrix equally likely, and a larger `eta`, such as 2, makes weak correlations more likely,
which often samples better. Giving the varying effects of one parameter a name of their own
keeps them apart from the others. The varying effects of one name must be over the same
columns, and grouped by the same columns, with a correlation matrix for each group when they
are grouped. Centered varying effects aren't correlated, and a prior of their correlations
in `correlation_priors` is an error. The correlation matrix is a variable of its own, named
after the varying effects under `varying_effects`, as in
`varying_effects.participant.correlation`, and the variables of each coefficient keep their
names.

The regressions are kept in the field `parameters`, each with its terms given their default
priors and settings and those of a parameter with several in a `CombinedRegressions`, and
the default priors and settings, `correlation_priors` and `drop_missing_predictor_rows` in
fields of the same name.

A full model builds the design of every regression once, before it is made, from the table
that [`MultipleSessionsInfo`](@ref) keeps, so sessions that were prepared one at a time can
only have an intercept. The field `designs` is `nothing` until then, and afterwards has,
for each parameter, the design of its regression, or those of the regressions of a
`CombinedRegressions` in a `Tuple` or a `NamedTuple`, each with:
- `coefficient_priors` and `design_columns`: the prior of each coefficient of the intercept,
  the predictors and the interactions, and the values it is multiplied by, one for every
  session, under the name of the coefficient: 1 for the intercept, the values of a
  continuous predictor, and those of the coefficients of a categorical predictor and of an
  interaction, as [`CategoricalPredictor`](@ref) and [`Interaction`](@ref) describe them.
- `reference_levels`: the reference level of each categorical predictor, which is `nothing`
  with the coding `:full_dummy`, and under the name of an interaction those of the
  categorical predictors it was given themselves, in a `NamedTuple`.
- `levels_of_predictors`: the levels of each categorical predictor, in the order of their
  first session, in the same places. A design for the sessions of another table keeps them,
  with the reference levels, so that the coefficients stay those of the model.
- `varying_effects`: for the varying effects of each column, the prior of the standard
  deviation of the deviations of each of their coefficients, `coefficient_sd_priors`, which
  is a `NamedTuple` with the prior under the symbol name of each group when the levels are
  grouped, the values that the deviations are multiplied by, `design_columns`, the
  `reference_levels` and the `levels_of_predictors` of their predictors, whether they are
  `centered`, and `levels`. These
  have the level of every session, `level_of_each_session`, the number of levels,
  `n_levels`, the symbol name of each level, `level_symbol_names`, and `groups`, which is
  `nothing` without groups and otherwise has the group of every level,
  `group_of_each_level`, the number of groups, `n_groups`, and the symbol name of each
  group, `group_symbol_names`. `new_levels` is `nothing`, except for the sessions of
  another table with levels that the model doesn't have, such as a new participant: it then
  has their `n_levels`, their `level_symbol_names` and their `groups` in the same way, and
  their sessions have the numbers after those of the model's levels. `correlated_rows` is
  `nothing` for independent varying effects, and otherwise has the rows of their
  coefficients among those of the correlated varying effects of their name.

The field `correlations` is `nothing` until then as well, and afterwards has, under the name
of each of the correlated varying effects, their prior, `prior`, which is a `NamedTuple`
with the prior under the symbol name of each group when the levels are grouped, the number
of their coefficients, `n_coefficients`, the regression and the name of each coefficient, in
the order of the rows and columns of the correlation matrix, `coefficient_paths`, the names
of the coefficients of each regression, as the names of a `NamedTuple` without values,
`coefficients_of_regressions`, the place of each regression among the parameters,
`places_of_regressions`, the rows of each regression's coefficients, `rows`, and their
`levels`. A regression has the name of its parameter there, and one of several the name that
its variables are under, such as `Symbol("expected_rewards.regressions[1]")`.

# Examples
```julia
using Turing
using LogExpFunctions: logistic

parameters_model = HierarchicalRegressionParameters(
    (;
        learning_rate = Regression(
            Intercept(Normal(0, 1)),
            ContinuousPredictor(:age, Normal(0, 0.5)),
            CategoricalPredictor(:diagnosis, Normal(0, 1); reference_level = "control"),
            CategoricalPredictor(:condition, Normal(0, 1)),
            Interaction((:diagnosis, :condition), Normal(0, 0.5)),
            VaryingEffects(
                :participant,
                Intercept(),
                CategoricalPredictor(:condition);
                group_by = :diagnosis,
            ),
            VaryingEffects((:id, :block), Intercept(); name = :session);
            transformation = logistic,
        ),
        inverse_temperature = Regression(
            Intercept(Normal(0, 1)),
            VaryingEffects((:id, :block), Intercept(); name = :session);
            transformation = exp,
            #Its own default prior of a varying intercept, used instead of the one below
            default_priors = DefaultRegressionPriors(;
                varying_intercept = Exponential(0.5)
            ),
        ),
    );
    default_priors = DefaultRegressionPriors(;
        varying_intercept = Exponential(1),
        varying_slope = Exponential(0.5),
        correlation = LKJCholeskyPrior(2.0),
    ),
    #The varying effects of the sessions are independent
    correlation_priors = (; session = nothing),
)
```
"""
struct HierarchicalRegressionParameters{
    Tparameters<:NamedTuple,
    Tdesigns<:Union{Nothing,NamedTuple},
    Tdefault_priors<:DefaultRegressionPriors,
    Tdefault_settings<:DefaultRegressionSettings,
    Tcorrelation_priors<:NamedTuple,
    Tcorrelations<:Union{Nothing,NamedTuple},
} <: AbstractParametersModel
    parameters::Tparameters
    designs::Tdesigns
    default_priors::Tdefault_priors
    default_settings::Tdefault_settings
    correlation_priors::Tcorrelation_priors
    correlations::Tcorrelations
    drop_missing_predictor_rows::Bool

    #Takes a regression for each parameter, or several which are combined, and gives the terms of each regression their default priors and settings, and the priors of the correlations of varying effects by their names. The designs of the regressions and the correlated varying effects aren't built yet
    function HierarchicalRegressionParameters(
        parameters::NamedTuple;
        default_priors::DefaultRegressionPriors=DefaultRegressionPriors(),
        default_settings::DefaultRegressionSettings=DefaultRegressionSettings(),
        correlation_priors::NamedTuple=(;),
        drop_missing_predictor_rows::Bool=false,
    )
        #The regression of each parameter, or the combination of several
        parameter_names = keys(parameters)
        regressions_of_parameters = NamedTuple{parameter_names}(
            map(regression_of_parameter, parameter_names, values(parameters))
        )

        #Every regression, whichever parameter it belongs to, with the defaults of its terms
        (; regressions) = flatten_regressions(regressions_of_parameters)
        regression_names = keys(regressions)
        regressions_with_defaults = NamedTuple{regression_names}(
            map(
                (name, regression) -> with_default_priors_and_settings(
                    regression, default_priors, default_settings, name
                ),
                regression_names,
                values(regressions),
            ),
        )

        #The priors of correlations are given under the names of varying effects of the regressions
        check_correlation_priors(correlation_priors, regressions_with_defaults)

        #The regressions of each parameter again, with their defaults
        with_defaults = map(
            with_regressions,
            regressions_of_parameters,
            regroup_by_parameter(regressions_of_parameters, regressions_with_defaults),
        )
        return new{
            typeof(with_defaults),
            Nothing,
            typeof(default_priors),
            typeof(default_settings),
            typeof(correlation_priors),
            Nothing,
        }(
            with_defaults,
            nothing,
            default_priors,
            default_settings,
            correlation_priors,
            nothing,
            drop_missing_predictor_rows,
        )
    end

    #The same model with the designs of its regressions and its correlated varying effects, for the sessions it is prepared for, and with its regressions as they are prepared for them, with the values that their distribution families are conditioned on
    function HierarchicalRegressionParameters(
        parameters_model::HierarchicalRegressionParameters,
        parameters::NamedTuple,
        designs::NamedTuple,
        correlations::NamedTuple,
    )
        return new{
            typeof(parameters),
            typeof(designs),
            typeof(parameters_model.default_priors),
            typeof(parameters_model.default_settings),
            typeof(parameters_model.correlation_priors),
            typeof(correlations),
        }(
            parameters,
            designs,
            parameters_model.default_priors,
            parameters_model.default_settings,
            parameters_model.correlation_priors,
            correlations,
            parameters_model.drop_missing_predictor_rows,
        )
    end
end

#Regressions that have names are given for the parameters of those names, such as regressions written as formulas
function HierarchicalRegressionParameters(
    regression::Union{Regression,CombinedRegressions},
    regressions::Union{Regression,CombinedRegressions}...;
    keyword_arguments...,
)
    return HierarchicalRegressionParameters(
        collect_regressions_by_name((regression, regressions...)); keyword_arguments...
    )
end

#It gives the parameters it has regressions for
function parameter_names(parameters_model::HierarchicalRegressionParameters)
    return keys(parameters_model.parameters)
end
#A transformation that is a model of the inference backend samples the values of the sessions in its own way, by their place, so such a model only takes its own sessions in their order
function takes_other_sessions(parameters_model::HierarchicalRegressionParameters)
    return !any(has_regression_submodel, values(parameters_model.parameters))
end

"""
    has_regression_submodel(regression)

Return whether `regression`, the [`Regression`](@ref) or the [`CombinedRegressions`](@ref)
of a parameter, has a [`RegressionSubmodel`](@ref) as a transformation, its own or that of
one of the regressions of a combination. Used by [`takes_other_sessions`](@ref).
"""
function has_regression_submodel(regression::Regression)
    return regression.transformation isa RegressionSubmodel
end
function has_regression_submodel(combined_regressions::CombinedRegressions)
    return combined_regressions.transformation isa RegressionSubmodel ||
           any(has_regression_submodel, values(combined_regressions.regressions))
end

#The design of every regression is built once, when a full model is prepared, and kept in the field for the designs, with the correlated varying effects, whose coefficients come from the designs. The values that distribution families are conditioned on are read then too, and kept in the families
function prepare_parameters_model(
    parameters_model::HierarchicalRegressionParameters, sessions_info::MultipleSessionsInfo
)
    return prepare_regressions(parameters_model, sessions_info, nothing)
end

#For the sessions of another table, the design of every regression keeps the levels that it has in the model, of its categorical predictors and of its varying effects, so that the sessions get the coefficients and the deviations that were estimated for their levels
function prepare_parameters_model(
    parameters_model::HierarchicalRegressionParameters,
    sessions_info::MultipleSessionsInfo,
    prepared_before::HierarchicalRegressionParameters,
)
    #The levels to keep are in the designs that the model was prepared with
    designs_before = prepared_before.designs
    if designs_before === nothing
        throw(
            ArgumentError(
                "A HierarchicalRegressionParameters is prepared for the sessions of another table with the model as it was prepared for the sessions of the first, whose levels it keeps, but it was given one that wasn't prepared, which has no designs.",
            ),
        )
    end
    return prepare_regressions(
        parameters_model,
        sessions_info,
        flatten_by_regression(parameters_model.parameters, designs_before),
    )
end

"""
    flatten_by_regression(parameters, values_of_parameters)

Return `values_of_parameters`, a `NamedTuple` with something of the regressions of each
parameter in `parameters` under the name of the parameter, such as the designs of a prepared
[`HierarchicalRegressionParameters`](@ref), by regression: that of every regression under
its name, as [`flatten_regressions`](@ref) names them, which is what
[`regroup_by_parameter`](@ref) makes it from. Used by [`prepare_parameters_model`](@ref) for
the sessions of another table.
"""
function flatten_by_regression(parameters::NamedTuple, values_of_parameters::NamedTuple)
    names = Symbol[]
    values_of_regressions = Any[]
    for (parameter_name, regression) in pairs(parameters)
        places = places_of_regressions(Val(parameter_name), regression)
        value = getproperty(values_of_parameters, parameter_name)
        if regression isa CombinedRegressions
            append!(names, map(name_of_place, values(places)))
            append!(values_of_regressions, values(value))
        else
            push!(names, name_of_place(places))
            push!(values_of_regressions, value)
        end
    end
    return NamedTuple{Tuple(names)}(Tuple(values_of_regressions))
end

"""
    prepare_regressions(parameters_model, sessions_info, designs_of_fit)

Return `parameters_model`, a [`HierarchicalRegressionParameters`](@ref), prepared for the
sessions in `sessions_info`: with the design of every regression, from
[`build_regression_design`](@ref), the correlated varying effects, and the values of the
data of its distribution families. `designs_of_fit` is `nothing`, or, for the sessions of
another table than the model was made with, a `NamedTuple` with the design that each
regression has in the model under its name, whose levels the designs keep. Used by
[`prepare_parameters_model`](@ref).
"""
function prepare_regressions(
    parameters_model::HierarchicalRegressionParameters,
    sessions_info::MultipleSessionsInfo,
    designs_of_fit::Union{Nothing,NamedTuple},
)
    #A regression needs the value of every column that it reads in every session
    check_predictors_of_every_session(parameters_model, sessions_info)

    (; regressions) = flatten_regressions(parameters_model.parameters)
    names = keys(regressions)
    designs = NamedTuple{names}(
        map(names, values(regressions)) do name, regression
            design_of_fit = if designs_of_fit === nothing
                nothing
            else
                getproperty(designs_of_fit, name)
            end
            return build_regression_design(sessions_info, regression, name, design_of_fit)
        end,
    )
    designs_of_fit === nothing || inform_of_new_levels(designs)
    correlations = build_correlated_varying_effects(parameters_model, designs)
    designs_of_parameters = regroup_by_parameter(
        parameters_model.parameters, with_correlated_rows(designs, correlations)
    )
    parameter_names = keys(parameters_model.parameters)
    parameters = NamedTuple{parameter_names}(
        map(
            (name, regression) -> with_data_values(sessions_info, regression, name),
            parameter_names,
            values(parameters_model.parameters),
        ),
    )
    return HierarchicalRegressionParameters(
        parameters_model, parameters, designs_of_parameters, correlations
    )
end

## The sessions without a predictor ##

#A regression needs the value of every column that it reads in every session. A session without one is an error, or is left out of the full model when the parameter model says so, as a regression of data leaves out the rows with a missing predictor
"""
    columns_read_by(term)

Return the names of the columns of the table that `term`, a term of a
[`Regression`](@ref), reads, in a tuple: the column of a
[`ContinuousPredictor`](@ref), the columns of a [`CategoricalPredictor`](@ref), those of the
predictors that an [`Interaction`](@ref) was given themselves, and for
[`VaryingEffects`](@ref) the columns of their levels, those that they are grouped by and
those of their terms. A predictor given by its name is a term of its own, and an
[`Intercept`](@ref) reads no column. Used by [`columns_read_by_regressions`](@ref).
"""
columns_read_by(::Intercept) = ()
columns_read_by(::Symbol) = ()
columns_read_by(term::ContinuousPredictor) = (term.column,)
columns_read_by(term::CategoricalPredictor) = term.columns
function columns_read_by(term::Interaction)
    return Tuple(Iterators.flatten(map(columns_read_by, term.predictors)))
end
function columns_read_by(term::VaryingEffects)
    columns_of_terms = Iterators.flatten(map(columns_read_by, values(term.terms)))
    return (term.columns..., term.group_by..., columns_of_terms...)
end

"""
    columns_read_by_regressions(parameters_model)

Return the names of the columns that the regressions of `parameters_model`, a
[`HierarchicalRegressionParameters`](@ref), read from the table of the sessions, as their
predictors and as the levels and the groups of their varying effects, each once, in the
order in which the regressions read them. The data of a [`DistributionFamily`](@ref) isn't
among them, since a session without it has its value sampled. Used by
[`sessions_without_predictors`](@ref).
"""
function columns_read_by_regressions(parameters_model::HierarchicalRegressionParameters)
    (; regressions) = flatten_regressions(parameters_model.parameters)
    columns = Symbol[]
    for regression in values(regressions), term in values(regression.terms)
        for column in columns_read_by(term)
            column in columns || push!(columns, column)
        end
    end
    return columns
end

"""
    sessions_without_predictors(parameters_model, sessions_info)

Return the columns that the regressions of `parameters_model`, a
[`HierarchicalRegressionParameters`](@ref), read in which a session of `sessions_info` has
no value, each as a pair of its name and the numbers of the sessions without one, in the
order of [`columns_read_by_regressions`](@ref). A session has no value of a column when the
column is `missing` in every one of its rows. Sessions without a table, and a column that
the table doesn't have, are left for the errors of the functions that read the columns.
Used by [`sessions_to_leave_out`](@ref) and [`check_predictors_of_every_session`](@ref).
"""
function sessions_without_predictors(
    parameters_model::HierarchicalRegressionParameters, sessions_info::MultipleSessionsInfo
)
    sessions_of_columns = Pair{Symbol,Vector{Int}}[]
    table = sessions_info.table
    table isa NamedTuple || return sessions_of_columns
    for column in columns_read_by_regressions(parameters_model)
        haskey(table, column) || continue
        values_of_sessions = session_column_values(sessions_info, column)
        without_value = findall(values -> all(ismissing, values), values_of_sessions)
        isempty(without_value) || push!(sessions_of_columns, column => without_value)
    end
    return sessions_of_columns
end

"""
    describe_sessions_without_predictors(sessions_of_columns, sessions_info)

Return a description of `sessions_of_columns`, the columns in which sessions of
`sessions_info` have no value, from [`sessions_without_predictors`](@ref): each column with
the data identifiers of its sessions, of which the first few are named, as in
`age in the sessions "a" and "c"; site in the session "b"`. Used by
[`sessions_to_leave_out`](@ref).
"""
function describe_sessions_without_predictors(
    sessions_of_columns::Vector{Pair{Symbol,Vector{Int}}},
    sessions_info::MultipleSessionsInfo,
)
    descriptions = map(sessions_of_columns) do (column, sessions)
        named = map(repr, sessions_info.session_ids[first(sessions, 5)])
        n_others = length(sessions) - length(named)
        identifiers = if n_others > 0
            "$(join(named, ", ")) and $n_others others"
        else
            join(named, ", ", " and ")
        end
        return "$column in the session$(length(sessions) == 1 ? "" : "s") $identifiers"
    end
    return join(descriptions, "; ")
end

#With the flag, the sessions without a predictor are left out of the full model, with a message that names them, since data that isn't used should be seen to be left out
function sessions_to_leave_out(
    parameters_model::HierarchicalRegressionParameters, sessions_info::MultipleSessionsInfo
)
    parameters_model.drop_missing_predictor_rows || return Int[]
    sessions_of_columns = sessions_without_predictors(parameters_model, sessions_info)
    isempty(sessions_of_columns) && return Int[]
    left_out = sort!(unique(Iterators.flatten(map(last, sessions_of_columns))))
    @info "HierarchicalRegressionParameters leaves $(length(left_out)) of the $(n_sessions(sessions_info)) sessions out of the full model, since drop_missing_predictor_rows is true and they have no value of a column that its regressions read: $(describe_sessions_without_predictors(sessions_of_columns, sessions_info))."
    return left_out
end

"""
    check_predictors_of_every_session(parameters_model, sessions_info)

Throw an `ArgumentError` if a session of `sessions_info` has no value of a column that the
regressions of `parameters_model`, a [`HierarchicalRegressionParameters`](@ref), read, as
[`sessions_without_predictors`](@ref) finds them. The error names the first such column, how
many sessions have no value of it, and the first of them. Used by
[`prepare_parameters_model`](@ref).
"""
function check_predictors_of_every_session(
    parameters_model::HierarchicalRegressionParameters, sessions_info::MultipleSessionsInfo
)
    sessions_of_columns = sessions_without_predictors(parameters_model, sessions_info)
    isempty(sessions_of_columns) && return nothing
    column, sessions = first(sessions_of_columns)
    return throw(
        ArgumentError(
            "HierarchicalRegressionParameters reads the column $column, which is missing in $(length(sessions)) of the $(n_sessions(sessions_info)) sessions, the first of them $(repr(sessions_info.session_ids[first(sessions)])). A regression needs the value of every column that it reads in every session. With drop_missing_predictor_rows = true, a full model leaves the sessions without one out.",
        ),
    )
end

"""
    with_data_values(sessions_info, regression, parameter_name)

Return `regression`, the [`Regression`](@ref) or the [`CombinedRegressions`](@ref)
of the parameter `parameter_name`, with the values of the data of its
[`DistributionFamily`](@ref) for the sessions in `sessions_info` kept in the family, as
[`transformation_with_data_values`](@ref) gives it, and the regressions of a combination in
the same way. A regression without a family that has data is returned as it is. Used by
[`prepare_parameters_model`](@ref).
"""
function with_data_values(
    sessions_info::MultipleSessionsInfo,
    parameter_regression::Regression,
    parameter_name::Symbol,
)
    transformation = transformation_with_data_values(
        sessions_info, parameter_regression.transformation, parameter_name
    )
    transformation === parameter_regression.transformation && return parameter_regression
    return Regression(parameter_regression, transformation)
end
function with_data_values(
    sessions_info::MultipleSessionsInfo,
    combined_regressions::CombinedRegressions,
    parameter_name::Symbol,
)
    regressions = map(
        regression -> with_data_values(sessions_info, regression, parameter_name),
        combined_regressions.regressions,
    )
    transformation = transformation_with_data_values(
        sessions_info, combined_regressions.transformation, parameter_name
    )
    if transformation === combined_regressions.transformation
        return CombinedRegressions(combined_regressions, regressions)
    end
    return CombinedRegressions(combined_regressions, regressions, transformation)
end

"""
    transformation_with_data_values(sessions_info, transformation, parameter_name)

Return `transformation`, the transformation of a regression of the parameter
`parameter_name`, as it is, unless it is a [`DistributionFamily`](@ref) with data, which is
returned with the values of the sessions in `sessions_info` in its field `data_values`, as
[`read_data_values`](@ref) reads them. Used by [`with_data_values`](@ref).
"""
function transformation_with_data_values(::MultipleSessionsInfo, transformation, ::Symbol)
    return transformation
end
function transformation_with_data_values(
    sessions_info::MultipleSessionsInfo, family::DistributionFamily, parameter_name::Symbol
)
    #The values that the family samples for the sessions are named after the numbers of the sessions, which those of another table than the model was made with bring along
    family = with_session_numbers(family, sessions_info.session_numbers)
    family.data === nothing && return family
    return DistributionFamily(
        family,
        read_data_values(
            sessions_info, family.data, family.missing_data_values, parameter_name
        ),
    )
end

"""
    with_session_numbers(family, session_numbers)

Return `family`, a [`DistributionFamily`](@ref), with `session_numbers` as the numbers that
the values which it samples for the sessions are named after: the family itself for sessions
numbered as they come, with [`OwnSessionNumbers`](@ref), which is what a family has until
then, and a copy with the numbers of a [`SessionNumbersOfModel`](@ref) for sessions that
were read from another table than their model was made with. Used by
[`transformation_with_data_values`](@ref).
"""
with_session_numbers(family::DistributionFamily, ::OwnSessionNumbers) = family
function with_session_numbers(
    family::DistributionFamily, session_numbers::SessionNumbersOfModel
)
    return DistributionFamily(family, session_numbers)
end

#The values that stand for a missing one are marked as those of the actions of a session are, so that the same values are missing in both, and a session without one gets its value sampled
"""
    read_data_values(sessions_info, data, missing_data_values, parameter_name)

Return the values of the data of a [`DistributionFamily`](@ref) of the parameter
`parameter_name`, as a vector with the value of each session in `sessions_info`: the value
of the column `data` in every session, from [`read_one_value_of_each_session`](@ref), or the
vector `data` itself, which must have a value for each session. The values that stand for a
missing one, in the tuple `missing_data_values`, are [`ImputedMissingValue`](@ref), as
[`mark_missing_values`](@ref) marks them. Data without a value for any session is an error.
Used by [`transformation_with_data_values`](@ref).
"""
function read_data_values(
    sessions_info::MultipleSessionsInfo,
    column::Symbol,
    missing_data_values::Tuple,
    parameter_name::Symbol,
)
    values = read_one_value_of_each_session(
        sessions_info,
        column,
        "HierarchicalRegressionParameters reads the data of $parameter_name from";
        missing_allowed=true,
    )
    return mark_missing_data_values(
        values, missing_data_values, parameter_name, "the column $column"
    )
end
function read_data_values(
    sessions_info::MultipleSessionsInfo,
    values::AbstractVector,
    missing_data_values::Tuple,
    parameter_name::Symbol,
)
    if length(values) != n_sessions(sessions_info)
        throw(
            ArgumentError(
                "HierarchicalRegressionParameters was given the data of $parameter_name as a vector of $(length(values)) values, but there are $(n_sessions(sessions_info)) sessions. The data of a DistributionFamily has the value of each session, in the order of the sessions.",
            ),
        )
    end
    return mark_missing_data_values(
        values, missing_data_values, parameter_name, "a vector of values"
    )
end

"""
    mark_missing_data_values(values, missing_data_values, parameter_name, described_data)

Return `values`, the value of each session in the data of a [`DistributionFamily`](@ref) of
the parameter `parameter_name`, with those that stand for a missing one, in the tuple
`missing_data_values`, as [`ImputedMissingValue`](@ref), as
[`mark_missing_values`](@ref) marks them. It is an error when no session has a value, which
says what the data is with `described_data`, as in `"the column measured_bias"`. Used by
[`read_data_values`](@ref).
"""
function mark_missing_data_values(
    values::AbstractVector,
    missing_data_values::Tuple,
    parameter_name::Symbol,
    described_data::String,
)
    marked = mark_missing_values(values, missing_data_values, true)

    #Asserted to be a Bool, since for an AbstractVector of unknown type all could return something else, which JET reports
    if all(value -> value isa ImputedMissingValue, marked)::Bool
        throw(
            ArgumentError(
                "HierarchicalRegressionParameters reads the data of $parameter_name from $described_data, which has no value for any session. A DistributionFamily without data samples the value of every session.",
            ),
        )
    end
    return marked
end

"""
    regression_of_parameter(name, regression)

Return the regression of the parameter `name` from what a
[`HierarchicalRegressionParameters`](@ref) was given for it: a
[`Regression`](@ref) or a [`CombinedRegressions`](@ref) as it is, after checking
that its name, when it has one, is the name it is given under, and a `CombinedRegressions`
of several regressions in an array, a `Tuple` or a `NamedTuple`, or of one with several
names. Anything else is an informative error. Used by the constructor of
`HierarchicalRegressionParameters`.
"""
function regression_of_parameter(name::Symbol, regression::Regression)
    #A regression with several names stands for several regressions, those of the parts of this parameter
    regression.name isa Tuple && return CombinedRegressions(regression)
    check_given_under_its_name(name, regression)
    return regression
end
function regression_of_parameter(name::Symbol, combined_regressions::CombinedRegressions)
    check_given_under_its_name(name, combined_regressions)
    return combined_regressions
end
function regression_of_parameter(
    name::Symbol, regressions::Union{AbstractArray,Tuple,NamedTuple}
)
    return regression_of_parameter(name, CombinedRegressions(regressions))
end
function regression_of_parameter(name::Symbol, given)
    return throw(
        ArgumentError(
            "HierarchicalRegressionParameters takes a Regression for each parameter, such as Regression(Intercept(Normal(0, 1)), VaryingEffects(:participant, Intercept(Exponential(1)))), or several which are combined, in a CombinedRegressions, an array, a Tuple or a NamedTuple, but for $name it was given $(repr(given)).",
        ),
    )
end

"""
    check_given_under_its_name(name, regression)

Throw an informative error if `regression`, a [`Regression`](@ref) or a
[`CombinedRegressions`](@ref) that was given for the parameter `name`, has another name, as
from the left-hand side of its formula. Used by [`regression_of_parameter`](@ref).
"""
function check_given_under_its_name(
    name::Symbol, regression::Union{Regression,CombinedRegressions}
)
    regression.name === nothing && return nothing
    regression.name === name && return nothing
    return throw(
        ArgumentError(
            "HierarchicalRegressionParameters was given the regression of $(regression.name) for the parameter $name. The name of a $(nameof(typeof(regression))), which the left-hand side of a formula gives, must be the name it is given under.",
        ),
    )
end

"""
    collect_regressions_by_name(regressions)

Return `regressions`, a tuple of [`Regression`](@ref)s and
[`CombinedRegressions`](@ref), in a `NamedTuple` with each under its name, and those that a
`Regression` with several names stands for under theirs. One without a name, and a
name that is given twice, are informative errors. Used by the constructor of
[`HierarchicalRegressionParameters`](@ref) that takes regressions without the names of their
parameters.
"""
function collect_regressions_by_name(regressions::Tuple)
    by_name = map(regressions) do regression
        if regression.name === nothing
            throw(
                ArgumentError(
                    "HierarchicalRegressionParameters was given a $(nameof(typeof(regression))) without a name. Give it under the name of its parameter in a NamedTuple, as in (; bias = Regression(Intercept(Normal(0, 1)))), or give it the name itself, as in name = :bias, or by the left-hand side of a formula.",
                ),
            )
        end
        regression.name isa Tuple && return split_by_name(regression)
        return NamedTuple{(regression.name,)}((regression,))
    end

    #Each parameter has one regression, or one combination
    names = collect(Iterators.flatten(map(keys, by_name)))
    repeated_names = unique(name for name in names if count(==(name), names) > 1)
    if !isempty(repeated_names)
        throw(
            ArgumentError(
                "HierarchicalRegressionParameters was given more than one regression of $(join(repeated_names, ", ", " and ")). Several regressions that give one parameter together are given in a CombinedRegressions.",
            ),
        )
    end
    return merge(by_name...)
end

"""
    places_of_regressions(Val(parameter_name), regression)

Return the place among the parameters of `regression`, the [`Regression`](@ref) of
the parameter `parameter_name`, a tuple with the name of the parameter,
`(Val(parameter_name),)`, or those of the regressions of a [`CombinedRegressions`](@ref),
in a tuple or a `NamedTuple`, as it keeps them: with the name of the regression after that
of the parameter, as in `(Val(:bias), Val(:mean))`, or with `regressions` and its index in
an array or a `Tuple`, a tuple of numbers, as in
`(Val(:expected_rewards), Val(:regressions), (2,))` and
`(Val(:transition_probabilities), Val(:regressions), (2, 1))`. The variables of a regression
are named after its place, as [`name_of_place`](@ref) writes it. Used by
[`flatten_regressions`](@ref), [`regroup_by_parameter`](@ref) and the models of the
inference backends.
"""
places_of_regressions(parameter_name::Val, ::Regression) = (parameter_name,)
function places_of_regressions(
    parameter_name::Val, ::CombinedRegressions{NamedTupleForm,<:NamedTuple{names}}
) where {names}
    return NamedTuple{names}(map(name -> (parameter_name, name), map(Val, names)))
end
function places_of_regressions(
    parameter_name::Val, combined_regressions::CombinedRegressions
)
    return map(
        index -> (parameter_name, Val(:regressions), index),
        indices_of_regressions(combined_regressions),
    )
end

"""
    indices_of_regressions(combined_regressions)

Return the index of each regression of `combined_regressions`, a
[`CombinedRegressions`](@ref) of regressions in an array or a `Tuple`, as a tuple of
numbers, in the order that it keeps the regressions in: its index in the array, such as
`(2, 1)` in a matrix, or its number in the `Tuple`, such as `(2,)`. Used by
[`places_of_regressions`](@ref).
"""
function indices_of_regressions(combined_regressions::CombinedRegressions{<:ArrayForm})
    cartesian_indices = CartesianIndices(combined_regressions.form.dimensions)
    return ntuple(
        number -> Tuple(cartesian_indices[number]),
        Val(length(combined_regressions.regressions)),
    )
end
function indices_of_regressions(combined_regressions::CombinedRegressions{TupleForm})
    return ntuple(number -> (number,), Val(length(combined_regressions.regressions)))
end

"""
    name_of_place(place)

Return the name of the regression at `place`, as [`places_of_regressions`](@ref) gives it,
which is the name that its variables are under, such as `:bias`, `Symbol("bias.mean")`,
`Symbol("expected_rewards.regressions[2]")` or
`Symbol("transition_probabilities.regressions[2, 1]")`. Used by
[`flatten_regressions`](@ref) and [`regroup_by_parameter`](@ref).
"""
name_of_place(::Tuple{Val{name}}) where {name} = name
function name_of_place(::Tuple{Val{name},Val{part}}) where {name,part}
    return Symbol(name, ".", part)
end
function name_of_place(
    place::Tuple{Val{name},Val{group},Tuple{Vararg{Int}}}
) where {name,group}
    return Symbol(name, ".", group, "[", join(last(place), ", "), "]")
end

"""
    flatten_regressions(parameters)

Return every regression in `parameters`, the [`Regression`](@ref) or the
[`CombinedRegressions`](@ref) of each parameter, whichever parameter it belongs to, in the
`NamedTuple` `regressions`, each under its name, as [`name_of_place`](@ref) gives it, and
its place among the parameters, as [`places_of_regressions`](@ref) gives it, under the same
name in `places`. The defaults, the design and the correlations of the varying effects of a
regression are the same for one that gives a parameter on its own as for one of several, so
they are worked out in this form. Used by the constructor of
[`HierarchicalRegressionParameters`](@ref), by [`prepare_parameters_model`](@ref) and by
[`build_correlated_varying_effects`](@ref).
"""
function flatten_regressions(parameters::NamedTuple)
    regressions = Regression[]
    places = Tuple[]
    for (parameter_name, regression) in pairs(parameters)
        places_of_parameter = places_of_regressions(Val(parameter_name), regression)
        if regression isa CombinedRegressions
            append!(regressions, values(regression.regressions))
            append!(places, values(places_of_parameter))
        else
            push!(regressions, regression)
            push!(places, places_of_parameter)
        end
    end
    names = Tuple(map(name_of_place, places))
    return (;
        regressions=NamedTuple{names}(Tuple(regressions)),
        places=NamedTuple{names}(Tuple(places)),
    )
end

"""
    regroup_by_parameter(parameters, values_of_regressions)

Return `values_of_regressions`, a `NamedTuple` with something of every regression in
`parameters` under its name, as [`flatten_regressions`](@ref) names them, such as its
design, by parameter again: that of the one regression of a parameter, and those of a
[`CombinedRegressions`](@ref) in a tuple or a `NamedTuple`, as it keeps its regressions.
Used by the constructor of [`HierarchicalRegressionParameters`](@ref) and by
[`prepare_parameters_model`](@ref).
"""
function regroup_by_parameter(parameters::NamedTuple, values_of_regressions::NamedTuple)
    value_at(place) = getproperty(values_of_regressions, name_of_place(place))
    parameter_names = keys(parameters)
    return NamedTuple{parameter_names}(
        map(parameter_names, values(parameters)) do parameter_name, regression
            places = places_of_regressions(Val(parameter_name), regression)
            return if regression isa CombinedRegressions
                map(value_at, places)
            else
                value_at(places)
            end
        end,
    )
end

"""
    with_regressions(regression, regressions)

Return `regression`, the [`Regression`](@ref) or the [`CombinedRegressions`](@ref)
of a parameter, with `regressions` in the place of its own: the one regression itself, or
the combination of the others in the same form. Used by the constructor of
[`HierarchicalRegressionParameters`](@ref).
"""
with_regressions(::Regression, regression::Regression) = regression
function with_regressions(
    combined_regressions::CombinedRegressions, regressions::Union{Tuple,NamedTuple}
)
    return CombinedRegressions(combined_regressions, regressions)
end

"""
    name_of_columns(columns)

Return the name of a term that reads `columns`, a tuple of names: the name of a single
column, or the names of several joined by two underscores, as the parts of the symbol name
of a session are, such as `id__block`. Used by the constructors of
[`CategoricalPredictor`](@ref) and [`VaryingEffects`](@ref).
"""
name_of_columns(columns::Tuple{Symbol}) = only(columns)
name_of_columns(columns::Tuple{Vararg{Symbol}}) = Symbol(join(columns, "__"))

"""
    check_has_columns(columns, description)

Throw an informative error if `columns`, the tuple of columns given to a term, is empty.
`description` names the kind of term, such as `"A CategoricalPredictor"`. Used by the
constructors of [`CategoricalPredictor`](@ref) and [`VaryingEffects`](@ref).
"""
function check_has_columns(columns::Tuple{Vararg{Symbol}}, description::String)
    isempty(columns) || return nothing
    return throw(
        ArgumentError(
            "$description reads one column or several, such as :diagnosis or (:diagnosis, :site), but it was given none.",
        ),
    )
end

"""
    with_default_priors_and_settings(parameter_regression, model_default_priors,
                                     model_default_settings, parameter_name)

Return `parameter_regression`, the [`Regression`](@ref) of the parameter
`parameter_name`, with the terms without a prior given the default prior of their kind, and
those without a coding or a choice of centering the default settings: those of the
regression where it gives them, and otherwise those of the
[`HierarchicalRegressionParameters`](@ref), `model_default_priors` and
`model_default_settings`, as [`merge_default_priors`](@ref) and
[`merge_default_settings`](@ref) merge them. A term without a prior is an error. Used by the
constructor of `HierarchicalRegressionParameters`.
"""
function with_default_priors_and_settings(
    parameter_regression::Regression,
    model_default_priors::DefaultRegressionPriors,
    model_default_settings::DefaultRegressionSettings,
    parameter_name::Symbol,
)
    #Correlations span the regressions, so only the model gives their default prior
    own_correlation = parameter_regression.default_priors.correlation
    if !(own_correlation isa CorrelationPriorNotGiven)
        throw(
            ArgumentError(
                "The default priors of the regression of $parameter_name give the correlations the prior $(repr(own_correlation)), but correlations are between the varying effects of one name in the regressions of all parameters, so their default prior is given to the HierarchicalRegressionParameters, as in default_priors = DefaultRegressionPriors(; correlation = LKJCholeskyPrior(1.0)), and the prior of the varying effects of one name in its correlation_priors.",
            ),
        )
    end
    default_priors = merge_default_priors(
        model_default_priors, parameter_regression.default_priors
    )
    default_settings = merge_default_settings(
        model_default_settings, parameter_regression.default_settings
    )
    description = "the regression of $parameter_name"

    #The terms without a prior take the default prior of their kind, and those without a coding or a choice of centering the default ones
    terms = map(values(parameter_regression.terms)) do term
        with_prior = with_default_prior(term, default_priors)
        return with_default_settings(with_prior, default_settings, description)
    end

    #Every coefficient needs a prior
    foreach(term -> check_has_prior(term, description), terms)
    return Regression(
        parameter_regression, NamedTuple{keys(parameter_regression.terms)}(terms)
    )
end

"""
    merge_default_priors(model_default_priors, own_default_priors)

Return the default priors of one regression: each of its own, those of its
[`Regression`](@ref), that is given, and where it gives `nothing`, the one of the
[`HierarchicalRegressionParameters`](@ref), whose default prior of correlations it has.
Used by [`with_default_priors_and_settings`](@ref).
"""
function merge_default_priors(
    model_default_priors::DefaultRegressionPriors,
    own_default_priors::DefaultRegressionPriors,
)
    own_or_model(field) = something(
        getfield(own_default_priors, field), Some(getfield(model_default_priors, field))
    )
    return DefaultRegressionPriors(;
        intercept=own_or_model(:intercept),
        continuous_predictor=own_or_model(:continuous_predictor),
        categorical_predictor=own_or_model(:categorical_predictor),
        interaction=own_or_model(:interaction),
        varying_intercept=own_or_model(:varying_intercept),
        varying_slope=own_or_model(:varying_slope),
        correlation=model_default_priors.correlation,
    )
end
"""
    merge_default_settings(model_default_settings, own_default_settings)

Return the default settings of one regression: each of its own, those of its
[`Regression`](@ref), that is given, and where it gives `nothing`, the one of the
[`HierarchicalRegressionParameters`](@ref), and where neither gives one, the coding `:dummy`
and non-centered deviations. Used by [`with_default_priors_and_settings`](@ref).
"""
function merge_default_settings(
    model_default_settings::DefaultRegressionSettings,
    own_default_settings::DefaultRegressionSettings,
)
    return DefaultRegressionSettings(;
        coding=something(
            own_default_settings.coding, model_default_settings.coding, :dummy
        ),
        centered=something(
            own_default_settings.centered, model_default_settings.centered, false
        ),
    )
end

"""
    with_default_prior(term, default_priors)

Return `term`, a term given to a [`Regression`](@ref), with the prior of its kind
in `default_priors`, a [`DefaultRegressionPriors`](@ref), when it has no prior, and
[`VaryingEffects`](@ref) with the prior of the standard deviation of each of their terms
that has none. Terms with a prior are returned as they are. Used by
[`with_default_priors_and_settings`](@ref).
"""
with_default_prior(term, ::DefaultRegressionPriors) = term
function with_default_prior(
    term::Union{Intercept,ContinuousPredictor,CategoricalPredictor,Interaction},
    default_priors::DefaultRegressionPriors,
)
    term.prior === nothing || return term
    return with_prior(term, getfield(default_priors, default_prior_field(term)))
end
function with_default_prior(
    varying_effects::VaryingEffects, default_priors::DefaultRegressionPriors
)
    terms = map(values(varying_effects.terms)) do term
        term.prior === nothing || return term
        return with_prior(term, getfield(default_priors, varying_default_prior_field(term)))
    end
    return VaryingEffects(
        varying_effects.columns,
        terms...;
        group_by=varying_effects.group_by,
        centered=varying_effects.centered,
        name=varying_effects.name,
    )
end

"""
    with_default_settings(term, default_settings, description)

Return `term`, a term of `description`, such as `"the regression of learning_rate"`, with
the settings in `default_settings`, a [`DefaultRegressionSettings`](@ref) which gives each,
that it was given without: the coding of a [`CategoricalPredictor`](@ref), also of one that
an [`Interaction`](@ref) was given itself, and for [`VaryingEffects`](@ref) whether they are
centered and the coding of their categorical predictors. A term's own settings are kept,
and anything else is returned as it is. A reference level is an error when the default
coding is `:full_dummy`, which has none. Used by
[`with_default_priors_and_settings`](@ref).
"""
with_default_settings(term, ::DefaultRegressionSettings, description::String) = term
function with_default_settings(
    predictor::CategoricalPredictor,
    default_settings::DefaultRegressionSettings,
    description::String,
)
    predictor.coding === nothing || return predictor

    #The coding with a coefficient for every level has no reference level
    if default_settings.coding === :full_dummy && predictor.reference_level !== nothing
        throw(
            ArgumentError(
                "The categorical predictor $(predictor.name) of $description has the reference level $(repr(predictor.reference_level)), but it takes the coding :full_dummy from the DefaultRegressionSettings, which has a coefficient for every level and no reference level. Give the predictor a coding of its own, such as coding = :dummy.",
            ),
        )
    end
    return CategoricalPredictor(
        predictor.columns,
        predictor.prior;
        reference_level=predictor.reference_level,
        coding=default_settings.coding,
        name=predictor.name,
        preprocessing=predictor.preprocessing,
    )
end
function with_default_settings(
    interaction::Interaction,
    default_settings::DefaultRegressionSettings,
    description::String,
)
    predictors = map(
        predictor -> with_default_settings(predictor, default_settings, description),
        interaction.predictors,
    )
    return Interaction(predictors, interaction.prior; name=interaction.name)
end
function with_default_settings(
    varying_effects::VaryingEffects,
    default_settings::DefaultRegressionSettings,
    description::String,
)
    terms = map(
        term -> with_default_settings(term, default_settings, description),
        values(varying_effects.terms),
    )
    return VaryingEffects(
        varying_effects.columns,
        terms...;
        group_by=varying_effects.group_by,
        centered=something(varying_effects.centered, default_settings.centered),
        name=varying_effects.name,
    )
end

"""
    default_prior_field(term)

Return the name of the field of a [`DefaultRegressionPriors`](@ref) with the default prior
of `term`, a term of a [`Regression`](@ref) other than [`VaryingEffects`](@ref),
such as `:continuous_predictor` for a [`ContinuousPredictor`](@ref). Used by
[`with_default_prior`](@ref) and [`check_has_prior`](@ref).
"""
default_prior_field(::Intercept) = :intercept
default_prior_field(::ContinuousPredictor) = :continuous_predictor
default_prior_field(::CategoricalPredictor) = :categorical_predictor
default_prior_field(::Interaction) = :interaction

"""
    varying_default_prior_field(term)

Return the name of the field of a [`DefaultRegressionPriors`](@ref) with the default prior
of the standard deviation of `term`, a term of [`VaryingEffects`](@ref):
`:varying_intercept` for an [`Intercept`](@ref), and `:varying_slope` for a predictor or an
[`Interaction`](@ref). Used by [`with_default_prior`](@ref) and [`check_has_prior`](@ref).
"""
varying_default_prior_field(::Intercept) = :varying_intercept
function varying_default_prior_field(
    ::Union{ContinuousPredictor,CategoricalPredictor,Interaction}
)
    return :varying_slope
end

"""
    check_has_prior(term, description)

Throw an informative error if `term`, a term of `description`, such as
`"the regression of learning_rate"`, after it was given the default priors, has no prior,
or if a term of [`VaryingEffects`](@ref) has none, naming the field of
[`DefaultRegressionPriors`](@ref) that would give it one. Used by
[`with_default_priors_and_settings`](@ref).
"""
function check_has_prior(
    term::Union{Intercept,ContinuousPredictor,CategoricalPredictor,Interaction},
    description::String,
)
    term.prior === nothing || return nothing
    field = default_prior_field(term)
    return throw(
        ArgumentError(
            "The term $(term.name) of $description has no prior. Give it one, as in ContinuousPredictor(:age, Normal(0, 1)), or give default_priors = DefaultRegressionPriors(; $field = Normal(0, 1)) to the HierarchicalRegressionParameters, or to the Regression, for every term of its kind without one.",
        ),
    )
end
function check_has_prior(varying_effects::VaryingEffects, description::String)
    for term in values(varying_effects.terms)
        term.prior === nothing || continue
        field = varying_default_prior_field(term)
        throw(
            ArgumentError(
                "The term $(term.name) of the varying effects $(varying_effects.name) of $description has no prior. Give it the prior of the standard deviation of its deviations, as in Intercept(Exponential(1)), or give default_priors = DefaultRegressionPriors(; $field = Exponential(1)) to the HierarchicalRegressionParameters, or to the Regression, for every term of its kind without one.",
            ),
        )
    end
    return nothing
end

"""
    with_prior(term, prior)

Return `term` with `prior` as its prior, and its other settings as they are. Used by
[`with_default_prior`](@ref).
"""
with_prior(term::Intercept, prior) = Intercept(prior; name=term.name)
function with_prior(term::ContinuousPredictor, prior)
    return ContinuousPredictor(
        term.column, prior; name=term.name, preprocessing=term.preprocessing
    )
end
function with_prior(term::CategoricalPredictor, prior)
    return CategoricalPredictor(
        term.columns,
        prior;
        reference_level=term.reference_level,
        coding=term.coding,
        name=term.name,
        preprocessing=term.preprocessing,
    )
end
function with_prior(term::Interaction, prior)
    return Interaction(term.predictors, prior; name=term.name)
end

"""
    collect_terms_by_name(terms, description)

Return `terms`, the terms given to a [`Regression`](@ref) or to
[`VaryingEffects`](@ref), as a `NamedTuple` with each term under its name, after checking
that each is an [`AbstractRegressionTerm`](@ref), that their names differ, that there is one
[`Intercept`](@ref) at most, and that each [`Interaction`](@ref) multiplies predictors among
them, or ones it was given themselves. `description` says what was given the terms, such as
`"a Regression"`, for the errors. Used by the constructors of `Regression`
and `VaryingEffects`.
"""
function collect_terms_by_name(terms::Tuple, description::String)

    #Each term must be one of the kinds of terms
    for term in terms
        if !(term isa AbstractRegressionTerm)
            throw(
                ArgumentError(
                    "The terms given to $description include $(repr(term)), which isn't a term of a regression. The terms are an Intercept, ContinuousPredictors, CategoricalPredictors, Interactions and VaryingEffects, such as ContinuousPredictor(:age, Normal(0, 1)).",
                ),
            )
        end
    end

    #Every term needs a name of its own, and there is one intercept at most
    names = map(term -> term.name, terms)
    check_unique_term_names(names, description)
    if count(term -> term isa Intercept, terms) > 1
        throw(
            ArgumentError(
                "The terms of $description include more than one Intercept, but a regression has one intercept at most.",
            ),
        )
    end
    terms_by_name = NamedTuple{names}(terms)

    #An interaction multiplies predictors among the terms
    for term in terms
        term isa Interaction && check_interaction_terms(term, terms_by_name, description)
    end
    return terms_by_name
end

"""
    check_unique_term_names(term_names, description)

Throw an informative error if two terms in `term_names`, the names of the terms given to
`description`, such as `"a Regression"`, are the same. Used by
[`collect_terms_by_name`](@ref).
"""
function check_unique_term_names(term_names, description::String)
    allunique(term_names) && return nothing
    repeated_names = unique(name for name in term_names if count(==(name), term_names) > 1)
    return throw(
        ArgumentError(
            "The terms of $description must each have a name of their own, but more than one is named $(join(repeated_names, ", ")). A term is named after its column or columns, and an interaction after its predictors, unless it is given another name, as in ContinuousPredictor(:age; name = :years).",
        ),
    )
end

"""
    check_interaction_terms(interaction, terms_by_name, description)

Throw an informative error if `interaction`, an [`Interaction`](@ref), multiplies a
predictor given by its name that isn't in `terms_by_name`, the terms given to `description`
under their names, or that isn't a [`ContinuousPredictor`](@ref) or a
[`CategoricalPredictor`](@ref) there. A predictor that the interaction was given itself
needs no term. Used by [`collect_terms_by_name`](@ref).
"""
function check_interaction_terms(
    interaction::Interaction, terms_by_name::NamedTuple, description::String
)
    for name in interaction.predictors
        name isa Symbol || continue
        if !haskey(terms_by_name, name)
            throw(
                ArgumentError(
                    "The interaction $(interaction.name) of $description multiplies $name, which isn't one of its terms. Its terms are $(keys(terms_by_name)). A predictor without a term of its own is given to the interaction itself, as in Interaction((ContinuousPredictor(:age), :diagnosis)).",
                ),
            )
        end
        term = getproperty(terms_by_name, name)
        if !(term isa Union{ContinuousPredictor,CategoricalPredictor})
            throw(
                ArgumentError(
                    "The interaction $(interaction.name) of $description multiplies $name, which is of type $(nameof(typeof(term))), but an interaction multiplies ContinuousPredictors and CategoricalPredictors.",
                ),
            )
        end
    end
    return nothing
end

"""
    describe_columns(columns)

Return how `columns`, a tuple of names, is named in an error message: as `the column age`
for one, and as `the columns (:diagnosis, :site)` for several. Used by the errors of
[`build_contrast_columns`](@ref).
"""
describe_columns(columns::Tuple{Symbol}) = "the column $(only(columns))"
describe_columns(columns::Tuple{Vararg{Symbol}}) = "the columns $columns"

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

"""
    build_regression_design(sessions_info, parameter_regression, parameter_name,
                            design_of_fit=nothing)

Return the design of the regression of the parameter `parameter_name` for the sessions in
`sessions_info`, as [`HierarchicalRegressionParameters`](@ref) keeps it in its field
`designs`: the prior and the values of each coefficient of the intercept, the predictors and
the interactions, from [`build_coefficients`](@ref), and the design of the varying effects
of each column, from [`build_varying_effects_design`](@ref).

For the sessions of another table than the model was made with, `design_of_fit` is the
design that the regression has for the sessions of that table. The design then keeps the
levels of its categorical predictors, with their reference levels, and the levels and the
groups of its varying effects, so that it has the same coefficients and deviations: the
sessions can have fewer of them, in any order. A level of a categorical predictor or a group
that `design_of_fit` doesn't have is an error, and a level of varying effects that it
doesn't have comes after its levels, as [`find_levels_among_those_of_fit`](@ref) describes.
Used by [`prepare_parameters_model`](@ref).
"""
function build_regression_design(
    sessions_info::MultipleSessionsInfo,
    parameter_regression::Regression,
    parameter_name::Symbol,
    design_of_fit=nothing,
)

    #The coefficients of the intercept, the predictors and the interactions, with the values that each is multiplied by
    non_varying_terms = select_terms(
        term -> !(term isa VaryingEffects), parameter_regression.terms
    )
    coefficients = build_coefficients(
        sessions_info,
        non_varying_terms,
        parameter_name,
        "the regression of $parameter_name",
        levels_of_fit(design_of_fit),
    )

    #The level of every session for the varying effects of each column, and the values that their deviations are multiplied by
    varying_effects = select_terms(
        term -> term isa VaryingEffects, parameter_regression.terms
    )
    varying_effects_names = keys(varying_effects)
    varying_effects_designs = NamedTuple{varying_effects_names}(
        map(varying_effects_names) do name
            design_of_fit_of_column = if design_of_fit === nothing
                nothing
            else
                getproperty(design_of_fit.varying_effects, name)
            end
            return build_varying_effects_design(
                sessions_info,
                getproperty(varying_effects, name),
                parameter_name,
                design_of_fit_of_column,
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

#A design built for the sessions of another table keeps the levels and the reference levels that the fit found for its categorical predictors, so that the coefficients of the levels are those of the fit, whichever levels that table has and in whichever order
"""
    levels_of_fit(design_of_fit)

Return what a design keeps of `design_of_fit`, the design of a regression or of its varying
effects for the sessions that the model was made with, for its categorical predictors: their
levels, `levels_of_predictors`, and their `reference_levels`, in a `NamedTuple`, or `nothing`
when `design_of_fit` is `nothing`, for the design of those sessions themselves. Used by
[`build_regression_design`](@ref) and [`build_varying_effects_design`](@ref).
"""
levels_of_fit(::Nothing) = nothing
function levels_of_fit(design_of_fit::NamedTuple)
    return (;
        levels_of_predictors=design_of_fit.levels_of_predictors,
        reference_levels=design_of_fit.reference_levels,
    )
end

"""
    levels_of_fit_of_term(kept, name, term)

Return what `term`, a term named `name`, keeps of `kept`, the levels and the reference levels
of the fit from [`levels_of_fit`](@ref): for a [`CategoricalPredictor`](@ref) its `levels`
and its `reference_level`, for an [`Interaction`](@ref) those of the categorical predictors
that it was given themselves, under their names, and `nothing` for any other term, and when
`kept` is `nothing`. Used by [`build_coefficients`](@ref).
"""
levels_of_fit_of_term(::Nothing, ::Symbol, term) = nothing
levels_of_fit_of_term(kept::NamedTuple, ::Symbol, term) = nothing
function levels_of_fit_of_term(kept::NamedTuple, name::Symbol, ::CategoricalPredictor)
    return (;
        levels=getproperty(kept.levels_of_predictors, name),
        reference_level=getproperty(kept.reference_levels, name),
    )
end
function levels_of_fit_of_term(kept::NamedTuple, name::Symbol, ::Interaction)
    return (;
        levels_of_predictors=get(kept.levels_of_predictors, name, (;)),
        reference_levels=get(kept.reference_levels, name, (;)),
    )
end

"""
    build_coefficients(sessions_info, terms, parameter_name, description, kept=nothing)

Return the coefficients of `terms`, a `NamedTuple` with an intercept, predictors and
interactions of `description`, such as `"the regression of learning_rate"`, for the
sessions in `sessions_info`, as a `NamedTuple` with the prior of each coefficient, `priors`,
and the values it is multiplied by in every session, `columns`, both under the name of the
coefficient and in the order of the terms, and with the reference level of each categorical
predictor, `reference_levels`, and its levels in their order, `levels_of_predictors`, under
the names of the predictors, and those of the categorical predictors that an interaction was
given themselves in a `NamedTuple` under the name of the interaction. The coefficients of
each term come from [`build_term_columns`](@ref) and [`build_interaction_columns`](@ref),
and must have names of their own. For the sessions of another table than the model was made
with, `kept` has the levels and the reference levels of the fit, from
[`levels_of_fit`](@ref), which the categorical predictors keep. Used by
[`build_regression_design`](@ref) and [`build_varying_effects_design`](@ref).
"""
function build_coefficients(
    sessions_info::MultipleSessionsInfo,
    terms::NamedTuple,
    parameter_name::Symbol,
    description::String,
    kept=nothing,
)

    #The intercept and the predictors first, since an interaction multiplies the columns of predictors
    columns_of_predictors = Dict{Symbol,Any}()
    for (name, term) in pairs(terms)
        term isa Interaction && continue
        columns_of_predictors[name] = build_term_columns(
            sessions_info, term, parameter_name, levels_of_fit_of_term(kept, name, term)
        )
    end

    #Then every term's coefficients in the order of the terms, each with the prior of its term
    coefficient_names = Symbol[]
    coefficient_priors = Any[]
    coefficient_columns = Vector{Float64}[]
    reference_levels = Pair{Symbol,Any}[]
    levels_of_predictors = Pair{Symbol,Any}[]
    for (name, term) in pairs(terms)
        columns_of_term = if term isa Interaction
            build_interaction_columns(
                sessions_info,
                term,
                columns_of_predictors,
                parameter_name,
                description,
                levels_of_fit_of_term(kept, name, term),
            )
        else
            columns_of_predictors[name]
        end
        append!(coefficient_names, columns_of_term.names)
        append!(coefficient_columns, columns_of_term.columns)
        append!(coefficient_priors, fill(term.prior, length(columns_of_term.names)))
        if term isa CategoricalPredictor
            push!(reference_levels, name => columns_of_term.reference_level)
            push!(levels_of_predictors, name => columns_of_term.levels)
        elseif term isa Interaction && !isempty(columns_of_term.reference_levels)
            push!(reference_levels, name => columns_of_term.reference_levels)
            push!(levels_of_predictors, name => columns_of_term.levels_of_predictors)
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
    build_term_columns(sessions_info, term, parameter_name, kept=nothing)

Return the coefficients of `term`, an [`Intercept`](@ref) or a predictor in the regression
of the parameter `parameter_name`, for the sessions in `sessions_info`, as a `NamedTuple`
with the name of each coefficient, `names`, and the values it is multiplied by in every
session, `columns`: 1 for the intercept, the values of a continuous predictor, and the
columns of the levels of a categorical predictor, from [`build_contrast_columns`](@ref),
with its `reference_level` and its `levels`. For the sessions of another table than the
model was made with, `kept` has the levels and the reference level that a categorical
predictor keeps, from [`levels_of_fit_of_term`](@ref). Used by [`build_coefficients`](@ref).
"""
function build_term_columns(
    sessions_info::MultipleSessionsInfo,
    term::Intercept,
    parameter_name::Symbol,
    kept=nothing,
)
    return (; names=[term.name], columns=[ones(n_sessions(sessions_info))])
end
function build_term_columns(
    sessions_info::MultipleSessionsInfo,
    term::ContinuousPredictor,
    parameter_name::Symbol,
    kept=nothing,
)
    values = read_predictor_values(sessions_info, term, parameter_name)
    return (; names=[term.name], columns=[values])
end
function build_term_columns(
    sessions_info::MultipleSessionsInfo,
    term::CategoricalPredictor,
    parameter_name::Symbol,
    kept=nothing,
)
    return build_contrast_columns(sessions_info, term, parameter_name, kept)
end

"""
    read_predictor_values(sessions_info, predictor, parameter_name)

Return the value of the column of `predictor`, a [`ContinuousPredictor`](@ref), in every
session, as a vector of `Float64`, for the regression of the parameter `parameter_name`,
after the values went through the predictor's preprocessing, with
[`preprocess_column`](@ref). A value that isn't a number is an error. Used by
[`build_term_columns`](@ref).
"""
function read_predictor_values(
    sessions_info::MultipleSessionsInfo,
    predictor::ContinuousPredictor,
    parameter_name::Symbol,
)
    column = predictor.column
    values = preprocess_column(
        predictor,
        read_one_value_of_each_session(
            sessions_info,
            column,
            "HierarchicalRegressionParameters predicts $parameter_name from",
        ),
        parameter_name,
    )
    for value in values
        if !(value isa Real)
            throw(
                ArgumentError(
                    "HierarchicalRegressionParameters predicts $parameter_name from the column $column as a continuous predictor, but it has the value $(repr(value))$(describe_preprocessed(predictor)), which isn't a number. Give it as a CategoricalPredictor instead.",
                ),
            )
        end
    end
    return Float64[value for value in values]
end

"""
    preprocess_column(predictor, column, parameter_name)

Return what the preprocessing of `predictor`, a [`ContinuousPredictor`](@ref) or a
[`CategoricalPredictor`](@ref) in the regression of the parameter `parameter_name`, makes of
`column`, a vector with its value or its level in every session. It is an error when the
function doesn't return a vector with an element for each session. Used by
[`read_predictor_values`](@ref) and [`build_contrast_columns`](@ref).
"""
function preprocess_column(
    predictor::Union{ContinuousPredictor,CategoricalPredictor},
    column::AbstractVector,
    parameter_name::Symbol,
)
    preprocessed = predictor.preprocessing(column)
    if !(preprocessed isa AbstractVector) || length(preprocessed) != length(column)
        throw(
            ArgumentError(
                "The preprocessing of the predictor $(predictor.name) of $parameter_name takes a vector with the value of each of the $(length(column)) sessions and must return a vector with one for each of them, but it returned $(summary(preprocessed)).",
            ),
        )
    end
    return preprocessed
end

"""
    describe_preprocessed(predictor)

Return `" after its preprocessing"` for a predictor with a preprocessing of its own, and an
empty string for one without, for the errors about the values of its column. Used by
[`read_predictor_values`](@ref) and [`build_contrast_columns`](@ref).
"""
function describe_preprocessed(predictor::Union{ContinuousPredictor,CategoricalPredictor})
    return predictor.preprocessing === identity ? "" : " after its preprocessing"
end

"""
    build_contrast_columns(sessions_info, predictor, parameter_name, kept=nothing)

Return the coefficients of `predictor`, a [`CategoricalPredictor`](@ref) in the regression
of the parameter `parameter_name`, in a `NamedTuple` with `names`, `columns`,
`reference_level` and `levels`: for each level other than the reference level, or for every
level with the coding `:full_dummy`, in the order of their first session, the name of its
coefficient and a vector with 1 for the sessions of that level and 0 for the others, and
every level in that order. The levels are the
values of a single column, whose coefficients are named after the predictor and the level,
as in `diagnosis_clinical`, or the `NamedTuple`s of the values of several, whose
coefficients are named by the symbol name of the level alone, as in
`diagnosis_clinical__site_2`, after they went through the predictor's preprocessing, with
[`preprocess_column`](@ref). With the coding `:effects`, the sessions of the reference
level have -1 in every column. The reference level is the predictor's, or the level of the
first session, and `nothing` with the coding `:full_dummy`. With one level only, it warns
that the predictor has no coefficient, or with the coding `:full_dummy` one that can't be
told apart from an intercept. It is an error when the reference level isn't one of the
levels.

For the sessions of another table than the model was made with, `kept` has the `levels` and
the `reference_level` that the predictor has for the sessions of that table. They are kept,
so that the coefficients are those of the fit: the sessions can have fewer levels, also one
only, in any order, and a level that isn't among them is an error. Used by
[`build_term_columns`](@ref).
"""
function build_contrast_columns(
    sessions_info::MultipleSessionsInfo,
    predictor::CategoricalPredictor,
    parameter_name::Symbol,
    kept=nothing,
)
    columns = predictor.columns
    level_of_each_session = preprocess_column(
        predictor,
        read_level_of_each_session(
            sessions_info,
            columns,
            "HierarchicalRegressionParameters predicts $parameter_name from",
        ),
        parameter_name,
    )

    #The levels and the reference level of the fit are kept for the sessions of another table, which must have no level beside them
    if kept !== nothing
        check_levels_are_of_fit(
            level_of_each_session, kept.levels, predictor, parameter_name
        )
        return contrast_columns_of_levels(
            predictor, level_of_each_session, kept.levels, kept.reference_level
        )
    end

    #The levels are the values of the columns, in the order of their first session
    levels = unique(level_of_each_session)

    #With one level there is no difference between levels to estimate. The sessions can still be fitted, so it is a warning that says what the predictor then is
    if length(levels) < 2
        consequence = if predictor.coding === :full_dummy
            "its one coefficient is the same in every session, and can't be told apart from an intercept if the regression has one"
        else
            "there is no difference between levels to estimate, and the predictor has no coefficient"
        end
        @warn "HierarchicalRegressionParameters predicts $parameter_name from $(describe_columns(columns)) as a categorical predictor, but every session has the value $(repr(only(levels)))$(describe_preprocessed(predictor)), so $consequence."
    end

    #Every level has a coefficient with the coding full_dummy, and otherwise every level but the reference level, which is the one that is given or the level of the first session
    reference_level = if predictor.coding === :full_dummy
        nothing
    elseif predictor.reference_level === nothing
        first(levels)
    else
        predictor.reference_level
    end

    #A reference level that no session has can't be what the other levels are compared with, as when a model is fitted to a part of the data without it. The level of the first session is the reference level then, with a warning, since a misspelled level comes here too
    if reference_level !== nothing && !any(isequal(reference_level), levels)
        @warn "The reference level of the categorical predictor $(predictor.name) of $parameter_name is $(repr(reference_level)), which isn't a value of $(describe_columns(columns))$(describe_preprocessed(predictor)). Its values are $levels. The level of the first session, $(repr(first(levels))), is the reference level instead, so the coefficients of the other levels are their differences from it."
        reference_level = first(levels)
    end
    return contrast_columns_of_levels(
        predictor, level_of_each_session, levels, reference_level
    )
end

"""
    check_levels_are_of_fit(level_of_each_session, levels_of_fit, predictor, parameter_name)

Throw an `ArgumentError` if a level in `level_of_each_session`, the level of every session
of another table than the model was made with for `predictor`, a
[`CategoricalPredictor`](@ref) in the regression of the parameter `parameter_name`, isn't
among `levels_of_fit`, the levels that the predictor has in the model. Used by
[`build_contrast_columns`](@ref).
"""
function check_levels_are_of_fit(
    level_of_each_session::AbstractVector,
    levels_of_fit::AbstractVector,
    predictor::CategoricalPredictor,
    parameter_name::Symbol,
)
    for level in level_of_each_session
        any(isequal(level), levels_of_fit) && continue
        throw(
            ArgumentError(
                "The table has the value $(repr(level)) in $(describe_columns(predictor.columns))$(describe_preprocessed(predictor)), which isn't a level of the categorical predictor $(predictor.name) of $parameter_name in the model. Its levels are $levels_of_fit, those of the table that the model was made with, and each has the coefficient that was estimated for it, so a session of another level has none.",
            ),
        )
    end
    return nothing
end

"""
    contrast_columns_of_levels(predictor, level_of_each_session, levels, reference_level)

Return the coefficients of `predictor`, a [`CategoricalPredictor`](@ref), for sessions with
the levels in `level_of_each_session`, as [`build_contrast_columns`](@ref) returns them:
for each of `levels` other than `reference_level`, or for every one when it is `nothing`,
the name of its coefficient and its column, with `reference_level` and `levels`. Used by
[`build_contrast_columns`](@ref).
"""
function contrast_columns_of_levels(
    predictor::CategoricalPredictor,
    level_of_each_session::AbstractVector,
    levels::AbstractVector,
    reference_level,
)
    columns = predictor.columns
    levels_with_coefficients = if reference_level === nothing
        levels
    else
        filter(!isequal(reference_level), levels)
    end

    #Each of these levels has a column with 1 for its sessions, and with -1 for the sessions of the reference level with effects coding, so that the coefficients sum to zero
    value_of_reference_level = predictor.coding === :effects ? -1.0 : 0.0
    contrast_columns = map(levels_with_coefficients) do level
        return map(level_of_each_session) do level_of_session
            if isequal(level_of_session, level)
                1.0
            elseif reference_level !== nothing && isequal(level_of_session, reference_level)
                value_of_reference_level
            else
                0.0
            end
        end
    end

    #A level of one column is named after the predictor and its value, and a level of several columns by its symbol name, which has the names of the columns
    names = map(levels_with_coefficients) do level
        if length(columns) == 1
            return Symbol(predictor.name, "_", session_id_to_symbol(level))
        else
            return session_id_to_symbol(level)
        end
    end
    return (; names, columns=contrast_columns, reference_level, levels)
end

"""
    build_interaction_columns(sessions_info, interaction, columns_of_predictors,
                              parameter_name, description, kept=nothing)

Return the coefficients of `interaction`, an [`Interaction`](@ref) of `description`, such as
`"the regression of learning_rate"`, as [`build_term_columns`](@ref) returns those of a
predictor: one for each combination of one coefficient of each of its predictors, named
after the coefficients it multiplies joined by `_by_`, with the product of their columns.
The coefficients of each predictor come from [`columns_of_interaction_predictor`](@ref). The
combinations are in the order of the coefficients of the first predictor, then of the
second, and so on. The reference levels of the categorical predictors that the interaction
was given themselves are returned as `reference_levels`, and their levels as
`levels_of_predictors`, under their names. A column that is zero in every session is an
error, since no session informs its coefficient. For the sessions of another table than the
model was made with, `kept` has the levels and the reference levels that those predictors
keep, from [`levels_of_fit_of_term`](@ref), and a column that is zero in every session is
fine, since its coefficient was estimated from the sessions of the fit. Used by
[`build_coefficients`](@ref).
"""
function build_interaction_columns(
    sessions_info::MultipleSessionsInfo,
    interaction::Interaction,
    columns_of_predictors::AbstractDict,
    parameter_name::Symbol,
    description::String,
    kept=nothing,
)
    columns_of_each_predictor = map(
        predictor -> columns_of_interaction_predictor(
            sessions_info, predictor, columns_of_predictors, parameter_name, kept
        ),
        interaction.predictors,
    )

    #One coefficient for each combination of one coefficient of each predictor, with the coefficients of the first predictor changing slowest
    ranges_of_coefficients = map(
        columns -> eachindex(columns.names), columns_of_each_predictor
    )
    names = Symbol[]
    columns = Vector{Float64}[]
    for reversed_indices in Iterators.product(reverse(ranges_of_coefficients)...)
        indices = reverse(reversed_indices)
        name = Symbol(
            join(
                map(
                    (columns, index) -> columns.names[index],
                    columns_of_each_predictor,
                    indices,
                ),
                "_by_",
            ),
        )
        column = reduce(
            .*,
            map(
                (columns, index) -> columns.columns[index],
                columns_of_each_predictor,
                indices,
            ),
        )

        #A coefficient whose column is zero in every session can't be estimated
        if kept === nothing && all(iszero, column)
            throw(
                ArgumentError(
                    "The coefficient $name of the interaction $(interaction.name) of $description is multiplied by zero in every session, such as when no session has that combination of levels, so it can't be estimated.",
                ),
            )
        end
        push!(names, name)
        push!(columns, column)
    end

    #The reference levels and the levels of the categorical predictors that the interaction was given themselves, which aren't terms
    reference_levels = Pair{Symbol,Any}[]
    levels_of_predictors = Pair{Symbol,Any}[]
    for (predictor, columns_of_predictor) in
        zip(interaction.predictors, columns_of_each_predictor)
        predictor isa CategoricalPredictor || continue
        push!(reference_levels, predictor.name => columns_of_predictor.reference_level)
        push!(levels_of_predictors, predictor.name => columns_of_predictor.levels)
    end
    return (;
        names,
        columns,
        reference_levels=(; reference_levels...),
        levels_of_predictors=(; levels_of_predictors...),
    )
end

"""
    columns_of_interaction_predictor(sessions_info, predictor, columns_of_predictors,
                                     parameter_name, kept=nothing)

Return the coefficients of `predictor`, a predictor of an [`Interaction`](@ref), as
[`build_term_columns`](@ref) returns them: those in `columns_of_predictors` under its name
for a predictor given by its name, which is a term of its own, and those that
`build_term_columns` builds for a predictor that the interaction was given itself, which
keeps its levels and its reference level in `kept`, those of the interaction's own
predictors from [`levels_of_fit_of_term`](@ref), for the sessions of another table than the
model was made with. Used by [`build_interaction_columns`](@ref).
"""
function columns_of_interaction_predictor(
    sessions_info::MultipleSessionsInfo,
    name::Symbol,
    columns_of_predictors::AbstractDict,
    parameter_name::Symbol,
    kept=nothing,
)
    return columns_of_predictors[name]
end
function columns_of_interaction_predictor(
    sessions_info::MultipleSessionsInfo,
    predictor::Union{ContinuousPredictor,CategoricalPredictor},
    columns_of_predictors::AbstractDict,
    parameter_name::Symbol,
    kept=nothing,
)
    return build_term_columns(
        sessions_info,
        predictor,
        parameter_name,
        levels_of_fit_of_term(kept, predictor.name, predictor),
    )
end

"""
    build_varying_effects_design(sessions_info, varying_effects, parameter_name,
                                 design_of_fit=nothing)

Return the design of `varying_effects`, a [`VaryingEffects`](@ref) of the regression of the
parameter `parameter_name`, for the sessions in `sessions_info`, as
[`HierarchicalRegressionParameters`](@ref) describes it: the prior of the standard
deviation of the deviations of each coefficient of their terms, with the prior under the
symbol name of each group when the levels are grouped, the values that the deviations are
multiplied by, from [`build_coefficients`](@ref), the reference levels and the levels of
their predictors, whether they are centered, and the levels of the sessions, from
[`find_varying_effects_levels`](@ref). The values of a coefficient other than the intercept
must differ between the sessions of some level, or it is an error.

For the sessions of another table than the model was made with, `design_of_fit` is the
design that the varying effects have for the sessions of that table, whose levels and
groups, and the levels of whose predictors, are kept, with the levels that it doesn't have
after them. The values of a coefficient needn't differ within a level then, since its
deviations were estimated from the sessions of the fit. Used by
[`build_regression_design`](@ref).
"""
function build_varying_effects_design(
    sessions_info::MultipleSessionsInfo,
    varying_effects::VaryingEffects,
    parameter_name::Symbol,
    design_of_fit=nothing,
)
    description = "the varying effects $(varying_effects.name) of $parameter_name"

    #The level of every session, and the group of every level when the standard deviations differ between groups
    levels = find_varying_effects_levels(
        sessions_info,
        varying_effects,
        parameter_name,
        design_of_fit === nothing ? nothing : design_of_fit.levels,
    )

    #The coefficients of the terms, whose deviations are multiplied by their values in each session
    coefficients = build_coefficients(
        sessions_info,
        varying_effects.terms,
        parameter_name,
        description,
        levels_of_fit(design_of_fit),
    )

    #A varying slope needs values that differ between the sessions of some level, when its deviations are estimated from these sessions
    intercept_names = Tuple(
        term.name for term in values(varying_effects.terms) if term isa Intercept
    )
    for (name, column) in pairs(coefficients.columns)
        design_of_fit === nothing || break
        name in intercept_names && continue
        check_varies_within_levels(column, levels.level_of_each_session, name, description)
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
    build_correlated_varying_effects(parameters_model, designs)

Return the correlated [`VaryingEffects`](@ref) of `parameters_model`, a
[`HierarchicalRegressionParameters`](@ref), whose regressions have the designs `designs`,
each under its name, as [`flatten_regressions`](@ref) names them, as a `NamedTuple` with
those of each name that are correlated under the name, as
[`build_correlated_block`](@ref) gives them. Used by [`prepare_parameters_model`](@ref).
"""
function build_correlated_varying_effects(
    parameters_model::HierarchicalRegressionParameters, designs::NamedTuple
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
        ),
        names,
    )
    correlated = Tuple(i for i in eachindex(blocks) if blocks[i] !== nothing)
    return NamedTuple{map(i -> names[i], correlated)}(map(i -> blocks[i], correlated))
end

"""
    build_correlated_block(name, regressions, places, designs, correlation_priors,
                           default_prior)

Return the correlated [`VaryingEffects`](@ref) named `name` in `regressions`, whose places
among the parameters are in `places` and whose designs are in `designs`, each under its
name, as [`flatten_regressions`](@ref) gives them, as
[`HierarchicalRegressionParameters`](@ref) keeps them in its field `correlations`, or
`nothing` when they are independent. Their prior is the one `correlation_priors` gives under
`name`, or else `default_prior`, and `nothing` makes them independent, as do centered
varying effects, and those with one coefficient, unless `correlation_priors` gives them a
prior, which is an error then. A prior that isn't given, for varying effects whose
coefficients can be correlated, is an error, as is a difference between the varying effects
of one name in their columns, their groups or whether they are centered. Used by
[`build_correlated_varying_effects`](@ref).
"""
function build_correlated_block(
    name::Symbol,
    regressions::NamedTuple,
    places::NamedTuple,
    designs::NamedTuple,
    correlation_priors::NamedTuple,
    default_prior,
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
                "The varying effects $name have the coefficients $description, whose deviations can be correlated, but no prior of their correlations is given. Give the HierarchicalRegressionParameters default_priors = DefaultRegressionPriors(; correlation = LKJCholeskyPrior(1.0)) for all varying effects, or correlation_priors = (; $name = LKJCholeskyPrior(1.0)) for these, or nothing in either for independent deviations.",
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
`nothing` for independent varying effects. Used by [`prepare_parameters_model`](@ref).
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
in `groups`, as [`group_sessions`](@ref) and [`find_groups_of_levels`](@ref) give them.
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
    check_varies_within_levels(column, level_of_each_session, coefficient_name, description)

Throw an informative error if the values in `column`, which the deviations of the varying
slope `coefficient_name` of `description`, such as
`"the varying effects participant of learning_rate"`, are multiplied by, are the same in all
the sessions of each level, where `level_of_each_session` has the level of every session.
Used by [`build_varying_effects_design`](@ref).
"""
function check_varies_within_levels(
    column::AbstractVector,
    level_of_each_session::AbstractVector,
    coefficient_name::Symbol,
    description::String,
)
    varies = any(unique(level_of_each_session)) do level
        values_of_level = column[level_of_each_session .== level]
        return any(!isequal(first(values_of_level)), values_of_level)
    end
    varies && return nothing
    return throw(
        ArgumentError(
            "The varying slope $coefficient_name of $description has one value in all the sessions of each level, so it can't be told apart from a varying intercept. A varying slope needs values that differ between the sessions of a level, such as a condition that changes between the blocks of a participant.",
        ),
    )
end

"""
    find_varying_effects_levels(sessions_info, varying_effects, parameter_name,
                                levels_of_fit=nothing)

Return the levels of `varying_effects`, a [`VaryingEffects`](@ref) of the regression of the
parameter `parameter_name`, as a `NamedTuple` with the level of every session,
`level_of_each_session`, the number of levels, `n_levels`, the symbol name of each level,
`level_symbol_names`, `groups`, from [`find_groups_of_levels`](@ref), and `new_levels`,
which is `nothing`. The levels are the values of a single column, or the combinations of
the values of several, numbered in the order of their first session.

For the sessions of another table than the model was made with, `levels_of_fit` has the
levels that the varying effects have for the sessions of that table, which are kept with
their groups, and `new_levels` has the levels of the sessions that aren't among them, as
[`find_levels_among_those_of_fit`](@ref) returns them. Used by
[`build_varying_effects_design`](@ref).
"""
function find_varying_effects_levels(
    sessions_info::MultipleSessionsInfo,
    varying_effects::VaryingEffects,
    parameter_name::Symbol,
    levels_of_fit=nothing,
)
    reader = "HierarchicalRegressionParameters has varying effects of $parameter_name for each value of"
    description = "the varying effects $(varying_effects.name) of $parameter_name"

    #The levels of the fit are kept for the sessions of another table, with the group of each, and the levels that the model doesn't have come after them
    if levels_of_fit !== nothing
        return find_levels_among_those_of_fit(
            sessions_info, varying_effects, levels_of_fit, reader, description
        )
    end
    levels = group_sessions(sessions_info, varying_effects.columns, reader)
    groups = find_groups_of_levels(
        sessions_info,
        varying_effects.group_by,
        levels.group_of_each_session,
        levels.group_symbol_names,
        description,
    )
    return (;
        level_of_each_session=levels.group_of_each_session,
        n_levels=levels.n_groups,
        level_symbol_names=levels.group_symbol_names,
        groups,
        new_levels=nothing,
    )
end

#A level that the model doesn't have, such as a new participant, has no deviations estimated for it. It is numbered after the levels of the model, and an inference backend samples its deviations as variables of their own, which a chain of the model has no values for: they are then drawn from the distribution of the deviations of the levels, with the standard deviation that each sample has, as for a new level
"""
    find_levels_among_those_of_fit(sessions_info, varying_effects, levels_of_fit, reader,
                                   description)

Return the levels of `varying_effects` for the sessions in `sessions_info`, the sessions of
another table than the model was made with, as [`find_varying_effects_levels`](@ref) returns
them, with the levels that the varying effects have in the model, in `levels_of_fit`, kept
with their groups: a session of one of them has its number, by the symbol name of its
level. A level that the model doesn't have gets a number after those of the model, in the
order of its first session, and `new_levels` has those levels: how many they are,
`n_levels`, their symbol names, `level_symbol_names`, and their `groups`, from
[`find_groups_of_new_levels`](@ref). Without such levels `new_levels` is `nothing`. A level
of the model whose sessions are in another group than in the model is an error, from
[`check_groups_of_levels_are_of_fit`](@ref). `reader` starts the errors of reading the
columns, and `description` says what is grouped, such as
`"the varying effects participant of learning_rate"`. Used by
[`find_varying_effects_levels`](@ref).
"""
function find_levels_among_those_of_fit(
    sessions_info::MultipleSessionsInfo,
    varying_effects::VaryingEffects,
    levels_of_fit::NamedTuple,
    reader::String,
    description::String,
)
    #The level of every session by its symbol name, which the levels of the model are found by
    symbol_name_of_each_session = map(
        session_id_to_symbol,
        read_level_of_each_session(sessions_info, varying_effects.columns, reader),
    )

    #A level of the model keeps its number, and the others are numbered after those, in the order of their first session
    symbol_names_of_fit = levels_of_fit.level_symbol_names
    new_level_symbol_names = unique(
        filter(!in(symbol_names_of_fit), symbol_name_of_each_session)
    )
    symbol_names = vcat(symbol_names_of_fit, new_level_symbol_names)
    level_of_each_session = map(
        symbol_name -> something(findfirst(==(symbol_name), symbol_names)),
        symbol_name_of_each_session,
    )

    #A level of the model keeps its group, and a level that the model doesn't have is in one of the model's groups
    check_groups_of_levels_are_of_fit(
        sessions_info,
        varying_effects.group_by,
        level_of_each_session,
        levels_of_fit,
        description,
    )
    new_levels = if isempty(new_level_symbol_names)
        nothing
    else
        (;
            n_levels=length(new_level_symbol_names),
            level_symbol_names=new_level_symbol_names,
            groups=find_groups_of_new_levels(
                sessions_info,
                varying_effects.group_by,
                level_of_each_session,
                levels_of_fit,
                new_level_symbol_names,
                description,
            ),
        )
    end
    return (;
        level_of_each_session,
        n_levels=levels_of_fit.n_levels,
        level_symbol_names=symbol_names_of_fit,
        groups=levels_of_fit.groups,
        new_levels,
    )
end

"""
    find_groups_of_new_levels(sessions_info, group_by, level_of_each_session, levels_of_fit,
                              new_level_symbol_names, description)

Return the groups of the levels of varying effects that the model doesn't have, whose symbol
names are in `new_level_symbol_names`, by the values of the columns in `group_by`, among the
groups that the levels have in the model, in `levels_of_fit`: a `NamedTuple` with the group
of each of those levels, `group_of_each_level`, and the number of groups and their symbol
names as the model has them, `n_groups` and `group_symbol_names`. Without columns it returns
`nothing`. `level_of_each_session` has the level of every session, where those levels are
numbered after the levels of the model. A level whose sessions are in more than one group
is an error, and so is a level in a group that the model doesn't have. `description` says
what is grouped, for the errors, such as
`"the varying effects participant of learning_rate"`. Used by
[`find_levels_among_those_of_fit`](@ref).
"""
function find_groups_of_new_levels(
    sessions_info::MultipleSessionsInfo,
    ::Tuple{},
    level_of_each_session,
    levels_of_fit::NamedTuple,
    new_level_symbol_names,
    description::String,
)
    return nothing
end
function find_groups_of_new_levels(
    sessions_info::MultipleSessionsInfo,
    group_by::Tuple{Vararg{Symbol}},
    level_of_each_session,
    levels_of_fit::NamedTuple,
    new_level_symbol_names,
    description::String,
)
    groups_of_fit = levels_of_fit.groups
    group_of_sessions = map(
        session_id_to_symbol,
        read_level_of_each_session(
            sessions_info,
            group_by,
            "HierarchicalRegressionParameters groups $description by",
        ),
    )
    group_of_each_level = map(eachindex(new_level_symbol_names)) do index
        level_symbol_name = new_level_symbol_names[index]

        #The sessions of one level are all in one group
        groups_of_level = unique(
            group_of_sessions[level_of_each_session .== levels_of_fit.n_levels + index]
        )
        if length(groups_of_level) != 1
            throw(
                ArgumentError(
                    "HierarchicalRegressionParameters groups $description by $group_by, but the sessions of $level_symbol_name are in the groups $(join(groups_of_level, ", ")). The sessions of one level of varying effects must all be in one group.",
                ),
            )
        end

        #The group is one of the model's, whose standard deviation the deviations of the level are drawn with
        group = findfirst(==(only(groups_of_level)), groups_of_fit.group_symbol_names)
        if group === nothing
            throw(
                ArgumentError(
                    "HierarchicalRegressionParameters groups $description by $group_by, and the table has $level_symbol_name, which the model doesn't have, in the group $(only(groups_of_level)), which isn't among the groups of the model: $(join(groups_of_fit.group_symbol_names, ", ")), those of the table that the model was made with. The deviations of a level that the model doesn't have are drawn with the standard deviation of its group, and the model has none for another group.",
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
[`prepare_regressions`](@ref).
"""
function inform_of_new_levels(designs::NamedTuple)
    named_before = Tuple{Symbol,Vector{Symbol}}[]
    for design in values(designs), (name, varying) in pairs(design.varying_effects)
        new_levels = varying.levels.new_levels
        new_levels === nothing && continue
        (name, new_levels.level_symbol_names) in named_before && continue
        push!(named_before, (name, new_levels.level_symbol_names))

        #The levels are named, since a misspelled value makes one
        named = first(new_levels.level_symbol_names, 5)
        n_others = new_levels.n_levels - length(named)
        level_names = if n_others > 0
            "$(join(named, ", ")) and $n_others others"
        else
            join(named, ", ", " and ")
        end
        @info "The table has $(new_levels.n_levels) level$(new_levels.n_levels == 1 ? "" : "s") of the varying effects $name that the model doesn't have: $level_names. Nothing was estimated for a level that the model doesn't have, so its deviations are drawn for it from the distribution of the deviations of the levels, with the standard deviations that each sample has, as for a new level."
    end
    return nothing
end

"""
    check_groups_of_levels_are_of_fit(sessions_info, group_by, level_of_each_session,
                                      levels_of_fit, description)

Throw an `ArgumentError` if a session in `sessions_info`, the sessions of another table than
the model was made with, is in another group than its level of varying effects has in the
model: its group by the columns in `group_by` against the group of its level in
`levels_of_fit`, the levels that the varying effects have in the model, by their symbol
names. `level_of_each_session` has the level of every session, and a session of a level
that the model doesn't have, whose number is after those of the model's levels, isn't
checked. `description` says what is grouped, such as
`"the varying effects participant of learning_rate"`. Without columns to group by there is
nothing to check. Used by [`find_levels_among_those_of_fit`](@ref).
"""
function check_groups_of_levels_are_of_fit(
    sessions_info::MultipleSessionsInfo,
    ::Tuple{},
    level_of_each_session,
    levels_of_fit::NamedTuple,
    description::String,
)
    return nothing
end
function check_groups_of_levels_are_of_fit(
    sessions_info::MultipleSessionsInfo,
    group_by::Tuple{Vararg{Symbol}},
    level_of_each_session,
    levels_of_fit::NamedTuple,
    description::String,
)
    groups_of_fit = levels_of_fit.groups
    group_of_sessions = read_level_of_each_session(
        sessions_info, group_by, "HierarchicalRegressionParameters groups $description by"
    )
    for (group, level) in zip(group_of_sessions, level_of_each_session)
        #A level that the model doesn't have has no group in the model
        level > levels_of_fit.n_levels && continue
        group_of_fit = groups_of_fit.group_symbol_names[groups_of_fit.group_of_each_level[level]]
        session_id_to_symbol(group) === group_of_fit && continue
        throw(
            ArgumentError(
                "HierarchicalRegressionParameters groups $description by $group_by, and the table has a session of $(levels_of_fit.level_symbol_names[level]) in the group $(session_id_to_symbol(group)), but in the model $(levels_of_fit.level_symbol_names[level]) is in the group $group_of_fit, as in the table that the model was made with. The standard deviation of the deviations of a level is that of its group, so a level keeps its group.",
            ),
        )
    end
    return nothing
end

"""
    find_groups_of_levels(sessions_info, group_by, level_of_each_session,
                          level_symbol_names, description)

Return the groups of the levels of varying effects by the values of the columns in
`group_by`, a tuple of names, so that each group has a standard deviation of its own: a
`NamedTuple` with the group of every level, `group_of_each_level`, the number of groups,
`n_groups`, and the symbol name of each group, `group_symbol_names`, as
[`group_sessions`](@ref) gives them for the sessions. Without columns it returns `nothing`,
for one standard deviation. A level whose sessions are in more than one group is an error.
`description` says what is grouped, for the errors, such as
`"the varying effects participant of learning_rate"`. Used by
[`find_varying_effects_levels`](@ref).
"""
function find_groups_of_levels(
    sessions_info::MultipleSessionsInfo,
    ::Tuple{},
    level_of_each_session,
    level_symbol_names,
    description::String,
)
    return nothing
end
function find_groups_of_levels(
    sessions_info::MultipleSessionsInfo,
    group_by::Tuple{Vararg{Symbol}},
    level_of_each_session,
    level_symbol_names,
    description::String,
)
    groups = group_sessions(
        sessions_info, group_by, "HierarchicalRegressionParameters groups $description by"
    )

    #The group of a level is the group of its sessions, which must all be in one
    group_of_each_level = map(eachindex(level_symbol_names)) do level
        groups_of_level = unique(
            groups.group_of_each_session[level_of_each_session .== level]
        )
        if length(groups_of_level) != 1
            throw(
                ArgumentError(
                    "HierarchicalRegressionParameters groups $description by $group_by, but the sessions of $(level_symbol_names[level]) are in the groups $(join(groups.group_symbol_names[groups_of_level], ", ")). The sessions of one level of varying effects must all be in one group.",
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
