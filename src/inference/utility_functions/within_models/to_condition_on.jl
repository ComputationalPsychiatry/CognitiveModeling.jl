### VALUES TO CONDITION ON ###

"""
    is_value_to_condition_on(value)
    is_value_to_condition_on(status, value)

Return whether a single action or observation in the data is a value to condition on:
neither [`ImputedMissingValue`](@ref), [`SimulatedMissingValue`](@ref) nor an
[`AbstractNoValue`](@ref), such as [`UnimputedMissingValue`](@ref) or [`NoValue`](@ref).
With `status`, the [`RowValueStatus`](@ref) of the timestep in its column, `value` is what
a fitted session reads there, from [`row_value`](@ref), which is such a value only when the
status is that of a value in the data. Used by [`collect_values_to_condition_on`](@ref) and
[`find_outputs_to_condition_on`](@ref).
"""
function is_value_to_condition_on(value)
    return !(value isa LatentValueMarker || value isa AbstractNoValue)
end
function is_value_to_condition_on(status::RowValueStatus, value)
    return status.value_status === VALUE_IN_DATA && is_value_to_condition_on(value)
end

"""
    action_names_to_condition_on(session_info)
    observation_names_to_condition_on(session_info)

Return the names of the actions, or of the observations, that have values to condition on in
the data of a session, which are scored against the distributions the cognitive model, or
the environment model, gave for them, in a `Val`. A session without an environment scores no
observations, so it has no such names. Used by fitted sessions, to select the distributions
they score.
"""
function action_names_to_condition_on(session_info::SessionInfo)
    return Val(keys(session_info.actions_to_condition_on))
end
observation_names_to_condition_on(::SessionInfo{<:Any,NoEnvironment}) = Val(())
function observation_names_to_condition_on(
    session_info::SessionInfo{<:Any,<:AbstractTimestepModel}
)
    return Val(keys(session_info.observations_to_condition_on))
end

"""
    find_outputs_to_condition_on(statuses, data_output, output_distribution, no_output,
                                 model)

Return whether each output of `model` on one timestep has a value to condition on in the
data, as a `NamedTuple` of `Bool`s with the names of `data_output`: the actions of a
cognitive model, or the observations an environment model gives, as a fitted session reads
them on the timestep, with `statuses`, the [`RowValueStatus`](@ref) of each in a tuple, from
[`statuses_of_row`](@ref). Such a value is scored against the distribution the model gave
for it in `output_distribution`, so it is an error when the model left it out, as
`no_output` of its [`ModelOutput`](@ref) says, or gave nothing for it, [`NoValue`](@ref).
Used by the timesteps of fitted sessions.
"""
function find_outputs_to_condition_on(
    statuses::Tuple,
    data_output::NamedTuple{names},
    output_distribution::NamedTuple,
    no_output,
    model,
) where {names}
    return NamedTuple{names}(
        find_outputs_to_condition_on(
            names, statuses, Tuple(data_output), output_distribution, no_output, model
        ),
    )
end

function find_outputs_to_condition_on(
    names::Tuple{},
    statuses::Tuple{},
    data_values::Tuple{},
    output_distribution,
    no_output,
    model,
)
    return ()
end
function find_outputs_to_condition_on(
    names::Tuple, statuses::Tuple, data_values::Tuple, output_distribution, no_output, model
)
    name = first(names)
    value = first(data_values)
    to_condition_on = is_value_to_condition_on(first(statuses), value)
    gives_no_output =
        leaves_out(no_output, name) ||
        getproperty(output_distribution, name) isa AbstractNoValue
    if to_condition_on && gives_no_output
        throw(
            ArgumentError(
                "$(uppercasefirst(describe_model(model))) gave no output $name on a timestep where the data has $value for it.",
            ),
        )
    end
    return (
        to_condition_on,
        find_outputs_to_condition_on(
            Base.tail(names),
            Base.tail(statuses),
            Base.tail(data_values),
            output_distribution,
            no_output,
            model,
        )...,
    )
end

"""
    initialize_output_distributions_for_conditioning(distributions_of_timestep, n_timesteps)

Return what the distributions of the outputs that have values to condition on in a session
are stored in: a `NamedTuple` with `vectors`, a vector for each output with a place for each
of the `n_timesteps` timesteps of the session, and `n_stored`, how many of the places of
each are filled, which is none yet. Each vector is typed by the output's distribution in
`distributions_of_timestep`, what the model gave on the first timestep, as
[`vector_of_output_distributions`](@ref) makes it, so that the vectors keep one type through
the session when every timestep gives the same type. Used by fitted sessions, after their
first timestep.
"""
function initialize_output_distributions_for_conditioning(
    distributions_of_timestep::NamedTuple, n_timesteps
)

    #The vectors have their places from the start, since one that grew would move the distributions in it, whose derivatives Enzyme.jl's reverse mode then loses without an error when a distribution holds a vector and a number, such as MvNormal(means, noise^2 * I) (Enzyme.jl issue 4143)
    return (;
        vectors=map(
            distribution -> vector_of_output_distributions(distribution, n_timesteps),
            distributions_of_timestep,
        ),
        n_stored=map(Returns(0), distributions_of_timestep),
    )
end

"""
    vector_of_output_distributions(distribution, n_timesteps)

Return a vector for the distributions of an output, with a place for each of `n_timesteps`
timesteps and nothing in them, typed by `distribution`, what the model gave for the output
on the first timestep. An output the model doesn't give on the first timestep gets a
`Vector{Union{}}`, which the first distribution stored sets the type of, as for
[`store_value!`](@ref). Used by
[`initialize_output_distributions_for_conditioning`](@ref).
"""
function vector_of_output_distributions(distribution, n_timesteps)
    return Vector{typeof(distribution)}(undef, n_timesteps)
end
function vector_of_output_distributions(::AbstractNoValue, n_timesteps)
    return Vector{Union{}}(undef, n_timesteps)
end

"""
    store_output_distributions_for_conditioning(stored_distributions,
                                                distributions_of_timestep,
                                                outputs_to_condition_on)

Put `distributions_of_timestep`, what a model gave on one timestep for the outputs that have
values to condition on in the session, in the next places of the vectors in
`stored_distributions`, from [`initialize_output_distributions_for_conditioning`](@ref), for
the outputs to condition on at the timestep, which `outputs_to_condition_on` says, and
return the vectors with how many of their places are filled, in the same form. A
distribution of another type than its vector widens the vector, as for
[`store_value!`](@ref). Used by fitted sessions, on every timestep.
"""
function store_output_distributions_for_conditioning(
    stored_distributions::NamedTuple,
    distributions_of_timestep::NamedTuple,
    outputs_to_condition_on::NamedTuple,
)
    (; vectors, n_stored) = stored_distributions
    names = keys(vectors)

    #An output to condition on at the timestep fills one more place
    to_condition_on = NamedTuple{names}(outputs_to_condition_on)
    n_stored_with_timestep = map(+, n_stored, to_condition_on)

    #Go through the values of each output, in the order of the vectors, so that each keeps its own types
    return (;
        vectors=map(
            (vector, distribution, is_to_condition_on, place) ->
                is_to_condition_on ? store_value!(vector, distribution, place) : vector,
            vectors,
            NamedTuple{names}(distributions_of_timestep),
            to_condition_on,
            n_stored_with_timestep,
        ),
        n_stored=n_stored_with_timestep,
    )
end

"""
    output_distributions_to_score(stored_distributions)

Return the distributions that a session stored for the outputs that have values to condition
on, a `NamedTuple` with a vector for each output: the `vectors` of `stored_distributions`,
from [`store_output_distributions_for_conditioning`](@ref), shortened in place to the places
that are filled. Used by fitted sessions, at their end.
"""
function output_distributions_to_score(stored_distributions::NamedTuple)
    return map(resize!, stored_distributions.vectors, stored_distributions.n_stored)
end
