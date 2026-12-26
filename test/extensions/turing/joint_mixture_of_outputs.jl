#The distribution of several outputs of a selection of models whose selected model a fit sums out, on one timestep
#together, which the tests compare what fitted sessions do with: a fitted session scores the outputs of its timesteps
#together in a ProductOfJointlyMixedOutputs, and imputes those that are missing given the others, with the same sums. It
#was in the Turing.jl extension, which never made one
const TURING_EXTENSION = Base.get_extension(CognitiveModeling, :CognitiveModelingTuringExt)

"""
    JointMixtureOfOutputs(log_weights, distributions_of_models)

The distribution of several outputs of a [`ModelSelection`](@ref) whose selected model a fit
sums out, on one timestep together, whose values are `NamedTuple`s with a value for each of
them: `distributions_of_models` is a `NamedTuple` with, for each of the outputs, a tuple
with the distribution that each model gave for it, and `log_weights` a tuple with the
logarithm of the weight of each model. Every value is from the same model: the density of
the values is the sum over the models of the weight of the model times the densities of the
values under its distributions, and a sample has one model, sampled with the weights, and
every value from the distributions of that model. [`marginal_distribution`](@ref) gives the
distribution of some of its outputs, and [`conditional_distribution`](@ref) that of one of
them given the values of others. A fitted session doesn't make one: it scores the outputs of
its timesteps together in a [`ProductOfJointlyMixedOutputs`](@ref), and imputes those that
are missing in [`turing_impute_missing_values`](@ref), with the same sums.
"""
struct JointMixtureOfOutputs{names,Tlog_weights<:Tuple,Tdistributions<:NamedTuple{names}} <:
       Turing.Distributions.Distribution{
    Turing.Distributions.NamedTupleVariate{names},Turing.Distributions.ValueSupport
}
    log_weights::Tlog_weights
    distributions_of_models::Tdistributions
end

function add_log_densities_of_each(
    log_weights::Tuple, distributions_of_outputs::Tuple{}, values::Tuple{}
)
    return log_weights
end
function add_log_densities_of_each(
    log_weights::Tuple, distributions_of_outputs::Tuple, values::Tuple
)
    return add_log_densities_of_each(
        TURING_EXTENSION.add_log_densities(
            log_weights, first(distributions_of_outputs), first(values)
        ),
        Base.tail(distributions_of_outputs),
        Base.tail(values),
    )
end

#The log density of a value for each output together: the logarithm of the sum over the models of the weight of the model times the densities of the values under its distributions
function Turing.Distributions.logpdf(
    joint::JointMixtureOfOutputs{names}, values::NamedTuple{names}
) where {names}
    return TURING_EXTENSION.logsumexp(
        add_log_densities_of_each(
            joint.log_weights, Tuple(joint.distributions_of_models), Tuple(values)
        ),
    )
end

#A sample of every output from the distributions of one model, sampled with the weights
function Base.rand(rng::Random.AbstractRNG, joint::JointMixtureOfOutputs)
    index = TURING_EXTENSION.sample_model_index_from_log_weights(rng, joint.log_weights)
    return map(
        distributions_of_models -> TURING_EXTENSION.apply_to_selected(
            distribution -> rand(rng, distribution), distributions_of_models, index
        ),
        joint.distributions_of_models,
    )
end

"""
    marginal_distribution(joint, ::Val{output_names})

Return the distribution of the outputs of `joint`, a [`JointMixtureOfOutputs`](@ref), that
are named in the `Val`, in a tuple, as in `Val((:choice, :rating))`, with its other outputs
marginalized: the `JointMixtureOfOutputs` of those outputs, with the same weights. The
outputs are independent under each model, so the distributions of the others are left out.
It is what a fitted session scores the outputs of a timestep that are in the data against,
when others are missing.

See also [`conditional_distribution`](@ref).
"""
function marginal_distribution(
    joint::JointMixtureOfOutputs, ::Val{output_names}
) where {output_names}
    check_names_are_outputs(joint, output_names)
    return JointMixtureOfOutputs(
        joint.log_weights, NamedTuple{output_names}(joint.distributions_of_models)
    )
end

"""
    conditional_distribution(joint, ::Val{output_name}, known_values)

Return the distribution of the output of `joint`, a [`JointMixtureOfOutputs`](@ref), that is
named in the `Val`, as in `Val(:rating)`, given the values of others in the `NamedTuple`
`known_values`, as in `(; choice = 1)`, with the rest marginalized: the
[`MixtureOfOutputs`](@ref) of the distributions that the models gave for it, with the
weights of the models given the known values, as [`log_weights_given_values`](@ref) gives
them, and with the weights of `joint` as they are when no values are known. It is what a
fitted session imputes a missing output of a timestep from, given the outputs in the data
and those imputed before it.

See also [`marginal_distribution`](@ref).
"""
function conditional_distribution(
    joint::JointMixtureOfOutputs, ::Val{output_name}, known_values::NamedTuple{()}
) where {output_name}
    check_names_are_outputs(joint, (output_name,))
    return TURING_EXTENSION.MixtureOfOutputs(
        joint.log_weights, getfield(joint.distributions_of_models, output_name)
    )
end
function conditional_distribution(
    joint::JointMixtureOfOutputs, ::Val{output_name}, known_values::NamedTuple{known_names}
) where {output_name,known_names}
    check_names_are_outputs(joint, (output_name, known_names...))
    if output_name in known_names
        throw(
            ArgumentError(
                "The distribution of the output $output_name of a JointMixtureOfOutputs was asked for given the outputs $known_names, which it is among: an output is given others than itself.",
            ),
        )
    end

    #The logarithm of the weight of each model times the densities of the known values under it
    log_weights = add_log_densities_of_each(
        joint.log_weights,
        Tuple(NamedTuple{known_names}(joint.distributions_of_models)),
        Tuple(known_values),
    )
    return TURING_EXTENSION.MixtureOfOutputs(
        TURING_EXTENSION.log_weights_given_values(joint.log_weights, log_weights),
        getfield(joint.distributions_of_models, output_name),
    )
end

"""
    check_names_are_outputs(joint, output_names)

Throw an informative error if `output_names` isn't a tuple with names of outputs of `joint`,
a [`JointMixtureOfOutputs`](@ref). Used by [`marginal_distribution`](@ref) and
[`conditional_distribution`](@ref).
"""
function check_names_are_outputs(
    joint::JointMixtureOfOutputs{names}, output_names
) where {names}
    if !(output_names isa Tuple{Vararg{Symbol}}) || !all(in(names), output_names)
        throw(
            ArgumentError(
                "The outputs $(repr(output_names)) of a JointMixtureOfOutputs were asked for, but its outputs are $names. Name them in a Val: several in a tuple, as in Val((:choice, :rating)), for marginal_distribution, and one for conditional_distribution, as in Val(:rating), with the known ones in a NamedTuple.",
            ),
        )
    end
    return nothing
end
