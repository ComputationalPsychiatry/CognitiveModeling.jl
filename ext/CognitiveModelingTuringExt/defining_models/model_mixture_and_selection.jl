### MIXTURES AND SELECTIONS OF MODELS ###

## The state where a session starts ##

#The state of a mixture or a selection of models before the first timestep: that of each model, from the Turing.jl version of its initialize_state, so that a model which samples its start has its variables, named under the model's name, as in initial_cognitive_state.learner.initial_offset
Turing.@model function CognitiveModeling.turing_initialize_state(
    model::CombinationOfModels, parameters
)
    state ~ to_submodel(
        turing_initial_state_of_each_model(
            Val(keys(model.models)), values(model.models), parameters
        ),
        false,
    )
    return state
end

"""
    turing_initial_state_of_each_model(::Val{names}, models, parameters)

Turing.jl model which gives the state that a [`ModelMixture`](@ref) or a
[`ModelSelection`](@ref) starts from, from `models`, a tuple of its models, named in
`names`: the state of each from [`turing_initialize_state`](@ref) with the model's own
parameters in `parameters`, run under the model's name, and kept under that name, as
[`named_state`](@ref) keeps it. Each model has a statement of its own, in a method for each
number of models up to [`MOST_MODELS_WRITTEN_OUT`](@ref), and with more models the first is
taken off until that many are left. Used by the method of `turing_initialize_state` of the
two types.
"""
Turing.@model function turing_initial_state_of_each_model(
    ::Val{names}, models::Tuple, parameters
) where {names}
    name = first(names)
    state ~ to_submodel(
        prefix(
            turing_initialize_state(first(models), getfield(parameters, name)),
            VarName{name}(),
        ),
        false,
    )
    other_states ~ to_submodel(
        turing_initial_state_of_each_model(
            Val(Base.tail(names)), Base.tail(models), parameters
        ),
        false,
    )
    return merge(named_state(Val(name), state), other_states)
end

Turing.@model function turing_initial_state_of_each_model(
    ::Val{()}, models::Tuple{}, parameters
)
    return (;)
end

## A timestep ##

"""
    turing_timestep_of_each_model(::Val{names}, models, model, context)

Turing.jl model which runs a timestep of each of `models`, a tuple of the models of `model`,
a [`ModelMixture`](@ref) or a [`ModelSelection`](@ref), named in `names`: each with
[`turing_timestep_model`](@ref) on the context that [`context_of_model`](@ref) makes of
`context`, run under the model's name, so that a model which samples within its timesteps
has its variables, named like `timesteps[3].learner.noise`. Each model has a statement of
its own, in a method for each number of models up to [`MOST_MODELS_WRITTEN_OUT`](@ref), and
with more models the first is taken off until that many are left. It returns what [`timestep_of_each_model`](@ref) returns for a
simulation: what each model gave for the outputs, under the names of the combined model, in
a tuple, the state of each model under its name, and whether the parameters of each are
valid, in a tuple. Used by the methods of `turing_timestep_model` of the two types.
"""
Turing.@model function turing_timestep_of_each_model(
    ::Val{names}, models::Tuple, model, context
) where {names}
    name = first(names)
    submodel = first(models)

    #Run the model on its own context, under its name, and check that it returned a ModelOutput
    output ~ to_submodel(
        prefix(
            turing_timestep_model(submodel, context_of_model(model, Val(name), context)),
            VarName{name}(),
        ),
        false,
    )
    output = check_model_output(output, submodel)

    #Run the other models, and put what this one gave before theirs
    others ~ to_submodel(
        turing_timestep_of_each_model(
            Val(Base.tail(names)), Base.tail(models), model, context
        ),
        false,
    )
    return (;
        outputs=(
            outputs_in_combined_names(model, Val(name), output.output_distribution),
            others.outputs...,
        ),
        new_state=merge(named_state(Val(name), output.new_state), others.new_state),
        parameters_valid=(output.parameters_valid, others.parameters_valid...),
    )
end

Turing.@model function turing_timestep_of_each_model(
    ::Val{()}, models::Tuple{}, model, context
)
    return (; outputs=(), new_state=(;), parameters_valid=())
end

"""
    MOST_MODELS_WRITTEN_OUT

The largest number of models of a [`ModelMixture`](@ref) or a [`ModelSelection`](@ref) for
which [`turing_initial_state_of_each_model`](@ref) and
[`turing_timestep_of_each_model`](@ref) have a method with a statement for each model.
"""
const MOST_MODELS_WRITTEN_OUT = 8

#A Turing.jl model which calls itself, as the two above do for the models after the first, hides the types of what it returns from the compiler, and a session then looks up what to call on every timestep while it runs. So the two have a method for each number of models up to MOST_MODELS_WRITTEN_OUT, made here, in which each model has a statement of its own
for n_models_written_out in 2:MOST_MODELS_WRITTEN_OUT
    indices = 1:n_models_written_out
    states = [Symbol(:state_, index) for index in indices]
    outputs = [Symbol(:output_, index) for index in indices]
    checked_outputs = [Symbol(:checked_output_, index) for index in indices]

    @eval Turing.@model function turing_initial_state_of_each_model(
        ::Val{names}, models::NTuple{$n_models_written_out,Any}, parameters
    ) where {names}

        #The state of each model, from the Turing.jl version of its initialize_state, run under its name
        $(
            [
                :(
                    $(states[index]) ~ to_submodel(
                        prefix(
                            turing_initialize_state(
                                models[$index], getfield(parameters, names[$index])
                            ),
                            VarName{names[$index]}(),
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )

        #The state of each model that has one, under the model's name
        return merge(
            $(
                [
                    :(named_state(Val(names[$index]), $(states[index]))) for
                    index in indices
                ]...
            ),
        )
    end

    @eval Turing.@model function turing_timestep_of_each_model(
        ::Val{names}, models::NTuple{$n_models_written_out,Any}, model, context
    ) where {names}

        #Run each model on its own context, under its name
        $(
            [
                :(
                    $(outputs[index]) ~ to_submodel(
                        prefix(
                            turing_timestep_model(
                                models[$index],
                                context_of_model(model, Val(names[$index]), context),
                            ),
                            VarName{names[$index]}(),
                        ),
                        false,
                    )
                ) for index in indices
            ]...
        )

        #Check that each returned a ModelOutput
        $(
            [
                :(
                    $(checked_outputs[index]) = check_model_output(
                        $(outputs[index]), models[$index]
                    )
                ) for index in indices
            ]...
        )

        #What each model gave for the outputs, under the names of the combined model, the state of each under its name, and whether the parameters of each are valid
        return (;
            outputs=(
                $(
                    [
                        :(outputs_in_combined_names(
                            model,
                            Val(names[$index]),
                            $(checked_outputs[index]).output_distribution,
                        )) for index in indices
                    ]...
                ),
            ),
            new_state=merge(
                $(
                    [
                        :(named_state(
                            Val(names[$index]), $(checked_outputs[index]).new_state
                        )) for index in indices
                    ]...
                ),
            ),
            parameters_valid=(
                $([:($(checked_outputs[index]).parameters_valid) for index in indices]...),
            ),
        )
    end
end

#A timestep of a mixture of models: every model runs, and each output has the mixture of the distributions that the models give for it, with the weights, where a simulation draws one of the models
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::ModelMixture, context::ModelContext
)
    check_one_output_to_mix(model)
    each_model ~ to_submodel(
        turing_timestep_of_each_model(
            Val(keys(model.models)), values(model.models), model, context
        ),
        false,
    )

    #The weights in a tuple, with one for each model
    weights = weights_of_models(context.parameters.mixture_weights, Val(n_models(model)))

    return ModelOutput(
        combine_each_output(
            given_by_models -> mixture_output(weights, given_by_models), each_model.outputs
        ),
        each_model.new_state;
        parameters_valid=parameters_valid_in_every_model(each_model.parameters_valid),
    )
end

#A timestep of a selection of models: every model runs, so that the variables of each are there whichever is selected, and each output has what the selected model gives for it
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::ModelSelection, context::ModelContext
)
    each_model ~ to_submodel(
        turing_timestep_of_each_model(
            Val(keys(model.models)), values(model.models), model, context
        ),
        false,
    )
    index = model_index(context.parameters.selected_model, Val(n_models(model)))
    return ModelOutput(
        combine_each_output(
            given_by_models -> selected_output(index, given_by_models), each_model.outputs
        ),
        each_model.new_state;
        parameters_valid=select_by_index(each_model.parameters_valid, index),
    )
end

"""
    check_one_output_to_mix(model)

Throw an informative error if the models of `model`, a [`ModelMixture`](@ref), give more
than one output: each output of a timestep is scored on its own, which would let each come
from another model, where a mixture gives every output of a timestep from the same one.
Used by the method of [`turing_timestep_model`](@ref) of a `ModelMixture`.
"""
function check_one_output_to_mix(model::ModelMixture)
    output_names = attribute_names(model).outputs
    if length(output_names) > 1
        throw(
            ArgumentError(
                "The models of $(describe_model(model)) give the outputs $output_names, but a ModelMixture is only fitted when its models give one output: each output of a timestep is scored on its own, which would let them come from different models. It can be simulated as it is, and a ModelSelection of the same models can be fitted.",
            ),
        )
    end
    return nothing
end

"""
    weights_of_models(weights, ::Val{n_models})

Return `weights`, the parameter `mixture_weights` of a [`ModelMixture`](@ref) of `n_models`
models, in a tuple, after checking that it has a weight for each model, with
[`check_weight_for_each_model`](@ref). Used by the method of
[`turing_timestep_model`](@ref) of a `ModelMixture`.
"""
function weights_of_models(weights, ::Val{n_models}) where {n_models}
    check_weight_for_each_model(weights, Val(n_models))
    return ntuple(index -> weights[index], Val(n_models))
end

"""
    combine_each_output(combine, outputs_of_models)

Return what a [`ModelMixture`](@ref) or a [`ModelSelection`](@ref) gives for each of its
outputs on a timestep, in a `NamedTuple`: `combine` of what each of its models gave for the
output, in a tuple in the order of the models. `outputs_of_models` is a tuple with the
outputs of each model, each a `NamedTuple` with the names and the order of the outputs of
the combined model. Used by the methods of [`turing_timestep_model`](@ref) of the two
types.
"""
function combine_each_output(
    combine::F, outputs_of_models::Tuple{NamedTuple{names},Vararg{NamedTuple{names}}}
) where {F,names}
    return NamedTuple{names}(
        ntuple(
            index -> combine(map(outputs -> outputs[index], outputs_of_models)),
            Val(length(names)),
        ),
    )
end

## What the models give together for an output ##

"""
    MixtureOfOutputs(weights, distributions_of_models)

The distribution of an output of a [`ModelMixture`](@ref) on a timestep: the mixture of
`distributions_of_models`, a tuple with the distribution that each of its models gave for
the output, with `weights`, a tuple with the weight of each model. Its log density at a
value is the logarithm of the weighted sum of the densities of the models' distributions,
and a sample is drawn from one of them, chosen with the weights. The distributions are kept
in a tuple, so that models which give distributions of different types are mixed without
losing their types. It is a distribution of the form of the models' distributions, such as
one of numbers, with their kind of values, as [`variate_form_of`](@ref) and
[`value_support_of`](@ref) read them. Used by [`mixture_output`](@ref).
"""
struct MixtureOfOutputs{
    Tform<:VariateForm,Tsupport<:ValueSupport,Tweights<:Tuple,Tdistributions<:Tuple
} <: Distribution{Tform,Tsupport}
    weights::Tweights
    distributions_of_models::Tdistributions

    #Takes the weights and the distributions of the models, whose form and kind of values the mixture has
    function MixtureOfOutputs(weights::Tuple, distributions_of_models::Tuple)
        return new{
            variate_form_of(distributions_of_models),
            value_support_of(distributions_of_models),
            typeof(weights),
            typeof(distributions_of_models),
        }(
            weights, distributions_of_models
        )
    end
end

"""
    SelectedOutput(index, distributions_of_models)

The distribution of an output of a [`ModelSelection`](@ref) on a timestep: the one at
`index` in `distributions_of_models`, a tuple with the distribution that each of its models
gave for the output. Its log density at a value and its samples are those of that
distribution. The distribution of every model is kept, so that its type doesn't depend on
which model is selected. It is a distribution of the form of the models' distributions, with
their kind of values, as for a [`MixtureOfOutputs`](@ref). Used by
[`selected_output`](@ref).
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
    variate_form_of(distributions)

Return the variate form of the distributions in the tuple `distributions`, such as
`Univariate` for distributions of numbers, which they must share, or an informative error is
thrown. It goes through the tuple one distribution at a time, so that the form is known when
the code is compiled. Used by [`MixtureOfOutputs`](@ref) and [`SelectedOutput`](@ref).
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
            "The models of a ModelMixture or a ModelSelection gave distributions of different forms for one output on a timestep, $form and $other_form, such as a number from one model and a vector from another, which can't be one output.",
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
    mixture_output(weights, given_by_models)

Return what a [`ModelMixture`](@ref) gives for an output on a timestep, from
`given_by_models`, a tuple with what each of its models gave for it, and `weights`, a tuple
with the weight of each model: the [`MixtureOfOutputs`](@ref) of the distributions, with a
[`Deterministic`](@ref) number as a point mass, or the marker itself when no model gives the
output on the timestep. Anything else is an informative error, from
[`distribution_to_mix`](@ref). Used by the method of [`turing_timestep_model`](@ref) of a
`ModelMixture`.
"""
function mixture_output(weights::Tuple, given_by_models::Tuple{Vararg{AbstractNoValue}})
    return first(given_by_models)
end
function mixture_output(weights::Tuple, given_by_models::Tuple)
    return MixtureOfOutputs(weights, map(distribution_to_mix, given_by_models))
end

"""
    distribution_to_mix(given)

Return `given`, what one model of a [`ModelMixture`](@ref) gave for an output on a
timestep, as a distribution to mix: a distribution as it is, and the `Dirac` at the value of
a [`Deterministic`](@ref) number. Anything else is an informative error: a marker for no
output, which is only mixed with other markers, and what isn't a distribution of
Distributions.jl. Used by [`mixture_output`](@ref).
"""
distribution_to_mix(given::Distribution) = given
distribution_to_mix(given::Deterministic{<:Real}) = Dirac(given.value)
function distribution_to_mix(given::AbstractNoValue)
    return throw(
        ArgumentError(
            "On a timestep, some models of a ModelMixture gave an output and others gave none for it, $(repr(given)), but the output of a mixture is mixed from what every model gives for it, or isn't given when none of them gives it.",
        ),
    )
end
function distribution_to_mix(given)
    return throw(
        ArgumentError(
            "A model of a ModelMixture gave $(repr(given)), of type $(typeof(given)), for an output, but a fitted mixture mixes distributions of Distributions.jl, and a Deterministic with a number as a point mass.",
        ),
    )
end

"""
    selected_output(index, given_by_models)

Return what a [`ModelSelection`](@ref) gives for an output on a timestep, from
`given_by_models`, a tuple with what each of its models gave for it, and `index`, the number
of the selected model: a [`SelectedOutput`](@ref) when every model gave a distribution of
the same form, so that the type of the output doesn't depend on which model is selected, and
otherwise what the selected model gave, as it is, such as a [`Deterministic`](@ref) or a
marker for no output. Used by the method of [`turing_timestep_model`](@ref) of a
`ModelSelection`.
"""
function selected_output(
    index::Integer, given_by_models::Tuple{Vararg{Distribution{Tform}}}
) where {Tform<:VariateForm}
    return SelectedOutput(index, given_by_models)
end
function selected_output(index::Integer, given_by_models::Tuple)
    return select_by_index(given_by_models, index)
end

## Scoring and sampling them ##

"""
    log_density_of_mixture(mixture, value)

Return the log density of `value` under `mixture`, a [`MixtureOfOutputs`](@ref): the
logarithm of the sum of the densities of the models' distributions, each times its weight.
Used by its methods of `logpdf`.
"""
function log_density_of_mixture(mixture::MixtureOfOutputs, value)
    return logsumexp(
        map(
            (weight, distribution) -> log(weight) + logpdf(distribution, value),
            mixture.weights,
            mixture.distributions_of_models,
        ),
    )
end

#A number under a mixture of distributions of numbers, an array under one of distributions of arrays, and any other value, such as a NamedTuple of a choice and a response time, under the mixture of distributions which score it
function Distributions.logpdf(mixture::MixtureOfOutputs{Univariate}, value::Real)
    return log_density_of_mixture(mixture, value)
end
function Distributions.logpdf(
    mixture::MixtureOfOutputs{ArrayLikeVariate{N}}, value::AbstractArray{<:Real,N}
) where {N}
    return log_density_of_mixture(mixture, value)
end
function Distributions.logpdf(mixture::MixtureOfOutputs, value)
    return log_density_of_mixture(mixture, value)
end

#A sample from the distribution of one of the models, chosen with the weights
function Base.rand(rng::AbstractRNG, mixture::MixtureOfOutputs)
    return apply_to_selected(
        distribution -> rand(rng, distribution),
        mixture.distributions_of_models,
        draw_model_index(rng, mixture.weights),
    )
end

"""
    apply_to_selected(apply, distributions_of_models, index)

Return `apply` of the element of the tuple `distributions_of_models` at `index`, going
through the tuple one element at a time, so that the compiler knows the types of what it can
return. Used to score and to sample the distribution of the selected model of a
[`SelectedOutput`](@ref), and to sample one of the distributions of a
[`MixtureOfOutputs`](@ref).
"""
function apply_to_selected(
    apply::F, distributions_of_models::Tuple{Any}, index::Integer
) where {F}
    return apply(first(distributions_of_models))
end
function apply_to_selected(
    apply::F, distributions_of_models::Tuple, index::Integer
) where {F}
    index == 1 && return apply(first(distributions_of_models))
    return apply_to_selected(apply, Base.tail(distributions_of_models), index - 1)
end

#The log density and the samples of the distribution of the selected model, with the same methods as for a mixture
function Distributions.logpdf(selected::SelectedOutput{Univariate}, value::Real)
    return apply_to_selected(
        distribution -> logpdf(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
function Distributions.logpdf(
    selected::SelectedOutput{ArrayLikeVariate{N}}, value::AbstractArray{<:Real,N}
) where {N}
    return apply_to_selected(
        distribution -> logpdf(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
function Distributions.logpdf(selected::SelectedOutput, value)
    return apply_to_selected(
        distribution -> logpdf(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
function Base.rand(rng::AbstractRNG, selected::SelectedOutput)
    return apply_to_selected(
        distribution -> rand(rng, distribution),
        selected.distributions_of_models,
        selected.index,
    )
end

#The size of a value is that of the values of the models' distributions, which are of one form
function Base.size(mixture::MixtureOfOutputs{<:ArrayLikeVariate})
    return size(first(mixture.distributions_of_models))
end
function Base.size(selected::SelectedOutput{<:ArrayLikeVariate})
    return size(first(selected.distributions_of_models))
end
function Base.length(mixture::MixtureOfOutputs{Multivariate})
    return length(first(mixture.distributions_of_models))
end
function Base.length(selected::SelectedOutput{Multivariate})
    return length(first(selected.distributions_of_models))
end

#The smallest and the largest value, which Turing.jl reads for a missing output that it samples as a latent variable: over the distribution of every model of a mixture, and of the distribution of the selected model
function Base.minimum(mixture::MixtureOfOutputs{Univariate})
    return minimum(map(minimum, mixture.distributions_of_models))
end
function Base.maximum(mixture::MixtureOfOutputs{Univariate})
    return maximum(map(maximum, mixture.distributions_of_models))
end
function Distributions.insupport(mixture::MixtureOfOutputs{Univariate}, value::Real)
    return any(
        distribution -> insupport(distribution, value), mixture.distributions_of_models
    )
end
function Base.minimum(selected::SelectedOutput{Univariate})
    return apply_to_selected(minimum, selected.distributions_of_models, selected.index)
end
function Base.maximum(selected::SelectedOutput{Univariate})
    return apply_to_selected(maximum, selected.distributions_of_models, selected.index)
end
function Distributions.insupport(selected::SelectedOutput{Univariate}, value::Real)
    return apply_to_selected(
        distribution -> insupport(distribution, value),
        selected.distributions_of_models,
        selected.index,
    )
end
