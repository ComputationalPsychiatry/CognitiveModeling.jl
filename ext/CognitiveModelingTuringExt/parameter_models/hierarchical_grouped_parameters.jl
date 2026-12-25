### EACH PARAMETER SAMPLED FROM THE DISTRIBUTION OF A GROUP OF SESSIONS ###

#Each parameter of every session sampled from the distribution of its group, with the group of every session found when the full model was prepared, by the model that goes through the parameters
Turing.@model function CognitiveModeling.turing_parameters_model(
    parameters_model::HierarchicalGroupedParameters{<:NamedTuple,<:NamedTuple},
    sessions_info::MultipleSessionsInfo,
)
    hierarchical_parameters = parameters_model.parameters
    parameters ~ to_submodel(
        turing_hierarchical_grouped_parameters(
            hierarchical_grouped_parameter_submodels(
                hierarchical_parameters,
                parameters_model.groups,
                sessions_info.session_numbers,
            ),
            names_as_types(hierarchical_parameters),
        ),
        false,
    )
    return ParametersModelOutput(parameters)
end

#One that wasn't prepared is an error when its model is made, since it would find the group of every session on each evaluation
function CognitiveModeling.turing_parameters_model(
    ::HierarchicalGroupedParameters{<:NamedTuple,Nothing}, ::MultipleSessionsInfo
)
    return throw(
        ArgumentError(
            "A HierarchicalGroupedParameters must be prepared for the sessions with CognitiveModeling.prepare_parameters_model(parameters_model, sessions_info) before turing_parameters_model makes its Turing.jl model, as full_model does.",
        ),
    )
end

"""
    hierarchical_grouped_parameter_submodels(parameters, groups, session_numbers)

Return a tuple with the submodel of each parameter in `parameters`, the
[`HierarchicalParameter`](@ref) of each parameter of a
[`HierarchicalGroupedParameters`](@ref), in their order:
[`turing_hierarchical_grouped_parameter`](@ref) with the groups that the sessions have for
the parameter in `groups`, with its variables under the parameter's name. For the sessions
of another table than the model was made with, whose `session_numbers` are a
[`CognitiveModeling.PreviousModelSessionNumbers`](@ref), it is the method of that model
which has the value of each session in a variable of its own. Used by
`turing_parameters_model` of a `HierarchicalGroupedParameters`, whose
[`turing_hierarchical_grouped_parameters`](@ref) runs them.
"""
function hierarchical_grouped_parameter_submodels(
    parameters::NamedTuple, groups::NamedTuple, session_numbers
)
    return map(
        (hierarchical_parameter, groups_of_parameter, name) -> submodel_under_name(
            hierarchical_grouped_parameter_model(
                hierarchical_parameter, groups_of_parameter, session_numbers
            ),
            name,
        ),
        values(parameters),
        values(groups),
        names_as_types(parameters),
    )
end

"""
    hierarchical_grouped_parameter_model(hierarchical_parameter, groups_of_parameter,
                                         session_numbers)

Return the Turing.jl model of one parameter of a [`HierarchicalGroupedParameters`](@ref):
[`turing_hierarchical_grouped_parameter`](@ref) with `groups_of_parameter`, the groups that
the sessions have for the parameter, with one variable for the sessions that a model was
made with, or with a variable for each session, under its number, for sessions with the
numbers of a model. Used by [`hierarchical_grouped_parameter_submodels`](@ref).
"""
function hierarchical_grouped_parameter_model(
    hierarchical_parameter, groups_of_parameter, ::OwnSessionNumbers
)
    return turing_hierarchical_grouped_parameter(
        hierarchical_parameter, groups_of_parameter
    )
end
function hierarchical_grouped_parameter_model(
    hierarchical_parameter,
    groups_of_parameter,
    session_numbers::PreviousModelSessionNumbers,
)
    return turing_hierarchical_grouped_parameter(
        hierarchical_parameter, groups_of_parameter, session_numbers
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_hierarchical_grouped_parameters(parameter_submodels, names)

Turing.jl model which samples one parameter at a time: it runs the first of
`parameter_submodels`, a tuple with the submodel of each parameter, as
[`hierarchical_grouped_parameter_submodels`](@ref) makes them, and calls itself for those
after it. It returns the parameters in a `NamedTuple`, each as a vector with a value for
every session, under its name in `names`, a tuple with the name of each parameter as a
`Val`, as [`names_as_types`](@ref) gives them. Used by `turing_parameters_model` of a
`HierarchicalGroupedParameters`.
"""
Turing.@model function turing_hierarchical_grouped_parameters(
    parameter_submodels::Tuple, names::Tuple{Val{name},Vararg}
) where {name}

    #The value of the first parameter for every session, under its name
    returned_values ~ first(parameter_submodels)
    first_parameter = NamedTuple{(name,)}((returned_values,))

    #The parameters after the first, from this model again
    returned_values ~ to_submodel(
        turing_hierarchical_grouped_parameters(
            Base.tail(parameter_submodels), Base.tail(names)
        ),
        false,
    )
    return merge(first_parameter, returned_values)
end

Turing.@model function turing_hierarchical_grouped_parameters(
    parameter_submodels::Tuple{}, names::Tuple{}
)
    return (;)
end

"""
    turing_hierarchical_grouped_parameter(hierarchical_parameter, groups_of_parameter)
    turing_hierarchical_grouped_parameter(hierarchical_parameter, groups_of_parameter,
                                          session_numbers)

Turing.jl model which samples one parameter for every session, as `hierarchical_parameter`,
a [`HierarchicalParameter`](@ref), says: the parameters of its group-level distribution for
each group, with [`turing_group_level_parameters`](@ref) from the priors in
`groups_of_parameter`, the groups that the sessions have for the parameter, and then the
value of every session. Centered, the value of every session is sampled from the
distribution of its group, which [`group_level_distribution`](@ref) makes, as the variable
`sessions`, named like `learning_rate.sessions` under the parameter's prefix. Non-centered,
a standard normal value is sampled for every session, as the variable `session_z`, named
like `learning_rate.session_z`, and the value of the session is what
[`non_centered_session_values`](@ref) makes of it. It returns the value of each session,
with [`values_of_sessions`](@ref), with the transformation applied to each. With
`session_numbers`, those of the sessions of another table than the model was made with, the
value of each session, or its standard normal value, is a variable of its own under the
number of the session. Used by [`hierarchical_grouped_parameter_model`](@ref).
"""
Turing.@model function turing_hierarchical_grouped_parameter(
    hierarchical_parameter, groups_of_parameter
)

    #Sample the parameters of the group-level distribution, each with a value for every group, or one value without groups
    group_priors = groups_of_parameter.group_priors
    group_parameters ~ to_submodel(
        turing_group_level_parameters(
            group_level_parameter_submodels(group_priors), names_as_types(group_priors)
        ),
        false,
    )

    #Sample the value of every session from the distribution of its group, or non-centered, as a standard normal value which the group's mean shifts and its standard deviation scales
    group_of_each_session = groups_of_parameter.group_of_each_session
    if hierarchical_parameter.centered
        sessions ~ arraydist(
            group_level_distributions(
                hierarchical_parameter.distribution,
                group_parameters,
                group_priors,
                group_of_each_session,
            ),
        )
        session_values = sessions
    else
        session_z ~ filldist(Normal(), length(group_of_each_session))
        session_values = non_centered_session_values(
            session_z, group_parameters, group_priors, group_of_each_session
        )
    end

    #Transform the value of each session to the scale of the parameter, also when the parameter is an array
    return map(hierarchical_parameter.transformation, values_of_sessions(session_values))
end

#The same for the sessions of another table than the model was made with: the value of each session, or its standard normal value, is a variable of its own under the number that the session has in the model, at its place in the variable sessions or session_z of the model
Turing.@model function turing_hierarchical_grouped_parameter(
    hierarchical_parameter,
    groups_of_parameter,
    session_numbers::PreviousModelSessionNumbers,
)

    #Sample the parameters of the group-level distribution, as for the sessions of the model
    group_priors = groups_of_parameter.group_priors
    group_parameters ~ to_submodel(
        turing_group_level_parameters(
            group_level_parameter_submodels(group_priors), names_as_types(group_priors)
        ),
        false,
    )

    #Sample the value of each session from the distribution of its group, or its standard normal value, under its number
    group_of_each_session = groups_of_parameter.group_of_each_session
    if hierarchical_parameter.centered
        session_values ~ to_submodel(
            turing_variable_per_numbered_session(
                group_level_distributions(
                    hierarchical_parameter.distribution,
                    group_parameters,
                    group_priors,
                    group_of_each_session,
                ),
                session_numbers.numbers,
            ),
            false,
        )
    else
        standard_normals ~
        to_submodel(turing_numbered_session_z(session_numbers.numbers), false)
        session_values = non_centered_session_values(
            standard_normals, group_parameters, group_priors, group_of_each_session
        )
    end

    #Transform the value of each session to the scale of the parameter
    return map(hierarchical_parameter.transformation, session_values)
end

#Only the default normal distribution is sampled non-centered, which HierarchicalParameter checks, so the parameters of the group-level distribution are its mean and its standard deviation, in that order
"""
    non_centered_session_values(standard_normals, group_parameters, group_priors,
                                group_of_each_session)

Return the value of every session of a parameter that is sampled non-centered, in a vector:
the mean of the session's group plus the standard deviation of its group times the standard
normal value of the session in `standard_normals`. `group_parameters` has the mean and the
standard deviation of each group, `group_priors` their priors, and `group_of_each_session`
the number of the group of every session. Used by
[`turing_hierarchical_grouped_parameter`](@ref).
"""
function non_centered_session_values(
    standard_normals,
    group_parameters::NamedTuple,
    group_priors::NamedTuple,
    group_of_each_session,
)
    means, standard_deviations = values(group_parameters)
    mean_prior, standard_deviation_prior = values(group_priors)
    return select_by_group(means, group_of_each_session, mean_prior) .+
           select_by_group(
        standard_deviations, group_of_each_session, standard_deviation_prior
    ) .* standard_normals
end

#The values are kept in a vector without a type of its elements while they are sampled, and the vector that is returned has the type of the values, as in turing_variable_per_numbered_session
"""
    turing_numbered_session_z(numbers)

Turing.jl model which samples a standard normal value for each session of another table
than a model was made with, as a variable of its own under the number that the session has
in the model, in `numbers`: `session_z[3]`, which is where the variable `session_z` of the
model has the value of its third session. It returns the values in a vector. Used by
[`turing_hierarchical_grouped_parameter`](@ref).
"""
Turing.@model function turing_numbered_session_z(numbers::Vector{Int})
    session_z = Vector{Any}(undef, maximum(numbers))
    for number in numbers
        session_z[number] ~ Normal()
    end
    return map(identity, session_z[numbers])
end

"""
    group_level_parameter_submodels(group_priors)

Return a tuple with the submodel of each parameter of a group-level distribution in
`group_priors`, the priors of the parameters under their names, in their order:
[`turing_group_level_parameter`](@ref) with the prior, with its variable under the name of
the prior. Used by [`turing_hierarchical_grouped_parameter`](@ref), whose
[`turing_group_level_parameters`](@ref) runs them.
"""
function group_level_parameter_submodels(group_priors::NamedTuple)
    return map(
        (prior, name) -> submodel_under_name(turing_group_level_parameter(prior), name),
        values(group_priors),
        names_as_types(group_priors),
    )
end

#The submodels come in a tuple and both statements have the same name on their left, so that the compiler follows the model, as described above turing_independent_parameters
"""
    turing_group_level_parameters(parameter_submodels, names)

Turing.jl model which samples one parameter of a group-level distribution at a time: it runs
the first of `parameter_submodels`, a tuple with the submodel of each parameter, as
[`group_level_parameter_submodels`](@ref) makes them, and calls itself for those after it.
It returns the parameters in a `NamedTuple`, each as a vector with a value for every group,
or as one value without groups, under its name in `names`, a tuple with the name of each
parameter as a `Val`, as [`names_as_types`](@ref) gives them. Used by
[`turing_hierarchical_grouped_parameter`](@ref).
"""
Turing.@model function turing_group_level_parameters(
    parameter_submodels::Tuple, names::Tuple{Val{name},Vararg}
) where {name}

    #The values of the first parameter, under its name
    returned_values ~ first(parameter_submodels)
    first_parameter = NamedTuple{(name,)}((returned_values,))

    #The parameters after the first, from this model again
    returned_values ~ to_submodel(
        turing_group_level_parameters(Base.tail(parameter_submodels), Base.tail(names)),
        false,
    )
    return merge(first_parameter, returned_values)
end

Turing.@model function turing_group_level_parameters(
    parameter_submodels::Tuple{}, names::Tuple{}
)
    return (;)
end

"""
    turing_group_level_parameter(prior)

Turing.jl model which samples the value of one parameter of a group-level distribution, as
the variable `group`, so that under the prefixes of the parameter and of the prior it is
named like `learning_rate.mean.group`. Without groups, `prior` is its prior, and the one
value is returned. With groups, `prior` is a `NamedTuple` with the prior of each group under
its symbol name, `group` has the value of each group under the same name, such as
`learning_rate.mean.group.clinical`, and the values are returned as a vector with a value
for every group. Used by [`group_level_parameter_submodels`](@ref).
"""
Turing.@model function turing_group_level_parameter(prior)
    group ~ prior
    return group
end

Turing.@model function turing_group_level_parameter(priors_of_groups::NamedTuple)
    group ~ product_distribution(priors_of_groups)

    #The value of each group as a vector, to look up the group of every session
    return collect(values(group))
end

#A function of its own, since a function written inside the model which used group_parameters, a variable that a ~ statement gives its value, would hide the type of the variable from the compiler in the whole model
"""
    group_level_distributions(distribution, group_parameters, group_priors,
                              group_of_each_session)

Return the distribution of the group of each session, in a vector: for each group number in
`group_of_each_session`, what [`group_level_distribution`](@ref) makes. Used by
[`turing_hierarchical_grouped_parameter`](@ref).
"""
function group_level_distributions(
    distribution,
    group_parameters::NamedTuple,
    group_priors::NamedTuple,
    group_of_each_session,
)
    return map(
        group_number -> group_level_distribution(
            distribution, group_parameters, group_priors, group_number
        ),
        group_of_each_session,
    )
end

"""
    group_level_distribution(distribution, group_parameters, group_priors, group_number)

Return the distribution of the group numbered `group_number`, made by `distribution` from the
values that the group has in `group_parameters`, a `NamedTuple` with the values of each
parameter of the distribution, in the order the distribution takes them, which
[`select_by_group`](@ref) reads with the priors in `group_priors`. `nothing` makes a normal
distribution. Used by [`group_level_distributions`](@ref).
"""
function group_level_distribution(
    distribution, group_parameters::NamedTuple, group_priors::NamedTuple, group_number
)
    return distribution(
        map(
            (values, prior) -> select_by_group(values, group_number, prior),
            Tuple(group_parameters),
            Tuple(group_priors),
        )...,
    )
end
function group_level_distribution(
    ::Nothing, group_parameters::NamedTuple, group_priors::NamedTuple, group_number
)
    return group_level_distribution(Normal, group_parameters, group_priors, group_number)
end

#Whether a group-level parameter has a value for each group is in the type of its prior, so a value that is itself a vector, such as the concentrations of a Dirichlet distribution, isn't taken for values of groups
"""
    select_by_group(values, group_numbers, prior)

Return the values in `values` of the groups numbered in `group_numbers`, which is one group
number or a vector of them, as `values[group_numbers]` does, when `prior` is a `NamedTuple`
with the prior of each group. Otherwise there are no groups, and `values` is the one value
that every group has, a number or an array, and is returned as it is. Used by
[`non_centered_session_values`](@ref) and [`group_level_distribution`](@ref).
"""
select_by_group(values, group_numbers, ::NamedTuple) = values[group_numbers]
select_by_group(value, group_numbers, prior) = value
