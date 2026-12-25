### THE OUTPUTS THAT A MODEL LEAVES OUT ON A TIMESTEP ###

"""
    check_no_output(no_output, output_distribution)

Return `no_output`, what a model gives in its [`ModelOutput`](@ref) to say which of its
outputs it leaves out on a timestep, if it is [`EveryOutputGiven`](@ref), a `Bool` for every
output, or a `NamedTuple` with a `Bool` under the names of outputs in `output_distribution`,
and throw an informative error otherwise. Used by the constructor of `ModelOutput`.
"""
check_no_output(no_output::Union{EveryOutputGiven,Bool}, ::NamedTuple) = no_output
function check_no_output(
    no_output::NamedTuple{flagged_names,<:Tuple{Vararg{Bool}}}, ::NamedTuple{output_names}
) where {flagged_names,output_names}
    has_every_name(flagged_names, output_names) ||
        throw_no_output_names_unknown_output(flagged_names, output_names)
    return no_output
end
function check_no_output(no_output, ::NamedTuple)
    return throw_no_output_of_another_type(no_output)
end

#The errors are functions of their own, so that the code of a model which gives the flag right holds no message
"""
    throw_no_output_names_unknown_output(flagged_names, output_names)
    throw_no_output_of_another_type(no_output)

Throw the `ArgumentError` for a `no_output` in a [`ModelOutput`](@ref) which names something
that isn't among the outputs of the model, `output_names`, and for one that is neither a
`Bool` nor a `NamedTuple` of them. Used by [`check_no_output`](@ref).
"""
@noinline function throw_no_output_names_unknown_output(flagged_names, output_names)
    return throw(
        ArgumentError(
            lazy"no_output of a ModelOutput has a Bool for $flagged_names, but the outputs of the model are $output_names. It can only name outputs.",
        ),
    )
end
@noinline function throw_no_output_of_another_type(no_output)
    return throw(
        ArgumentError(
            lazy"no_output of a ModelOutput must be a Bool for every output, as in no_output = !is_asked, or a NamedTuple with a Bool for each output that can be left out, as in no_output = (; choice = !is_asked), but it has the type $(typeof(no_output)). A Bool that a compiler like Reactant.jl traces can't be one, since an output that is left out is another type of value than one that is given.",
        ),
    )
end

"""
    leaves_out(no_output, name)

Return whether a model leaves out its output `name` on a timestep, as `no_output` of its
[`ModelOutput`](@ref) says. Used by the timesteps of fitted sessions.
"""
leaves_out(::EveryOutputGiven, name::Symbol) = false
leaves_out(no_output::Bool, name::Symbol) = no_output
function leaves_out(no_output::NamedTuple, name::Symbol)
    return haskey(no_output, name) && getproperty(no_output, name)
end

"""
    without_outputs_always_given(flags)

Return what a model gives for `no_output` in its [`ModelOutput`](@ref), from `flags`, a
`NamedTuple` with whether it leaves out each of its outputs on a timestep, a `Bool`, or
[`EveryOutputGiven`](@ref) for an output that it always gives: the `NamedTuple` of the
`Bool`s, or `EveryOutputGiven()` when there are none. Which they are is in its type. Used by
[`combine_no_output`](@ref).
"""
@generated function without_outputs_always_given(
    flags::NamedTuple{names,Tflags}
) where {names,Tflags}
    names_with_flag = Tuple(
        name for
        (name, Tflag) in zip(names, fieldtypes(Tflags)) if Tflag !== EveryOutputGiven
    )
    isempty(names_with_flag) && return :(EveryOutputGiven())
    return :(NamedTuple{$names_with_flag}(flags))
end

#One flag for every output is read once for the whole row, so that the compiler doesn't count a row for each combination of outputs that are left out, which never differ
"""
    leaves_out_every_output(no_output)
    flags_of_single_outputs(no_output)

Return whether a model leaves out every output on a timestep with one flag for all of them,
and the flags that are then left to read, when it doesn't: those of a `NamedTuple`, and
[`EveryOutputGiven`](@ref) otherwise. `no_output` is what the model gave in its
[`ModelOutput`](@ref). Used by the timesteps of fitted sessions, for the values that are
missing in the data.
"""
leaves_out_every_output(no_output) = false
leaves_out_every_output(no_output::Bool) = no_output
flags_of_single_outputs(no_output) = no_output
flags_of_single_outputs(::Bool) = EveryOutputGiven()

"""
    value_left_out(data_value)

Return the value of an output that a model leaves out on a timestep of a fitted session,
where the data has `data_value` for it, as the session reads it: [`NoValue`](@ref), also for
a value that the session would impute or simulate, and a marker for no value as it is. Used
by the timesteps of fitted sessions, for the values that are missing in the data.
"""
value_left_out(data_value) = NoValue()
value_left_out(no_value::AbstractNoValue) = no_value

"""
    MOST_OUTPUTS_BRANCHED_OVER

The largest number of outputs with a flag of their own for which
[`map_given_outputs`](@ref) has a branch for each combination of the flags.
"""
const MOST_OUTPUTS_BRANCHED_OVER = 4

#Each branch returns a NamedTuple of one known type, so that the compiler knows the types that the outputs of a timestep can have, and splits what uses them over them. The entry of a NamedTuple isn't typed as a Union of the two instead, since Mooncake.jl can't differentiate code which makes such a NamedTuple
"""
    map_given_outputs(f, output_distribution, no_output)

Return a `NamedTuple` with what `f` returns for each entry of `output_distribution`, what a
model gave for its outputs on a timestep, and [`NoValue`](@ref) for each output that it
leaves out, as `no_output` of its [`ModelOutput`](@ref) says: none with
[`EveryOutputGiven`](@ref), every one when it is `true`, and when it is a `NamedTuple` those
whose flag is `true`. `f` isn't called for an output that is left out. Used by
[`sample_output`](@ref) and [`given_distributions`](@ref).
"""
@inline function map_given_outputs(
    f::F, output_distribution::NamedTuple, ::EveryOutputGiven
) where {F}
    return map(f, output_distribution)
end
@inline function map_given_outputs(
    f::F, output_distribution::NamedTuple{names}, no_output::Bool
) where {F,names}
    if no_output
        return NamedTuple{names}(map(_ -> NoValue(), names))
    else
        return map(f, output_distribution)
    end
end
@generated function map_given_outputs(
    f, output_distribution::NamedTuple{names}, no_output::NamedTuple{flagged_names}
) where {names,flagged_names}

    #More flags than have a branch for each combination: each output is left out or not in a statement of its own
    if length(flagged_names) > MOST_OUTPUTS_BRANCHED_OVER
        entries = map(names) do name
            given = :(f(output_distribution.$name))
            name in flagged_names ? :(no_output.$name ? NoValue() : $given) : given
        end
        return :(NamedTuple{$names}(($(entries...),)))
    end
    return quote
        $(Expr(:meta, :inline))
        $(branch_over_flags(names, flagged_names, ()))
    end
end

"""
    branch_over_flags(names, flagged_names, names_left_out)

Return the expression which branches over the flags in `flagged_names`, a tuple of names,
one after another, and in each branch returns the `NamedTuple` of the outputs `names`, with
[`NoValue`](@ref) for those that are in `names_left_out` by then. Used while the code of
[`map_given_outputs`](@ref) is generated.
"""
function branch_over_flags(names::Tuple, flagged_names::Tuple, names_left_out::Tuple)

    #With every flag branched over, the outputs that are left out are known
    if isempty(flagged_names)
        entries = map(
            name -> name in names_left_out ? :(NoValue()) : :(f(output_distribution.$name)),
            names,
        )
        return :(return NamedTuple{$names}(($(entries...),)))
    end

    #Branch over the first flag, and over the others in each branch
    name = first(flagged_names)
    others = Base.tail(flagged_names)
    return Expr(
        :if,
        :(no_output.$name),
        branch_over_flags(names, others, (names_left_out..., name)),
        branch_over_flags(names, others, names_left_out),
    )
end

"""
    given_distributions(output_distribution, no_output)

Return `output_distribution`, what a model gave for its outputs on a timestep, with
[`NoValue`](@ref) for each output that it leaves out, as `no_output` of its
[`ModelOutput`](@ref) says. Used by [`select_distributions_to_save`](@ref).
"""
@inline function given_distributions(output_distribution::NamedTuple, no_output)
    return map_given_outputs(identity, output_distribution, no_output)
end

#The distributions are read from the types of the outputs that were sampled, and not from the flags, so that a NamedTuple of outputs comes with one type of NamedTuple of distributions, where a second branch over the flags would give the compiler every combination of the two
"""
    distributions_of_outputs(model_output, output)

Return what a model gave for its outputs on a timestep in `model_output`, its
[`ModelOutput`](@ref), with [`NoValue`](@ref) for each output that it left out, read from
`output`, the outputs that [`sample_output`](@ref) sampled from it, which have `NoValue`
there. Used where a simulation saves output distributions.
"""
function distributions_of_outputs(model_output::ModelOutput, output::NamedTuple)
    return distributions_of_outputs(
        model_output.output_distribution, model_output.no_output, output
    )
end
function distributions_of_outputs(
    output_distribution::NamedTuple, ::EveryOutputGiven, output::NamedTuple
)
    return output_distribution
end
function distributions_of_outputs(
    output_distribution::NamedTuple, no_output, output::NamedTuple
)
    return map(distribution_of_output, output_distribution, output)
end

"""
    distribution_of_output(output_distribution, output)

Return `output_distribution`, what a model that can leave outputs out gave for one of them
on a timestep, or [`NoValue`](@ref) when that is the `output`. Used by
[`distributions_of_outputs`](@ref).
"""
distribution_of_output(output_distribution, output) = output_distribution
distribution_of_output(output_distribution, no_value::NoValue) = no_value
