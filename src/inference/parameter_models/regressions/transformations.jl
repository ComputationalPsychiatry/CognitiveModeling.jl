### FROM THE OUTCOME OF A REGRESSION TO THE PARAMETER: DISTRIBUTION FAMILIES AND SUBMODELS ###

"""
    PredictedValue()

The marker for the value that the distribution of a [`DistributionFamily`](@ref) is given
for each row, among the parameters of the distribution: it stands in the place of the prior
of that parameter. In a regression the value is the outcome of the regression, which is the
sum of the effects of its terms for each session, or the values of several regressions in a
[`CombinedRegressions`](@ref). In a [`MeasurementOf`](@ref) it is what was measured.
"""
struct PredictedValue end

"""
    DistributionFamily(distribution,
                       distribution_parameters=(; outcome=PredictedValue());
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
  [`PredictedValue`](@ref) for the one that the regression gives and a prior for each of
  the others, such as `(; mean = PredictedValue(), sd = Exponential(1))`. Each of the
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
[`ImputedValue`](@ref) for a session whose value is missing. Beside them it keeps
the values of the sessions that have one in `values_in_data`, and the numbers of the
sessions with a value and of those without one in `sessions_with_data` and
`sessions_without_data`, which are `nothing` before it is prepared too.

In a [`RegressionDownstreamModel`](@ref), the family gives the distribution of a measurement
in the data, which has a value for a timestep of a session each, and `data` is the column
that it is read from, when that isn't the column with the name of the regression, or a
vector with the value of every timestep of every session.

# Examples
```jldoctest
julia> using Distributions: Normal, Exponential

julia> family = DistributionFamily(Normal, (; mean = PredictedValue(), sd = Exponential(1)));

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
    Tsession_numbers<:Union{
        OwnSessionNumbers,PreviousModelSessionNumbers,SessionAndTimestepNumbers
    },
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
    #The numbers that the values it samples are named after: those of the sessions it is prepared for, or those of the sessions and the timesteps of the measurements of a downstream model
    session_numbers::Tsession_numbers

    #Checks that one parameter is the outcome of the regression, and keeps the priors of the others on their own, in their order, and the data that the family is fitted to
    function DistributionFamily(
        distribution,
        distribution_parameters=(; outcome=PredictedValue());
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
                    "A DistributionFamily takes the parameters of its distribution in a NamedTuple, in the order in which the distribution takes them, with PredictedValue() for the one that the regression gives and a prior for each of the others, such as (; mean = PredictedValue(), sd = Exponential(1)), but it was given $(repr(distribution_parameters)).",
                ),
            )
        end

        #The regression gives one of them
        outcome_names = Tuple(
            name for (name, parameter) in pairs(distribution_parameters) if
            parameter isa PredictedValue
        )
        if length(outcome_names) != 1
            throw(
                ArgumentError(
                    "A DistributionFamily has PredictedValue() in the place of the one parameter of its distribution that the regression gives, as in (; mean = PredictedValue(), sd = Exponential(1)), but it has it for $(isempty(outcome_names) ? "none" : join(outcome_names, " and ")) of $(keys(distribution_parameters)).",
                ),
            )
        end

        #The priors of the parameters that are sampled, in the order of the distribution
        prior_names = Tuple(
            name for (name, parameter) in pairs(distribution_parameters) if
            !(parameter isa PredictedValue)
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
            session -> data_values[session] isa ImputedValue, eachindex(data_values)
        )
        sessions_with_data = setdiff(eachindex(data_values), sessions_without_data)

        #The values come from mark_missing_values, as a DataColumn when a marker can stand among them. When every session has a value, its plain vector of values is kept, and otherwise the values of the sessions that have one are kept beside all of them, or nothing when no session has one
        if isempty(sessions_without_data)
            kept_values = data_values isa DataColumn ? data_values.values : data_values
            values_in_data = kept_values
        elseif isempty(sessions_with_data)
            kept_values = data_values
            values_in_data = nothing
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

    #The same family for sessions that were read from a new table, with the numbers that they have in the model, or for the measurements of a downstream model, with the numbers of their sessions and their timesteps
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
        session_numbers::Tsession_numbers,
    ) where {
        Tdistribution,
        Tdistribution_parameters,
        Tpriors,
        Tdata,
        Tmissing_data_values,
        Tdata_values,
        Tvalues_in_data,
        Tsessions,
        Tsession_numbers<:Union{PreviousModelSessionNumbers,SessionAndTimestepNumbers},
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
            Tsession_numbers,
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
regression for the session, in the place of [`PredictedValue`](@ref), and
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
the place of [`PredictedValue`](@ref), and the next of `sampled_values`, a tuple, in the
place of each prior. Used by [`build_family_distribution`](@ref).
"""
merge_family_arguments(::Tuple{}, regression_outcome, ::Tuple{}) = ()

#Each call takes the first of the parameters and calls itself with the remaining ones, so that the compiler knows the type of every argument
function merge_family_arguments(
    distribution_parameters::Tuple{PredictedValue,Vararg{Any}},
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
