## The values that a distribution family is conditioned on, and the numbers that its sampled values are named after ##

"""
    with_data_values(sessions_info, regression, parameter_name)

Return `regression`, the [`Regression`](@ref) or the [`CombinedRegressions`](@ref) of the
parameter `parameter_name`, with the values of the data of its [`DistributionFamily`](@ref)
for the sessions in `sessions_info` kept in the family, as
[`transformation_with_data_values`](@ref) gives it, and the regressions of a combination in
the same way. A regression without a `DistributionFamily` is returned as it is. Used by
[`prepare_regressions`](@ref).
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
`parameter_name`, as it is, unless it is a [`DistributionFamily`](@ref): a family gets the
session numbers of `sessions_info`, from [`with_session_numbers`](@ref), and one with data
also the values of the sessions in its field `data_values`, as [`read_data_values`](@ref)
reads them. Used by [`with_data_values`](@ref).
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
