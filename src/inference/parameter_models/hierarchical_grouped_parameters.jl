### EACH PARAMETER SAMPLED FROM THE DISTRIBUTION OF A GROUP OF SESSIONS ###

"""
    ConstructorOf{T}()

A function which makes an object of the type `T` from its arguments, so that
`ConstructorOf{Normal}()(0, 1)` is `Normal(0, 1)`. Used by [`HierarchicalParameter`](@ref)
for a group-level distribution that is given as a type, and by
[`DistributionFamily`](@ref) for a distribution that is.
"""
struct ConstructorOf{T} end
(::ConstructorOf{T})(arguments...) where {T} = T(arguments...)

"""
    HierarchicalParameter(priors; distribution=nothing, transformation=identity,
                          group_by=nothing, centered=nothing)

How one parameter of a [`HierarchicalGroupedParameters`](@ref) is sampled for every
session: from a group-level distribution, whose own parameters are sampled from `priors`,
once for each group of sessions.

# Arguments
- `priors::NamedTuple`: the priors of the parameters of the group-level distribution, in the
  order in which the distribution takes them, such as
  `(; mean = Normal(0, 1), sd = Exponential(1))`. Their names name the variables of the
  group-level parameters.

# Keyword arguments
- `distribution=nothing`: the group-level distribution, as a function of its parameters,
  such as `Normal` or `(location, scale) -> Laplace(location, scale)`. `nothing` is a normal
  distribution, whose two priors are those of its mean and its standard deviation.
- `transformation=identity`: a function applied to the value of each session after it is
  sampled, such as `exp` for a parameter that must be positive or `logistic` for one between
  0 and 1, as an inverse link function does in a regression.
- `group_by=nothing`: a column of the table that the sessions were split from, or a tuple of
  columns, whose values group the sessions, so that each group has a group-level
  distribution of its own, such as `:diagnosis` for a clinical and a non-clinical group.
  Each session must have one value of each of the columns. The group-level parameters then
  have a value for each group under the group's symbol name, made from its values as
  [`session_id_to_symbol`](@ref) makes that of a session. With `nothing`, every session is
  in one group, and each group-level parameter is one value.
- `centered=nothing`: for the default normal distribution, whether the value of each session
  is sampled from the distribution of its group, with `true`, or non-centered, as a standard
  normal value which the group's mean shifts and its standard deviation scales, with
  `false`, which is the default, since it usually samples better when the data of a session
  informs its parameters little. Any other distribution is always sampled from directly, and
  giving `centered` with one is an error.

Each argument is kept in a field of the same name, with `group_by` as a tuple of column
names, which is empty for one group, `centered` as `true` or `false`, and a `distribution`
that is given as a type inside a function which makes it.

# Examples
```jldoctest
julia> using Distributions: Normal, Exponential, Laplace

julia> learning_rate = HierarchicalParameter((; mean = Normal(0, 1), sd = Exponential(1)); transformation = exp, group_by = :diagnosis);

julia> learning_rate.group_by, learning_rate.centered
((:diagnosis,), false)

julia> inverse_temperature = HierarchicalParameter((; location = Normal(0, 1), scale = Exponential(1)); distribution = Laplace, transformation = exp);

julia> inverse_temperature.centered
true
```
"""
struct HierarchicalParameter{
    Tpriors<:NamedTuple,Tdistribution,Ttransformation,Tgroup_by<:Tuple{Vararg{Symbol}}
}
    priors::Tpriors
    distribution::Tdistribution
    transformation::Ttransformation
    group_by::Tgroup_by
    centered::Bool

    #Checks the settings, and keeps the columns to group by as a tuple of names, and whether the values are sampled from the distribution directly as the distribution decides it by default
    function HierarchicalParameter(
        priors;
        distribution=nothing,
        transformation=identity,
        group_by=nothing,
        centered::Union{Nothing,Bool}=nothing,
    )

        #The priors of the group-level parameters must be given
        if !(priors isa NamedTuple) || isempty(priors)
            throw(
                ArgumentError(
                    "A HierarchicalParameter takes the priors of the parameters of its group-level distribution in a NamedTuple, such as (; mean = Normal(0, 1), sd = Exponential(1)), but it was given $(repr(priors)).",
                ),
            )
        end

        #The default normal distribution takes the priors of its mean and its standard deviation
        if distribution === nothing && length(priors) != 2
            throw(
                ArgumentError(
                    "The group-level distribution of a HierarchicalParameter is a normal distribution by default, which takes two priors, of its mean and its standard deviation, but it was given the priors $(keys(priors)).",
                ),
            )
        end

        #Only the default normal distribution has the choice of being sampled non-centered, as standard normal values, which is its default. Any other distribution is sampled from directly
        if centered !== nothing && distribution !== nothing
            throw(
                ArgumentError(
                    "A HierarchicalParameter was given centered = $centered, but centered only applies to the default normal distribution, and its distribution is $distribution, which is always sampled from directly. Leave centered out.",
                ),
            )
        end
        sampled_directly = something(centered, distribution !== nothing)

        #The columns to group by are kept as a tuple of names, which is empty for one group
        columns_to_group_by =
            group_by === nothing ? () : as_tuple(group_by)::Tuple{Vararg{Symbol}}

        #A distribution given as a type, such as Normal, is kept inside a function which has the type in its own type. A type on its own is only known to be a type when a model is compiled, so that the method to call is looked up on every call, which is slower
        kept_distribution = if distribution isa Type
            ConstructorOf{distribution}()
        else
            distribution
        end

        return new{
            typeof(priors),
            typeof(kept_distribution),
            typeof(transformation),
            typeof(columns_to_group_by),
        }(
            priors, kept_distribution, transformation, columns_to_group_by, sampled_directly
        )
    end
end

"""
    HierarchicalGroupedParameters(parameters)

The parameter model of a full model which samples each parameter of every session from a
group-level distribution, whose own parameters are sampled from priors, once for each group
of sessions. `parameters` is a `NamedTuple` with a [`HierarchicalParameter`](@ref) for each
parameter that is fitted, which has its priors, its group-level distribution, its
transformation and the columns that group the sessions, so the parameters can be grouped by
different columns. It is kept in the field `parameters`.

A full model finds the group of every session once, before it is made, from the table that
[`MultipleSessionsInfo`](@ref) keeps, so sessions that were prepared one at a time can only
be in one group. The field `groups` is `nothing` until then, and afterwards has, for each
parameter, the group of every session, `group_of_each_session`, the number of groups,
`n_groups`, the symbol name of each group, `group_symbol_names`, and the priors of the
group-level parameters, `group_priors`, each a `NamedTuple` with the prior under the symbol
name of each group when the sessions are grouped, and the prior itself when they aren't.

# Examples
```julia
using Turing
using LogExpFunctions: logistic

parameters_model = HierarchicalGroupedParameters((;
    learning_rate = HierarchicalParameter(
        (; mean = Normal(0, 1), sd = Exponential(1));
        transformation = logistic,
        group_by = :diagnosis,
    ),
    inverse_temperature = HierarchicalParameter(
        (; mean = Normal(0, 1), sd = Exponential(1)); transformation = exp
    ),
))
```
"""
struct HierarchicalGroupedParameters{
    Tparameters<:NamedTuple,Tgroups<:Union{Nothing,NamedTuple}
} <: AbstractParametersModel
    parameters::Tparameters
    groups::Tgroups

    #Takes a HierarchicalParameter for each parameter. The groups of the sessions aren't found yet
    function HierarchicalGroupedParameters(parameters::NamedTuple)
        foreach(check_is_hierarchical_parameter, keys(parameters), values(parameters))
        return new{typeof(parameters),Nothing}(parameters, nothing)
    end

    #The same model with the groups of the sessions it is prepared for
    function HierarchicalGroupedParameters(
        parameters_model::HierarchicalGroupedParameters, groups::NamedTuple
    )
        parameters = parameters_model.parameters
        return new{typeof(parameters),typeof(groups)}(parameters, groups)
    end
end

#It gives the parameters it has a HierarchicalParameter for
function parameter_names(parameters_model::HierarchicalGroupedParameters)
    return keys(parameters_model.parameters)
end
supports_other_tables(::HierarchicalGroupedParameters) = true

#The group of every session is found once for each parameter, when a full model is prepared, and kept in the field for the groups, with the priors of the group-level parameters under the symbol name of each group
function prepare_parameters_model(
    parameters_model::HierarchicalGroupedParameters, sessions_info::MultipleSessionsInfo
)
    names = keys(parameters_model.parameters)
    groups = NamedTuple{names}(
        map(names, values(parameters_model.parameters)) do name, hierarchical_parameter
            groups_of_parameter = group_sessions(
                sessions_info,
                hierarchical_parameter.group_by,
                "HierarchicalGroupedParameters groups $name by",
            )

            #Without columns to group by, each group-level parameter is one value with its prior
            named_groups =
                isempty(hierarchical_parameter.group_by) ? nothing : groups_of_parameter
            group_priors = map(
                prior -> priors_of_groups(prior, named_groups),
                hierarchical_parameter.priors,
            )
            return merge(groups_of_parameter, (; group_priors))
        end,
    )
    return HierarchicalGroupedParameters(parameters_model, groups)
end

#For the sessions of another table, the groups of each parameter are those of the fit, with their priors, and every session has its group among them
function prepare_parameters_model(
    parameters_model::HierarchicalGroupedParameters,
    sessions_info::MultipleSessionsInfo,
    previous_model::HierarchicalGroupedParameters,
)
    #The groups to keep are those that the model was prepared with
    groups_of_previous_model = previous_model.groups
    if groups_of_previous_model === nothing
        throw(
            ArgumentError(
                "A HierarchicalGroupedParameters is prepared for the sessions of another table with the model as it was prepared for the sessions of the first, whose groups it keeps, but it was given one that wasn't prepared, which has no groups.",
            ),
        )
    end
    names = keys(parameters_model.parameters)
    groups = NamedTuple{names}(
        map(names, values(parameters_model.parameters)) do name, hierarchical_parameter
            groups_of_parameter_in_previous_model = getproperty(
                groups_of_previous_model, name
            )
            groups_of_parameter = group_sessions(
                sessions_info,
                hierarchical_parameter.group_by,
                "HierarchicalGroupedParameters groups $name by",
                groups_of_parameter_in_previous_model,
                "the groups of $name",
            )
            return merge(
                groups_of_parameter, (; groups_of_parameter_in_previous_model.group_priors)
            )
        end,
    )
    return HierarchicalGroupedParameters(parameters_model, groups)
end

"""
    check_is_hierarchical_parameter(name, hierarchical_parameter)

Throw an informative error if what a [`HierarchicalGroupedParameters`](@ref) was given for
the parameter `name` isn't a [`HierarchicalParameter`](@ref). Used by the constructor of
`HierarchicalGroupedParameters`.
"""
check_is_hierarchical_parameter(name::Symbol, ::HierarchicalParameter) = nothing
function check_is_hierarchical_parameter(name::Symbol, hierarchical_parameter)
    return throw(
        ArgumentError(
            "HierarchicalGroupedParameters takes a HierarchicalParameter for each parameter, such as HierarchicalParameter((; mean = Normal(0, 1), sd = Exponential(1)); transformation = exp), but for $name it was given $(repr(hierarchical_parameter)).",
        ),
    )
end
