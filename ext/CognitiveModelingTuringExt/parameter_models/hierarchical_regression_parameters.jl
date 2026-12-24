### EACH PARAMETER GIVEN BY A REGRESSION ON COLUMNS OF THE SESSIONS' TABLE ###

#Each parameter of every session given by its regression, with the design of every regression and the correlated varying effects built when the full model was prepared, and the distribution of each correlation matrix made from its prior
function CognitiveModeling.turing_parameters_model(
    parameters_model::HierarchicalRegressionParameters{
        <:NamedTuple,<:NamedTuple,<:Any,<:Any,<:Any,<:NamedTuple
    },
    sessions_info::MultipleSessionsInfo,
)
    correlations = parameters_model.correlations
    correlation_blocks = NamedTuple{keys(correlations)}(
        map(turing_correlation_block, keys(correlations), values(correlations))
    )
    return turing_regression_parameters_model(
        parameters_model.parameters,
        parameters_model.designs,
        correlation_blocks,
        n_sessions(sessions_info),
    )
end

#One that wasn't prepared is an error when its model is made, since it would build the design of every regression on each evaluation
function CognitiveModeling.turing_parameters_model(
    ::HierarchicalRegressionParameters{<:NamedTuple,Nothing}, ::MultipleSessionsInfo
)
    return throw(
        ArgumentError(
            "A HierarchicalRegressionParameters must be prepared for the sessions with prepare_parameters_model(parameters_model, sessions_info) before turing_parameters_model makes its Turing.jl model, as full_model does.",
        ),
    )
end

"""
    turing_regression_parameters_model(parameters, designs, correlation_blocks, n_sessions)

Turing.jl model of a [`HierarchicalRegressionParameters`](@ref): it samples the correlated
varying effects first, with [`turing_correlated_varying_effects`](@ref), since the
regressions of several parameters can share them, and then gives one parameter at a time
from `parameters`, the [`Regression`](@ref) or the [`CombinedRegressions`](@ref)
of each parameter, with [`turing_hierarchical_regression_parameters`](@ref). It returns the
parameters in a [`ParametersModelOutput`](@ref), each as a vector with a value for each of
`n_sessions` sessions. `designs` has the design of each regression, and
`correlation_blocks` the correlated varying effects of each name, as
[`turing_correlation_block`](@ref) makes them.
Used by `HierarchicalRegressionParameters`.
"""
Turing.@model function turing_regression_parameters_model(
    parameters::NamedTuple, designs::NamedTuple, correlation_blocks::NamedTuple, n_sessions
)
    correlated ~ to_submodel(turing_correlated_varying_effects(correlation_blocks), false)
    values ~ to_submodel(
        turing_hierarchical_regression_parameters(
            parameter_regression_submodels(parameters, designs, correlated, n_sessions),
            names_as_types(parameters),
        ),
        false,
    )
    return ParametersModelOutput(values)
end

"""
    parameter_regression_submodels(parameters, designs, correlated, n_sessions)

Return a tuple with the submodel of each parameter in `parameters`, the
[`Regression`](@ref) or the [`CombinedRegressions`](@ref) of each parameter of a
[`HierarchicalRegressionParameters`](@ref), in their order, as
[`submodel_of_parameter`](@ref) makes it with the design of its regression, or of each of
its regressions, in `designs`. `correlated` has the correlated standard normal values of
the correlated varying effects of each name, and each parameter is given for each of
`n_sessions` sessions. Used by [`turing_regression_parameters_model`](@ref), whose
[`turing_hierarchical_regression_parameters`](@ref) runs them.
"""
function parameter_regression_submodels(
    parameters::NamedTuple, designs::NamedTuple, correlated::NamedTuple, n_sessions
)
    return map(
        (regression, design, name) ->
            submodel_of_parameter(regression, design, correlated, n_sessions, name),
        values(parameters),
        values(designs),
        names_as_types(parameters),
    )
end

"""
    submodel_of_parameter(regression, design, correlated, n_sessions, Val(name))

Return the submodel of the parameter `name`, which gives it to each of `n_sessions`
sessions: for a [`Regression`](@ref),
[`turing_hierarchical_regression_parameter`](@ref) with its design `design`, with its
variables under the parameter's name, and for a [`CombinedRegressions`](@ref),
[`turing_combined_regressions`](@ref) with such a submodel of each of its regressions, whose
designs are in `design`, with its variables under its place among the parameters.
`correlated` has the correlated standard normal values of the correlated varying effects of
each name. Used by [`parameter_regression_submodels`](@ref).
"""
function submodel_of_parameter(
    parameter_regression::Regression, design, correlated, n_sessions, name::Val
)
    return submodel_under_place(
        turing_hierarchical_regression_parameter(
            parameter_regression, design, correlated, n_sessions
        ),
        (name,),
    )
end
function submodel_of_parameter(
    combined_regressions::CombinedRegressions, designs, correlated, n_sessions, name::Val
)
    regression_submodels = map(
        (parameter_regression, design, place) -> submodel_under_place(
            turing_hierarchical_regression_parameter(
                parameter_regression, design, correlated, n_sessions
            ),
            place,
        ),
        values(combined_regressions.regressions),
        values(designs),
        values(places_of_regressions(name, combined_regressions)),
    )
    return to_submodel(
        turing_combined_regressions(combined_regressions, regression_submodels, name), false
    )
end

"""
    submodel_under_place(model, place)
    variable_name_of_place(place)

Return `model`, the Turing.jl model of a regression, as a submodel whose variables are
named under its place among the parameters, `place`, as
[`CognitiveModeling.places_of_regressions`](@ref) gives it, and return that name, a
`VarName` such as `bias`, `bias.mean`, `expected_rewards.regressions[2]` or
`transition_probabilities.regressions[2, 1]`. Used by [`submodel_of_parameter`](@ref) and
[`turing_correlation_block`](@ref).
"""
function submodel_under_place(model, place::Tuple)
    return to_submodel(prefix(model, variable_name_of_place(place)), false)
end
variable_name_of_place(::Tuple{Val{name}}) where {name} = VarName{name}()
function variable_name_of_place(::Tuple{Val{name},Val{part}}) where {name,part}
    return VarName{name}(Property{part}(Iden()))
end
function variable_name_of_place(
    place::Tuple{Val{name},Val{group},Tuple{Vararg{Int}}}
) where {name,group}
    return VarName{name}(Property{group}(Index(last(place), (;), Iden())))
end

"""
    turing_combined_regressions(combined_regressions, regression_submodels, Val(name))

Turing.jl model which gives the parameter `name` to every session from several regressions,
as `combined_regressions`, a [`CombinedRegressions`](@ref), says. It runs
`regression_submodels`, a tuple with the submodel of each regression, with
[`turing_values_of_regressions`](@ref), puts their values for each session together with
[`values_of_every_session`](@ref), and gives the values of the sessions from them with
[`turing_regression_transformation`](@ref), whose variables are named under the parameter's
name. Used by [`submodel_of_parameter`](@ref).
"""
Turing.@model function turing_combined_regressions(
    combined_regressions, regression_submodels::Tuple, name::Val
)

    #The values that each regression gives the sessions, with the transformation of its own
    values_of_regressions ~
    to_submodel(turing_values_of_regressions(regression_submodels), false)

    #The values of each session together are its outcome, which the transformation gives the value of the session from
    outcomes = values_of_every_session(combined_regressions, values_of_regressions)
    parameter_values ~ submodel_under_place(
        turing_regression_transformation(combined_regressions.transformation, outcomes),
        (name,),
    )
    return parameter_values
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_values_of_regressions(regression_submodels)

Turing.jl model which runs the regressions of a [`CombinedRegressions`](@ref) one at a
time: the first of `regression_submodels`, a tuple with the submodel of each regression, as
[`submodel_of_parameter`](@ref) makes them, and itself for those after it. It returns the
values of each, a vector with one for every session, in a tuple in their order. Used by
[`turing_combined_regressions`](@ref).
"""
Turing.@model function turing_values_of_regressions(regression_submodels::Tuple)

    #The values of the first regression
    returned_values ~ first(regression_submodels)
    values_of_first = returned_values

    #Those of the regressions after the first, from this model again
    returned_values ~
    to_submodel(turing_values_of_regressions(Base.tail(regression_submodels)), false)
    return (values_of_first, returned_values...)
end

Turing.@model function turing_values_of_regressions(regression_submodels::Tuple{})
    return ()
end

"""
    values_of_every_session(combined_regressions, values_of_regressions)

Return the values that the regressions of `combined_regressions`, a
[`CombinedRegressions`](@ref), gave each session, in a vector: for every session, those in
`values_of_regressions`, a tuple with a vector of each regression, in the form that
[`CognitiveModeling.collect_values`](@ref) puts them together in. Used by
[`turing_combined_regressions`](@ref).
"""
function values_of_every_session(combined_regressions, values_of_regressions::Tuple)
    return map(
        (values_of_session...) -> collect_values(combined_regressions, values_of_session),
        values_of_regressions...,
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_hierarchical_regression_parameters(parameter_submodels, names)

Turing.jl model which gives one parameter at a time: it runs the first of
`parameter_submodels`, a tuple with the submodel of each parameter, as
[`parameter_regression_submodels`](@ref) makes them, and calls itself for those after it. It
returns the parameters in a `NamedTuple`, each as a vector with a value for every session,
under its name in `names`, a tuple with the name of each parameter as a `Val`, as
[`names_as_types`](@ref) gives them. Used by [`turing_regression_parameters_model`](@ref).
"""
Turing.@model function turing_hierarchical_regression_parameters(
    parameter_submodels::Tuple, names::Tuple{Val{name},Vararg}
) where {name}

    #The value of the first parameter for every session, under its name
    returned_values ~ first(parameter_submodels)
    first_parameter = NamedTuple{(name,)}((returned_values,))

    #The parameters after the first, from this model again
    returned_values ~ to_submodel(
        turing_hierarchical_regression_parameters(
            Base.tail(parameter_submodels), Base.tail(names)
        ),
        false,
    )
    return merge(first_parameter, returned_values)
end

Turing.@model function turing_hierarchical_regression_parameters(
    parameter_submodels::Tuple{}, names::Tuple{}
)
    return (;)
end

"""
    turing_hierarchical_regression_parameter(parameter_regression, design, correlated,
                                             n_sessions)

Turing.jl model which gives one parameter to every session, as `parameter_regression`, a
[`Regression`](@ref), says. It samples the non-varying coefficients of the
intercept, the predictors and the interactions as one variable `coef`, a `NamedTuple` with
each under its name, so that under the parameter's prefix one is named like
`learning_rate.coef.age`, and adds up their effects with [`add_up_effects`](@ref). It
samples the deviations of the varying coefficients and adds up their effects with
[`turing_regression_varying_effects`](@ref), with the correlated standard normal values in
`correlated` for the correlated varying effects. The sum of the effects on every session is
the outcome of the regression, which [`turing_regression_transformation`](@ref) gives the
values of the sessions from, and it returns those. `design` has the design columns and the
levels of the regression, for each of `n_sessions` sessions. Used by
[`parameter_regression_submodels`](@ref).
"""
Turing.@model function turing_hierarchical_regression_parameter(
    parameter_regression, design, correlated, n_sessions
)

    #Sample the non-varying coefficients, as one variable named coef, and add up their effects on every session, which are zero without coefficients
    coefficient_priors = design.coefficient_priors
    if isempty(coefficient_priors)
        non_varying_effects = zeros(n_sessions)
    else
        coef ~ product_distribution(coefficient_priors)
        non_varying_effects = add_up_effects(coef, design.design_columns, n_sessions)
    end

    #Sample the deviations of the varying coefficients of each grouping column, and add up their effects on every session
    designs_of_varying_effects = design.varying_effects
    varying_effects ~ to_submodel(
        turing_regression_varying_effects(
            varying_coefficients_submodels(designs_of_varying_effects, correlated),
            values(designs_of_varying_effects),
        ),
        false,
    )

    #The sum of the effects on every session is the outcome of the regression, which the transformation gives the values of the sessions from
    outcomes = non_varying_effects .+ varying_effects
    parameter_values ~ to_submodel(
        turing_regression_transformation(parameter_regression.transformation, outcomes),
        false,
    )
    return parameter_values
end

"""
    turing_regression_transformation(transformation, outcomes)

Turing.jl model which gives the value of a parameter for every session, in a vector, from
`outcomes`, the outcome of its regression for each session, as `transformation`, the
transformation of its [`Regression`](@ref), says. A function is applied to each
outcome, without sampling anything. For a [`DistributionFamily`](@ref), it is
[`turing_distribution_family`](@ref), which samples the values of the sessions, or, for a
family with data, that model conditioned on the values of the sessions that have one, with
[`conditioned_on_values`](@ref). A [`RegressionSubmodel`](@ref) gives them with the model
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

#A family is its model, which is conditioned on the values of the sessions that have one when the family has data
function turing_regression_transformation(distribution_family::DistributionFamily, outcomes)
    return conditioned_on_values(
        model_of_distribution_family(distribution_family, outcomes), distribution_family
    )
end

#Which of the two models it is, is read from the type of the values in the data, which the compiler knows. A method of one model for families with such values would be the natural way to choose, but Julia ranks a method for DistributionFamily with some of its type parameters given below the method for every DistributionFamily, when the parameters before them are written as <:Any, and then calls the general one
"""
    model_of_distribution_family(distribution_family, outcomes)

Return the Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref), for
`outcomes`, the outcome of the regression for each session:
[`turing_distribution_family_with_missing_data`](@ref) when its data has no value for some
sessions, whose values in the data are then a [`CognitiveModeling.DataColumn`](@ref), and
[`turing_distribution_family`](@ref) otherwise. Used by
[`turing_regression_transformation`](@ref).
"""
function model_of_distribution_family(distribution_family::DistributionFamily, outcomes)
    if distribution_family.data_values isa DataColumn
        return turing_distribution_family_with_missing_data(distribution_family, outcomes)
    end

    #The sessions of another table than the model was made with have the values that are sampled for them under their numbers, when the family has no data to give them
    if distribution_family.session_numbers isa SessionNumbersOfModel &&
        distribution_family.data_values === nothing
        return turing_distribution_family_of_other_sessions(distribution_family, outcomes)
    end
    return turing_distribution_family(distribution_family, outcomes)
end

"""
    turing_distribution_family(distribution_family, outcomes)

Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref): it samples the
other parameters of its distribution once as one variable `family`, named like
`learning_rate.family.sd` under the parameter's name, and the values of the sessions as the
variable `sessions`, named like `learning_rate.sessions`, from the distributions that
[`family_distributions`](@ref) makes of `outcomes`, the outcome of the regression for each
session, and returns the value of each session. Used by
[`model_of_distribution_family`](@ref).
"""
Turing.@model function turing_distribution_family(
    distribution_family::DistributionFamily, outcomes
)
    family_priors = distribution_family.priors
    if isempty(family_priors)
        sessions ~ arraydist(family_distributions(distribution_family, outcomes, ()))
    else
        family ~ product_distribution(family_priors)
        sessions ~ arraydist(family_distributions(distribution_family, outcomes, family))
    end

    #A value that is a vector or a matrix is a vector or a matrix of its own for each session
    return values_of_sessions(sessions)
end

#The same for the sessions of another table than the model was made with: the value of each session is a variable of its own under the number that the session has in the model
"""
    turing_distribution_family_of_other_sessions(distribution_family, outcomes)

Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref) without data, for
the sessions of another table than the model was made with, as
[`turing_distribution_family`](@ref) is for the sessions of the model: it samples the other
parameters of its distribution as the variable `family`, and the value of each session as a
variable of its own, under the number that the session has in the model, with
[`turing_numbered_session_values`](@ref), and returns the value of each session. Used by
[`model_of_distribution_family`](@ref).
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
        turing_numbered_session_values(
            distributions, distribution_family.session_numbers.numbers
        ),
        false,
    )
    return session_values
end

#The sessions with a value in the data are one variable, as when every session has one, so that the model is conditioned on them in the same way, and the others are sampled one by one under their numbers, as the missing actions of a session are under their timesteps
"""
    turing_distribution_family_with_missing_data(distribution_family, outcomes)

Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref) whose data has no
value for some sessions, as [`turing_distribution_family`](@ref) is of any other: its
variable `sessions` has the values of the sessions that have one, for
[`conditioned_on_values`](@ref) to condition it on, and each session without one has its
value in a variable of its own, named after the number of the session, like
`learning_rate.sessions[3].imputed`, from [`turing_impute_value`](@ref), as a missing action
of a session has, where the number is the one that the session has in the model for the
sessions of another table. It returns the value of each session, in the order of the
sessions. Used by [`model_of_distribution_family`](@ref).
"""
Turing.@model function turing_distribution_family_with_missing_data(
    distribution_family::DistributionFamily, outcomes
)
    family_priors = distribution_family.priors
    if isempty(family_priors)
        distributions = family_distributions(distribution_family, outcomes, ())
    else
        family ~ product_distribution(family_priors)
        distributions = family_distributions(distribution_family, outcomes, family)
    end

    #The sessions that have a value in the data
    sessions_with_data = distribution_family.sessions_with_data::Vector{Int}
    sessions ~ arraydist(distributions[sessions_with_data])
    values_with_data = values_of_sessions(sessions)

    #The first session without one, whose value says which type the values of the sessions have together
    sessions_without_data = distribution_family.sessions_without_data::Vector{Int}
    first_session = first(sessions_without_data)
    session_numbers = distribution_family.session_numbers
    number_of_first_session = session_number(session_numbers, first_session)
    first_value ~ to_submodel(
        prefix(
            turing_impute_value(STATUS_OF_MISSING_DATA_VALUE, distributions[first_session]),
            @varname(sessions[number_of_first_session]),
        ),
        false,
    )
    values = Vector{type_of_session_values(eltype(values_with_data), typeof(first_value))}(
        undef, length(outcomes)
    )
    values[first_session] = first_value

    #The other sessions without one
    for index in 2:length(sessions_without_data)
        session = sessions_without_data[index]
        number = session_number(session_numbers, session)
        value ~ to_submodel(
            prefix(
                turing_impute_value(STATUS_OF_MISSING_DATA_VALUE, distributions[session]),
                @varname(sessions[number]),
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

"""
    STATUS_OF_MISSING_DATA_VALUE

The [`CognitiveModeling.RowValueStatus`](@ref) of a value that is missing in the data of a
[`DistributionFamily`](@ref), which is imputed, for [`turing_impute_value`](@ref).
"""
const STATUS_OF_MISSING_DATA_VALUE = RowValueStatus{ImputedMissingValue}(VALUE_TO_IMPUTE)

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

#The values are in the place of the variable sessions, so that Turing.jl adds their log density to that of the model, and nothing is sampled for them
"""
    conditioned_on_values(model, distribution_family)

Return `model`, the Turing.jl model of `distribution_family`, a [`DistributionFamily`](@ref),
as [`turing_distribution_family`](@ref) makes it, conditioned on the values of the sessions
that have one in the data, in the family's field `values_in_data`: its variable `sessions`
has those values, as [`sessions_as_sampled`](@ref) arranges them, and isn't sampled. A
family without data leaves the model as it is. One with data whose values weren't read for
the sessions is an error. Used by [`turing_regression_transformation`](@ref).
"""
function conditioned_on_values(model, ::DistributionFamily{<:Any,<:Any,<:Any,Nothing})
    return model
end
function conditioned_on_values(
    model,
    distribution_family::DistributionFamily{
        <:Any,
        <:Any,
        <:Any,
        <:Union{Symbol,AbstractVector},
        <:Any,
        <:AbstractVector,
        <:AbstractVector,
    },
)
    return model | (; sessions=sessions_as_sampled(distribution_family.values_in_data))
end
function conditioned_on_values(
    model,
    distribution_family::DistributionFamily{
        <:Any,<:Any,<:Any,<:Union{Symbol,AbstractVector},<:Any,Nothing
    },
)
    return throw(
        ArgumentError(
            "A DistributionFamily has $(describe_data(distribution_family.data)) as its data, whose values weren't read for the sessions. A HierarchicalRegressionParameters reads them when it is prepared with prepare_parameters_model(parameters_model, sessions_info), as full_model does.",
        ),
    )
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

Return `values`, a vector with the value of each session, as the variable `sessions` of
[`turing_distribution_family`](@ref) has them: the vector itself, and for values that are
vectors or matrices one array with the sessions along its last dimension, which
[`values_of_sessions`](@ref) takes apart again. Used by [`conditioned_on_values`](@ref).
"""
sessions_as_sampled(values::AbstractVector) = values
sessions_as_sampled(values::AbstractVector{<:AbstractArray}) = stack(values)

#A submodel is the model that its function makes of the outcomes, with its variables under submodel
function turing_regression_transformation(regression_submodel::RegressionSubmodel, outcomes)
    model = regression_submodel.submodel(outcomes)
    check_is_turing_model(model)
    return prefix(model, @varname(submodel))
end

#A function of its own, since a function written inside the model which used family, a variable that a ~ statement gives its value, would hide the type of the variable from the compiler in the whole model
"""
    family_distributions(distribution_family, outcomes, other_parameters)

Return the distribution of the value of every session, in a vector: what
[`CognitiveModeling.build_family_distribution`](@ref) makes of `distribution_family`, a
[`DistributionFamily`](@ref), each of `outcomes`, the outcome of the regression for a
session, and `other_parameters`, the other parameters of the family's distribution, which is
empty without any. Used by [`turing_regression_transformation`](@ref).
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

"""
    add_up_effects(coefficients, design_columns, n_sessions)

Return the sum of the effects of the non-varying coefficients in `coefficients`, a
`NamedTuple`: each coefficient times the design column of the same name in
`design_columns`, as a vector with a value for each of `n_sessions` sessions. Used by
[`turing_hierarchical_regression_parameter`](@ref).
"""
function add_up_effects(
    coefficients::NamedTuple, design_columns::NamedTuple{names}, n_sessions
) where {names}

    #The coefficients in the order of the design columns
    ordered_coefficients = values(NamedTuple{names}(coefficients))
    effects = map(
        (coefficient, column) -> coefficient .* column,
        ordered_coefficients,
        values(design_columns),
    )
    return foldl(.+, effects; init=zeros(n_sessions))
end

"""
    varying_coefficients_submodels(designs, correlated)

Return a tuple with the submodel of the varying effects of each grouping column in
`designs`, the design of the varying effects of each grouping column under their name, in
their order: [`turing_regression_varying_coefficients`](@ref) with the submodels that
[`deviations_submodels`](@ref) makes of their coefficients, with its variables under the
name of the varying effects. Correlated varying effects get their rows of the correlated
standard normal values in `correlated`. Used by
[`turing_hierarchical_regression_parameter`](@ref), whose
[`turing_regression_varying_effects`](@ref) runs them.
"""
function varying_coefficients_submodels(designs::NamedTuple, correlated::NamedTuple)
    return map(
        (design, name) -> submodel_under_name(
            turing_regression_varying_coefficients(
                deviations_submodels(
                    design.coefficient_sd_priors,
                    design.levels,
                    design.centered,
                    correlated_values_of(correlated, name, design.correlated_rows),
                ),
            ),
            name,
        ),
        values(designs),
        names_as_types(designs),
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_regression_varying_effects(coefficient_submodels, designs)

Turing.jl model which goes through the varying effects of a regression one grouping column
at a time: it runs the first of `coefficient_submodels`, a tuple with the submodel of the
varying effects of each grouping column, as [`varying_coefficients_submodels`](@ref) makes
them, which samples the deviations of their varying coefficients, adds up their effects
with [`add_up_varying_effects`](@ref) and the first of `designs`, a tuple with the design of
the varying effects of each grouping column, and calls itself for those after it. It returns
the sum of the effects of all varying effects on every session, as a vector with a value for
every session, or zero without varying effects. Used by
[`turing_hierarchical_regression_parameter`](@ref).
"""
Turing.@model function turing_regression_varying_effects(
    coefficient_submodels::Tuple, designs::Tuple
)

    #The deviations of the varying coefficients of the first grouping column, and their effects on every session
    design = first(designs)
    returned_values ~ first(coefficient_submodels)
    effects = add_up_varying_effects(
        returned_values, design.design_columns, design.levels.level_of_each_session
    )

    #The effects of the grouping columns after the first, from this model again
    returned_values ~ to_submodel(
        turing_regression_varying_effects(
            Base.tail(coefficient_submodels), Base.tail(designs)
        ),
        false,
    )
    return effects .+ returned_values
end

Turing.@model function turing_regression_varying_effects(
    coefficient_submodels::Tuple{}, designs::Tuple{}
)
    return 0.0
end

"""
    correlated_values_of(correlated, Val(name), correlated_rows)

Return the rows `correlated_rows` of the correlated standard normal values of the varying
effects `name` in `correlated`, a matrix with a row for each of the regression's
coefficients of them and a column for each level, or `nothing` for independent varying
effects, whose `correlated_rows` are `nothing`. Used by
[`varying_coefficients_submodels`](@ref).
"""
correlated_values_of(correlated::NamedTuple, ::Val, ::Nothing) = nothing
function correlated_values_of(
    correlated::NamedTuple, ::Val{name}, correlated_rows::UnitRange
) where {name}
    return getfield(correlated, name)[correlated_rows, :]
end

"""
    add_up_varying_effects(deviations, design_columns, level_of_each_session)

Return the sum of the effects of the varying coefficients of one grouping column: for every
session, the deviation of the session's level, in `level_of_each_session`, times the
session's value in the coefficient's design column in `design_columns`, added up over the
coefficients, as a vector with a value for every session. `deviations` has the deviations
of each coefficient, a vector with a value for each level, in the order of
`design_columns`. Used by [`turing_regression_varying_effects`](@ref).
"""
function add_up_varying_effects(
    deviations::Tuple, design_columns::NamedTuple, level_of_each_session
)
    effects = map(
        (deviations_of_levels, column) ->
            deviations_of_levels[level_of_each_session] .* column,
        deviations,
        values(design_columns),
    )
    return foldl(.+, effects; init=0.0)
end

"""
    deviations_submodels(coefficient_sd_priors, levels, centered, correlated_values)

Return a tuple with the submodel of each varying coefficient of one grouping column, in the
order of `coefficient_sd_priors`, the prior of the standard deviation of the deviations of
each coefficient under its name: [`turing_regression_deviations`](@ref) with that prior,
with its variables under the name of the coefficient. `levels` has the number of levels and
their groups, and `centered` says how the deviations are sampled. `correlated_values` has
the correlated standard normal values of the coefficients, a row for each, in their order,
of which each coefficient gets its row, when the varying effects are correlated, and is
`nothing` otherwise. Used by [`varying_coefficients_submodels`](@ref), whose
[`turing_regression_varying_coefficients`](@ref) runs them.
"""
function deviations_submodels(
    coefficient_sd_priors::NamedTuple{names}, levels, centered, correlated_values
) where {names}
    return map(
        (sd_prior, name, row) -> submodel_under_name(
            turing_regression_deviations(
                sd_prior, levels, centered, row_of(correlated_values, row)
            ),
            name,
        ),
        values(coefficient_sd_priors),
        names_as_types(coefficient_sd_priors),
        ntuple(identity, Val(length(names))),
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_regression_varying_coefficients(deviations_submodels)

Turing.jl model which samples the deviations of the varying coefficients of one grouping
column, one coefficient at a time: it runs the first of `deviations_submodels`, a tuple with
the submodel of each coefficient, as [`deviations_submodels`](@ref) makes them, and calls
itself for those after it. It returns the deviations of each coefficient, a vector with a
value for each level, in a tuple in the order of the coefficients, which is empty without
coefficients. Used by [`varying_coefficients_submodels`](@ref).
"""
Turing.@model function turing_regression_varying_coefficients(deviations_submodels::Tuple)

    #The deviations of the first coefficient
    returned_values ~ first(deviations_submodels)
    deviations_of_first = returned_values

    #Those of the coefficients after the first, from this model again
    returned_values ~ to_submodel(
        turing_regression_varying_coefficients(Base.tail(deviations_submodels)), false
    )
    return (deviations_of_first, returned_values...)
end

Turing.@model function turing_regression_varying_coefficients(deviations_submodels::Tuple{})
    return ()
end

"""
    row_of(correlated_values, row)

Return row number `row` of `correlated_values`, the correlated standard normal values of the
coefficients of varying effects, a row for each coefficient, or `nothing` for independent
varying effects, whose values are `nothing`. Used by [`deviations_submodels`](@ref).
"""
row_of(::Nothing, row) = nothing
row_of(correlated_values::AbstractMatrix, row) = correlated_values[row, :]

"""
    turing_regression_deviations(sd_prior, levels, centered, correlated_row)

Turing.jl model which samples the deviations of one varying coefficient, one for each
level, and returns them. Their standard deviation is the variable `sd`, so that under the
prefixes of the parameter, the varying effects and the coefficient it is named like
`learning_rate.participant.intercept.sd`: one value with `sd_prior` as its prior, or, when
the levels are grouped, a value for each group under its symbol name, such as
`learning_rate.participant.intercept.sd.clinical`, with `sd_prior` a `NamedTuple` with the
prior of each group. Centered, when `centered` is `true`, the deviations are the variable
`deviation`, named like `learning_rate.participant.intercept.deviation`, from normal
distributions around zero. Non-centered, a standard normal value is sampled for each level
as the variable `deviation_z`, named like `learning_rate.participant.intercept.deviation_z`,
and the deviation is that value times the standard deviation. When the varying effects are
correlated, `correlated_row` has the coefficient's correlated standard normal values, which
the standard deviation scales, and is `nothing` otherwise. `levels` has the number of levels
and their groups.

For the sessions of another table with levels that the model doesn't have, in the
`new_levels` of `levels`, the deviations of those levels are sampled in the same way as
variables of their own, `deviation_of_new_levels` and `deviation_z_of_new_levels`, and come
after those of the model's levels in what is returned. Used by
[`deviations_submodels`](@ref).
"""
Turing.@model function turing_regression_deviations(
    sd_prior, levels, centered, correlated_row
)

    #Sample the standard deviation, one value, or one for each group when the levels are grouped
    sd ~ standard_deviation_distribution(sd_prior)

    #Correlated, the deviation of every level is its correlated standard normal value, which the standard deviation of its group scales
    if correlated_row !== nothing
        return standard_deviation_of_levels(sd, groups_of_every_level(levels)) .*
               correlated_row
    end

    #Otherwise sample the deviation of every level from a normal distribution around zero, with the standard deviation of its group, or non-centered, as a standard normal value which the standard deviation scales
    sd_of_levels = standard_deviation_of_levels(sd, levels.groups)
    new_levels = levels.new_levels
    if centered
        deviation ~ deviation_distribution(sd_of_levels, levels.n_levels)
        if new_levels === nothing
            return deviation
        end

        #A chain of the model has no values for the levels that the model doesn't have, so their deviations are variables of their own, which are drawn from this distribution with the standard deviation of each sample
        deviation_of_new_levels ~ deviation_distribution(
            standard_deviation_of_levels(sd, new_levels.groups), new_levels.n_levels
        )
        return vcat(deviation, deviation_of_new_levels)
    else
        deviation_z ~ filldist(Normal(), levels.n_levels)
        if new_levels === nothing
            return sd_of_levels .* deviation_z
        end

        #The same for their standard normal values
        deviation_z_of_new_levels ~ filldist(Normal(), new_levels.n_levels)
        return vcat(
            sd_of_levels .* deviation_z,
            standard_deviation_of_levels(sd, new_levels.groups) .*
            deviation_z_of_new_levels,
        )
    end
end

"""
    standard_deviation_distribution(sd_prior)
    standard_deviation_of_levels(sd, groups)

Return the distribution of the standard deviation of the deviations of one varying
coefficient: `sd_prior` itself, or, when it is a `NamedTuple` with the prior of each group,
a product of them. And return the standard deviation of every level: `sd` itself without
groups, where `groups` is `nothing`, or else the value of every level's group. Used by
[`turing_regression_deviations`](@ref).
"""
standard_deviation_distribution(sd_prior) = sd_prior
standard_deviation_distribution(sd_prior::NamedTuple) = product_distribution(sd_prior)
standard_deviation_of_levels(sd, ::Nothing) = sd
function standard_deviation_of_levels(sd::NamedTuple, groups::NamedTuple)

    #The value of each group as a vector, to look up the group of every level
    sd_of_groups = collect(values(sd))
    return sd_of_groups[groups.group_of_each_level]
end

"""
    deviation_distribution(sd_of_levels, n_levels)

Return the distribution of the deviations of `n_levels` levels of varying effects: normal
distributions around zero with the standard deviation `sd_of_levels`, which is one value for
every level, or a vector with the value of each. Used by
[`turing_regression_deviations`](@ref).
"""
deviation_distribution(sd::Real, n_levels) = filldist(Normal(0, sd), n_levels)
function deviation_distribution(sd_of_levels::AbstractVector, n_levels)
    return arraydist(map(sd -> Normal(0, sd), sd_of_levels))
end

### CORRELATED VARYING EFFECTS ###

"""
    turing_correlation_block(name, block)

Return `block`, the correlated varying effects `name` of a
[`HierarchicalRegressionParameters`](@ref), as its field `correlations` has them, with the
distribution of their correlation matrix, `distribution`, which
[`distribution_of_correlations`](@ref) makes of their prior, in the place of the prior, with
the names of the coefficients of each regression, `coefficients_of_regressions`, and the
`levels`, as they are, and with the name that the variables of each regression are under,
`names_of_regressions`, from [`variable_name_of_place`](@ref). Used by
`turing_parameters_model` of a `HierarchicalRegressionParameters`.
"""
function turing_correlation_block(name::Symbol, block::NamedTuple)
    return (;
        distribution=distribution_of_correlations(
            block.prior,
            block.levels.groups,
            block.n_coefficients,
            block.coefficient_paths,
            name,
        ),
        coefficients_of_regressions=values(block.coefficients_of_regressions),
        names_of_regressions=map(variable_name_of_place, block.places_of_regressions),
        levels=block.levels,
    )
end

"""
    distribution_of_correlations(prior, groups, n_coefficients, coefficient_paths, name)

Return the distribution that the correlation matrix of the varying effects `name` is sampled
from: what [`correlation_distribution`](@ref) makes of `prior`, and when the levels are
grouped, in `groups`, a product of what it makes of the prior of each group, which `prior`
then has under the symbol name of the group. Used by [`turing_correlation_block`](@ref).
"""
function distribution_of_correlations(
    prior, ::Nothing, n_coefficients::Integer, coefficient_paths, name::Symbol
)
    return correlation_distribution(prior, n_coefficients, coefficient_paths, name)
end
function distribution_of_correlations(
    priors::NamedTuple,
    ::NamedTuple,
    n_coefficients::Integer,
    coefficient_paths,
    name::Symbol,
)
    return product_distribution(
        map(
            prior ->
                correlation_distribution(prior, n_coefficients, coefficient_paths, name),
            priors,
        ),
    )
end

"""
    correlation_distribution(prior, n_coefficients, coefficient_paths, name)

Return the distribution of the correlation matrix of the varying effects `name`, which have
`n_coefficients` coefficients, of the parameters and with the names in `coefficient_paths`:
`LKJCholesky` of Distributions.jl for an [`LKJCholeskyPrior`](@ref), with its shape, and an
`LKJCholesky` as it is, which must have one row for each coefficient. Any other prior is an
error. Used by [`distribution_of_correlations`](@ref).
"""
function correlation_distribution(
    prior::LKJCholeskyPrior, n_coefficients::Integer, coefficient_paths, name::Symbol
)
    return LKJCholesky(n_coefficients, prior.eta)
end
function correlation_distribution(
    prior::LKJCholesky, n_coefficients::Integer, coefficient_paths, name::Symbol
)
    if first(size(prior)) != n_coefficients
        throw(
            ArgumentError(
                "The varying effects $name have the $n_coefficients coefficients $(describe_coefficient_paths(coefficient_paths)), but the prior of their correlations is an LKJCholesky of size $(first(size(prior))). Give it one of size $n_coefficients, or an LKJCholeskyPrior, which takes the number of coefficients from the model.",
            ),
        )
    end
    return prior
end
function correlation_distribution(
    prior, n_coefficients::Integer, coefficient_paths, name::Symbol
)
    return throw(
        ArgumentError(
            "The prior of the correlations of the varying effects $name is $(repr(prior)), but the Turing.jl extension takes an LKJCholeskyPrior, or an LKJCholesky with a row for each coefficient.",
        ),
    )
end

"""
    describe_coefficient_paths(coefficient_paths)

Return the parameters and the names of the coefficients in `coefficient_paths` as text, such
as `learning_rate.intercept, inverse_temperature.intercept`, for the errors. Used by
[`correlation_distribution`](@ref).
"""
function describe_coefficient_paths(coefficient_paths)
    return join(
        ("$parameter.$coefficient" for (parameter, coefficient) in coefficient_paths), ", "
    )
end

"""
    turing_correlated_varying_effects(correlation_blocks)

Turing.jl model which samples the correlated varying effects of each name in
`correlation_blocks`, as [`turing_correlation_block`](@ref) makes them: the correlation
matrix as a variable named like `varying_effects.participant.correlation`, from
[`turing_correlation_matrix`](@ref), and a standard normal value of each coefficient for
every level, under the name the coefficient's variable has without correlations, such as
`learning_rate.participant.intercept.deviation_z`, from
[`turing_standard_normals_of_regressions`](@ref). It returns, under the name of the varying
effects, the standard normal values correlated by [`correlate_standard_normals`](@ref), a
matrix with a row for each coefficient and a column for each level, in a `NamedTuple`. Each
name has statements of its own, in a method for each number of names up to
[`MOST_CORRELATED_WRITTEN_OUT`](@ref), and with more names the first is taken off until
that many are left. Used by [`turing_regression_parameters_model`](@ref).
"""
Turing.@model function turing_correlated_varying_effects(
    correlation_blocks::NamedTuple{names}
) where {names}
    name = first(names)
    block = first(correlation_blocks)
    correlation ~ to_submodel(
        prefix(
            prefix(turing_correlation_matrix(block.distribution), VarName{name}()),
            @varname(varying_effects),
        ),
        false,
    )
    standard_normals ~ to_submodel(
        turing_standard_normals_of_regressions(
            block.coefficients_of_regressions,
            block.names_of_regressions,
            Val(name),
            block.levels,
        ),
        false,
    )
    values = correlate_standard_normals(
        standard_normals, correlation, groups_of_every_level(block.levels)
    )
    other_values ~
    to_submodel(turing_correlated_varying_effects(Base.tail(correlation_blocks)), false)
    return merge(NamedTuple{(name,)}((values,)), other_values)
end

Turing.@model function turing_correlated_varying_effects(correlation_blocks::NamedTuple{()})
    return (;)
end

"""
    turing_correlation_matrix(distribution)

Turing.jl model which samples the correlation matrix of correlated varying effects from
`distribution`, as the variable `correlation`, and returns it: the Cholesky factor of the
matrix, or one for each group in a `NamedTuple`. Used by
[`turing_correlated_varying_effects`](@ref).
"""
Turing.@model function turing_correlation_matrix(distribution)
    correlation ~ distribution
    return correlation
end

"""
    turing_standard_normals_of_regressions(coefficients_of_regressions,
                                           names_of_regressions, Val(name), levels)
    turing_standard_normals_of_coefficients(coefficients, levels)

Turing.jl models which sample a standard normal value of each coefficient of the correlated
varying effects `name` for every level in `levels`, one regression at a time from
`coefficients_of_regressions`, a tuple with the names of the coefficients of each
regression as the names of a `NamedTuple`, and one coefficient at a time, as the variable
`deviation_z` under the names of the regression, the varying effects and the coefficient, as
in `learning_rate.participant.intercept.deviation_z`, from
[`turing_standard_normals`](@ref). `names_of_regressions` has the name that the variables
of each regression are under, a `VarName` from [`variable_name_of_place`](@ref), in a tuple.
They return the values of each coefficient in a tuple, in the order of the regressions and
their coefficients. Each regression and each coefficient has a statement of its own, in a
method for each number of them up to [`MOST_CORRELATED_WRITTEN_OUT`](@ref), and with more
the first is taken off until that many are left. Used by
[`turing_correlated_varying_effects`](@ref).
"""
Turing.@model function turing_standard_normals_of_regressions(
    coefficients_of_regressions::Tuple, names_of_regressions::Tuple, ::Val{name}, levels
) where {name}
    values_of_regression ~ to_submodel(
        prefix(
            prefix(
                turing_standard_normals_of_coefficients(
                    first(coefficients_of_regressions), levels
                ),
                VarName{name}(),
            ),
            first(names_of_regressions),
        ),
        false,
    )
    other_values ~ to_submodel(
        turing_standard_normals_of_regressions(
            Base.tail(coefficients_of_regressions),
            Base.tail(names_of_regressions),
            Val(name),
            levels,
        ),
        false,
    )
    return (values_of_regression..., other_values...)
end

Turing.@model function turing_standard_normals_of_regressions(
    coefficients_of_regressions::Tuple{}, names_of_regressions::Tuple{}, ::Val, levels
)
    return ()
end

#The standard normal values of the coefficients of one regression, see turing_standard_normals_of_regressions
Turing.@model function turing_standard_normals_of_coefficients(
    coefficients::NamedTuple{coefficient_names}, levels
) where {coefficient_names}
    coefficient_name = first(coefficient_names)
    values_of_coefficient ~
    to_submodel(prefix(turing_standard_normals(levels), VarName{coefficient_name}()), false)
    other_values ~ to_submodel(
        turing_standard_normals_of_coefficients(Base.tail(coefficients), levels), false
    )
    return (values_of_coefficient, other_values...)
end

Turing.@model function turing_standard_normals_of_coefficients(
    coefficients::NamedTuple{()}, levels
)
    return ()
end

"""
    MOST_CORRELATED_WRITTEN_OUT

The largest number of names of correlated varying effects, of regressions with coefficients
of one name, and of coefficients of one regression, for which
[`turing_correlated_varying_effects`](@ref),
[`turing_standard_normals_of_regressions`](@ref) and
`turing_standard_normals_of_coefficients` have a method with a statement for each.
"""
const MOST_CORRELATED_WRITTEN_OUT = 16

#A Turing.jl model which calls itself, as the three above do for what comes after the first, hides the types of what it returns from the compiler. The regressions, which take the correlated values, were then called without their types known, on every evaluation. So the three have a method for each number up to MOST_CORRELATED_WRITTEN_OUT, made here, in which each name, each regression and each coefficient has a statement of its own
for n_written_out in 1:MOST_CORRELATED_WRITTEN_OUT
    indices = 1:n_written_out
    correlations = [Symbol(:correlation_, index) for index in indices]
    standard_normals = [Symbol(:standard_normals_, index) for index in indices]
    values_of_each = [Symbol(:values_, index) for index in indices]

    @eval Turing.@model function turing_correlated_varying_effects(
        correlation_blocks::NamedTuple{names,<:NTuple{$n_written_out,Any}}
    ) where {names}

        #The correlation matrix of the varying effects of each name, under varying_effects and the name
        $(
            [
                :(
                    $(correlations[index]) ~ to_submodel(
                        prefix(
                            prefix(
                                turing_correlation_matrix(
                                    correlation_blocks[$index].distribution
                                ),
                                VarName{names[$index]}(),
                            ),
                            @varname(varying_effects),
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )

        #A standard normal value of each of their coefficients for every level, under the names of the coefficients' variables
        $(
            [
                :(
                    $(standard_normals[index]) ~ to_submodel(
                        turing_standard_normals_of_regressions(
                            correlation_blocks[$index].coefficients_of_regressions,
                            correlation_blocks[$index].names_of_regressions,
                            Val(names[$index]),
                            correlation_blocks[$index].levels,
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )

        #The correlated values of each name, under the name
        return NamedTuple{names}((
            $(
                [
                    :(correlate_standard_normals(
                        $(standard_normals[index]),
                        $(correlations[index]),
                        groups_of_every_level(correlation_blocks[$index].levels),
                    )) for index in indices
                ]...
            ),
        ))
    end

    @eval Turing.@model function turing_standard_normals_of_regressions(
        coefficients_of_regressions::NTuple{$n_written_out,Any},
        names_of_regressions::NTuple{$n_written_out,Any},
        ::Val{name},
        levels,
    ) where {name}

        #The values of the coefficients of each regression, under the names of the regression and of the varying effects
        $(
            [
                :(
                    $(values_of_each[index]) ~ to_submodel(
                        prefix(
                            prefix(
                                turing_standard_normals_of_coefficients(
                                    coefficients_of_regressions[$index], levels
                                ),
                                VarName{name}(),
                            ),
                            names_of_regressions[$index],
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )
        return ($([:($(values_of_each[index])...) for index in indices]...),)
    end

    @eval Turing.@model function turing_standard_normals_of_coefficients(
        coefficients::NamedTuple{coefficient_names,<:NTuple{$n_written_out,Any}}, levels
    ) where {coefficient_names}

        #The values of each coefficient, under the name of the coefficient
        $(
            [
                :(
                    $(values_of_each[index]) ~ to_submodel(
                        prefix(
                            turing_standard_normals(levels),
                            VarName{coefficient_names[$index]}(),
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )
        return ($(values_of_each...),)
    end
end

"""
    turing_standard_normals(levels)

Turing.jl model which samples a standard normal value for every level in `levels`, the
levels of varying effects, as the variable `deviation_z`, and returns them. For the sessions
of another table with levels that the model doesn't have, in the `new_levels` of `levels`,
the values of those levels are a variable of their own, `deviation_z_of_new_levels`, and
come after those of the model's levels. Used by
[`turing_standard_normals_of_regressions`](@ref).
"""
Turing.@model function turing_standard_normals(levels)
    deviation_z ~ filldist(Normal(), levels.n_levels)
    new_levels = levels.new_levels
    if new_levels === nothing
        return deviation_z
    end

    #A chain of the model has no values for the levels that the model doesn't have, so theirs are a variable of their own, which is drawn
    deviation_z_of_new_levels ~ filldist(Normal(), new_levels.n_levels)
    return vcat(deviation_z, deviation_z_of_new_levels)
end

"""
    correlate_standard_normals(standard_normals, correlation, groups)

Return the correlated standard normal values of the coefficients of correlated varying
effects, a matrix with a row for each coefficient and a column for each level: the Cholesky
factor of `correlation`, the correlation matrix, times the standard normal values in
`standard_normals`, a vector for each coefficient. When the levels are grouped, in `groups`,
`correlation` has a Cholesky factor for each group, which multiplies the values of the
levels of the group. Used by [`turing_correlated_varying_effects`](@ref).
"""
function correlate_standard_normals(standard_normals::Tuple, correlation, ::Nothing)
    return correlation.L * stack(standard_normals; dims=1)
end
function correlate_standard_normals(
    standard_normals::Tuple, correlations::NamedTuple, groups::NamedTuple
)
    standard_normal_matrix = stack(standard_normals; dims=1)
    factors = map(correlation -> correlation.L, values(correlations))
    columns = map(eachindex(groups.group_of_each_level)) do level
        return factors[groups.group_of_each_level[level]] * standard_normal_matrix[:, level]
    end
    return stack(columns)
end
