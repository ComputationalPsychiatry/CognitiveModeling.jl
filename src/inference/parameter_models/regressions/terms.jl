### THE TERMS OF A REGRESSION ###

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
    ContinuousPredictor(columns::Tuple, prior=nothing; name, preprocessing)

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

The second form is a predictor that a function makes of several columns, given in a tuple.
`preprocessing` is then that function: it takes a vector for each column, in their order,
and returns the vector of the predictor, which needs a `name` of its own. The product of
several predictors is an [`Interaction`](@ref).

Each argument is kept in a field of the same name, and the columns in `columns`, as a tuple.

# Examples
```jldoctest
julia> using Distributions: Normal

julia> ContinuousPredictor(:age, Normal(0, 0.5); name = :years).columns
(:age,)

julia> in_decades = ContinuousPredictor(:age; preprocessing = ages -> ages ./ 10);

julia> in_decades.preprocessing([30, 40])
2-element Vector{Float64}:
 3.0
 4.0

julia> body_mass_index = ContinuousPredictor(
           (:weight, :height);
           name = :body_mass_index,
           preprocessing = (weights, heights) -> weights ./ heights .^ 2,
       );

julia> body_mass_index.preprocessing([70.0, 80.0], [1.75, 2.0])
2-element Vector{Float64}:
 22.857142857142858
 20.0
```
"""
struct ContinuousPredictor{Tcolumns<:Tuple{Vararg{Symbol}},Tprior,Tpreprocessing} <:
       AbstractRegressionTerm
    columns::Tcolumns
    prior::Tprior
    name::Symbol
    preprocessing::Tpreprocessing

    #Takes one column, the prior and the function that its values go through, and is named after the column unless another name is given
    function ContinuousPredictor(
        column::Symbol, prior=nothing; name::Symbol=column, preprocessing=identity
    )
        columns = (column,)
        return new{typeof(columns),typeof(prior),typeof(preprocessing)}(
            columns, prior, name, preprocessing
        )
    end

    #Takes several columns, which its function makes one predictor of, with a name of its own. One column in a tuple is the predictor of that column
    function ContinuousPredictor(
        columns::Tuple{Symbol,Vararg{Symbol}},
        prior=nothing;
        name::Union{Nothing,Symbol}=nothing,
        preprocessing=identity,
    )
        if length(columns) == 1
            column = only(columns)
            return ContinuousPredictor(
                column, prior; name=something(name, column), preprocessing
            )
        end
        if name === nothing || preprocessing === identity
            throw(
                ArgumentError(
                    "A ContinuousPredictor of the columns $columns is what a function makes of them, so it needs a name and a preprocessing, a function which takes a vector with the values of each column and returns the vector of the predictor, as in ContinuousPredictor((:weight, :height); name = :body_mass_index, preprocessing = (weights, heights) -> weights ./ heights .^ 2). The product of several predictors is an Interaction.",
                ),
            )
        end
        return new{typeof(columns),typeof(prior),typeof(preprocessing)}(
            columns, prior, name, preprocessing
        )
    end
end

#A continuous predictor reads a column, or several in a tuple
function ContinuousPredictor(columns, prior=nothing; keyword_arguments...)
    return throw(
        ArgumentError(
            "A ContinuousPredictor reads a column, given as a Symbol such as :age, or several in a tuple of Symbols, but it was given $(repr(columns)).",
        ),
    )
end

"""
    CategoricalPredictor(columns, prior=nothing; reference_level=nothing, coding=nothing,
                         name, preprocessing=identity, levels=nothing)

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
  it is the first level, which is the level of the first session unless `levels` are given.
  A reference level that isn't among the levels is an error, which lists them. The coding
  `:full_dummy` has no reference level.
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
- `levels=nothing`: the levels in their order, in a tuple, such as
  `("control", "clinical")`, or with `nothing` the values of the columns after the
  preprocessing, in the order of their first session. A session with a value that isn't
  among the levels is an error, and a level that no session of the table has is kept, with a
  warning, and its coefficient is informed only by its prior. A column that the sessions
  give when the model runs, such as a state of the cognitive model, has its values only
  then: without `levels`, the levels of a predictor of such a column are the possible values
  that the cognitive model gives it, and a predictor of it with a preprocessing, or of it
  and other columns, needs `levels`, the values that the preprocessing can return or the
  `NamedTuple`s of the values of the columns.

Each argument is kept in a field of the same name, with `columns` as a tuple of names.

# Examples
```jldoctest
julia> using Distributions: Normal

julia> CategoricalPredictor((:diagnosis, :site), Normal(0, 1); coding = :effects).name
:diagnosis__site

julia> CategoricalPredictor(:diagnosis; levels = ["control", "clinical"]).levels
("control", "clinical")
```
"""
struct CategoricalPredictor{
    Tcolumns<:Tuple{Vararg{Symbol}},Tprior,Treference_level,Tpreprocessing,Tlevels
} <: AbstractRegressionTerm
    columns::Tcolumns
    prior::Tprior
    reference_level::Treference_level
    coding::Union{Nothing,Symbol}
    name::Symbol
    preprocessing::Tpreprocessing
    levels::Tlevels

    #Takes one column or several, the prior and the settings, checks the coding and the levels when they are given, and is named after the columns unless another name is given
    function CategoricalPredictor(
        columns,
        prior=nothing;
        reference_level=nothing,
        coding::Union{Nothing,Symbol}=nothing,
        name::Union{Nothing,Symbol}=nothing,
        preprocessing=identity,
        levels=nothing,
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

        #Levels that are given are kept in a tuple
        levels_tuple = given_levels(levels, reference_level, predictor_name)
        return new{
            typeof(columns_tuple),
            typeof(prior),
            typeof(reference_level),
            typeof(preprocessing),
            typeof(levels_tuple),
        }(
            columns_tuple,
            prior,
            reference_level,
            coding,
            predictor_name,
            preprocessing,
            levels_tuple,
        )
    end
end

"""
    given_levels(levels, reference_level, name)

Return `levels`, the levels given to the [`CategoricalPredictor`](@ref) named `name`, as a
tuple, or `nothing` when none are given. It is an error when they aren't a tuple or a
vector, when there are none, when one of them is given more than once, and when
`reference_level`, the reference level given to the predictor, isn't among them. Used by
the constructor of `CategoricalPredictor`.
"""
given_levels(::Nothing, reference_level, name::Symbol) = nothing
function given_levels(levels::Union{Tuple,AbstractVector}, reference_level, name::Symbol)
    levels_tuple = Tuple(levels)
    if isempty(levels_tuple)
        throw(
            ArgumentError(
                "The levels of the CategoricalPredictor $name are given in a tuple of one level or more, such as (\"control\", \"clinical\"), but it was given none.",
            ),
        )
    end

    #Each level has one coefficient, so it is given once
    if !allunique(levels_tuple)
        repeated_levels = unique(
            level for level in levels_tuple if count(isequal(level), levels_tuple) > 1
        )
        throw(
            ArgumentError(
                "The levels of the CategoricalPredictor $name are each given once, but it was given $(join(map(repr, repeated_levels), ", ")) more than once.",
            ),
        )
    end
    if reference_level !== nothing && !any(isequal(reference_level), levels_tuple)
        throw(
            ArgumentError(
                "The reference level of the CategoricalPredictor $name is one of its levels, $levels_tuple, but it was given the reference level $(repr(reference_level)).",
            ),
        )
    end
    return levels_tuple
end
function given_levels(levels, reference_level, name::Symbol)
    return throw(
        ArgumentError(
            "The levels of the CategoricalPredictor $name are given in a tuple, such as (\"control\", \"clinical\"), but it was given $(repr(levels)).",
        ),
    )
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
