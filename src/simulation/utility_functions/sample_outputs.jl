### SAMPLING OUTPUTS ###
"""
    sample_output(rng, output_distribution)
    sample_output(rng, model_output::ModelOutput)

Sample an output from what a model returned, using `rand`. Each output in a `NamedTuple` is
sampled on its own, so a `NamedTuple` inside it gives a `NamedTuple` of samples, and an
entry that is [`NoValue`](@ref) is kept. From a [`ModelOutput`](@ref), every output that the
model gives is sampled, and one that it leaves out, as `no_output` says, is
[`NoValue`](@ref), without sampling anything. A number, a string or a symbol is a value and
not something to sample from, and throws an `ArgumentError` which names
[`Deterministic`](@ref). A [`SelectedModelOutput`](@ref) is sampled from what each model of
the selection gave, and the sample of its selected model is kept, without branching. Used on
each timestep of a simulation, by [`simulate_timestep_both_models`](@ref) and
[`simulate_timestep_one_model`](@ref).
"""
function sample_output(rng, output_distribution)
    return rand(rng, output_distribution)
end

#Samples each named output on its own
function sample_output(rng, output_distributions::NamedTuple)
    return map(
        output_distribution -> sample_output(rng, output_distribution), output_distributions
    )
end

#Samples the outputs that the model gives on the timestep
@inline function sample_output(rng, model_output::ModelOutput)
    return map_given_outputs(
        output_distribution -> sample_output(rng, output_distribution),
        model_output.output_distribution,
        model_output.no_output,
    )
end

#An output that isn't given has nothing to sample
function sample_output(rng, no_value::AbstractNoValue)
    return no_value
end

#A number, a string or a symbol is a value, which rand would read as something else or not at all
function sample_output(rng, value::Union{Number,AbstractString,Symbol})
    return throw(
        ArgumentError(
            "A model gave $(repr(value)), of type $(typeof(value)), as what to sample an output from, but it is a value. An output that isn't random is given in a Deterministic, as in Deterministic($(repr(value))).",
        ),
    )
end

#The output of a selection whose selected model is traced can't be chosen by branching, so the output of every model is sampled, and the sample of the selected model is kept with ifelse
function sample_output(rng, output::SelectedModelOutput)

    #Sample what each model gave
    samples = map(output_of_model -> sample_output(rng, output_of_model), output.outputs)

    #Keep the sample of the selected model, one number at a time
    check_samples_of_one_layout(samples)
    return select_by_index(samples, output.selected_model)
end

"""
    check_samples_of_one_layout(samples)

Throw an informative error if `samples`, a tuple with a sample of what each model of a
[`ModelSelection`](@ref) gave for one output, can't be selected from one number at a time,
and return `nothing` otherwise. They must be numbers, or `NamedTuple`s, tuples and arrays of
numbers, of one layout, and the same value where they have a value of a type with a single
value, such as [`NoValue`](@ref). Decided by their types and sizes. Used by
[`sample_output`](@ref) of a [`SelectedModelOutput`](@ref).
"""
function check_samples_of_one_layout(samples::Tuple)
    if !all(sample -> have_one_layout(first(samples), sample), Base.tail(samples))
        throw_samples_of_different_layouts(samples)
    end
    return nothing
end

"""
    have_one_layout(sample, other_sample)

Return whether `sample` and `other_sample`, samples that two models of a
[`ModelSelection`](@ref) gave for one output, can be selected between one number at a time,
with [`select_values`](@ref): numbers; `NamedTuple`s with the same names and tuples of the
same length, whose entries have one layout in turn; arrays of the same size, whatever they
hold; or the same value of a type with a single value. Used by
[`check_samples_of_one_layout`](@ref).
"""
function have_one_layout(
    sample::NamedTuple{names}, other_sample::NamedTuple{names}
) where {names}
    return have_one_layout(values(sample), values(other_sample))
end
function have_one_layout(sample::Tuple, other_sample::Tuple)
    return length(sample) == length(other_sample) &&
           all(map(have_one_layout, sample, other_sample))
end
function have_one_layout(sample::AbstractArray, other_sample::AbstractArray)
    return size(sample) == size(other_sample)
end
have_one_layout(sample::Number, other_sample::Number) = true
function have_one_layout(sample, other_sample)
    return Base.issingletontype(typeof(sample)) && sample === other_sample
end

"""
    throw_samples_of_different_layouts(samples)

Throw the `ArgumentError` of [`check_samples_of_one_layout`](@ref) for `samples`, the
samples of the models of a [`ModelSelection`](@ref) for one output, which can't be selected
from one number at a time.
"""
@noinline function throw_samples_of_different_layouts(samples)
    return throw(
        ArgumentError(
            "The models of a ModelSelection gave samples of the types $(join(map(sample -> string(typeof(sample)), samples), ", ", " and ")) for an output, on a timestep where the number of the selected model is traced by a compiler, as when Reactant.jl compiles a simulation that samples the model with a generator that it traces. The selection then samples the output of every model, and keeps the sample of the selected model one number at a time, so the samples of every model must have one layout: numbers, or NamedTuples, tuples and arrays of numbers of one size, and the same value where a model gives a marker such as NoValue().",
        ),
    )
end
