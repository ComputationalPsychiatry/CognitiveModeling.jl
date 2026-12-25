### FROM THE OUTCOME OF A REGRESSION TO THE PARAMETER ###

### A FUNCTION ###

"""
    turing_regression_transformation(transformation, outcomes)

Turing.jl model which gives the value of a parameter for every session, in a vector, from
`outcomes`, the outcome of its regression for each session, as `transformation`, the
transformation of its [`Regression`](@ref), says. A function is applied to each
outcome, without sampling anything. For a [`DistributionFamily`](@ref), it is the model
that [`model_of_distribution_family`](@ref) chooses, which samples the values of the
sessions, or, for a family with data, that model conditioned on the values of the sessions
that have one, with [`conditioned_on_values`](@ref). A [`RegressionSubmodel`](@ref) gives them with the model
that it makes of the outcomes, whose variables are named under `submodel`, like
`learning_rate.submodel.sd`. The outcomes can be those of several regressions together,
with the transformation of their [`CombinedRegressions`](@ref). Used by
[`turing_hierarchical_regression_parameter`](@ref) and
[`turing_combined_regressions`](@ref).
"""
Turing.@model function turing_regression_transformation(transformation, outcomes)
    transformed_outcomes = map(transformation, outcomes)
    check_transformed_outcomes(transformed_outcomes)
    return transformed_outcomes
end

"""
    check_transformed_outcomes(transformed_outcomes)

Throw an informative error if `transformed_outcomes`, what the transformation of a
[`Regression`](@ref) or a [`CombinedRegressions`](@ref) that is a function gave for
each session, are distributions or Turing.jl models, as of a distribution that wasn't given
in a [`DistributionFamily`](@ref), or a function made with `@model` that wasn't given in a
[`RegressionSubmodel`](@ref). Used by [`turing_regression_transformation`](@ref).
"""
check_transformed_outcomes(transformed_outcomes::AbstractVector) = nothing
function check_transformed_outcomes(distributions::AbstractVector{<:Distribution})
    return throw(
        ArgumentError(
            "The transformation of a parameter's regression gave a distribution for each session, such as $(first(distributions)). A distribution that the values of the sessions are sampled from is given in a DistributionFamily, as in transformation = DistributionFamily(BernoulliLogit).",
        ),
    )
end
function check_transformed_outcomes(models::AbstractVector{<:DynamicPPL.Model})
    return throw(
        ArgumentError(
            "The transformation of a parameter's regression gave a Turing.jl model for each session. A Turing.jl model which gives the values of the sessions is given in a RegressionSubmodel, as in transformation = RegressionSubmodel(my_model), and takes the outcomes of all sessions.",
        ),
    )
end

### A RegressionSubmodel ###

#A submodel is the model that its function makes of the outcomes, with its variables under submodel
function turing_regression_transformation(regression_submodel::RegressionSubmodel, outcomes)
    model = regression_submodel.submodel(outcomes)
    check_is_turing_model(model)
    return prefix(model, @varname(submodel))
end

"""
    check_is_turing_model(model)

Throw an informative error if `model`, what the function of a [`RegressionSubmodel`](@ref)
returned for the outcomes of the sessions, isn't a Turing.jl model. Used by
[`turing_regression_transformation`](@ref).
"""
check_is_turing_model(model::DynamicPPL.Model) = nothing
function check_is_turing_model(returned)
    return throw(
        ArgumentError(
            "A RegressionSubmodel takes a function which makes a Turing.jl model of the outcomes of the sessions, such as one written with @model, but its function returned a value of type $(typeof(returned)). A function of the outcome of each session is given as the transformation itself, and one of the outcomes of all sessions can be written with @model without any ~.",
        ),
    )
end

### A DistributionFamily ###

#A family is its model, which is conditioned on the values of the sessions that have one when the family has data
function turing_regression_transformation(distribution_family::DistributionFamily, outcomes)
    return conditioned_on_values(
        model_of_distribution_family(distribution_family, outcomes), distribution_family
    )
end

#Which of the models it is, is read from the fields of the family, whose types the compiler knows. A method of each model for families with such fields would be the natural way to choose, but Julia ranks a method for DistributionFamily with some of its type parameters given below the method for every DistributionFamily, when the parameters before them are written as <:Any, and then calls the general one
"""
    model_of_distribution_family(distribution_family, outcomes)

Return the Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref), for
`outcomes`, the outcome of the regression for each session:
[`turing_distribution_family_without_values_in_data`](@ref) when its data has no value at
all, as the measurement of a downstream model can,
[`turing_distribution_family_with_missing_data`](@ref) when its data has no value for some
sessions, whose values in the data are then a [`CognitiveModeling.DataColumn`](@ref),
[`turing_distribution_family_of_other_sessions`](@ref) for a family without data whose
sessions are those of another table than the model was made with, and
[`turing_distribution_family`](@ref) otherwise. Used by
[`turing_regression_transformation`](@ref).
"""
function model_of_distribution_family(distribution_family::DistributionFamily, outcomes)

    #Data without a value at all has the values that were read for the sessions, and none of them to be conditioned on
    if distribution_family.data_values !== nothing &&
        distribution_family.values_in_data === nothing
        return turing_distribution_family_without_values_in_data(
            distribution_family, outcomes
        )
    end

    #Data without a value for some sessions has its values in a DataColumn
    if distribution_family.data_values isa DataColumn
        return turing_distribution_family_with_missing_data(
            distribution_family, outcomes, distribution_family.session_numbers
        )
    end

    #The sessions of another table than the model was made with have the values that are sampled for them under their numbers, when the family has no data to give them
    if distribution_family.session_numbers isa PreviousModelSessionNumbers &&
        distribution_family.data_values === nothing
        return turing_distribution_family_of_other_sessions(distribution_family, outcomes)
    end
    return turing_distribution_family(
        distribution_family, outcomes, distribution_family.session_numbers
    )
end

#A function of its own, since a function written inside the model which used family, a variable that a ~ statement gives its value, would hide the type of the variable from the compiler in the whole model
"""
    family_distributions(distribution_family, outcomes, other_parameters)

Return the distribution of the value of every session, in a vector: what
[`CognitiveModeling.build_family_distribution`](@ref) makes of `distribution_family`, a
[`DistributionFamily`](@ref), each of `outcomes`, the outcome of the regression for a
session, and `other_parameters`, the other parameters of the family's distribution, which is
empty without any. Used by the models of a family, such as
[`turing_distribution_family`](@ref).
"""
function family_distributions(distribution_family, outcomes, other_parameters)
    return map(
        regression_outcome -> build_family_distribution(
            distribution_family, regression_outcome, other_parameters
        ),
        outcomes,
    )
end

"""
    turing_distribution_family(distribution_family, outcomes, session_numbers)

Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref): it samples the
other parameters of its distribution once as one variable `family`, named like
`learning_rate.family.sd` under the parameter's name, and the values as one variable, from
the distributions that [`family_distributions`](@ref) makes of `outcomes`, the outcome of the
regression for each value, and returns the values. The variable is named after what its
elements are, as [`name_of_family_values`](@ref) gives it from `session_numbers`, the
numbering of the values: `sessions`, named like `learning_rate.sessions`, for a value of
each session, and `timesteps`, named like `rating.timesteps`, for a value of each timestep
of each session, as the measurements of a downstream model with a row for each timestep
have. Used by [`model_of_distribution_family`](@ref).
"""
function turing_distribution_family end

#The same for the sessions of another table than the model was made with: the value of each session is a variable of its own under the number that the session has in the model
"""
    turing_distribution_family_of_other_sessions(distribution_family, outcomes)

Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref) without data, for
the sessions of another table than the model was made with, as
[`turing_distribution_family`](@ref) is for the sessions of the model: it samples the other
parameters of its distribution as the variable `family`, and the value of each session as a
variable of its own, under the number that the session has in the model, with
[`turing_variable_per_numbered_session`](@ref), and returns the value of each session. Used
by [`model_of_distribution_family`](@ref).
"""
Turing.@model function turing_distribution_family_of_other_sessions(
    distribution_family::DistributionFamily, outcomes
)
    family_priors = distribution_family.priors
    if isempty(family_priors)
        distributions = family_distributions(distribution_family, outcomes, ())
    else
        family ~ product_distribution(family_priors)
        distributions = family_distributions(distribution_family, outcomes, family)
    end
    session_values ~ to_submodel(
        turing_variable_per_numbered_session(
            distributions, distribution_family.session_numbers.numbers
        ),
        false,
    )
    return session_values
end

"""
    STATUS_OF_MISSING_DATA_VALUE

The [`CognitiveModeling.RowValueStatus`](@ref) of a value that is missing in the data of a
[`DistributionFamily`](@ref), which is imputed, for [`turing_impute_value`](@ref).
"""
const STATUS_OF_MISSING_DATA_VALUE = RowValueStatus{ImputedMissingValue}(VALUE_TO_IMPUTE)

#The values with data are one variable, as when every value has one, so that the model is conditioned on them in the same way, and the others are sampled one by one under their numbers, as the missing actions of a session are under their timesteps
"""
    turing_distribution_family_with_missing_data(distribution_family, outcomes,
                                                 session_numbers)

Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref) whose data has no
value for some sessions, as [`turing_distribution_family`](@ref) is of any other: its
variable `sessions`, or `timesteps` for a value of each timestep, as
[`name_of_family_values`](@ref) gives it from `session_numbers`, has the values that the
data has, for [`conditioned_on_values`](@ref) to condition it on, and each value that the
data doesn't have is a variable of its own, named after the number of its session, like
`learning_rate.sessions[3].imputed`, from [`turing_impute_value`](@ref), as a missing action
of a session is, where the number is the one that the session has in the model for the
sessions of another table. The measurements of a downstream model, which are of a timestep
of a session each, are named after both, like `rating.sessions[3].timesteps[2].imputed`, as
[`varname_of_sampled_value`](@ref) names them. It returns the value of each session, in the
order of the sessions. Used by [`model_of_distribution_family`](@ref).
"""
function turing_distribution_family_with_missing_data end

"""
    NAMES_OF_FAMILY_VALUES

The numberings of the values of a [`DistributionFamily`](@ref), each with the name of the
variable that has the values its data has: `sessions` for a value of each session, and
`timesteps` for a value of each timestep of each session, as the measurements of a
downstream model with a row for each timestep have.
"""
const NAMES_OF_FAMILY_VALUES = (
    (:(Union{OwnSessionNumbers,PreviousModelSessionNumbers}), :sessions),
    (:SessionAndTimestepNumbers, :timesteps),
)

"""
    name_of_family_values(session_numbers)

Return the name of the variable that has the values that the data of a
[`DistributionFamily`](@ref) has, from `session_numbers`, the numbering of its values:
`:sessions` for a value of each session and `:timesteps` for a value of each timestep of
each session, as [`NAMES_OF_FAMILY_VALUES`](@ref) has them. Used by
[`conditioned_on_values`](@ref).
"""
function name_of_family_values end

#The variable of the values that the data has is named after what its elements are, sessions or timesteps, and a ~ statement takes the name of its variable as it is written, so each model has a method for each numbering, made here from the same code, as name_of_family_values has
for (numbering, name) in NAMES_OF_FAMILY_VALUES
    @eval name_of_family_values(::$numbering) = $(QuoteNode(name))

    @eval Turing.@model function turing_distribution_family(
        distribution_family::DistributionFamily, outcomes, ::$numbering
    )
        family_priors = distribution_family.priors
        if isempty(family_priors)
            $name ~ arraydist(family_distributions(distribution_family, outcomes, ()))
        else
            family ~ product_distribution(family_priors)
            $name ~ arraydist(family_distributions(distribution_family, outcomes, family))
        end

        #A value that is a vector or a matrix is a vector or a matrix of its own for each session
        return values_of_sessions($name)
    end

    @eval Turing.@model function turing_distribution_family_with_missing_data(
        distribution_family::DistributionFamily, outcomes, ::$numbering
    )
        family_priors = distribution_family.priors
        if isempty(family_priors)
            distributions = family_distributions(distribution_family, outcomes, ())
        else
            family ~ product_distribution(family_priors)
            distributions = family_distributions(distribution_family, outcomes, family)
        end

        #The sessions that have a value in the data, which a family with missing data has in a vector
        sessions_with_data = distribution_family.sessions_with_data::Vector{Int}
        $name ~ arraydist(distributions[sessions_with_data])
        values_with_data = values_of_sessions($name)

        #The first session without one, whose value says which type the values of the sessions have together
        sessions_without_data = distribution_family.sessions_without_data::Vector{Int}
        first_session = first(sessions_without_data)
        session_numbers = distribution_family.session_numbers
        first_value ~ to_submodel(
            prefix(
                turing_impute_value(
                    STATUS_OF_MISSING_DATA_VALUE, distributions[first_session]
                ),
                varname_of_sampled_value(session_numbers, first_session),
            ),
            false,
        )
        values = Vector{
            type_of_session_values(eltype(values_with_data), typeof(first_value))
        }(
            undef, length(outcomes)
        )
        values[first_session] = first_value

        #The other sessions without one
        for index in 2:length(sessions_without_data)
            session = sessions_without_data[index]
            value ~ to_submodel(
                prefix(
                    turing_impute_value(
                        STATUS_OF_MISSING_DATA_VALUE, distributions[session]
                    ),
                    varname_of_sampled_value(session_numbers, session),
                ),
                false,
            )
            values[session] = value
        end

        #The value of each session, in the order of the sessions
        for (index, session) in enumerate(sessions_with_data)
            values[session] = values_with_data[index]
        end
        return values
    end
end

#Nothing is conditioned on when the data has no value at all, as the measurement of a downstream model in a table that it is predicted for, so every value is sampled, under the name that it has when only some are
"""
    turing_distribution_family_without_values_in_data(distribution_family, outcomes)

Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref) whose data has no
value at all, as [`turing_distribution_family_with_missing_data`](@ref) is of one whose data
has some: it samples the other parameters of its distribution as the variable `family`, and
every value in a variable of its own, from [`turing_impute_value`](@ref), under the name
that [`varname_of_sampled_value`](@ref) gives it, like
`rating.sessions[3].timesteps[2].imputed`. It returns the values, in their order. Used by
[`model_of_distribution_family`](@ref).
"""
Turing.@model function turing_distribution_family_without_values_in_data(
    distribution_family::DistributionFamily, outcomes
)
    family_priors = distribution_family.priors
    if isempty(family_priors)
        distributions = family_distributions(distribution_family, outcomes, ())
    else
        family ~ product_distribution(family_priors)
        distributions = family_distributions(distribution_family, outcomes, family)
    end

    #The first value, which says which type the values have
    session_numbers = distribution_family.session_numbers
    first_value ~ to_submodel(
        prefix(
            turing_impute_value(STATUS_OF_MISSING_DATA_VALUE, distributions[1]),
            varname_of_sampled_value(session_numbers, 1),
        ),
        false,
    )
    values = Vector{typeof(first_value)}(undef, length(outcomes))
    values[1] = first_value

    #The others
    for index in 2:length(outcomes)
        value ~ to_submodel(
            prefix(
                turing_impute_value(STATUS_OF_MISSING_DATA_VALUE, distributions[index]),
                varname_of_sampled_value(session_numbers, index),
            ),
            false,
        )
        values[index] = value
    end
    return values
end

"""
    varname_of_sampled_value(session_numbers, index)

Return the name that the value at `index` among those that a [`DistributionFamily`](@ref)
has is sampled under when it is missing in the data, from `session_numbers`, the numbers
that the family names its values after: `sessions[3]` for the value of a session, with the
number that [`CognitiveModeling.session_number`](@ref) gives the session, and
`sessions[3].timesteps[2]` for the value of a timestep of a session, with a
[`CognitiveModeling.SessionAndTimestepNumbers`](@ref). Used by
[`turing_distribution_family_with_missing_data`](@ref) and
[`turing_distribution_family_without_values_in_data`](@ref).
"""
function varname_of_sampled_value(
    session_numbers::Union{OwnSessionNumbers,PreviousModelSessionNumbers}, index::Integer
)
    number = session_number(session_numbers, index)
    return @varname(sessions[number])
end
function varname_of_sampled_value(numbers::SessionAndTimestepNumbers, index::Integer)
    number = numbers.session_numbers[index]
    timestep = numbers.timesteps[index]
    return @varname(sessions[number].timesteps[timestep])
end

"""
    type_of_session_values(type_in_data, type_of_imputed)

Return the type that holds the value of a session from the data, of `type_in_data`, and an
imputed one, of `type_of_imputed`: the promoted type of two numbers, an array with the
promoted element type for two arrays, and the union of the two otherwise. Used by
[`turing_distribution_family_with_missing_data`](@ref).
"""
function type_of_session_values(
    ::Type{Tdata}, ::Type{Timputed}
) where {Tdata<:Number,Timputed<:Number}
    return promote_type(Tdata, Timputed)
end
function type_of_session_values(
    ::Type{<:AbstractArray{Tdata,N}}, ::Type{<:AbstractArray{Timputed,N}}
) where {Tdata,Timputed,N}
    return Array{promote_type(Tdata, Timputed),N}
end
function type_of_session_values(type_in_data::Type, type_of_imputed::Type)
    return Union{type_in_data,type_of_imputed}
end

#The values are in the place of the variable of the values that the data has, sessions or timesteps, so that Turing.jl adds their log density to that of the model, and nothing is sampled for them
"""
    conditioned_on_values(model, distribution_family)

Return `model`, the Turing.jl model of `distribution_family`, a
[`DistributionFamily`](@ref), as [`model_of_distribution_family`](@ref) chooses it,
conditioned on the values of the sessions that have one in the data, in the family's field
`values_in_data`: its variable of those values, `sessions` or `timesteps` as
[`name_of_family_values`](@ref) names it, has them, as [`sessions_as_sampled`](@ref)
arranges them, and isn't sampled. A family without data leaves the model as it is, and so
does one whose data has no value at all. One with data whose values weren't read for the
sessions is an error. Used by [`turing_regression_transformation`](@ref).
"""
function conditioned_on_values(model, distribution_family::DistributionFamily)

    #A family without data leaves the model as it is
    distribution_family.data === nothing && return model

    #The values of the data are read for the sessions when the model is prepared
    if distribution_family.data_values === nothing
        throw(
            ArgumentError(
                "A DistributionFamily has $(describe_data(distribution_family.data)) as its data, whose values weren't read for the sessions. A HierarchicalRegressionParameters reads them when it is prepared with CognitiveModeling.prepare_parameters_model(parameters_model, sessions_info), as full_model does.",
            ),
        )
    end

    #Data without a value at all leaves the model as it is too, with every value sampled
    distribution_family.values_in_data === nothing && return model
    name = name_of_family_values(distribution_family.session_numbers)
    return model |
           NamedTuple{(name,)}((sessions_as_sampled(distribution_family.values_in_data),))
end

"""
    describe_data(data)

Return what the data of a [`DistributionFamily`](@ref) is, as errors write it:
`the column measured_bias` for the name of a column, and `a vector of values` for a vector.
Used by [`conditioned_on_values`](@ref).
"""
describe_data(column::Symbol) = "the column $column"
describe_data(::AbstractVector) = "a vector of values"

"""
    sessions_as_sampled(values)

Return `values`, a vector with the value of each session, as the variable of the values of
[`turing_distribution_family`](@ref), `sessions` or `timesteps`, has them: the vector
itself, and for values that are vectors or matrices one array with the sessions along its
last dimension, which [`values_of_sessions`](@ref) takes apart again. Used by
[`conditioned_on_values`](@ref).
"""
sessions_as_sampled(values::AbstractVector) = values
sessions_as_sampled(values::AbstractVector{<:AbstractArray}) = stack(values)
