### SUBMODELS OF PARAMETERS UNDER THEIR NAMES ###

"""
    names_as_types(values)

Return the names of `values`, a `NamedTuple`, as a tuple with a `Val` of each, in their
order. Used by the Turing.jl models that go through parameters one at a time, such as
[`turing_independent_parameters`](@ref), which take the name of each parameter from it.
"""
names_as_types(::NamedTuple{names}) where {names} = map(Val, names)

"""
    submodel_under_name(model, Val(name))

Return `model`, a Turing.jl model, as a submodel whose variables are named under `name`.
Used by the functions that make the submodel of each parameter, such as
[`independent_parameter_submodels`](@ref).
"""
function submodel_under_name(model, ::Val{name}) where {name}
    return to_submodel(prefix(model, VarName{name}()), false)
end

### THE VALUE OF EACH SESSION ###

#A parameter whose value is an array, such as a vector of probabilities from a Dirichlet prior, is sampled for every session at once, as an array with one more dimension, which has the sessions along it. Each session gets its own array, copied rather than viewed: a model which reads its parameter on every timestep runs faster on a vector of its own than on a view, which makes up for the copy many times over, and not every distribution takes a view, as Distributions.jl's Categorical doesn't
"""
    values_of_sessions(values)

Return the value of each session in `values`: a vector with a value for every session as it
is, and a matrix or an array of three dimensions with the value of each session along its
last dimension as a vector with the vector or the matrix of each session. Used by the
Turing.jl models that sample the value of every session in one variable, such as
[`turing_independent_parameter`](@ref).
"""
values_of_sessions(values::AbstractVector) = values
function values_of_sessions(values::AbstractMatrix)
    return [values[:, session] for session in axes(values, 2)]
end
function values_of_sessions(values::AbstractArray{<:Any,3})
    return [values[:, :, session] for session in axes(values, 3)]
end

### THE VALUES OF THE SESSIONS OF ANOTHER TABLE ###

#A model has the values that it samples for its sessions in one variable, sessions, with the value of each along its last dimension. In a copy of the model for another table, each session has its value in a variable of its own, at the place that the session has in that variable: sessions[3] for the third session of the model. A chain of the model has the variable sessions, and its values are looked up at that place, so a session keeps what was sampled for it, whichever sessions the table has and in whichever order. A session that the model doesn't have has a number above those of the model, where the chain has nothing, so its value is sampled from its distribution when the chain's values are the rest, as for a new session
"""
    turing_variable_per_numbered_session(distributions, numbers)

Turing.jl model which samples the value of each session of another table than a model was
made with from its distribution in `distributions`, a vector with the distribution of each
session, as a variable of its own under the number that the session has in the model, in
`numbers`: `sessions[3]` for a number, `sessions[:, 3]` for a vector and `sessions[:, :, 3]`
for a matrix, which is where the variable `sessions` of the model has the value of its third
session. It returns the value of each session in a vector. Used by the models of
[`IndependentParameters`](@ref), [`HierarchicalGroupedParameters`](@ref) and
[`DistributionFamily`](@ref) for sessions with a
[`CognitiveModeling.PreviousModelSessionNumbers`](@ref), and by
[`turing_variable_per_session_by_numbering`](@ref).
"""
function turing_variable_per_numbered_session(
    distributions::AbstractVector, numbers::Vector{Int}
)
    return turing_variable_per_numbered_session(
        distributions, numbers, Val(length(size(first(distributions))))
    )
end

#The values are kept in an array without a type of its elements while they are sampled, since the type of a value is only known once it is sampled, and the vector that is returned has the type of the values
Turing.@model function turing_variable_per_numbered_session(
    distributions::AbstractVector, numbers::Vector{Int}, ::Val{0}
)
    sessions = Vector{Any}(undef, maximum(numbers))
    for (index, number) in enumerate(numbers)
        sessions[number] ~ distributions[index]
    end
    return map(identity, sessions[numbers])
end

Turing.@model function turing_variable_per_numbered_session(
    distributions::AbstractVector, numbers::Vector{Int}, ::Val{1}
)
    sessions = Matrix{Any}(undef, length(first(distributions)), maximum(numbers))
    for (index, number) in enumerate(numbers)
        sessions[:, number] ~ distributions[index]
    end
    return map(number -> map(identity, sessions[:, number]), numbers)
end

Turing.@model function turing_variable_per_numbered_session(
    distributions::AbstractVector, numbers::Vector{Int}, ::Val{2}
)
    sessions = Array{Any,3}(undef, size(first(distributions))..., maximum(numbers))
    for (index, number) in enumerate(numbers)
        sessions[:, :, number] ~ distributions[index]
    end
    return map(number -> map(identity, sessions[:, :, number]), numbers)
end

#A model of one's own samples the values of its sessions with this, and then takes the sessions of another table. The model is chosen by the numbering of the sessions, and is no layer of its own
function CognitiveModeling.turing_variable_per_session(
    distributions::AbstractVector, sessions_info::MultipleSessionsInfo
)
    return turing_variable_per_session_by_numbering(
        distributions, sessions_info.session_numbers
    )
end

"""
    turing_variable_per_session_by_numbering(distributions, session_numbers)

Return the Turing.jl model which samples the value of each session from its distribution in
`distributions`, a vector with the distribution of each session, and returns the values in a
vector: one variable `sessions` for sessions numbered as they come, with
[`CognitiveModeling.OwnSessionNumbers`](@ref), and for the sessions of another table than
the model was made with, whose `session_numbers` are a
[`CognitiveModeling.PreviousModelSessionNumbers`](@ref), a variable of its own for each
session, under the number that the session has in the model, from
[`turing_variable_per_numbered_session`](@ref). Used by
[`CognitiveModeling.turing_variable_per_session`](@ref).
"""
Turing.@model function turing_variable_per_session_by_numbering(
    distributions::AbstractVector, ::OwnSessionNumbers
)
    sessions ~ arraydist(distributions)
    return values_of_sessions(sessions)
end
function turing_variable_per_session_by_numbering(
    distributions::AbstractVector, session_numbers::PreviousModelSessionNumbers
)
    return turing_variable_per_numbered_session(distributions, session_numbers.numbers)
end
