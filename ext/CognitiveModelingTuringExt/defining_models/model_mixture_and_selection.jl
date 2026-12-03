### MIXTURES AND SELECTIONS OF MODELS ###

## The state where a session starts ##

#The state of a mixture or a selection of models before the first timestep: that of each model, from the Turing.jl version of its initialize_state, so that a model which samples its start has its variables, named under the model's name, as in initial_cognitive_state.learner.initial_offset
Turing.@model function CognitiveModeling.turing_initialize_state(
    model::CombinationOfModels, context
)
    state ~ to_submodel(
        turing_initial_state_of_each_model(
            Val(keys(model.models)), values(model.models), context
        ),
        false,
    )
    return state
end

"""
    turing_initial_state_of_each_model(::Val{names}, models, context)

Turing.jl model which gives the state that a [`ModelMixture`](@ref) or a
[`ModelSelection`](@ref) starts from, from `models`, a tuple of its models, named in
`names`: the state of each from [`turing_initialize_state`](@ref) with the model's own
context, which [`context_of_submodel`](@ref) makes from `context`, the
[`InitializationContext`](@ref) of the combined model, run under the model's name, and kept
under that name, as
[`named_state`](@ref) keeps it. Each model has a statement of its own, in a method for each
number of models up to [`MOST_MODELS_WRITTEN_OUT`](@ref), and with more models the first is
taken off until that many are left. Used by the method of `turing_initialize_state` of the
two types.
"""
Turing.@model function turing_initial_state_of_each_model(
    ::Val{names}, models::Tuple, context
) where {names}
    name = first(names)
    state ~ to_submodel(
        prefix(
            turing_initialize_state(first(models), context_of_submodel(context, name)),
            VarName{name}(),
        ),
        false,
    )
    other_states ~ to_submodel(
        turing_initial_state_of_each_model(
            Val(Base.tail(names)), Base.tail(models), context
        ),
        false,
    )
    return merge(named_state(Val(name), state), other_states)
end

Turing.@model function turing_initial_state_of_each_model(
    ::Val{()}, models::Tuple{}, context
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
with more models the first is taken off until that many are left. It returns what
[`timestep_of_each_model`](@ref) returns for a simulation: what each model gave for the
outputs, under the names of the combined model, in a tuple, the state of each model under
its name, and whether the parameters of each are valid, in a tuple. Used by the methods of
`turing_timestep_model` of the two types.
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
        ::Val{names}, models::NTuple{$n_models_written_out,Any}, context
    ) where {names}

        #The state of each model, from the Turing.jl version of its initialize_state, run under its name
        $(
            [
                :(
                    $(states[index]) ~ to_submodel(
                        prefix(
                            turing_initialize_state(
                                models[$index], context_of_submodel(context, names[$index])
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

#A timestep of a mixture of models: every model runs, and the outputs are mixed from the distributions that the models give for them, with the weights, where a simulation draws one of the models
Turing.@model function CognitiveModeling.turing_timestep_model(
    model::ModelMixture, context::ModelContext
)
    each_model ~ to_submodel(
        turing_timestep_of_each_model(
            Val(keys(model.models)), values(model.models), model, context
        ),
        false,
    )

    #The weights in a tuple, with one for each model
    weights = weights_of_models(context.parameters.mixture_weights, Val(n_models(model)))

    return ModelOutput(
        mix_each_output(weights, each_model.outputs),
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
the combined model. It goes through the outputs one at a time, with
[`combine_first_of_each`](@ref), so that the compiler knows the type of what each model gave
for each output, also when the outputs are of different types. Used by
[`mix_each_output`](@ref) and by the method of [`turing_timestep_model`](@ref) of a
`ModelSelection`.
"""
function combine_each_output(
    combine::F, outputs_of_models::Tuple{NamedTuple{names},Vararg{NamedTuple{names}}}
) where {F,names}
    return NamedTuple{names}(combine_first_of_each(combine, map(Tuple, outputs_of_models)))
end

"""
    combine_first_of_each(combine, outputs_of_models)

Return a tuple with `combine` of what each model gave for each output: of the first element
of every tuple in `outputs_of_models`, a tuple with the outputs of each model in a tuple,
followed by the same of the elements after the first, until none are left. Used by
[`combine_each_output`](@ref).
"""
function combine_first_of_each(
    combine::F, outputs_of_models::Tuple{Tuple{},Vararg{Tuple{}}}
) where {F}
    return ()
end
function combine_first_of_each(combine::F, outputs_of_models::Tuple) where {F}
    return (
        combine(map(first, outputs_of_models)),
        combine_first_of_each(combine, map(Base.tail, outputs_of_models))...,
    )
end

"""
    mix_each_output(weights, outputs_of_models)

Return what a [`ModelMixture`](@ref) gives for each of its outputs on a timestep, in a
`NamedTuple`, from `outputs_of_models`, a tuple with the outputs of each model, as
[`combine_each_output`](@ref) takes them, and `weights`, a tuple with the weight of each
model. The output of a mixture with one output is its [`mixture_output`](@ref), a
distribution which is scored as any other. The outputs of a mixture with more are each a
[`jointly_mixed_output`](@ref), which are scored together, so that every output of a
timestep is from the same model. How many outputs there are is in the type of
`outputs_of_models`, so that the compiler knows which of the two it is. Used by the method
of [`turing_timestep_model`](@ref) of a `ModelMixture`.
"""
function mix_each_output(
    weights::Tuple,
    outputs_of_models::Tuple{NamedTuple{<:Any,<:Tuple{Any}},Vararg{NamedTuple}},
)
    return combine_each_output(
        given_by_models -> mixture_output(weights, given_by_models), outputs_of_models
    )
end
function mix_each_output(weights::Tuple, outputs_of_models::Tuple)
    return combine_each_output(
        given_by_models -> jointly_mixed_output(weights, given_by_models), outputs_of_models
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
    JointlyMixedOutput(weights, distributions_of_models)

What a [`ModelMixture`](@ref) whose models give more than one output gives for one of them
on a timestep: `distributions_of_models`, a tuple with the distribution that each of its
models gave for the output, and `weights`, a tuple with the weight of each model, which
every output of the timestep has. Every output of a timestep is from the same model, so the
outputs of a timestep are scored and sampled together, and not each under a mixture of its
own: it isn't a distribution, and its `logpdf` and `rand` throw an informative error. A
session scores the outputs of each timestep together at its end, in a
[`ProductOfJointlyMixedOutputs`](@ref), and imputes those that are missing in the data one
after another, each given the others, in [`turing_impute_missing_values`](@ref). The
distributions are of one form, as those of a [`MixtureOfOutputs`](@ref). Used by
[`jointly_mixed_output`](@ref).
"""
struct JointlyMixedOutput{Tweights<:Tuple,Tdistributions<:Tuple}
    weights::Tweights
    distributions_of_models::Tdistributions

    #Takes the weights and the distributions of the models, after checking that the distributions are of one form
    function JointlyMixedOutput(weights::Tuple, distributions_of_models::Tuple)
        variate_form_of(distributions_of_models)
        return new{typeof(weights),typeof(distributions_of_models)}(
            weights, distributions_of_models
        )
    end
end

"""
    JointlyMixedOutputs

The type of a `NamedTuple` with what a [`ModelMixture`](@ref) whose models give more than
one output gives for some of them on a timestep: the [`JointlyMixedOutput`](@ref) of each,
or the marker of an output that no model gave. The methods which keep, score and impute
those outputs together are chosen by it. The outputs of any other model have the type too
on a timestep where it gives none of them, and those methods then do what the methods for
any outputs do.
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
[`distribution_to_mix`](@ref). Used by [`mix_each_output`](@ref).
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
output, which is only mixed with other markers, a [`JointlyMixedOutput`](@ref), which a
model that is itself a mixture of models with more than one output gives, and what isn't a
distribution of Distributions.jl. Used by [`mixture_output`](@ref) and
[`jointly_mixed_output`](@ref).
"""
distribution_to_mix(given::Distribution) = given
distribution_to_mix(given::Deterministic{<:Real}) = Dirac(given.value)
function distribution_to_mix(given::JointlyMixedOutput)
    return throw(
        ArgumentError(
            "A model of a ModelMixture is itself a ModelMixture whose models give more than one output, whose outputs are scored together, and a mixture of such mixtures isn't fitted. Give the models of all of them in one ModelMixture.",
        ),
    )
end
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
    jointly_mixed_output(weights, given_by_models)

Return what a [`ModelMixture`](@ref) whose models give more than one output gives for one of
them on a timestep, from `given_by_models`, a tuple with what each of its models gave for
it, and `weights`, a tuple with the weight of each model: the [`JointlyMixedOutput`](@ref)
of the distributions, with a [`Deterministic`](@ref) number as a point mass, or the marker
itself when no model gives the output on the timestep, as for [`mixture_output`](@ref).
Used by [`mix_each_output`](@ref).
"""
function jointly_mixed_output(
    weights::Tuple, given_by_models::Tuple{Vararg{AbstractNoValue}}
)
    return first(given_by_models)
end
function jointly_mixed_output(weights::Tuple, given_by_models::Tuple)
    return JointlyMixedOutput(weights, map(distribution_to_mix, given_by_models))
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

## The outputs of a timestep of a mixture together ##

#An output of a mixture with more than one output is neither scored nor sampled on its own, where it could be from another model than the other outputs of its timestep
function Distributions.logpdf(output::JointlyMixedOutput, value)
    return throw_jointly_mixed_output_on_its_own("scored")
end
function Base.rand(rng::AbstractRNG, output::JointlyMixedOutput)
    return throw_jointly_mixed_output_on_its_own("sampled")
end

"""
    throw_jointly_mixed_output_on_its_own(scored_or_sampled)

Throw the informative error for a [`JointlyMixedOutput`](@ref) that is scored or sampled on
its own, as `scored_or_sampled` says.
"""
@noinline function throw_jointly_mixed_output_on_its_own(scored_or_sampled)
    return throw(
        ArgumentError(
            "An output of a ModelMixture whose models give more than one output can't be $scored_or_sampled on its own: every output of a timestep is from the same model, so the outputs of a timestep are $scored_or_sampled together, as a fitted session does. A JointMixtureOfOutputs is their distribution together, and CognitiveModeling.marginal_distribution and CognitiveModeling.conditional_distribution give that of some of them.",
        ),
    )
end

"""
    JointMixtureOfOutputs(weights, distributions_of_models)

The distribution of several outputs of a [`ModelMixture`](@ref) on one timestep together,
whose values are `NamedTuple`s with a value for each of them: `distributions_of_models` is a
`NamedTuple` with, for each of the outputs, a tuple with the distribution that each model
gave for it, and `weights` a tuple with the weight of each model. Every value is from the
same model: the density of the values is the sum over the models of the weight of the model
times the densities of the values under its distributions, and a sample draws one model with
the weights, and every value from its distributions. It has a method of
[`CognitiveModeling.marginal_distribution`](@ref), for the outputs named in a `Val`, and one
of [`CognitiveModeling.conditional_distribution`](@ref), for an output named in a `Val`
given the values of others in a `NamedTuple`. A fitted session doesn't make one: it scores
the outputs of its timesteps together in a [`ProductOfJointlyMixedOutputs`](@ref), and
imputes those that are missing in [`turing_impute_missing_values`](@ref), with the same
sums.
"""
struct JointMixtureOfOutputs{names,Tweights<:Tuple,Tdistributions<:NamedTuple{names}} <:
       Distribution{Distributions.NamedTupleVariate{names},ValueSupport}
    weights::Tweights
    distributions_of_models::Tdistributions
end

"""
    add_log_densities(log_weights, distributions_of_models, value)
    add_log_densities_of_each(log_weights, distributions_of_outputs, values)

Return `log_weights`, a tuple with a number for each model of a [`ModelMixture`](@ref),
with the log density of `value` under the model's distribution in the tuple
`distributions_of_models` added to each, as [`log_density_of_value_to_condition_on`](@ref)
gives it, which for a value whose other components are missing is that of the components in
the data. From the logarithms of the weights, the outputs of
a timestep are added one after another, which gives the logarithm of the weight of each
model times the densities of the values under it: the terms of the density of the values
together, and the weights of the models given the values, before they are made to sum to
one. The second form adds each of `values`, a tuple with the values of several outputs,
under the distributions of its output in the tuple `distributions_of_outputs`, going through
the outputs one at a time. Used to score and to split the outputs of a timestep, to impute
those that are missing, by [`add_known_value`](@ref), and by the method of
[`CognitiveModeling.conditional_distribution`](@ref) of a [`JointMixtureOfOutputs`](@ref).
"""
function add_log_densities(log_weights::Tuple, distributions_of_models::Tuple, value)
    return map(
        (log_weight, distribution) ->
            log_weight + log_density_of_value_to_condition_on(distribution, value),
        log_weights,
        distributions_of_models,
    )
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
        add_log_densities(log_weights, first(distributions_of_outputs), first(values)),
        Base.tail(distributions_of_outputs),
        Base.tail(values),
    )
end

"""
    weights_given_values(weights, log_weights)

Return the weights of the models of a [`ModelMixture`](@ref) given the values of some of its
outputs on a timestep, in a tuple: the probability of each model given the values, from
`log_weights`, the logarithm of each weight in the tuple `weights` plus the log density of
the values under its model, as [`add_log_densities`](@ref) gives them. Values that no model
gives leave `weights` as they are, where the probabilities would be zero divided by zero:
the log density of such values is `-Inf` where they are scored. Used by
[`distribution_to_impute_from`](@ref) and by the method of
[`CognitiveModeling.conditional_distribution`](@ref) of a [`JointMixtureOfOutputs`](@ref).
"""
function weights_given_values(weights::Tuple, log_weights::Tuple)
    log_density_of_values = logsumexp(log_weights)

    #The weights as they are, with the number type of the others, when no model gives the values
    if log_density_of_values == -Inf
        return map((weight, log_weight) -> oftype(log_weight, weight), weights, log_weights)
    end
    return map(log_weight -> exp(log_weight - log_density_of_values), log_weights)
end

#The log density of a value for each output together: the logarithm of the sum over the models of the weight of the model times the densities of the values under its distributions
function Distributions.logpdf(
    joint::JointMixtureOfOutputs{names}, values::NamedTuple{names}
) where {names}
    return logsumexp(
        add_log_densities_of_each(
            map(log, joint.weights), Tuple(joint.distributions_of_models), Tuple(values)
        ),
    )
end

#A sample of every output from the distributions of one model, drawn with the weights
function Base.rand(rng::AbstractRNG, joint::JointMixtureOfOutputs)
    index = draw_model_index(rng, joint.weights)
    return map(
        distributions_of_models -> apply_to_selected(
            distribution -> rand(rng, distribution), distributions_of_models, index
        ),
        joint.distributions_of_models,
    )
end

#The outputs named in the Val together, with the others marginalized: under each model the outputs are independent, so the distributions of the others are left out
function CognitiveModeling.marginal_distribution(
    joint::JointMixtureOfOutputs, ::Val{component_names}
) where {component_names}
    check_components_are_outputs(joint, component_names)
    return JointMixtureOfOutputs(
        joint.weights, NamedTuple{component_names}(joint.distributions_of_models)
    )
end

#The output named in the Val given the values of others, with the rest marginalized: the mixture of the distributions that the models gave for it, with the weights of the models given the known values, and with the weights of the mixture as they are when no values are known
function CognitiveModeling.conditional_distribution(
    joint::JointMixtureOfOutputs, ::Val{component_name}, known_components::NamedTuple{()}
) where {component_name}
    check_components_are_outputs(joint, (component_name,))
    return MixtureOfOutputs(
        joint.weights, getfield(joint.distributions_of_models, component_name)
    )
end
function CognitiveModeling.conditional_distribution(
    joint::JointMixtureOfOutputs,
    ::Val{component_name},
    known_components::NamedTuple{known_names},
) where {component_name,known_names}
    check_components_are_outputs(joint, (component_name, known_names...))
    if component_name in known_names
        throw(
            ArgumentError(
                "The distribution of the component $component_name of a JointMixtureOfOutputs was asked for given the components $known_names, which it is among: a component is given others than itself.",
            ),
        )
    end

    #The logarithm of the weight of each model times the densities of the known values under it
    log_weights = add_log_densities_of_each(
        map(log, joint.weights),
        Tuple(NamedTuple{known_names}(joint.distributions_of_models)),
        Tuple(known_components),
    )
    return MixtureOfOutputs(
        weights_given_values(joint.weights, log_weights),
        getfield(joint.distributions_of_models, component_name),
    )
end

"""
    check_components_are_outputs(joint, component_names)

Throw an informative error if `component_names` isn't a tuple with names of outputs of
`joint`, a [`JointMixtureOfOutputs`](@ref), whose components are its outputs. Used by its
methods of [`CognitiveModeling.marginal_distribution`](@ref) and
[`CognitiveModeling.conditional_distribution`](@ref).
"""
function check_components_are_outputs(
    joint::JointMixtureOfOutputs{names}, component_names
) where {names}
    if !(component_names isa Tuple{Vararg{Symbol}}) || !all(in(names), component_names)
        throw(
            ArgumentError(
                "The components $(repr(component_names)) of a JointMixtureOfOutputs were asked for, but its components are its outputs, $names. Name them in a Val: several in a tuple, as in Val((:choice, :rating)), for marginal_distribution, and one for conditional_distribution, as in Val(:rating), with the known ones in a NamedTuple.",
            ),
        )
    end
    return nothing
end

## The components of the values of an output of a mixture or a selection ##

#The components of the values of an output of a mixture, such as the choice of a response with a choice and a response time: the mixture of what each model's distribution gives for them, with the weights as they are
function CognitiveModeling.marginal_distribution(mixture::MixtureOfOutputs, components)
    return MixtureOfOutputs(
        mixture.weights,
        map(
            distribution -> marginal_distribution(distribution, components),
            mixture.distributions_of_models,
        ),
    )
end

#One component of a value of an output of a mixture given others: the mixture of what each model's distribution gives for it, with the weights of the models given the known components
function CognitiveModeling.conditional_distribution(
    mixture::MixtureOfOutputs, component, known_components
)
    log_weights = map(
        (weight, distribution) ->
            log(weight) + log_density_of_known_components(distribution, known_components),
        mixture.weights,
        mixture.distributions_of_models,
    )
    return MixtureOfOutputs(
        weights_given_values(mixture.weights, log_weights),
        map(
            distribution ->
                conditional_distribution(distribution, component, known_components),
            mixture.distributions_of_models,
        ),
    )
end

#The components of the values of an output of a selection: what the distribution of the selected model gives for them, with that of every model, so that the type doesn't depend on which is selected
function CognitiveModeling.marginal_distribution(selected::SelectedOutput, components)
    return SelectedOutput(
        selected.index,
        map(
            distribution -> marginal_distribution(distribution, components),
            selected.distributions_of_models,
        ),
    )
end
function CognitiveModeling.conditional_distribution(
    selected::SelectedOutput, component, known_components
)
    return SelectedOutput(
        selected.index,
        map(
            distribution ->
                conditional_distribution(distribution, component, known_components),
            selected.distributions_of_models,
        ),
    )
end
