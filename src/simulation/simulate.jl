## Sampling outputs ##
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

## Starting a simulation ##
"""
    merge_default_parameters(model, parameters)

Return `parameters` with the values from [`default_parameters`](@ref) of `model`, a
cognitive model or an environment model, and of its submodels, under their flat names, for
the parameters it doesn't have, if they provide defaults for them. Used by
[`simulate_session`](@ref), [`simulate_timestep`](@ref), [`InstantiatedModel`](@ref) and
fitted sessions.
"""
function merge_default_parameters(model::AbstractTimestepModel, parameters)
    return merge(collected_default_parameters(model), parameters)
end

## Passing outputs between the model and the environment ##
"""
    check_names_fit(cognitive_model, environment, observation_map=nothing,
                    action_map=nothing)

Throw an informative error if `cognitive_model` and `environment` can't be simulated
together. Without a map, the outputs of each must be the inputs of the other in
[`attribute_names`](@ref): the observations the environment gives are the inputs in the
cognitive model's attributes, and the actions the cognitive model gives are the inputs in
the environment's attributes. With a [`NameMap`](@ref) for the observations or the actions,
the map must take names in the giver's attributes, and give exactly the names in the
receiver's attributes. Used by [`simulate_session`](@ref), [`simulate_session!`](@ref), and
[`SessionInfo`](@ref) for a session with an environment.
"""
function check_names_fit(
    cognitive_model::AbstractTimestepModel,
    environment::AbstractTimestepModel,
    observation_map=nothing,
    action_map=nothing,
)
    cognitive_attributes = check_type_attribute_names(
        attribute_names(cognitive_model), cognitive_model
    )
    environment_attributes = check_type_attribute_names(
        attribute_names(environment), environment
    )
    check_observation_names_fit(
        cognitive_model,
        environment,
        cognitive_attributes.inputs,
        environment_attributes.outputs,
        observation_map,
    )
    check_action_names_fit(
        cognitive_model,
        environment,
        cognitive_attributes.outputs,
        environment_attributes.inputs,
        action_map,
    )
    return nothing
end

"""
    check_observation_names_fit(cognitive_model, environment, cognitive_model_names,
                                environment_names, observation_map)
    check_action_names_fit(cognitive_model, environment, cognitive_model_names,
                           environment_names, action_map)

Throw an informative error if the observations `environment` gives, its outputs, don't fit
the inputs in the attributes of `cognitive_model`, or the actions `cognitive_model` gives,
its outputs, don't fit the inputs in the attributes of `environment`, as
[`check_names_fit`](@ref) describes, with or without a [`NameMap`](@ref). Used by
[`check_names_fit`](@ref).
"""
function check_observation_names_fit(
    cognitive_model, environment, cognitive_model_names, environment_names, ::Nothing
)
    if !same_names(cognitive_model_names, environment_names)
        throw(
            ArgumentError(
                "The attributes of $(describe_model(cognitive_model)) have the observations $cognitive_model_names as inputs, but $(describe_model(environment)) gives $environment_names. Without a map, the two must have the same observations in their attributes. A NameMap as observation_map can select and rename them.",
            ),
        )
    end
    return nothing
end

#Without a map, the actions the cognitive model gives must be the inputs in the environment's attributes. The method above is for the observations
function check_action_names_fit(
    cognitive_model, environment, cognitive_model_names, environment_names, ::Nothing
)
    if !same_names(cognitive_model_names, environment_names)
        throw(
            ArgumentError(
                "$(uppercasefirst(describe_model(cognitive_model))) gives the actions $cognitive_model_names, but the attributes of $(describe_model(environment)) have $environment_names as inputs. Without a map, the two must have the same actions in their attributes. A NameMap as action_map can select and rename them.",
            ),
        )
    end
    return nothing
end

#With a map, it must take observations the environment gives, and give exactly the inputs in the cognitive model's attributes
function check_observation_names_fit(
    cognitive_model,
    environment,
    cognitive_model_names,
    environment_names,
    ::NameMap{Tgiven,Treceived},
) where {Tgiven,Treceived}
    if !has_every_name(Tgiven, environment_names)
        throw(
            ArgumentError(
                "The observation_map takes the observations $Tgiven, but $(describe_model(environment)) gives $environment_names. A map can only take observations the environment gives.",
            ),
        )
    end
    if !same_names(Treceived, cognitive_model_names)
        throw(
            ArgumentError(
                "The observation_map gives the observations $Treceived, but the attributes of $(describe_model(cognitive_model)) have $cognitive_model_names as inputs. A map must give exactly the observations in the cognitive model's attributes.",
            ),
        )
    end
    return nothing
end

#With a map, it must take actions the cognitive model gives, and give exactly the inputs in the environment's attributes
function check_action_names_fit(
    cognitive_model,
    environment,
    cognitive_model_names,
    environment_names,
    ::NameMap{Tgiven,Treceived},
) where {Tgiven,Treceived}
    if !has_every_name(Tgiven, cognitive_model_names)
        throw(
            ArgumentError(
                "The action_map takes the actions $Tgiven, but $(describe_model(cognitive_model)) gives $cognitive_model_names. A map can only take actions the cognitive model gives.",
            ),
        )
    end
    if !same_names(Treceived, environment_names)
        throw(
            ArgumentError(
                "The action_map gives the actions $Treceived, but the attributes of $(describe_model(environment)) have $environment_names as inputs. A map must give exactly the actions in the environment's attributes.",
            ),
        )
    end
    return nothing
end

## The values of a timestep ##
"""
    size_of_timestep(timestep_sizes, t)

Return the size of timestep `t`. A vector has one size for each timestep, and anything else
is the size of all of them. Used on each timestep, by the simulation loop and by fitted
sessions.
"""
function size_of_timestep(timestep_sizes::AbstractVector, t)
    return timestep_sizes[t]
end

function size_of_timestep(timestep_size, t)
    return timestep_size
end

#Its own function, so that the compiler can split the call when an output can have two types, like an observation with an entry that is sometimes NoValue. What follows from an output, its values as the other model has them and the distributions to save, is made here from it, since the compiler would otherwise count their types as if they could differ from those of the output
"""
    collect_timestep_values(environment_output, cognitive_output, environment_observation,
                            action, observation_map, action_map, cognitive_model,
                            environment, save_cognitive_trajectories,
                            save_environment_trajectories)

Collect the values of a timestep in a `NamedTuple`: the state and the action of the
cognitive model, and under `environment` the state and the observation of the environment,
which the next timestep starts from, whether the parameters of both models are valid, under
`parameters_valid`, whether those of each are, under `parameters_valid_of_each_model`, from
[`parameters_valid_of_each_model`](@ref), and under `saved` what
`save_cognitive_trajectories` and `save_environment_trajectories` select, as
[`map_saved`](@ref) arranges them.

Each side has the values in its own names: `environment_observation` is the observation as
the environment gave it, which the cognitive model receives as `observation_map` passes it
on, and `action` is the action as the cognitive model gave it, which the environment
receives as `action_map` passes it on. The two differ when a [`NameMap`](@ref) selects or
renames them. Used by [`simulate_timestep_both_models`](@ref).
"""
function collect_timestep_values(
    environment_output,
    cognitive_output,
    environment_observation,
    action,
    observation_map,
    action_map,
    cognitive_model,
    environment,
    save_cognitive_trajectories,
    save_environment_trajectories,
)
    #Whether the parameters of both models are valid on this timestep
    parameters_valid = combine_parameters_valid(
        cognitive_output.parameters_valid, environment_output.parameters_valid
    )

    return (;
        state=cognitive_output.new_state,
        action,
        environment=environment_values(
            environment_output.new_state, environment_observation
        ),
        parameters_valid,
        parameters_valid_of_each_model=parameters_valid_of_each_model(
            parameters_valid, cognitive_output, environment_output
        ),
        saved=(;
            states=select_state_to_save(
                cognitive_model,
                cognitive_output.new_state,
                state_selection(save_cognitive_trajectories),
            ),
            observations=select_names(
                map_names(environment_observation, observation_map),
                input_selection(save_cognitive_trajectories),
            ),
            actions=select_names(action, output_selection(save_cognitive_trajectories)),
            action_distributions=select_names(
                distributions_of_outputs(cognitive_output, action),
                output_distribution_selection(save_cognitive_trajectories),
            ),
            environment=(;
                states=select_state_to_save(
                    environment,
                    environment_output.new_state,
                    state_selection(save_environment_trajectories),
                ),
                observations=select_names(
                    environment_observation, output_selection(save_environment_trajectories)
                ),
                actions=select_names(
                    map_names(action, action_map),
                    input_selection(save_environment_trajectories),
                ),
                observation_distributions=select_names(
                    distributions_of_outputs(environment_output, environment_observation),
                    output_distribution_selection(save_environment_trajectories),
                ),
            ),
        ),
    )
end

"""
    parameters_valid_of_each_model(parameters_valid, cognitive_output, environment_output)

Return whether the parameters of each model stayed valid on a timestep, for its record from
[`record_of_timestep`](@ref): the cognitive model's under `cognitive_model` and the
environment's under `environment`. `parameters_valid` is the flag of both models together,
and with [`ValidByDefault`](@ref), when no timestep can turn invalid, `nothing` is returned
instead, so that no record is made. Used by [`collect_timestep_values`](@ref).
"""
parameters_valid_of_each_model(::ValidByDefault, _, _) = nothing
function parameters_valid_of_each_model(
    parameters_valid, cognitive_output, environment_output
)
    return (;
        cognitive_model=parameters_are_valid(cognitive_output.parameters_valid),
        environment=parameters_are_valid(environment_output.parameters_valid),
    )
end

#Only the number of the timestep and the flags of the models are kept. What a model gave on a timestep that turned invalid isn't: it can be anything, and the states from before the first timestep can have other types than later ones, such as the selected model of a selection per timestep
"""
    record_of_timestep(parameters_valid_of_each_model, t)

Return what a simulation returns as `last_timestep` for timestep `t`: its number, under
`timestep`, and whether the parameters of each model stayed valid on it, from what
[`parameters_valid_of_each_model`](@ref) gave for the timestep, with the cognitive model's
under `parameters_valid` and the environment's under `environment`. When no timestep can
turn invalid, which it says with `nothing`, `nothing` is returned instead. Used by the
simulation loops when a simulation ends.
"""
record_of_timestep(::Nothing, t) = nothing
function record_of_timestep(parameters_valid_of_each_model::NamedTuple, t)
    return (;
        timestep=t,
        parameters_valid=parameters_valid_of_each_model.cognitive_model,
        environment=(; parameters_valid=parameters_valid_of_each_model.environment),
    )
end

"""
    kept_values(keeps_last_values::Val, timestep_values)

Return `timestep_values`, the values of the last timestep that was kept, when
`keeps_last_values` is `Val(true)`, for [`simulate_session!`](@ref), which continues from
them, and `nothing` otherwise, for [`simulate_session`](@ref), which doesn't. Used by the
simulation loops.
"""
kept_values(::Val{true}, timestep_values) = timestep_values
kept_values(::Val{false}, timestep_values) = nothing

#A call of its own, so that an observation which can have two types, like one with an entry that is sometimes NoValue, gives one of two NamedTuples with concrete fields, as the call is split by type
"""
    environment_values(state, observation)

Return the values of a timestep that the environment continues from, its state and its
observation, in a `NamedTuple`. Used by [`collect_timestep_values`](@ref).
"""
environment_values(state, observation) = (; state, observation)

"""
    collect_initial_timestep_values(save_initial_timestep::Val,
                                    previous_timestep_values, cognitive_model,
                                    environment, observation_map, action_map,
                                    save_cognitive_trajectories,
                                    save_environment_trajectories)

Return what is saved from before the first timestep, the initial timestep, arranged as the
`saved` values of [`collect_timestep_values`](@ref), or `nothing` when
`save_initial_timestep` is `Val(false)`.

The observation and the action are the previous ones, as each side receives them, the
output distributions are [`NoInitialValue`](@ref) for every output, since none was
given yet, and the states are the states before the first timestep. They must be saved
before the first timestep is simulated, since it can change a state in place. Used by
[`simulate_session`](@ref).
"""
function collect_initial_timestep_values(
    ::Val{false},
    previous_timestep_values,
    cognitive_model,
    environment,
    observation_map,
    action_map,
    save_cognitive_trajectories,
    save_environment_trajectories,
)
    return nothing
end

function collect_initial_timestep_values(
    ::Val{true},
    previous_timestep_values,
    cognitive_model,
    environment,
    observation_map,
    action_map,
    save_cognitive_trajectories,
    save_environment_trajectories,
)
    return (;
        states=select_state_to_save(
            cognitive_model,
            previous_timestep_values.state,
            state_selection(save_cognitive_trajectories),
        ),
        observations=select_names(
            map_names(previous_timestep_values.environment.observation, observation_map),
            input_selection(save_cognitive_trajectories),
        ),
        actions=select_names(
            previous_timestep_values.action, output_selection(save_cognitive_trajectories)
        ),
        action_distributions=select_names(
            output_before_first_timestep(cognitive_model),
            output_distribution_selection(save_cognitive_trajectories),
        ),
        environment=(;
            states=select_state_to_save(
                environment,
                previous_timestep_values.environment.state,
                state_selection(save_environment_trajectories),
            ),
            observations=select_names(
                previous_timestep_values.environment.observation,
                output_selection(save_environment_trajectories),
            ),
            actions=select_names(
                map_names(previous_timestep_values.action, action_map),
                input_selection(save_environment_trajectories),
            ),
            observation_distributions=select_names(
                output_before_first_timestep(environment),
                output_distribution_selection(save_environment_trajectories),
            ),
        ),
    )
end

## Storing what is saved ##
#The function and the number of NamedTuples are type parameters, since Julia doesn't specialize on varargs which are only passed on, and boxes them otherwise
#Always inlined, since Enzyme can't prove the types of the vectors it creates otherwise, and throws an EnzymeNoTypeError
"""
    map_saved(f, saved...)

Apply `f` to each kind of saved value in `saved`, and return the results arranged in the
same way: the cognitive model's `states`, `observations`, `actions` and
`action_distributions`, and under `environment` the environment's `states`, `observations`,
`actions` and `observation_distributions`, as [`simulate_session`](@ref) returns them. What
a fitted session without an environment saves has no `environment`, and is arranged without
one. With several, `f` takes the values of the same kind from each. Used to create, fill and
shorten the vectors of the storage of a simulation and of a fitted session.
"""
@inline function map_saved(f::F, saved::Vararg{NamedTuple,N}) where {F,N}

    #Whether there is an environment is read from the names, which are in the types
    if haskey(first(saved), :environment)
        environments = map(each -> each.environment, saved)
        return (;
            states=f(map(each -> each.states, saved)...),
            observations=f(map(each -> each.observations, saved)...),
            actions=f(map(each -> each.actions, saved)...),
            action_distributions=f(map(each -> each.action_distributions, saved)...),
            environment=(;
                states=f(map(each -> each.states, environments)...),
                observations=f(map(each -> each.observations, environments)...),
                actions=f(map(each -> each.actions, environments)...),
                observation_distributions=f(
                    map(each -> each.observation_distributions, environments)...
                ),
            ),
        )
    end
    return (;
        states=f(map(each -> each.states, saved)...),
        observations=f(map(each -> each.observations, saved)...),
        actions=f(map(each -> each.actions, saved)...),
        action_distributions=f(map(each -> each.action_distributions, saved)...),
    )
end

"""
    initialize_all_storage(saved, n_steps)

Create the vectors for saving `n_steps` timesteps, arranged as [`map_saved`](@ref) arranges
them, and typed by `saved`, what the first timestep saved. Used by
[`simulate_all_timesteps`](@ref) and by fitted sessions.
"""
function initialize_all_storage(saved, n_steps)
    return map_saved(value -> initialize_storage(value, n_steps), saved)
end

"""
    store_timestep_values!(storage, saved, t)

Store `saved`, what timestep `t` saved, as element `t` of each vector in `storage`, with
[`store_value!`](@ref), and return the vectors arranged in the same way, in which a vector
is wider when a value didn't fit it. Used by [`simulate_remaining_timesteps`](@ref),
[`simulate_remaining_timesteps_masked`](@ref) and fitted sessions.
"""
function store_timestep_values!(storage, saved, t)
    return map_saved((vector, value) -> store_value!(vector, value, t), storage, saved)
end

#Its own function, which isn't inlined, so that it is compiled for the types of what was saved, also when the compiler can't tell them where it is called. Inlined into such a simulation, it gave Enzyme.jl's forward mode a wrong gradient, with no error
"""
    saved_trajectories(storage, timestep_sizes, initial_timestep, parameters_valid,
                       n_timesteps, last_timestep,
                       submodel_states=(; cognitive_model=(;), environment=(;)))

Return the [`SessionTrajectories`](@ref) of a simulation or of a fitted session: the vectors
in `storage`, with the cognitive model's under `states`, `observations`, `actions` and
`action_distributions` and the environment's under `environment`, and then the other
arguments as given, `initial_timestep` with what was saved from before the first timestep,
or `nothing`, and with which states hold the state of a submodel, from
[`submodel_states_of`](@ref), for models with submodels. The `storage` of a fitted session
without an environment has no `environment`, and its trajectories have
[`NoEnvironment`](@ref) there. Used by [`simulate_session`](@ref),
[`simulate_session!`](@ref) and fitted sessions.
"""
@noinline function saved_trajectories(
    storage::NamedTuple,
    timestep_sizes,
    initial_timestep,
    parameters_valid,
    n_timesteps,
    last_timestep,
    submodel_states=(; cognitive_model=(;), environment=(;)),
)
    return SessionTrajectories(
        storage.states,
        storage.observations,
        storage.actions,
        storage.action_distributions,
        environment_trajectories(storage),
        timestep_sizes,
        initial_timestep,
        parameters_valid,
        n_timesteps,
        last_timestep,
        submodel_states,
    )
end

"""
    environment_trajectories(storage)

Return the trajectories of the environment in `storage`, the vectors with what a session
saved, as [`map_saved`](@ref) arranges them, and [`NoEnvironment`](@ref) when it has none,
as that of a fitted session without an environment. Used by [`saved_trajectories`](@ref).
"""
function environment_trajectories(storage::NamedTuple)

    #Whether there is an environment is read from the names, which are in the type
    return haskey(storage, :environment) ? storage.environment : NoEnvironment()
end

#A function of its own, called only when a simulation stops for invalid parameters, since a warning holds a try block, which Mooncake.jl can't differentiate
"""
    warn_of_invalid_parameters(last_timestep, cognitive_model, environment)

Warn that the parameters of `cognitive_model`, of `environment` or of both turned invalid on
the timestep in `last_timestep`, from [`record_of_timestep`](@ref), so that the simulation
stopped before it. Used by [`simulate_session`](@ref) and
[`simulate_session!`](@ref), unless they are told not to warn.
"""
@noinline function warn_of_invalid_parameters(last_timestep, cognitive_model, environment)
    models = String[]
    last_timestep.parameters_valid || push!(models, describe_model(cognitive_model))
    last_timestep.environment.parameters_valid || push!(models, describe_model(environment))
    t = last_timestep.timestep
    @warn "$(uppercasefirst(join(models, " and "))) set parameters_valid to false on timestep $t, so the simulation stopped after timestep $(t - 1). simulate_timestep shows what a model gives on a single timestep."
    return nothing
end

## Simulating timesteps ##
#Always inlined, because a call here makes the loop several times slower
"""
    simulate_timestep_both_models(::EnvironmentStarts, cognitive_model, environment,
                         cognitive_parameters, environment_parameters,
                         save_cognitive_trajectories, save_environment_trajectories,
                         observation_map, action_map, rng, timestep_size, previous)

Simulate a timestep where the environment moves first, starting from `previous`, the values
of the timestep before, and return its values, from [`collect_timestep_values`](@ref). Used
by [`simulate_all_timesteps`](@ref) and [`simulate_remaining_timesteps`](@ref).
"""
@inline function simulate_timestep_both_models(
    ::EnvironmentStarts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_size,
    previous,
)

    #The environment receives the previous action as action_map passes it on
    previous_environment_action = map_names(previous.action, action_map)

    #Update the environment
    environment_output = check_model_output(
        @inline(
            timestep_model(
                environment,
                ModelContext(
                    previous_environment_action,
                    previous.environment.state,
                    previous.environment.observation,
                    environment_parameters,
                    timestep_size,
                    rng,
                    EnvironmentStarts(),
                ),
            )
        ),
        environment,
    )

    #Sample observation
    environment_observation = sample_output(rng, environment_output)

    #The cognitive model receives the observation as observation_map passes it on
    observation = map_names(environment_observation, observation_map)

    #Update the cognitive model
    cognitive_output = check_model_output(
        @inline(
            timestep_model(
                cognitive_model,
                ModelContext(
                    observation,
                    previous.state,
                    previous.action,
                    cognitive_parameters,
                    timestep_size,
                    rng,
                    EnvironmentStarts(),
                ),
            )
        ),
        cognitive_model,
    )

    #Sample action
    action = sample_output(rng, cognitive_output)

    return collect_timestep_values(
        environment_output,
        cognitive_output,
        environment_observation,
        action,
        observation_map,
        action_map,
        cognitive_model,
        environment,
        save_cognitive_trajectories,
        save_environment_trajectories,
    )
end

#Always inlined, because a call here makes the loop several times slower
"""
    simulate_timestep_both_models(::AgentStarts, cognitive_model, environment,
                         cognitive_parameters, environment_parameters,
                         save_cognitive_trajectories, save_environment_trajectories,
                         observation_map, action_map, rng, timestep_size, previous)

Simulate a timestep where the agent moves first, starting from `previous`, the values of the
timestep before, and return its values, from [`collect_timestep_values`](@ref). Used by
[`simulate_all_timesteps`](@ref) and [`simulate_remaining_timesteps`](@ref).
"""
@inline function simulate_timestep_both_models(
    ::AgentStarts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_size,
    previous,
)

    #The cognitive model receives the previous observation as observation_map passes it on
    previous_observation = map_names(previous.environment.observation, observation_map)

    #Update the cognitive model
    cognitive_output = check_model_output(
        @inline(
            timestep_model(
                cognitive_model,
                ModelContext(
                    previous_observation,
                    previous.state,
                    previous.action,
                    cognitive_parameters,
                    timestep_size,
                    rng,
                    AgentStarts(),
                ),
            )
        ),
        cognitive_model,
    )

    #Sample action
    action = sample_output(rng, cognitive_output)

    #The environment receives the action as action_map passes it on
    environment_action = map_names(action, action_map)

    #Update the environment
    environment_output = check_model_output(
        @inline(
            timestep_model(
                environment,
                ModelContext(
                    environment_action,
                    previous.environment.state,
                    previous.environment.observation,
                    environment_parameters,
                    timestep_size,
                    rng,
                    AgentStarts(),
                ),
            )
        ),
        environment,
    )

    #Sample observation
    environment_observation = sample_output(rng, environment_output)

    return collect_timestep_values(
        environment_output,
        cognitive_output,
        environment_observation,
        action,
        observation_map,
        action_map,
        cognitive_model,
        environment,
        save_cognitive_trajectories,
        save_environment_trajectories,
    )
end

"""
    check_stopping_criterion_not_met(model, state, parameters)

Throw an informative error if [`stopping_criterion`](@ref) of `model` is already met with
`state` and `parameters`, before the first timestep, since no timestep can then run, and
return `false` otherwise. A criterion that must be masked, as [`must_be_masked`](@ref) says,
such as a traced `Bool` of a compiler like Reactant.jl, can't be checked, and is returned
instead, for the masking of the simulation or the session. Used for each model by
[`simulate_all_timesteps`](@ref), and by fitted sessions, where there is nothing to check
for an environment a session doesn't have.
"""
function check_stopping_criterion_not_met(model, state, parameters)
    criterion_met = stopping_criterion_is_met(stopping_criterion(model, state, parameters))
    must_be_masked(criterion_met) && return criterion_met
    if criterion_met
        throw(
            ArgumentError(
                "The stopping criterion of $(describe_model(model)) is already met before the first timestep, so no timestep can run. An InstantiatedModel whose stopping criterion is met starts again after reset!, and a fitted session needs parameters, and priors, under which it isn't met before the first timestep.",
            ),
        )
    end
    return false
end

#Its own function, which isn't inlined, so that it is compiled for the types that the vectors have when the simulation ends. Inside the loop over the timesteps a vector of saved values can be one of two types, where Enzyme.jl's forward mode with runtime activity threw an IllegalTypeAnalysisException on the resize!
"""
    shorten_saved_vectors!(storage, n_timesteps)

Shorten each vector in `storage`, the vectors with what a simulation saved, to its first
`n_timesteps` elements. Used by [`simulation_if_stopped_before_timestep`](@ref).
"""
@noinline function shorten_saved_vectors!(storage, n_timesteps)
    map_saved(vector -> resize!(vector, n_timesteps), storage)
    return nothing
end

#Ends the simulation when a stopping criterion is met after a timestep, and is inlined, since a call on every timestep makes the loop slower
"""
    simulation_if_stopped_before_timestep(timestep_values, t, storage, keeps_last_values,
                                          who_starts, cognitive_model, environment,
                                          cognitive_parameters, environment_parameters,
                                          save_cognitive_trajectories,
                                          save_environment_trajectories, observation_map,
                                          action_map, rng, timestep_sizes, n_steps)

Return what [`simulate_remaining_timesteps`](@ref) returns when the
[`stopping_criterion`](@ref) of either model is met after timestep `t - 1`, whose values are
`timestep_values`, so that the simulation ends before timestep `t`, and `nothing` when it
goes on. The simulation keeps the timesteps before `t`, and its last record is that of
timestep `t - 1`. A criterion that must be masked, as [`must_be_masked`](@ref) says,
continues the simulation with [`simulate_remaining_timesteps_masked`](@ref) from timestep
`t` instead. Used by `simulate_remaining_timesteps`.
"""
@inline function simulation_if_stopped_before_timestep(
    timestep_values,
    t,
    storage,
    keeps_last_values,
    who_starts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_sizes,
    n_steps,
)
    #Whether the stopping criterion of either model is met after the timestep. Without a criterion in either model, nothing is checked
    criterion_met = stopping_criterion_is_met(
        stopping_criterion_of_either_model(
            cognitive_model,
            environment,
            timestep_values,
            cognitive_parameters,
            environment_parameters,
        ),
    )

    #A criterion that must be masked can't be branched on, so the remaining timesteps are masked
    if must_be_masked(criterion_met)
        return simulate_remaining_timesteps_masked(
            storage,
            masking_before_timestep(timestep_values, t),
            t,
            who_starts,
            cognitive_model,
            environment,
            cognitive_parameters,
            environment_parameters,
            save_cognitive_trajectories,
            save_environment_trajectories,
            observation_map,
            action_map,
            rng,
            timestep_sizes,
            n_steps,
        )
    end

    #A criterion that is met ends the simulation, which keeps only the timesteps that were simulated
    if criterion_met
        shorten_saved_vectors!(storage, t - 1)
        return (;
            storage,
            last_kept_values=kept_values(keeps_last_values, timestep_values),
            n_timesteps=t - 1,
            parameters_valid=true,
            last_record=record_of_timestep(
                timestep_values.parameters_valid_of_each_model, t - 1
            ),
            masked=Val(false),
        )
    end
    return nothing
end

#Its own function, so that it is compiled for the types of the values of the first timestep
"""
    simulate_remaining_timesteps(storage, timestep_values, who_starts, cognitive_model,
                                 environment, cognitive_parameters, environment_parameters,
                                 save_cognitive_trajectories, save_environment_trajectories,
                                 observation_map, action_map, rng, timestep_sizes, n_steps,
                                 keeps_last_values::Val)

Simulate the timesteps after the first, whose values are `timestep_values`, and return what
[`simulate_all_timesteps`](@ref) returns. The simulation stops before `n_steps` timesteps if
[`stopping_criterion`](@ref) of either model is met after a timestep, as
[`simulation_if_stopped_before_timestep`](@ref) checks. It also stops when the parameters of
either model turn invalid on a timestep, which is left out. From the first timestep whose
stopping criterion or `parameters_valid` must be masked, as [`flag_must_be_masked`](@ref)
says, the simulation continues with [`simulate_remaining_timesteps_masked`](@ref) instead.
The record of the last timestep that was simulated comes from [`record_of_timestep`](@ref)
when the simulation ends. Used by [`simulate_all_timesteps`](@ref).
"""
function simulate_remaining_timesteps(
    storage,
    timestep_values,
    who_starts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_sizes,
    n_steps,
    keeps_last_values::Val,
)

    #A simulation of one timestep ends after it, with the record of that timestep
    if n_steps == 1
        return (;
            storage,
            last_kept_values=kept_values(keeps_last_values, timestep_values),
            n_timesteps=1,
            parameters_valid=true,
            last_record=record_of_timestep(
                timestep_values.parameters_valid_of_each_model, 1
            ),
            masked=Val(false),
        )
    end

    #Stop before the second timestep if the stopping criterion of either model is met after the first
    stopped_simulation = simulation_if_stopped_before_timestep(
        timestep_values,
        2,
        storage,
        keeps_last_values,
        who_starts,
        cognitive_model,
        environment,
        cognitive_parameters,
        environment_parameters,
        save_cognitive_trajectories,
        save_environment_trajectories,
        observation_map,
        action_map,
        rng,
        timestep_sizes,
        n_steps,
    )
    stopped_simulation === nothing || return stopped_simulation

    #Loop through timesteps
    for t in 2:n_steps

        #The values to continue from if this timestep turns invalid, for a caller that continues, and for masking from this timestep
        values_before = kept_values(keeps_last_values, timestep_values)
        previous_timestep_values = timestep_values

        #Simulate the timestep, starting from the values of the one before
        timestep_values = simulate_timestep_both_models(
            who_starts,
            cognitive_model,
            environment,
            cognitive_parameters,
            environment_parameters,
            save_cognitive_trajectories,
            save_environment_trajectories,
            observation_map,
            action_map,
            rng,
            size_of_timestep(timestep_sizes, t),
            previous_timestep_values,
        )

        #A flag that must be masked can't be branched on, so this timestep is counted as the masking loop counts it, which masks the remaining ones
        if flag_must_be_masked(timestep_values.parameters_valid)
            return simulate_remaining_timesteps_masked(
                store_timestep_values!(storage, timestep_values.saved, t),
                masking_after_timestep(
                    previous_timestep_values,
                    timestep_values,
                    t,
                    selected_model_of_either_had_stopped(
                        cognitive_model,
                        environment,
                        previous_timestep_values,
                        timestep_values,
                        cognitive_parameters,
                        environment_parameters,
                    ),
                ),
                t + 1,
                who_starts,
                cognitive_model,
                environment,
                cognitive_parameters,
                environment_parameters,
                save_cognitive_trajectories,
                save_environment_trajectories,
                observation_map,
                action_map,
                rng,
                timestep_sizes,
                n_steps,
            )
        end

        #Stop if the parameters of either model turned invalid, and leave this timestep out. When the model that either model selected had stopped before the timestep, the simulation ends as when a stopping criterion is met, and the parameters count as valid
        if !parameters_are_valid(timestep_values.parameters_valid)
            map_saved(vector -> resize!(vector, t - 1), storage)
            return (;
                storage,
                last_kept_values=values_before,
                n_timesteps=t - 1,
                parameters_valid=selected_model_of_either_had_stopped(
                    cognitive_model,
                    environment,
                    previous_timestep_values,
                    timestep_values,
                    cognitive_parameters,
                    environment_parameters,
                ),
                last_record=record_of_timestep(
                    timestep_values.parameters_valid_of_each_model, t
                ),
                masked=Val(false),
            )
        end

        #Store what the timestep saved
        storage = store_timestep_values!(storage, timestep_values.saved, t)

        #Stop before the next timestep if the stopping criterion of either model is met after this one
        if t < n_steps
            stopped_simulation = simulation_if_stopped_before_timestep(
                timestep_values,
                t + 1,
                storage,
                keeps_last_values,
                who_starts,
                cognitive_model,
                environment,
                cognitive_parameters,
                environment_parameters,
                save_cognitive_trajectories,
                save_environment_trajectories,
                observation_map,
                action_map,
                rng,
                timestep_sizes,
                n_steps,
            )
            stopped_simulation === nothing || return stopped_simulation
        end
    end

    #Return what was stored, and the values of the last timestep for continuing from
    return (;
        storage,
        last_kept_values=kept_values(keeps_last_values, timestep_values),
        n_timesteps=n_steps,
        parameters_valid=true,
        last_record=record_of_timestep(
            timestep_values.parameters_valid_of_each_model, n_steps
        ),
        masked=Val(false),
    )
end

"""
    simulate_all_timesteps(previous_timestep_values, who_starts, cognitive_model,
                           environment, cognitive_parameters, environment_parameters,
                           save_cognitive_trajectories, save_environment_trajectories,
                           observation_map, action_map, rng, timestep_sizes, n_steps,
                           keeps_last_values::Val=Val(true))

Simulate up to `n_steps` timesteps starting from `previous_timestep_values`, and return in a
`NamedTuple` the vectors with what the simulated timesteps saved, under `storage`, the
values of the last timestep that was kept, under `last_kept_values`, the number of timesteps
that were kept, under `n_timesteps`, whether the parameters of both models stayed valid,
under `parameters_valid`, under `last_record` the record of the last timestep that was
simulated, from [`record_of_timestep`](@ref) with the timestep's number, and under `masked`
whether the simulation was masked, as `Val(true)` or `Val(false)`. The simulation stops
before `n_steps` timesteps if [`stopping_criterion`](@ref) of either model is met, and none
can be simulated if it is met already, which [`check_stopping_criterion_not_met`](@ref)
makes an error. The simulation also stops when the parameters of either model turn invalid,
and that timestep is left out, so that it is the last one simulated but not the last one
kept. When the model that either model selected on that timestep had stopped before it, as
[`selected_model_of_either_had_stopped`](@ref) says, the parameters count as valid. The
vectors start with the first timestep: what is saved from before it, the initial timestep,
is collected by the caller, with [`collect_initial_timestep_values`](@ref), before the first
timestep is simulated, since a timestep can change a state in place.

A flag that must be masked, as [`flag_must_be_masked`](@ref) says, such as a traced Bool of
a compiler like Reactant.jl, can't be branched on. From the first timestep with such a
`parameters_valid` or stopping criterion, the simulation is masked instead of stopped, with
[`simulate_remaining_timesteps_masked`](@ref): every timestep is simulated and stored, and
`n_timesteps`, `parameters_valid` and `last_record` say where the simulation ended, while
`last_kept_values` is `nothing`. A stopping criterion that must be masked and is met before
the first timestep isn't an error, but leaves no timestep kept.

`previous_timestep_values` and the last values kept are those of a timestep: the state and
the action of the cognitive model, and under `environment` the state and the observation of
the environment, each in its own names. When no timestep was kept, the last values kept are
those of the first timestep, which turned invalid. The vectors are arranged as
[`map_saved`](@ref) arranges them, with what `save_cognitive_trajectories` and
`save_environment_trajectories` select.

[`simulate_session!`](@ref) continues from the values of the last timestep instead of from
what was saved, because what is saved of a state can be a selection or a copy of it, and
because the next simulation can change a state in place. Used by [`simulate_session`](@ref)
and [`simulate_session!`](@ref).
"""
function simulate_all_timesteps(
    previous_timestep_values,
    who_starts,
    cognitive_model,
    environment,
    cognitive_parameters,
    environment_parameters,
    save_cognitive_trajectories,
    save_environment_trajectories,
    observation_map,
    action_map,
    rng,
    timestep_sizes,
    n_steps,
    keeps_last_values::Val=Val(true),
)

    #The first timestep sets the types of the storage, so there must be at least one
    n_steps >= 1 || throw(ArgumentError("n_steps must be at least 1, but it is $n_steps."))

    #A vector of timestep sizes must have one size for each timestep
    if timestep_sizes isa AbstractVector && length(timestep_sizes) != n_steps
        throw(
            DimensionMismatch(
                "timestep_sizes must have one size for each timestep, but it has $(length(timestep_sizes)) sizes and n_steps is $n_steps.",
            ),
        )
    end

    #No timestep can be simulated when the stopping criterion of either model is met already. A criterion that must be masked can't be checked, and ends a masked simulation before its first timestep instead
    stopped_before_first =
        check_stopping_criterion_not_met(
            environment, previous_timestep_values.environment.state, environment_parameters
        ) | check_stopping_criterion_not_met(
            cognitive_model, previous_timestep_values.state, cognitive_parameters
        )

    #Simulate the first timestep outside the loop, since its inputs can have other types than all the rest
    timestep_values = simulate_timestep_both_models(
        who_starts,
        cognitive_model,
        environment,
        cognitive_parameters,
        environment_parameters,
        save_cognitive_trajectories,
        save_environment_trajectories,
        observation_map,
        action_map,
        rng,
        size_of_timestep(timestep_sizes, 1),
        previous_timestep_values,
    )

    #Initialize storage for the trajectories that are saved, which start with the first timestep
    storage = initialize_all_storage(timestep_values.saved, n_steps)

    #Nothing can branch on a flag that a compiler traces, so the remaining timesteps are masked when the flag of the first timestep or the stopping criterion before it must be masked
    if flag_must_be_masked(timestep_values.parameters_valid) |
        must_be_masked(stopped_before_first)
        return simulate_remaining_timesteps_masked(
            storage,
            masking_after_first_timestep(
                timestep_values,
                stopped_before_first,
                selected_model_of_either_had_stopped(
                    cognitive_model,
                    environment,
                    previous_timestep_values,
                    timestep_values,
                    cognitive_parameters,
                    environment_parameters,
                ),
            ),
            2,
            who_starts,
            cognitive_model,
            environment,
            cognitive_parameters,
            environment_parameters,
            save_cognitive_trajectories,
            save_environment_trajectories,
            observation_map,
            action_map,
            rng,
            timestep_sizes,
            n_steps,
        )
    end

    #Stop if the parameters of either model turned invalid on the first timestep, which is left out. The storage still gets the types of its values. When the model that either model selected had stopped before the timestep, the simulation ends as when a stopping criterion is met, and the parameters count as valid
    if !parameters_are_valid(timestep_values.parameters_valid)
        map_saved(vector -> resize!(vector, 0), storage)
        return (;
            storage,
            last_kept_values=kept_values(keeps_last_values, timestep_values),
            n_timesteps=0,
            parameters_valid=selected_model_of_either_had_stopped(
                cognitive_model,
                environment,
                previous_timestep_values,
                timestep_values,
                cognitive_parameters,
                environment_parameters,
            ),
            last_record=record_of_timestep(
                timestep_values.parameters_valid_of_each_model, 1
            ),
            masked=Val(false),
        )
    end

    #Simulate the remaining timesteps
    return simulate_remaining_timesteps(
        storage,
        timestep_values,
        who_starts,
        cognitive_model,
        environment,
        cognitive_parameters,
        environment_parameters,
        save_cognitive_trajectories,
        save_environment_trajectories,
        observation_map,
        action_map,
        rng,
        timestep_sizes,
        n_steps,
        keeps_last_values,
    )
end

## Simulating a cognitive model with an environment ##
"""
    simulate_session(cognitive_model, environment; <keyword arguments>)

Simulate `cognitive_model` interacting with `environment`, and return the trajectories that
were saved, which are what changed over the timesteps, in a [`SessionTrajectories`](@ref):
`states`, `observations`, `actions` and `action_distributions` of the cognitive model,
`environment` with the `states`, `observations`, `actions` and `observation_distributions`
of the environment, and `timestep_sizes`. Each is a vector with one element for each
timestep, so that element `t` is timestep `t`. After them come `initial_timestep`, what was
saved from before the first timestep, `parameters_valid`, whether the parameters of both
models stayed valid, `n_timesteps`, the number of timesteps in the trajectories, and
`last_timestep`, the number of the last timestep that was simulated and whether the
parameters of each model stayed valid on it, for models that can set `parameters_valid`, and
`nothing` for others.

Each element is what happened on that timestep, and the states are those after it. The
observations are those the cognitive model received, and the actions those it gave, and
under `environment` the observations are those the environment gave and the actions those it
received, which differ from the cognitive model's when a [`NameMap`](@ref) selects or
renames them. The action distributions are what the cognitive model gave its actions to be
sampled from, and the observation distributions what the environment gave its observations
to be sampled from. The initial timestep, timestep 0, has one value of each kind, under the
same names: the states before the first timestep, the previous observation and action, which
are [`NoInitialValue`](@ref) unless others are given, and `NoInitialValue()` for
every distribution. [`with_initial_timestep`](@ref) puts it in front of the vectors, so that
element `t + 1` is timestep `t`, as for a plot that starts at timestep 0.

`save_cognitive_trajectories` and `save_environment_trajectories` select what is kept of
each element of each model, which is nothing by default: give
`SaveTrajectories(SaveEverything())` to keep everything, and
`SaveTrajectories(SaveEverything(); save_initial_timestep = false)` to leave out the initial
timestep, so that `initial_timestep` is `nothing`. Whether it is saved follows
`save_cognitive_trajectories`, for both models. The sizes of the timesteps are returned as
they were given: a single size as it is, and a vector of sizes with the sizes of the
timesteps that were simulated.

Parameters that aren't given take the values in [`default_parameters`](@ref), if
`cognitive_model` or `environment` provides defaults for them. The parameters of a model
with submodels are given flat, and the model receives them bundled, as
[`AbstractSubmodel`](@ref) describes. The names of the parameters, the states, the previous
action and the previous observation must be those in [`attribute_names`](@ref), with those
of the submodels as [`CognitiveModeling.get_attribute_names`](@ref) collects them, and the
outputs of each model must be the inputs of the other, or an `ArgumentError` is thrown
before the first timestep. When the two name things
differently, or one gives something that isn't in the other's attributes, `observation_map`
and `action_map` say which outputs of one the other receives, and under which names.

The simulation stops before `n_steps` timesteps if [`stopping_criterion`](@ref) of either
model is met, and everything returned then has the timesteps that were simulated. A model
whose criterion is met already, before the first timestep, can't be simulated, and throws an
error.

The simulation also stops when either model sets `parameters_valid` to `false` in its
[`ModelOutput`](@ref), and that timestep is left out of the trajectories. `parameters_valid`
is then `false`, and `last_timestep` is that timestep: its number, under `timestep`, and
whether the parameters of each model stayed valid on it, the cognitive model's under
`parameters_valid` and the environment's under `environment`. A warning says so, unless
`warn_on_invalid_parameters` is `false`. What the models gave on that timestep isn't kept.
To look at it, simulate the timestep alone with [`simulate_timestep`](@ref): give the model
the input of that timestep, with the last state in its trajectories as `previous_state` and
its last output as `previous_output`, and it returns the output it sampled, its new state
and whether its parameters are valid.

Under a compiler like Reactant.jl, `parameters_valid` and what `stopping_criterion` returns
can be traced Bools, whose values aren't known when the code is compiled, so nothing can
branch on them. From the first timestep where one is, the simulation is masked instead of
stopped: every one of the `n_steps` timesteps is simulated, and once the simulation has
ended, each starts from the values of the last timestep that was kept. The vectors then
have every timestep, of which the first `n_timesteps` were kept, and the sizes of the
timesteps are those of every timestep. `parameters_valid`, `n_timesteps` and
`last_timestep` are what they are when the simulation stops, as traced
values. There is no warning, and a stopping criterion that is met before the first timestep
isn't an error, but leaves no timestep kept. A model whose parameters can turn invalid must
then keep its values finite on the timestep that turns invalid, as with
`ifelse(parameters_valid, new_value, previous_value)`, since the timesteps after it are
still differentiated.

# Arguments
- `cognitive_model::AbstractTimestepModel`: the cognitive model, usually an
  [`AbstractCognitiveModel`](@ref).
- `environment::AbstractTimestepModel`: the environment model, usually an
  [`AbstractEnvironmentModel`](@ref). A cognitive model can serve as the environment of
  another when its outputs are the inputs in the other's attributes, and vice versa.
- `who_starts::Union{AgentStarts, EnvironmentStarts}`: who moves first on each timestep. It
  has no default, because a wrong choice shifts the model by a timestep without any error.
- `n_steps::Int`: the number of timesteps to simulate, which must be at least 1. It is the
  most timesteps there can be when a model has a `stopping_criterion`.
- `timestep_sizes=1`: how much time each timestep covers, which both `cognitive_model` and
  `environment` receive. A value that isn't a vector, such as a single number, is the size
  of every timestep. A vector has one size for each timestep, so its length must be
  `n_steps`.
- `cognitive_parameters::NamedTuple`: the parameters of `cognitive_model`, with its default
  values for those that aren't given, if it provides any.
- `environment_parameters::NamedTuple`: the parameters of `environment`, with its default
  values for those that aren't given, if it provides any.
- `rng::AbstractRNG=default_rng()`: the random number generator to sample actions and
  observations from, which `cognitive_model` and `environment` also receive in their
  contexts.
- `save_cognitive_trajectories::SaveTrajectories=SaveTrajectories()`: which states, inputs,
  outputs and output distributions of `cognitive_model` are saved, by name, and whether
  the initial timestep is. Nothing is saved by default, and
  `SaveTrajectories(SaveEverything())` saves everything. See [`SaveTrajectories`](@ref).
- `save_environment_trajectories::SaveTrajectories=SaveTrajectories()`: the same for
  `environment`, whose inputs are the actions it receives and whose outputs are the
  observations it gives. Whether the initial timestep is saved follows
  `save_cognitive_trajectories`.
- `observation_map::Union{Nothing, NameMap}=nothing`: which observations of `environment`
  are passed on to `cognitive_model`, and under which names, as a [`NameMap`](@ref) from the
  names `environment` gives to exactly those in the attributes of `cognitive_model`. Without
  one, the two must have the same observations in their attributes, which `cognitive_model`
  receives under the same names.
- `action_map::Union{Nothing, NameMap}=nothing`: which actions of `cognitive_model` are
  passed on to `environment`, and under which names, as a `NameMap` from the names
  `cognitive_model` gives to exactly those in the attributes of `environment`. Without one,
  the two must have the same actions in their attributes, which `environment` receives under
  the same names.
- `check_parameter_domains::Bool=true`: whether the parameters of the two models are checked
  against their domains in [`parameter_domains`](@ref) before the simulation, where a value
  outside its domain throws a [`ParameterDomainError`](@ref).
- `warn_on_invalid_parameters::Bool=true`: whether a warning says when the parameters of
  either model turn invalid, which stops the simulation.
- `previous_cognitive_state=initialize_state(cognitive_model, ...)`: the state of
  `cognitive_model` before the first timestep, by default its initial state from the full
  parameters, `rng` and `who_starts`, in an [`InitializationContext`](@ref). A state that
  `cognitive_model` changes in place will be changed.
- `previous_action=output_before_first_timestep(cognitive_model)`: the action before the
  first timestep. By default every action is [`NoInitialValue`](@ref), with the names
  from [`attribute_names`](@ref).
- `previous_environment_state=initialize_state(environment, ...)`: the state of
  `environment` before the first timestep, by default its initial state from the full
  parameters, `rng` and `who_starts`.
- `previous_observation=output_before_first_timestep(environment)`: the observation before
  the first timestep. By default every observation is `NoInitialValue()`, with the
  names from `attribute_names` of `environment`.

See also [`simulate_session!`](@ref), which continues from where the last simulation left
off.

# Examples
```jldoctest
using CognitiveModeling
using Distributions: Bernoulli, BernoulliLogit

#A cognitive model which learns the expected reward
struct RescorlaWagner <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(model::RescorlaWagner, context::InitializationContext)
    return (; expected_reward = 0.5)
end

function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    return ModelOutput((; choice = BernoulliLogit(Vₜ - 0.5)), (; expected_reward = Vₜ))
end

function CognitiveModeling.attribute_names(model::RescorlaWagner)
    return ModelAttributes(; parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice)
end

#An environment which takes the choice, and gives a reward with a fixed probability whatever it is
struct BernoulliRewards <: AbstractEnvironmentModel end

function CognitiveModeling.initialize_state(environment::BernoulliRewards, context::InitializationContext)
    return (;)
end

function CognitiveModeling.timestep_model(environment::BernoulliRewards, context::ModelContext)
    return ModelOutput((; reward = Bernoulli(context.parameters.reward_probability)))
end

function CognitiveModeling.attribute_names(environment::BernoulliRewards)
    return ModelAttributes(; parameters = :reward_probability, states = (), inputs = :choice, outputs = :reward)
end

simulation = simulate_session(
    RescorlaWagner(),
    BernoulliRewards();
    who_starts = EnvironmentStarts(),
    n_steps = 3,
    cognitive_parameters = (; learning_rate = 0.5),
    environment_parameters = (; reward_probability = 1.0),
    save_cognitive_trajectories = SaveTrajectories(SaveEverything()),
)

#The state after each timestep. The initial state is in simulation.initial_timestep.states
simulation.states

# output

3-element Vector{@NamedTuple{expected_reward::Float64}}:
 (expected_reward = 0.75,)
 (expected_reward = 0.875,)
 (expected_reward = 0.9375,)
```

# Extended help
The return type is concrete as long as the types of the outputs don't change between
timesteps. If they do, like an observation with an entry that is sometimes
[`NoValue`](@ref), the vector for that output holds a `Union` of the types. The initial
timestep usually has other types than the timesteps after it, as the observations and
actions are `NoInitialValue()` there, and it is kept apart, so that it doesn't widen
the types of the vectors.

Nothing is copied when outputs are saved. A model or environment which changes an object in
its state in place, instead of returning a new one, must add a method of
[`prepare_state_for_saving`](@ref), or all the saved states show the final values, with no
error. Observations and actions have no such function, so they must be new objects on each
timestep.
"""
function simulate_session(
    cognitive_model::AbstractTimestepModel,
    environment::AbstractTimestepModel;
    who_starts::Union{AgentStarts,EnvironmentStarts},
    n_steps::Int,
    timestep_sizes=1,
    cognitive_parameters::NamedTuple,
    environment_parameters::NamedTuple,
    rng::AbstractRNG=default_rng(),
    save_cognitive_trajectories::SaveTrajectories=SaveTrajectories(),
    save_environment_trajectories::SaveTrajectories=SaveTrajectories(),
    observation_map::Union{Nothing,NameMap}=nothing,
    action_map::Union{Nothing,NameMap}=nothing,
    check_parameter_domains::Bool=true,
    warn_on_invalid_parameters::Bool=true,
    previous_cognitive_state=initial_state(
        cognitive_model,
        InitializationContext(
            bundle_parameters(
                cognitive_model,
                merge_default_parameters(cognitive_model, cognitive_parameters),
            ),
            rng,
            who_starts,
        ),
    ),
    previous_action=output_before_first_timestep(cognitive_model),
    previous_environment_state=initial_state(
        environment,
        InitializationContext(
            bundle_parameters(
                environment, merge_default_parameters(environment, environment_parameters)
            ),
            rng,
            who_starts,
        ),
    ),
    previous_observation=output_before_first_timestep(environment),
)

    #Check what can be checked of each model alone: its attributes, its submodels, and that its domains and its default parameters are under names in its attributes
    check_model(cognitive_model)
    check_model(environment)

    #Fill in the default parameters
    cognitive_parameters = merge_default_parameters(cognitive_model, cognitive_parameters)
    environment_parameters = merge_default_parameters(environment, environment_parameters)

    #Check the names of everything against attribute_names, and that the cognitive model and the environment fit together
    check_match_attribute_names(
        cognitive_model, cognitive_parameters, previous_cognitive_state, previous_action
    )
    check_match_attribute_names(
        environment,
        environment_parameters,
        previous_environment_state,
        previous_observation,
    )
    check_names_fit(cognitive_model, environment, observation_map, action_map)

    #Check that each parameter is within its domain, unless the check is left out
    if check_parameter_domains
        check_parameters_in_domains(cognitive_model, cognitive_parameters)
        check_parameters_in_domains(environment, environment_parameters)
    end
    check_save_trajectories_selection_names(save_cognitive_trajectories, cognitive_model)
    check_save_trajectories_selection_names(save_environment_trajectories, environment)

    #The parameters of a model with submodels are bundled, as the model reads them
    cognitive_parameters = bundle_parameters(cognitive_model, cognitive_parameters)
    environment_parameters = bundle_parameters(environment, environment_parameters)

    #Collect the values from before the first timestep, each side's in its own names
    previous_timestep_values = (;
        state=previous_cognitive_state,
        action=previous_action,
        environment=(; state=previous_environment_state, observation=previous_observation),
    )

    #Save what is kept from before the first timestep, when save_cognitive_trajectories saves the initial timestep, before the first timestep is simulated, since it can change a state in place
    initial_timestep = collect_initial_timestep_values(
        Val(saves_initial_timestep(save_cognitive_trajectories)),
        previous_timestep_values,
        cognitive_model,
        environment,
        observation_map,
        action_map,
        save_cognitive_trajectories,
        save_environment_trajectories,
    )

    #Simulate the timesteps
    simulation = simulate_all_timesteps(
        previous_timestep_values,
        who_starts,
        cognitive_model,
        environment,
        cognitive_parameters,
        environment_parameters,
        save_cognitive_trajectories,
        save_environment_trajectories,
        observation_map,
        action_map,
        rng,
        timestep_sizes,
        n_steps,
        Val(false),
    )

    #Warn when the parameters of either model turned invalid, which stopped the simulation early. A masked simulation can't branch on whether they did
    if warn_on_invalid_parameters &&
        simulation.masked === Val(false) &&
        !simulation.parameters_valid
        warn_of_invalid_parameters(simulation.last_record, cognitive_model, environment)
    end

    #The sizes of the timesteps that were simulated, since a model can stop the simulation early, or of every timestep, which a masked simulation keeps
    n_timesteps_stored = simulation.masked === Val(true) ? n_steps : simulation.n_timesteps
    timestep_sizes_stored = returned_timestep_sizes(timestep_sizes, n_timesteps_stored)

    #Return the trajectories that were saved, with what was saved from before the first timestep, how the simulation ended and which states hold those of submodels
    return saved_trajectories(
        simulation.storage,
        timestep_sizes_stored,
        initial_timestep,
        simulation.parameters_valid,
        simulation.n_timesteps,
        simulation.last_record,
        submodel_states_of(cognitive_model, environment),
    )
end

"""
    simulate_session!(agent::InstantiatedModel, environment::InstantiatedModel;
                      <keyword arguments>)

Simulate `agent` interacting with `environment` from where they are, update them both, and
return the trajectories of this call in a [`SessionTrajectories`](@ref), as
[`simulate_session`](@ref) does, without an initial timestep: what `agent.save_trajectories`
selects of the states, observations, actions and action distributions on each timestep, what
`environment.save_trajectories` selects of the environment's under `environment`, and the
sizes of the timesteps. What the two select is also added to `agent.trajectories` and
`environment.trajectories`, in each model's own names, together with the sizes of the
timesteps, unless a selection is empty. The trajectories of an instantiated model have their
initial timestep from where it started, when its [`SaveTrajectories`](@ref) saves it.

The two models must fit together, as for `simulate_session`, directly or through
`observation_map` and `action_map`. The agent's trajectories hold the observations as its
model received them, and the environment's trajectories the actions as its model did.

The simulation stops before `n_steps` timesteps if [`stopping_criterion`](@ref) of either
model is met. A model where it is met already can't be simulated further, and throws an
error until it is [`reset!`](@ref). The simulation also stops when either model sets
`parameters_valid` to `false`, as for `simulate_session`: that timestep is left out, the
agent and the environment stay where they were after the timestep before, and its number is
under `last_timestep` in what is returned. A simulation that must be masked, as under a
compiler like Reactant.jl, is an error, since the trajectories of an instantiated model
can't grow by a number of timesteps that isn't known: use `simulate_session`.

An instantiated model isn't type stable, as [`InstantiatedModel`](@ref) describes. Use
`simulate_session` where that matters, or if most calls are for a single timestep.

# Arguments
- `who_starts::Union{AgentStarts, EnvironmentStarts}`: who moves first on each timestep.
- `n_steps::Int`: the number of timesteps to simulate, which must be at least 1. It is the
  most timesteps there can be when a model has a `stopping_criterion`.
- `timestep_sizes=1`: how much time each timestep covers. A value that isn't a vector, such
  as a single number, is the size of every timestep of this call. A vector has one size for
  each timestep of this call, so its length must be `n_steps`.
- `rng::AbstractRNG=default_rng()`: the random number generator to sample from.
- `observation_map::Union{Nothing, NameMap}=nothing`: which observations of the environment
  the agent receives, and under which names, as for `simulate_session`.
- `action_map::Union{Nothing, NameMap}=nothing`: which actions of the agent the environment
  receives, and under which names, as for `simulate_session`.
- `warn_on_invalid_parameters::Bool=true`: whether a warning says when the parameters of
  either model turn invalid, as for `simulate_session`.

# Examples
```jldoctest
using CognitiveModeling
using Distributions: Bernoulli

struct RandomChoices <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(model::RandomChoices, context::InitializationContext)
    return (;)
end

function CognitiveModeling.timestep_model(model::RandomChoices, context::ModelContext)
    return ModelOutput((; choice = Bernoulli(0.5)))
end

function CognitiveModeling.attribute_names(model::RandomChoices)
    return ModelAttributes(; parameters = (), states = (), inputs = :timestep, outputs = :choice)
end

struct TimestepCounter <: AbstractEnvironmentModel end

function CognitiveModeling.initialize_state(model::TimestepCounter, context::InitializationContext)
    return (; n_timesteps = 0)
end

function CognitiveModeling.timestep_model(model::TimestepCounter, context::ModelContext)
    n_timesteps = context.previous_state.n_timesteps + 1
    return ModelOutput((; timestep = Deterministic(n_timesteps)), (; n_timesteps))
end

function CognitiveModeling.attribute_names(model::TimestepCounter)
    return ModelAttributes(; parameters = (), states = :n_timesteps, inputs = :choice, outputs = :timestep)
end

agent = InstantiatedModel(RandomChoices(), (;))
environment = InstantiatedModel(TimestepCounter(), (;))

simulate_session!(agent, environment; who_starts = EnvironmentStarts(), n_steps = 2)
simulate_session!(agent, environment; who_starts = EnvironmentStarts(), n_steps = 3)

environment.state

# output

(n_timesteps = 5,)
```
"""
function simulate_session!(
    agent::InstantiatedModel,
    environment::InstantiatedModel;
    who_starts::Union{AgentStarts,EnvironmentStarts},
    n_steps::Int,
    timestep_sizes=1,
    rng::AbstractRNG=default_rng(),
    observation_map::Union{Nothing,NameMap}=nothing,
    action_map::Union{Nothing,NameMap}=nothing,
    warn_on_invalid_parameters::Bool=true,
)

    #Check that the two models fit together
    check_names_fit(agent.model, environment.model, observation_map, action_map)

    #Collect where the agent and the environment are, each in its own names
    previous_timestep_values = (;
        state=agent.state,
        action=agent.previous_output,
        environment=(; state=environment.state, observation=environment.previous_output),
    )

    #Simulate the timesteps. The trajectories of the agent and of the environment have the initial timestep from where they started
    simulation = simulate_all_timesteps(
        previous_timestep_values,
        who_starts,
        agent.model,
        environment.model,
        bundle_parameters(agent.model, agent.parameters),
        bundle_parameters(environment.model, environment.parameters),
        agent.save_trajectories,
        environment.save_trajectories,
        observation_map,
        action_map,
        rng,
        timestep_sizes,
        n_steps,
    )

    #The trajectories and the counts of the models grow by the number of timesteps that were kept, which a masked simulation doesn't know
    if simulation.masked === Val(true)
        throw(
            ArgumentError(
                "simulate_session! can't simulate models whose parameters_valid or stopping criterion must be masked, such as a Bool that a compiler like Reactant.jl traces, since the number of timesteps that their trajectories and counts grow by isn't known. Use simulate_session, which returns every timestep and the number of them that were kept.",
            ),
        )
    end
    storage = simulation.storage

    #Warn when the parameters of either model turned invalid, which stopped the simulation early
    if warn_on_invalid_parameters && !simulation.parameters_valid
        warn_of_invalid_parameters(simulation.last_record, agent.model, environment.model)
    end

    #Update agent and environment to the last timestep that was kept, when there is one
    if simulation.n_timesteps > 0
        last_kept_values = simulation.last_kept_values
        agent.state = last_kept_values.state
        agent.previous_output = last_kept_values.action
        environment.state = last_kept_values.environment.state
        environment.previous_output = last_kept_values.environment.observation
    end

    #The sizes of the timesteps that were kept, since a model can stop the simulation early
    n_timesteps_kept = simulation.n_timesteps
    timestep_sizes_kept = returned_timestep_sizes(timestep_sizes, n_timesteps_kept)
    sizes_for_trajectories = each_timestep_size(timestep_sizes_kept, n_timesteps_kept)

    #Count the timesteps that were kept in both
    agent.n_timesteps += n_timesteps_kept
    environment.n_timesteps += n_timesteps_kept

    #Add to the agent's trajectories, in its own names
    if !saves_nothing(agent.save_trajectories)
        append!(agent.trajectories.states, storage.states)
        append!(agent.trajectories.inputs, storage.observations)
        append!(agent.trajectories.outputs, storage.actions)
        append!(agent.trajectories.output_distributions, storage.action_distributions)
        append!(agent.trajectories.timestep_sizes, sizes_for_trajectories)
    end

    #Add to the environment's trajectories, in its own names
    if !saves_nothing(environment.save_trajectories)
        append!(environment.trajectories.states, storage.environment.states)
        append!(environment.trajectories.inputs, storage.environment.actions)
        append!(environment.trajectories.outputs, storage.environment.observations)
        append!(
            environment.trajectories.output_distributions,
            storage.environment.observation_distributions,
        )
        append!(environment.trajectories.timestep_sizes, sizes_for_trajectories)
    end

    #Return the trajectories that were saved, with how the simulation ended and which states hold those of submodels
    return saved_trajectories(
        storage,
        timestep_sizes_kept,
        nothing,
        simulation.parameters_valid,
        simulation.n_timesteps,
        simulation.last_record,
        submodel_states_of(agent.model, environment.model),
    )
end

## Simulating a model on a single input ##
#Its own function, so that it is compiled for the types in an instantiated model's untyped fields, which makes simulate_timestep! several times faster
"""
    simulate_timestep_one_model(model, input, previous_state, previous_output, parameters,
                       timestep_size, rng, save_trajectories)

Simulate a timestep of `model` on `input`, without the other side of a simulation, and
return the output sampled from what it gave, its new state, whether its parameters are
valid, as it gave it in its [`ModelOutput`](@ref), and under `saved` what
`save_trajectories` selects of its `states`, `inputs`, `outputs` and `output_distributions`,
in a `NamedTuple`. The input must have the names in the attributes of `model`.
[`simulate_timestep`](@ref) and [`simulate_timestep!`](@ref) both use this.
"""
function simulate_timestep_one_model(
    model,
    input,
    previous_state,
    previous_output,
    parameters,
    timestep_size,
    rng,
    save_trajectories,
)

    #Check that the input has the names in the model's attributes
    check_input_names(model, input)

    #Update the model
    model_output = check_model_output(
        @inline(
            timestep_model(
                model,
                ModelContext(
                    input,
                    previous_state,
                    previous_output,
                    parameters,
                    timestep_size,
                    rng,
                    UnknownWhoStarts(),
                ),
            )
        ),
        model,
    )

    #Sample the output
    output = sample_output(rng, model_output)

    return collect_values_of_one_model(
        model, input, model_output, output, save_trajectories
    )
end

#Its own function, as collect_timestep_values is for both models
"""
    collect_values_of_one_model(model, input, model_output, output, save_trajectories)

Collect the values of a timestep of `model` without the other side of a simulation in a
`NamedTuple`, as [`simulate_timestep_one_model`](@ref) returns them, from the `input` it
received, the [`ModelOutput`](@ref) it gave, `model_output`, and the `output` that was
sampled from it. Used by `simulate_timestep_one_model`.
"""
function collect_values_of_one_model(model, input, model_output, output, save_trajectories)
    return (;
        output,
        state=model_output.new_state,
        parameters_valid=model_output.parameters_valid,
        saved=(;
            states=select_state_to_save(
                model, model_output.new_state, state_selection(save_trajectories)
            ),
            inputs=select_names(input, input_selection(save_trajectories)),
            outputs=select_names(output, output_selection(save_trajectories)),
            output_distributions=select_names(
                distributions_of_outputs(model_output, output),
                output_distribution_selection(save_trajectories),
            ),
        ),
    )
end

#A function of its own, called only when the parameters turn invalid, since a warning holds a try block, which Mooncake.jl can't differentiate
"""
    warn_of_invalid_parameters_on_timestep(model, consequence)

Warn that the parameters of `model` turned invalid on a single timestep, followed by
`consequence`, which says what happened. Used by [`simulate_timestep`](@ref) and
[`simulate_timestep!`](@ref), unless they are told not to warn.
"""
@noinline function warn_of_invalid_parameters_on_timestep(model, consequence::String)
    @warn "$(uppercasefirst(describe_model(model))) set parameters_valid to false on this timestep$consequence."
    return nothing
end

#Its code is put into the code that calls it, so that a call with warn_on_invalid_parameters = false holds no warning at all: the compiler then drops the branch that warns, which a GPU kernel can't compile, where it otherwise depends on the model whether it does
"""
    simulate_timestep(model, input; <keyword arguments>)

Simulate a single timestep of `model`, a cognitive model or an environment model, on
`input`, without the other side of a simulation, and return the sampled output, the new
state of the model, and whether its parameters are valid, as a `Bool`, which is `true`
unless the model sets `parameters_valid` to `false` in its [`ModelOutput`](@ref). A warning
then says so. Under a compiler like Reactant.jl, the flag can be a traced Bool, which is
returned without a warning.

Nothing is kept between calls, so pass the returned state and output on as `previous_state`
and `previous_output` to simulate the next timestep. [`simulate_timestep!`](@ref) does the
same for an [`InstantiatedModel`](@ref), which keeps them. This is type stable, which an
instantiated model isn't, so it is the faster of the two.

The output is in a `NamedTuple` with the names the model gave it, as in `output.choice`. The
input must be a `NamedTuple` with every input in the model's attributes, from
[`attribute_names`](@ref), or an `ArgumentError` is thrown. Parameters that aren't given
take the values in [`default_parameters`](@ref), if `model` provides defaults for them, and
the names of the parameters, the state and the previous output are checked as in a full
simulation.

# Arguments
- `model::AbstractTimestepModel`: the model.
- `input::NamedTuple`: what the model receives on this timestep, such as `(; reward = 1.0)`
  for a cognitive model. An entry that isn't there is [`NoValue`](@ref).
- `parameters::NamedTuple`: the parameters of `model`, with its default values for those
  that aren't given, if it provides any.
- `timestep_size=1`: how much time this timestep covers.
- `rng::AbstractRNG=default_rng()`: the random number generator to sample from.
- `previous_state=initialize_state(model, ...)`: the state of `model` before this timestep,
  by default its initial state from the full parameters and `rng`, in an
  [`InitializationContext`](@ref). A state that `model` changes in place will be changed.
- `previous_output=output_before_first_timestep(model)`: the output before this timestep.
  By default every output is [`NoInitialValue`](@ref).
- `check_parameter_domains::Bool=true`: whether the parameters are checked against their
  domains in [`parameter_domains`](@ref), as for a whole simulation.
- `warn_on_invalid_parameters::Bool=true`: whether a warning says when the parameters turn
  invalid on the timestep.

# Examples
```jldoctest
using CognitiveModeling
using Distributions: Bernoulli

struct RescorlaWagner <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(model::RescorlaWagner, context::InitializationContext)
    return (; expected_reward = 0.5)
end

function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    return ModelOutput((; choice = Bernoulli(Vₜ)), (; expected_reward = Vₜ))
end

function CognitiveModeling.attribute_names(model::RescorlaWagner)
    return ModelAttributes(; parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice)
end

parameters = (; learning_rate = 0.5)

#The first timestep starts from the initial state
action, state = simulate_timestep(RescorlaWagner(), (; reward = 1.0); parameters)

#The next one continues from what the first returned
action, state = simulate_timestep(
    RescorlaWagner(),
    (; reward = 1.0);
    parameters,
    previous_state = state,
    previous_output = action,
)

state

# output

(expected_reward = 0.875,)
```
"""
@inline function simulate_timestep(
    model::AbstractTimestepModel,
    input;
    parameters::NamedTuple,
    timestep_size=1,
    rng::AbstractRNG=default_rng(),
    previous_state=initial_state(
        model,
        InitializationContext(
            bundle_parameters(model, merge_default_parameters(model, parameters)), rng
        ),
    ),
    previous_output=output_before_first_timestep(model),
    check_parameter_domains::Bool=true,
    warn_on_invalid_parameters::Bool=true,
)

    #Check what can be checked of the model alone: its attributes, its submodels, and that its domains and its default parameters are under names in its attributes
    check_model(model)

    #Fill in the default parameters
    parameters = merge_default_parameters(model, parameters)

    #Check the names of the parameters, the state and the previous output against attribute_names, and that each parameter is within its domain, unless that check is left out
    check_match_attribute_names(model, parameters, previous_state, previous_output)
    check_parameter_domains && check_parameters_in_domains(model, parameters)

    #Simulate the timestep, where nothing is selected for saving, since everything is returned, with the parameters of a model with submodels bundled
    timestep_values = simulate_timestep_one_model(
        model,
        input,
        previous_state,
        previous_output,
        bundle_parameters(model, parameters),
        timestep_size,
        rng,
        SaveTrajectories(),
    )

    #Warn when the parameters turned invalid, which nothing can branch on when the flag must be masked
    parameters_valid = parameters_are_valid(timestep_values.parameters_valid)
    if warn_on_invalid_parameters && !must_be_masked(parameters_valid) && !parameters_valid
        warn_of_invalid_parameters_on_timestep(model, "")
    end

    return timestep_values.output, timestep_values.state, parameters_valid
end

"""
    simulate_timestep!(instantiated_model::InstantiatedModel, input; timestep_size=1,
                       rng=default_rng(), warn_on_invalid_parameters=true)

Simulate a single timestep of `instantiated_model` on `input`, update it, and return the
sampled output. What `instantiated_model.save_trajectories` selects of the state, the input,
the output and the output distribution is added to `instantiated_model.trajectories`,
together with the size of the timestep.

When the model sets `parameters_valid` to `false` in its [`ModelOutput`](@ref), the
instantiated model is left as it was before the timestep, nothing is added to its
trajectories, and a warning says so, unless `warn_on_invalid_parameters` is `false`. The
output is still returned. [`simulate_timestep`](@ref) gives the new state of such a
timestep. A flag that must be masked, as under a compiler like Reactant.jl, is an error,
since whether the instantiated model is updated depends on it: use `simulate_timestep`.

The output is in a `NamedTuple` with the names the model gave it, as in `output.choice`, as
for [`simulate_timestep`](@ref). The input must be a `NamedTuple` with every input in the
model's attributes, from [`attribute_names`](@ref), or an `ArgumentError` is thrown.

# Arguments
- `instantiated_model::InstantiatedModel`: the model to update.
- `input::NamedTuple`: what the model receives on this timestep, such as `(; reward = 1.0)`
  for a cognitive model. An entry that isn't there is [`NoValue`](@ref).
- `timestep_size=1`: how much time this timestep covers.
- `rng::AbstractRNG=default_rng()`: the random number generator to sample from.
- `warn_on_invalid_parameters::Bool=true`: whether a warning says when the parameters turn
  invalid on the timestep.

# Examples
```jldoctest
using CognitiveModeling
using Distributions: Bernoulli

struct RescorlaWagner <: AbstractCognitiveModel end

function CognitiveModeling.initialize_state(model::RescorlaWagner, context::InitializationContext)
    return (; expected_reward = 0.5)
end

function CognitiveModeling.timestep_model(model::RescorlaWagner, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    return ModelOutput((; choice = Bernoulli(Vₜ)), (; expected_reward = Vₜ))
end

function CognitiveModeling.attribute_names(model::RescorlaWagner)
    return ModelAttributes(; parameters = :learning_rate, states = :expected_reward, inputs = :reward, outputs = :choice)
end

agent = InstantiatedModel(RescorlaWagner(), (; learning_rate = 0.5); save_trajectories = SaveTrajectories(SaveEverything()))

simulate_timestep!(agent, (; reward = 1.0))
simulate_timestep!(agent, (; reward = 1.0))

with_initial_timestep(agent.trajectories).states

# output

3-element Vector{Any}:
 (expected_reward = 0.5,)
 (expected_reward = 0.75,)
 (expected_reward = 0.875,)
```
"""
function simulate_timestep!(
    instantiated_model::InstantiatedModel,
    input;
    timestep_size=1,
    rng::AbstractRNG=default_rng(),
    warn_on_invalid_parameters::Bool=true,
)

    #Simulate the timestep
    timestep_values = simulate_timestep_one_model(
        instantiated_model.model,
        input,
        instantiated_model.state,
        instantiated_model.previous_output,
        bundle_parameters(instantiated_model.model, instantiated_model.parameters),
        timestep_size,
        rng,
        instantiated_model.save_trajectories,
    )

    #Whether the instantiated model is updated depends on the flag, which nothing can branch on when it must be masked
    if flag_must_be_masked(timestep_values.parameters_valid)
        throw(
            ArgumentError(
                "simulate_timestep! can't simulate a model whose parameters_valid must be masked, such as a Bool that a compiler like Reactant.jl traces, since whether the instantiated model is updated depends on it. Use simulate_timestep, which returns the flag.",
            ),
        )
    end

    #When the parameters turned invalid, the instantiated model stays as it was before the timestep
    if !parameters_are_valid(timestep_values.parameters_valid)
        if warn_on_invalid_parameters
            warn_of_invalid_parameters_on_timestep(
                instantiated_model.model,
                ", so the instantiated model was left as it was before the timestep",
            )
        end
        return timestep_values.output
    end

    #Update the instantiated model
    instantiated_model.state = timestep_values.state
    instantiated_model.previous_output = timestep_values.output
    instantiated_model.n_timesteps += 1

    #Add to its trajectories
    if !saves_nothing(instantiated_model.save_trajectories)
        push!(instantiated_model.trajectories.states, timestep_values.saved.states)
        push!(instantiated_model.trajectories.inputs, timestep_values.saved.inputs)
        push!(instantiated_model.trajectories.outputs, timestep_values.saved.outputs)
        push!(
            instantiated_model.trajectories.output_distributions,
            timestep_values.saved.output_distributions,
        )
        push!(instantiated_model.trajectories.timestep_sizes, timestep_size)
    end

    return timestep_values.output
end
