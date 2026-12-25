## Several regressions that give one parameter together ##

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
