### FUNCTIONS THAT USERS CALL TO READ A MODEL ###

"""
    get_attribute_names(model; with_default_parameters=true)::ModelAttributes

Return the names of the attributes of `model` together with those of its submodels, in a
[`ModelAttributes`](@ref): the parameters of the model and of every submodel, under the flat
names that they are given with, which start with the submodel's name and `__` when the model
uses prefixes, as [`CognitiveModeling.uses_submodel_prefixes`](@ref) says, the model's own
states and the name of each submodel that has a state, under which that state is kept, and
the model's own inputs and outputs. For a model without submodels, these are the names that
[`attribute_names`](@ref) gives.

These are the names that a model is given its parameters and its state with, so they are
the ones to give priors and fixed values for. With `with_default_parameters = false`, the
parameters with a default value in [`default_parameters`](@ref) of the model or of its
submodel are left out, which leaves those that a fit needs priors or fixed values for.
Before the names are collected, the submodels are checked, as [`check_submodels`](@ref)
describes.

# Examples
```jldoctest
julia> struct Perception <: AbstractSubmodel end

julia> CognitiveModeling.attribute_names(::Perception) = ModelAttributes(;
           parameters = :learning_rate, states = :expected_reward, inputs = (), outputs = ());

julia> struct Response <: AbstractSubmodel end

julia> CognitiveModeling.attribute_names(::Response) = ModelAttributes(;
           parameters = :inverse_temperature, states = (), inputs = (), outputs = ());

julia> CognitiveModeling.default_parameters(::Response) = (; inverse_temperature = 1.0);

julia> struct PerceptionAndResponse <: AbstractCognitiveModel
           perception::Perception
           response::Response
       end

julia> CognitiveModeling.submodel_fields(::PerceptionAndResponse) = (:perception, :response);

julia> CognitiveModeling.attribute_names(::PerceptionAndResponse) = ModelAttributes(;
           parameters = :lapse_rate, states = (), inputs = :reward, outputs = :choice);

julia> model = PerceptionAndResponse(Perception(), Response());

julia> CognitiveModeling.get_attribute_names(model)
ModelAttributes
Parameters: lapse_rate, learning_rate, inverse_temperature
States: perception
Inputs: reward
Outputs: choice

julia> CognitiveModeling.get_attribute_names(model; with_default_parameters = false)
ModelAttributes
Parameters: lapse_rate, learning_rate
States: perception
Inputs: reward
Outputs: choice
```
"""
function get_attribute_names(model::AbstractSubmodel; with_default_parameters::Bool=true)
    return checked_attribute_names(model, Val(with_default_parameters))
end

"""
    get_parameter_names(model; with_default_parameters=true)

Return the names of the parameters of `model` and of its submodels, as a tuple, in the
order of the attributes and under the flat names that
[`CognitiveModeling.get_attribute_names`](@ref) gives them. With
`with_default_parameters = false`, the parameters with a default value in
[`default_parameters`](@ref) of the model or of its submodel are left out, which leaves
those that a fit needs priors or fixed values for. Not to be confused with
[`parameter_names`](@ref), which gives the names of the parameters that a parameter model
samples.

# Examples
```jldoctest
julia> struct Learner <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Learner) = ModelAttributes(;
           parameters = (:learning_rate, :inverse_temperature),
           states = (), inputs = (), outputs = ());

julia> CognitiveModeling.default_parameters(::Learner) = (; inverse_temperature = 1.0);

julia> CognitiveModeling.get_parameter_names(Learner())
(:learning_rate, :inverse_temperature)

julia> CognitiveModeling.get_parameter_names(Learner(); with_default_parameters = false)
(:learning_rate,)
```
"""
function get_parameter_names(model::AbstractSubmodel; with_default_parameters::Bool=true)
    return get_attribute_names(model; with_default_parameters).parameters
end

"""
    get_default_parameters(model)

Return the default values of the parameters of `model` and of its submodels, in a
`NamedTuple` under the flat names that [`CognitiveModeling.get_attribute_names`](@ref)
gives the parameters: the values that [`default_parameters`](@ref) gives for the model,
followed by those of each of its submodels. A parameter without a default value isn't in
it.

# Examples
```jldoctest
julia> struct Perception <: AbstractSubmodel end

julia> CognitiveModeling.attribute_names(::Perception) = ModelAttributes(;
           parameters = (:learning_rate, :initial_value),
           states = (), inputs = (), outputs = ());

julia> CognitiveModeling.default_parameters(::Perception) = (; initial_value = 0.5);

julia> struct PerceivesAndLapses <: AbstractCognitiveModel
           perception::Perception
       end

julia> CognitiveModeling.submodel_fields(::PerceivesAndLapses) = (:perception,);

julia> CognitiveModeling.attribute_names(::PerceivesAndLapses) = ModelAttributes(;
           parameters = :lapse_rate, states = (), inputs = (), outputs = ());

julia> CognitiveModeling.default_parameters(::PerceivesAndLapses) = (; lapse_rate = 0.0);

julia> CognitiveModeling.get_default_parameters(PerceivesAndLapses(Perception()))
(lapse_rate = 0.0, initial_value = 0.5)
```
"""
function get_default_parameters(model::AbstractSubmodel)
    check_submodels(model)
    check_default_parameter_names(model)
    return collected_default_parameters(model)
end

"""
    get_parameter_domains(model)

Return the [`Domain`](@ref)s of the parameters of `model` and of its submodels, in a
`NamedTuple` under the flat names that [`CognitiveModeling.get_attribute_names`](@ref)
gives the parameters: the domains that [`parameter_domains`](@ref) gives for the model,
followed by those of each of its submodels. A parameter without a domain isn't in it.

# Examples
```jldoctest
julia> struct Perception <: AbstractSubmodel end

julia> CognitiveModeling.attribute_names(::Perception) = ModelAttributes(;
           parameters = (:learning_rate, :initial_value),
           states = (), inputs = (), outputs = ());

julia> CognitiveModeling.parameter_domains(::Perception) = (;
           learning_rate = Domain(; lower = 0, upper = 1));

julia> struct PerceivesAndLapses <: AbstractCognitiveModel
           perception::Perception
       end

julia> CognitiveModeling.submodel_fields(::PerceivesAndLapses) = (:perception,);

julia> CognitiveModeling.attribute_names(::PerceivesAndLapses) = ModelAttributes(;
           parameters = :lapse_rate, states = (), inputs = (), outputs = ());

julia> CognitiveModeling.parameter_domains(::PerceivesAndLapses) = (;
           lapse_rate = Domain(; lower = 0, upper = 1));

julia> keys(CognitiveModeling.get_parameter_domains(PerceivesAndLapses(Perception())))
(:lapse_rate, :learning_rate)
```
"""
function get_parameter_domains(model::AbstractSubmodel)
    check_submodels(model)
    return collected_parameter_domains(model)
end

"""
    get_state_domains(model)

Return the [`Domain`](@ref)s of the states of `model` and of its submodels, in a
`NamedTuple` laid out as the state of the model is: the domains that
[`state_domains`](@ref) gives for the model's own states, under their names, followed by
those of each submodel that has any, under the submodel's name, in the same way down
through its submodels. A state without a domain isn't in it, and neither is a submodel
without any.

# Examples
```jldoctest
julia> struct Perception <: AbstractSubmodel end

julia> CognitiveModeling.attribute_names(::Perception) = ModelAttributes(;
           parameters = :learning_rate, states = :expected_reward, inputs = (), outputs = ());

julia> CognitiveModeling.state_domains(::Perception) = (;
           expected_reward = Domain(; lower = 0, upper = 1));

julia> struct PerceivesAndSwitches <: AbstractCognitiveModel
           perception::Perception
       end

julia> CognitiveModeling.submodel_fields(::PerceivesAndSwitches) = (:perception,);

julia> CognitiveModeling.attribute_names(::PerceivesAndSwitches) = ModelAttributes(;
           parameters = (), states = :strategy, inputs = (), outputs = ());

julia> CognitiveModeling.state_domains(::PerceivesAndSwitches) = (;
           strategy = Domain(; possible_values = (:explore, :exploit)));

julia> domains = CognitiveModeling.get_state_domains(PerceivesAndSwitches(Perception()));

julia> keys(domains)
(:strategy, :perception)

julia> keys(domains.perception)
(:expected_reward,)
```
"""
function get_state_domains(model::AbstractSubmodel)
    check_submodels(model)
    check_domain_names(model)
    return collected_state_domains(model)
end

"""
    discrete_parameter_names(model; with_default_parameters=true)

Return the names of the parameters of `model` and of its submodels that are discrete in
[`parameter_domains`](@ref), as a tuple, in the order of the attributes and under the flat
names that [`CognitiveModeling.get_attribute_names`](@ref) gives them. Every other
parameter is continuous, see [`CognitiveModeling.continuous_parameter_names`](@ref).
With `with_default_parameters = false`, the parameters with a default value in
[`default_parameters`](@ref) are left out. Useful for choosing how each parameter is
sampled, since a discrete parameter needs another kind of sampler than a continuous one.
"""
function discrete_parameter_names(
    model::AbstractSubmodel; with_default_parameters::Bool=true
)
    names = get_parameter_names(model; with_default_parameters)
    domains = collected_parameter_domains(model)
    return Tuple(
        name for
        name in names if haskey(domains, name) && is_discrete(getproperty(domains, name))
    )
end

"""
    continuous_parameter_names(model; with_default_parameters=true)

Return the names of the parameters of `model` and of its submodels that are continuous, as a
tuple, in the order of the attributes and under the flat names that
[`CognitiveModeling.get_attribute_names`](@ref) gives them: every parameter that isn't
discrete in [`parameter_domains`](@ref), also those without a domain. The others are in
[`CognitiveModeling.discrete_parameter_names`](@ref). With
`with_default_parameters = false`, the parameters with a default value in
[`default_parameters`](@ref) are left out. Useful for choosing how each parameter is
sampled, since a sampler which uses gradients can only sample the continuous ones.
"""
function continuous_parameter_names(
    model::AbstractSubmodel; with_default_parameters::Bool=true
)
    names = get_parameter_names(model; with_default_parameters)
    discrete_names = discrete_parameter_names(model)
    return Tuple(name for name in names if !(name in discrete_names))
end

### FUNCTION THAT USERS CALL TO CHECK A MODEL ###

"""
    check_model(model)

Check what can be checked of `model`, a cognitive model, an environment model or a submodel,
from the model alone, and throw an informative error when its parts don't fit each other:

- [`attribute_names`](@ref) must return a [`ModelAttributes`](@ref), whose names are each
  used once.
- Its submodels must be declared and named as [`CognitiveModeling.submodel_fields`](@ref)
  and [`CognitiveModeling.submodels`](@ref) describe.
- The domains of its parameters, its states, its inputs and its outputs, from
  [`parameter_domains`](@ref), [`state_domains`](@ref), [`input_domains`](@ref) and
  [`output_domains`](@ref), must be [`Domain`](@ref)s under names in its attributes.
- The default values of its parameters, from [`default_parameters`](@ref), must be under
  names of parameters in its attributes.

Its submodels are checked in the same way, and `nothing` is returned when everything fits.
What the methods of the model return for parameters and inputs is checked when the model
runs.

Every model is checked like this when it is first used: by [`InstantiatedModel`](@ref),
[`simulate_session`](@ref) and [`simulate_timestep`](@ref), and when a fitted session is
prepared, by [`SessionInfo`](@ref) and [`MultipleSessionsInfo`](@ref). A
[`ModelSelection`](@ref) is checked when it is made too, with its models. Useful right after
defining a model, to find a misspelled name before the model is used.

# Examples
```jldoctest
julia> struct Learner <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::Learner) = ModelAttributes(;
           parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice);

julia> CognitiveModeling.parameter_domains(::Learner) = (; learning_rate = Domain(; lower = 0, upper = 1));

julia> CognitiveModeling.check_model(Learner())

julia> struct MisspelledLearner <: AbstractCognitiveModel end

julia> CognitiveModeling.attribute_names(::MisspelledLearner) = ModelAttributes(;
           parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice);

julia> CognitiveModeling.default_parameters(::MisspelledLearner) = (; learning_rte = 0.1);

julia> CognitiveModeling.check_model(MisspelledLearner())
ERROR: ArgumentError: default_parameters of a cognitive model of type MisspelledLearner has values for (:learning_rte,), but the parameters in its attributes are (:learning_rate,).
```
"""
function check_model(model::AbstractSubmodel)
    check_submodels(model)
    check_domain_names(model)
    check_default_parameter_names(model)
    return nothing
end

### FUNCTIONS THAT USERS CALL TO BUNDLE AND FLATTEN THE PARAMETERS OF A MODEL ###

"""
    bundle_parameters(model::AbstractSubmodel, parameters::NamedTuple)

Return the parameters of `model` as the model itself reads them, in `context.parameters` of
[`timestep_model`](@ref) and of [`initialize_state`](@ref): its own parameters under their
names, and those of each submodel bundled in a `NamedTuple` under the submodel's name, in
the same way down through its submodels. `parameters` has every parameter of the model and
of its submodels in one flat `NamedTuple`, under the names that
[`CognitiveModeling.get_parameter_names`](@ref) gives, which is how a model is given its
parameters everywhere else. A model without submodels gets its parameters as they are given,
and a parameter that isn't given is an informative error.
[`CognitiveModeling.flatten_parameters`](@ref) turns them back.

Useful for calling a model's own functions by hand, such as `initialize_state` with an
[`InitializationContext`](@ref), with the parameters of an [`InstantiatedModel`](@ref) or of
a fit.

# Examples
```jldoctest
julia> struct Perception <: AbstractSubmodel end

julia> CognitiveModeling.attribute_names(::Perception) = ModelAttributes(;
           parameters = :learning_rate, states = (), inputs = (), outputs = ());

julia> struct PerceivesAndLapses <: AbstractCognitiveModel
           perception::Perception
       end

julia> CognitiveModeling.submodel_fields(::PerceivesAndLapses) = (:perception,);

julia> CognitiveModeling.attribute_names(::PerceivesAndLapses) = ModelAttributes(;
           parameters = :lapse_rate, states = (), inputs = (), outputs = ());

julia> model = PerceivesAndLapses(Perception());

julia> bundled = CognitiveModeling.bundle_parameters(
           model, (; lapse_rate = 0.1, learning_rate = 0.3)
       )
(lapse_rate = 0.1, perception = (learning_rate = 0.3,))

julia> CognitiveModeling.flatten_parameters(model, bundled)
(lapse_rate = 0.1, learning_rate = 0.3)
```
"""
function bundle_parameters(model::AbstractSubmodel, parameters::NamedTuple)
    return bundle_parameters(model_layout(model), parameters)
end

"""
    flatten_parameters(model::AbstractSubmodel, bundled::NamedTuple)

Return the parameters of `model` and of its submodels in one flat `NamedTuple`, under the
names that [`CognitiveModeling.get_parameter_names`](@ref) gives and in their order, from
`bundled`, the parameters as the model itself reads them, with those of each submodel in a
`NamedTuple` under the submodel's name, as [`CognitiveModeling.bundle_parameters`](@ref)
gives them. The two undo each other. Useful for giving parameters that were written in the
bundled form to a simulation or a fit, which take them flat.
"""
function flatten_parameters(model::AbstractSubmodel, bundled::NamedTuple)
    return flatten_parameters(model_layout(model), bundled)
end
