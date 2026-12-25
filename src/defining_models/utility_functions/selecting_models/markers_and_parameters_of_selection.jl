### THE MARKERS AND THE PARAMETERS OF A SELECTION ###

"""
    selection_markers(markers)

Return the markers of a [`ModelSelection`](@ref) from `markers`, the tuple of the arguments
of its constructor after its models: of when it selects its model, a subtype of
[`AbstractSelectionTiming`](@ref), and of how a fit treats the selected model, a subtype of
[`AbstractSelectionFitting`](@ref), in either order, with [`SelectedPerSession`](@ref) and
[`MarginalizedFitting`](@ref) for those that aren't given. Two markers of one kind, and an
argument that isn't a marker, are informative errors. Used by the constructor of
`ModelSelection`.
"""
function selection_markers(markers::Tuple)
    timing = nothing
    fitting = nothing
    for marker in markers
        if marker isa AbstractSelectionTiming
            timing === nothing || throw_two_markers_of_one_kind(timing, marker)
            timing = marker
        elseif marker isa AbstractSelectionFitting
            fitting === nothing || throw_two_markers_of_one_kind(fitting, marker)
            fitting = marker
        else
            throw(
                ArgumentError(
                    "A ModelSelection takes its models, in a NamedTuple, and then markers: SelectedPerSession() or SelectedPerTimestep() for when it selects its model, and MarginalizedFitting() or SampledFitting() for how a fit treats the selected model. It was given $(repr(marker)), of type $(typeof(marker)).",
                ),
            )
        end
    end
    return something(timing, SelectedPerSession()),
    something(fitting, MarginalizedFitting())
end

"""
    throw_two_markers_of_one_kind(marker, other_marker)

Throw the `ArgumentError` of [`selection_markers`](@ref) for two markers of one kind,
`marker` and `other_marker`, given to a [`ModelSelection`](@ref).
"""
@noinline function throw_two_markers_of_one_kind(marker, other_marker)
    return throw(
        ArgumentError(
            "A ModelSelection was given both $(repr(marker)) and $(repr(other_marker)), but it takes at most one marker of when it selects its model, SelectedPerSession() or SelectedPerTimestep(), and one of how a fit treats the selected model, MarginalizedFitting() or SampledFitting().",
        ),
    )
end

"""
    ProbabilityOfEachModel{n_models}()

The constraint of the domain of `selection_probabilities`, the parameter of a
[`ModelSelection`](@ref) of `n_models` models: a function which returns whether a vector has
a probability for each model, which sum to 1. It shows as what it requires, which names it
in the display of a model and in the error for probabilities that don't satisfy it. Used by
[`parameter_domains`](@ref) of a `ModelSelection`.
"""
struct ProbabilityOfEachModel{n_models} end
function (::ProbabilityOfEachModel{n_models})(probabilities) where {n_models}
    return length(probabilities) == n_models && isapprox(sum(probabilities), 1)
end
function Base.show(io::IO, ::ProbabilityOfEachModel{n_models}) where {n_models}
    print(io, "a probability for each of the ", n_models, " models, which sum to 1")
    return nothing
end

"""
    check_probability_for_each_model(probabilities, ::Val{n_models})

Throw an informative error if `probabilities`, the parameter `selection_probabilities` of a
[`ModelSelection`](@ref) of `n_models` models, doesn't have a probability for each model,
and return `probabilities` otherwise. Used where a selection reads the parameter, since the
check of the parameters against their domains can be left out.
"""
function check_probability_for_each_model(probabilities, ::Val{n_models}) where {n_models}
    if length(probabilities) != n_models
        throw(
            ArgumentError(
                lazy"The parameter selection_probabilities of a ModelSelection has $(length(probabilities)) probabilities, but it has a probability for each of its $n_models models, in their order.",
            ),
        )
    end
    return probabilities
end

"""
    model_index(selected_model, ::Val{n_models})

Return the number of the model that `selected_model`, the state of a
[`ModelSelection`](@ref) of `n_models` models, selects, in the order of its models, as an
`Int`. Anything but the number of one of the models is an informative error, such as
[`NoValue`](@ref) in the state of a fit which sums the selected model out. A number that a
compiler like Reactant.jl traces isn't a real number, and is returned as it is, unchecked.
Used by the methods of [`timestep_model`](@ref) and [`stopping_criterion`](@ref) of a
selection per session, by [`probabilities_of_models`](@ref), and by an inference backend.
"""
function model_index(selected_model::Real, ::Val{n_models}) where {n_models}
    if !(isinteger(selected_model) && 1 <= selected_model <= n_models)
        throw_not_a_model_index(selected_model, n_models)
    end
    return Int(selected_model)
end
#The value of a traced number isn't known until the compiled code runs, so it can't be checked
model_index(selected_model::Number, ::Val{n_models}) where {n_models} = selected_model
function model_index(selected_model, ::Val{n_models}) where {n_models}
    return throw_not_a_model_index(selected_model, n_models)
end

"""
    throw_not_a_model_index(selected_model, n_models)

Throw the `ArgumentError` of [`model_index`](@ref) for a `selected_model` that isn't the
number of one of the `n_models` models of a [`ModelSelection`](@ref).
"""
@noinline function throw_not_a_model_index(selected_model, n_models)
    return throw(
        ArgumentError(
            lazy"The state selected_model of a ModelSelection is $(lazily(repr, selected_model)), but it must be the number of one of its $n_models models, in their order, from 1 to $n_models. A simulation samples it when the session starts, and the state of a fit which sums the selected model out has none.",
        ),
    )
end

"""
    sample_model_index(rng, probabilities)

Return the number of a model of a [`ModelSelection`](@ref), sampled with `rng`: each number
with the probability at its place in `probabilities`. It is counted without branching on the
number sampled, so a number that a compiler like Reactant.jl traces gives a traced number.
Used when a simulated selection samples its model, for a session or for a timestep.
"""
function sample_model_index(rng::AbstractRNG, probabilities)

    #The first model whose cumulative probability passes a uniform number, which is one more than the number of the models before the last whose cumulative probability the number reaches
    threshold = rand(rng)
    index = 1
    cumulative = zero(eltype(probabilities))
    for position in firstindex(probabilities):(lastindex(probabilities) - 1)
        cumulative += probabilities[position]

        #Each comparison is added to the number instead of being branched on, which a traced comparison can't be
        index += cumulative <= threshold
    end
    return index
end
