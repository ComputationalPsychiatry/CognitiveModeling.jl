### WHAT THE MODELS GIVE TOGETHER FOR AN OUTPUT ###

"""
    MixtureOfOutputs(log_weights, distributions_of_models)

The distribution of an output of a [`ModelSelection`](@ref) whose selected model a fit sums
out, on a timestep: the mixture of `distributions_of_models`, a tuple with the distribution
that each of its models gave for the output, with `log_weights`, a tuple with the logarithm
of the weight of each model. The weights sum to 1. Its log density at a value is the
logarithm of the weighted sum of the densities of the models' distributions, and a sample is
sampled from one of them, chosen with the weights. The distributions are kept in a tuple, so
that models which give distributions of different types are mixed without losing their
types. It is a distribution of the form of the models' distributions, such as one of
numbers, with their kind of values, as [`variate_form_of`](@ref) and
[`value_support_of`](@ref) read them. Used by [`mixture_output`](@ref).
"""
struct MixtureOfOutputs{
    Tform<:VariateForm,Tsupport<:ValueSupport,Tlog_weights<:Tuple,Tdistributions<:Tuple
} <: Distribution{Tform,Tsupport}
    log_weights::Tlog_weights
    distributions_of_models::Tdistributions

    #Takes the logarithms of the weights, which are kept as logarithms since a weight that rounds to zero would give a gradient that isn't a number, and the distributions of the models, whose form and kind of values the mixture has
    function MixtureOfOutputs(log_weights::Tuple, distributions_of_models::Tuple)
        return new{
            variate_form_of(distributions_of_models),
            value_support_of(distributions_of_models),
            typeof(log_weights),
            typeof(distributions_of_models),
        }(
            log_weights, distributions_of_models
        )
    end
end

"""
    SelectedOutput(index, distributions_of_models)

The distribution of an output of a [`ModelSelection`](@ref) whose selected model a fit
samples, on a timestep: the one at `index` in `distributions_of_models`, a tuple with the
distribution that each of its models gave for the output. Its log density at a value and its
samples are those of that distribution. The distribution of every model is kept, so that its
type doesn't depend on which model is selected. It is a distribution of the form of the
models' distributions, with their kind of values, as for a [`MixtureOfOutputs`](@ref). Used
by [`selected_output`](@ref).
"""
struct SelectedOutput{Tform<:VariateForm,Tsupport<:ValueSupport,Tdistributions<:Tuple} <:
       Distribution{Tform,Tsupport}
    index::Int
    distributions_of_models::Tdistributions

    #Takes the number of the selected model and the distributions of the models, whose form and kind of values it has
    function SelectedOutput(index::Integer, distributions_of_models::Tuple)
        return new{
            variate_form_of(distributions_of_models),
            value_support_of(distributions_of_models),
            typeof(distributions_of_models),
        }(
            index, distributions_of_models
        )
    end
end

"""
    JointlyMixedOutput(log_weights, distributions_of_models)

What a [`ModelSelection`](@ref) whose selected model a fit sums out, and whose models give
more than one output, gives for one of them on a timestep: `distributions_of_models`, a
tuple with the distribution that each of its models gave for the output, and `log_weights`,
a tuple with the logarithm of the weight of each model, which every output of the timestep
has. Every output of a timestep is from the same model, so the outputs of a timestep are
scored and sampled together, and not each under a mixture of its own: it isn't a
distribution, and its `logpdf` and `rand` throw an informative error. A session scores the
outputs of each timestep together at its end, in a [`ProductOfJointlyMixedOutputs`](@ref),
and imputes those that are missing in the data one after another, each given the others, in
[`turing_impute_missing_values`](@ref). The distributions are of one form, as those of a
[`MixtureOfOutputs`](@ref). Used by [`jointly_mixed_output`](@ref).
"""
struct JointlyMixedOutput{Tlog_weights<:Tuple,Tdistributions<:Tuple}
    log_weights::Tlog_weights
    distributions_of_models::Tdistributions

    #Takes the logarithms of the weights and the distributions of the models, after checking that the distributions are of one form
    function JointlyMixedOutput(log_weights::Tuple, distributions_of_models::Tuple)
        variate_form_of(distributions_of_models)
        return new{typeof(log_weights),typeof(distributions_of_models)}(
            log_weights, distributions_of_models
        )
    end
end

"""
    JointlyMixedOutputs

The type of a `NamedTuple` with what a [`ModelSelection`](@ref) whose selected model a fit
sums out, and whose models give more than one output, gives for some of them on a timestep:
the [`JointlyMixedOutput`](@ref) of each, or the marker of an output that no model gave. The
methods which keep, score and impute those outputs together are chosen by it. The outputs of
any other model have the type too on a timestep where it gives none of them, and those
methods then do what the methods for any outputs do.
"""
const JointlyMixedOutputs = NamedTuple{
    <:Any,<:Tuple{Vararg{Union{JointlyMixedOutput,AbstractNoValue}}}
}

"""
    variate_form_of(distributions)

Return the variate form of the distributions in the tuple `distributions`, such as
`Univariate` for distributions of numbers, which they must share, or an informative error is
thrown. It goes through the tuple one distribution at a time, so that the form is known when
the code is compiled. Used by [`MixtureOfOutputs`](@ref), [`SelectedOutput`](@ref) and
[`JointlyMixedOutput`](@ref).
"""
function variate_form_of(distributions::Tuple{Distribution})
    return Distributions.variate_form(typeof(first(distributions)))
end
function variate_form_of(distributions::Tuple)
    return same_variate_form(
        Distributions.variate_form(typeof(first(distributions))),
        variate_form_of(Base.tail(distributions)),
    )
end

"""
    same_variate_form(form, other_form)

Return the variate form that two distributions share, and throw an informative error when
`form` and `other_form` differ. Used by [`variate_form_of`](@ref).
"""
same_variate_form(::Type{Tform}, ::Type{Tform}) where {Tform<:VariateForm} = Tform
function same_variate_form(form::Type, other_form::Type)
    return throw(
        ArgumentError(
            "The models of a ModelSelection gave distributions of different forms for one output on a timestep, $form and $other_form, such as a number from one model and a vector from another, which can't be one output.",
        ),
    )
end

"""
    value_support_of(distributions)

Return the kind of values of the distributions in the tuple `distributions`: `Discrete` or
`Continuous` when all of them have that kind, `Continuous` when some are discrete and others
continuous, such as a point mass and a normal distribution, and `ValueSupport` otherwise. It
goes through the tuple one distribution at a time, so that the kind is known when the code
is compiled. Used by [`MixtureOfOutputs`](@ref) and [`SelectedOutput`](@ref).
"""
function value_support_of(distributions::Tuple{Distribution})
    return Distributions.value_support(typeof(first(distributions)))
end
function value_support_of(distributions::Tuple)
    return joined_value_support(
        Distributions.value_support(typeof(first(distributions))),
        value_support_of(Base.tail(distributions)),
    )
end

"""
    joined_value_support(support, other_support)

Return the kind of values of two distributions together, from the kind of each, as
[`value_support_of`](@ref) describes.
"""
function joined_value_support(
    ::Type{Tsupport}, ::Type{Tsupport}
) where {Tsupport<:ValueSupport}
    return Tsupport
end
joined_value_support(::Type{Discrete}, ::Type{Continuous}) = Continuous
joined_value_support(::Type{Continuous}, ::Type{Discrete}) = Continuous
joined_value_support(::Type{<:ValueSupport}, ::Type{<:ValueSupport}) = ValueSupport

"""
    mixture_output(log_weights, given_by_models)

Return what a [`ModelSelection`](@ref) whose selected model a fit sums out gives for an
output on a timestep, from `given_by_models`, a tuple with what each of its models gave for
it, and `log_weights`, a tuple with the logarithm of the weight of each model: the
[`MixtureOfOutputs`](@ref) of the distributions, with a [`Deterministic`](@ref) as a point
mass, or the marker itself when no model gives the output on the timestep. Anything else is
an informative error, from [`distribution_to_mix`](@ref). Used by
[`mix_each_output`](@ref).
"""
function mixture_output(log_weights::Tuple, given_by_models::Tuple{Vararg{AbstractNoValue}})
    return first(given_by_models)
end
function mixture_output(log_weights::Tuple, given_by_models::Tuple)
    return MixtureOfOutputs(log_weights, map(distribution_to_mix, given_by_models))
end

"""
    distribution_to_mix(given)

Return `given`, what one model of a [`ModelSelection`](@ref) whose selected model a fit sums
out gave for an output on a timestep, as a distribution to mix: a distribution as it is, and
the [`point_mass`](@ref) at the value of a [`Deterministic`](@ref). Anything else is an
informative error: a marker for no output, which is only mixed with other markers, a
[`JointlyMixedOutput`](@ref), which a model that is itself such a selection with more than
one output gives, a `Deterministic` whose value isn't a [`PointMassValue`](@ref), and what
isn't a distribution of Distributions.jl. Used by [`mixture_output`](@ref) and
[`jointly_mixed_output`](@ref).
"""
distribution_to_mix(given::Distribution) = given
distribution_to_mix(given::Deterministic{<:PointMassValue}) = point_mass(given.value)
function distribution_to_mix(given::JointlyMixedOutput)
    return throw(
        ArgumentError(
            "A model of a ModelSelection which a fit sums out is itself such a ModelSelection whose models give more than one output, whose outputs are scored together, and a mixture of such mixtures isn't fitted. Give the models of all of them in one ModelSelection.",
        ),
    )
end
function distribution_to_mix(given::AbstractNoValue)
    return throw(
        ArgumentError(
            "On a timestep, some models of a ModelSelection gave an output and others gave none for it, $(repr(given)), but a fit which sums the selected model out mixes the output from what every model gives for it, or leaves it out when none of them gives it.",
        ),
    )
end
function distribution_to_mix(given)
    return throw(
        ArgumentError(
            "A model of a ModelSelection gave $(repr(given)), of type $(typeof(given)), for an output, but a fit which sums the selected model out mixes distributions of Distributions.jl, and a Deterministic with a number, a Bool, an array of them, or a NamedTuple of those as a point mass.",
        ),
    )
end

"""
    jointly_mixed_output(log_weights, given_by_models)

Return what a [`ModelSelection`](@ref) whose selected model a fit sums out, and whose models
give more than one output, gives for one of them on a timestep, from `given_by_models`, a
tuple with what each of its models gave for it, and `log_weights`, a tuple with the
logarithm of the weight of each model: the [`JointlyMixedOutput`](@ref) of the
distributions, with a [`Deterministic`](@ref) as a point mass, or the marker itself when no
model gives the output on the timestep, as for [`mixture_output`](@ref). Used by
[`mix_each_output`](@ref).
"""
function jointly_mixed_output(
    log_weights::Tuple, given_by_models::Tuple{Vararg{AbstractNoValue}}
)
    return first(given_by_models)
end
function jointly_mixed_output(log_weights::Tuple, given_by_models::Tuple)
    return JointlyMixedOutput(log_weights, map(distribution_to_mix, given_by_models))
end

#A function of its own, since a function written inside the model which used selected_model, a variable that a ~ statement gives its value, would hide the type of the variable from the compiler in the whole model
"""
    selected_outputs(index, outputs_of_models)

Return what a [`ModelSelection`](@ref) whose selected model a fit samples gives for each of
its outputs on a timestep, in a `NamedTuple`: what [`selected_output`](@ref) gives for each,
from `outputs_of_models`, a tuple with the outputs of each model, and `index`, the number of
the selected model. Used by the method of [`turing_timestep_model`](@ref) of a selection per
timestep which a fit samples.
"""
function selected_outputs(index, outputs_of_models::Tuple)
    return combine_each_output(
        given_by_models -> selected_output(index, given_by_models), outputs_of_models
    )
end

"""
    selected_output(index, given_by_models)

Return what a [`ModelSelection`](@ref) whose selected model a fit samples gives for an
output on a timestep, from `given_by_models`, a tuple with what each of its models gave for
it, and `index`, the number of the selected model: a [`SelectedOutput`](@ref) when every
model gave a distribution of the same form, so that the type of the output doesn't depend on
which model is selected, and otherwise what the selected model gave, as it is, such as a
[`Deterministic`](@ref) or a marker for no output. Used by the methods of
[`turing_timestep_model`](@ref) of a selection which a fit samples.
"""
function selected_output(
    index::Integer, given_by_models::Tuple{Vararg{Distribution{Tform}}}
) where {Tform<:VariateForm}
    return SelectedOutput(index, given_by_models)
end
function selected_output(index::Integer, given_by_models::Tuple)
    return select_by_index(given_by_models, index)
end
