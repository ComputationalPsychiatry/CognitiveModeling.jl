### THE TRAJECTORIES OF FITTED SESSIONS, AS A CHAIN ###

#The returned values of a full model, or of several sessions, with every entry named after the session it belongs to
function CognitiveModeling.sampled_session_trajectories(
    returned_values::AbstractMatrix,
    sessions_info::MultipleSessionsInfo;
    with_initial_timestep::Bool=true,
    iter_indices::AbstractVector{<:Integer}=1:size(returned_values, 1),
    chain_indices::AbstractVector{<:Integer}=1:size(returned_values, 2),
)
    check_returned_values(returned_values)
    check_returned_values_of_multiple_sessions(first(returned_values), sessions_info)

    #The returned values of a full model and of several sessions hold what each session saved under saved_trajectories
    entries = empty_entries()
    for (i, session_id) in enumerate(sessions_info.session_ids)
        add_session_entries!(
            entries,
            returned_values,
            (session_id_to_symbol(session_id),),
            trajectories_reader(
                returned_value -> returned_value.saved_trajectories[i],
                with_initial_timestep,
            ),
        )
    end
    return chain_of_entries(entries, size(returned_values)...; iter_indices, chain_indices)
end

#The returned values of a single session, with every entry named without the symbol name of a session
function CognitiveModeling.sampled_session_trajectories(
    returned_values::AbstractMatrix;
    with_initial_timestep::Bool=true,
    iter_indices::AbstractVector{<:Integer}=1:size(returned_values, 1),
    chain_indices::AbstractVector{<:Integer}=1:size(returned_values, 2),
)
    check_returned_values(returned_values)
    check_returned_values_of_single_session(first(returned_values))
    entries = empty_entries()
    add_session_entries!(
        entries,
        returned_values,
        (),
        trajectories_reader(
            returned_value -> returned_value.saved_trajectories, with_initial_timestep
        ),
    )
    return chain_of_entries(entries, size(returned_values)...; iter_indices, chain_indices)
end

### THE PARAMETERS OF FITTED SESSIONS, AS A CHAIN ###

#The parameters of every session from the returned values of a full model or of several sessions, named after the session, with the environment's under environment
function CognitiveModeling.sampled_session_parameters(
    returned_values::AbstractMatrix,
    sessions_info::MultipleSessionsInfo;
    iter_indices::AbstractVector{<:Integer}=1:size(returned_values, 1),
    chain_indices::AbstractVector{<:Integer}=1:size(returned_values, 2),
)
    check_returned_values(returned_values)
    check_returned_values_of_multiple_sessions(first(returned_values), sessions_info)
    check_parameter_names_not_reserved(first(returned_values))

    #Each parameter has one vector with a value for every session, so session i has the value i of each
    entries = empty_entries()
    for (i, session_id) in enumerate(sessions_info.session_ids)
        symbol_name_of_session = session_id_to_symbol(session_id)
        add_parameter_entries!(
            entries,
            returned_values,
            (symbol_name_of_session,),
            returned_value -> map(
                values_of_sessions -> values_of_sessions[i],
                parameters_in(returned_value).cognitive_parameters,
            ),
        )
        add_parameter_entries!(
            entries,
            returned_values,
            (symbol_name_of_session, :environment),
            returned_value -> map(
                values_of_sessions -> values_of_sessions[i],
                parameters_in(returned_value).environment_parameters,
            ),
        )
    end
    return chain_of_entries(entries, size(returned_values)...; iter_indices, chain_indices)
end

#The parameters of a single session, named after the parameter alone, with the environment's under environment
function CognitiveModeling.sampled_session_parameters(
    returned_values::AbstractMatrix;
    iter_indices::AbstractVector{<:Integer}=1:size(returned_values, 1),
    chain_indices::AbstractVector{<:Integer}=1:size(returned_values, 2),
)
    check_returned_values(returned_values)
    check_returned_values_of_single_session(first(returned_values))
    check_parameter_names_not_reserved(first(returned_values))
    entries = empty_entries()
    add_parameter_entries!(
        entries, returned_values, (), returned_value -> returned_value.cognitive_parameters
    )
    add_parameter_entries!(
        entries,
        returned_values,
        (:environment,),
        returned_value -> returned_value.environment_parameters,
    )
    return chain_of_entries(entries, size(returned_values)...; iter_indices, chain_indices)
end

"""
    parameters_in(returned_value)

Return what has the parameters of every session in `returned_value`, what a model of the
sessions returned for one sample: the `parameters_model_output` of a full model, and the
returned value itself for a model of one or several sessions, which returns the parameters
it was given. Both have them under `cognitive_parameters` and `environment_parameters`. Used
by [`CognitiveModeling.sampled_session_parameters`](@ref) and
[`check_parameter_names_not_reserved`](@ref).
"""
function parameters_in(returned_value::NamedTuple)
    return if hasproperty(returned_value, :parameters_model_output)
        returned_value.parameters_model_output
    else
        returned_value
    end
end

### ADDING THE ENTRIES OF EACH SESSION ###

"""
    trajectories_reader(saved_trajectories_of, with_initial_timestep::Bool)

Return a function that gives the trajectories of one session from the returned value of one
sample as the chain holds them: what `saved_trajectories_of` gives, with the initial
timestep in front of each vector when `with_initial_timestep` is `true`, as
[`initial_timestep_in_front_when_saved`](@ref) puts it, and as they are otherwise. Used by
[`sampled_session_trajectories`](@ref).
"""
function trajectories_reader(saved_trajectories_of, with_initial_timestep::Bool)
    with_initial_timestep || return saved_trajectories_of
    return returned_value ->
        initial_timestep_in_front_when_saved(saved_trajectories_of(returned_value))
end

"""
    initial_timestep_in_front_when_saved(saved_trajectories)

Return the fields of `saved_trajectories`, the [`SessionTrajectories`](@ref) of one sample,
with the initial timestep in front of each vector, as [`with_initial_timestep`](@ref) gives
them, when the session saved it, and the trajectories as they are when it didn't. Used by
[`trajectories_reader`](@ref).
"""
function initial_timestep_in_front_when_saved(saved_trajectories::SessionTrajectories)
    saved_trajectories.initial_timestep === nothing && return saved_trajectories
    return CognitiveModeling.with_initial_timestep(saved_trajectories)
end

"""
    add_parameter_entries!(entries, returned_values, prefix, parameters_of)

Add an entry under `prefix` to `entries` for each parameter of one session, where
`parameters_of` gives the session's parameters from the returned value of one sample, as a
`NamedTuple` with the value of each parameter. Used by [`sampled_session_parameters`](@ref).
"""
function add_parameter_entries!(
    entries, returned_values, prefix::Tuple{Vararg{Symbol}}, parameters_of
)
    for parameter in keys(parameters_of(first(returned_values)))
        add_entry!(
            entries,
            entry_name(prefix..., parameter),
            map(
                returned_value -> getproperty(parameters_of(returned_value), parameter),
                returned_values,
            ),
        )
    end
    return entries
end

"""
    add_session_entries!(entries, returned_values, session_prefix, saved_trajectories_of)

Add an entry to `entries` for everything one session saved, where `saved_trajectories_of`
gives the session's [`SessionTrajectories`](@ref) from the returned value of one sample, or
their fields with the initial timestep in front of the vectors, and `session_prefix` holds
the session's symbol name, or nothing for a single session. The
cognitive model's values are named under the session alone, and the environment's under
`environment` after it, as [`add_model_entries!`](@ref) names them. When the session gives
`parameters_valid` as a `Bool`, as every fitted session does, an entry `parameters_valid`
under the session says for each sample whether its parameters stayed valid. A state, an
observation or an action of the cognitive model named `environment` is an error when the
environment has entries too. Used by [`sampled_session_trajectories`](@ref).
"""
function add_session_entries!(
    entries, returned_values, session_prefix::Tuple{Vararg{Symbol}}, saved_trajectories_of
)
    first_saved = saved_trajectories_of(first(returned_values))
    check_saved_names_not_reserved(first_saved)
    add_model_entries!(
        entries,
        returned_values,
        session_prefix,
        saved_trajectories_of,
        :action_distributions,
        first_saved.submodel_states.cognitive_model,
    )
    if !(first_saved.environment isa NoEnvironment)
        add_model_entries!(
            entries,
            returned_values,
            (session_prefix..., :environment),
            returned_value -> saved_trajectories_of(returned_value).environment,
            :observation_distributions,
            first_saved.submodel_states.environment,
        )
    end

    #Whether the parameters stayed valid, for models that can set it
    if first_saved.parameters_valid isa Bool
        add_entry!(
            entries,
            entry_name(session_prefix..., :parameters_valid),
            map(
                returned_value -> saved_trajectories_of(returned_value).parameters_valid,
                returned_values,
            ),
        )
    end
    return entries
end

"""
    add_model_entries!(entries, returned_values, prefix, saved_trajectories_of,
                       distribution_kind, submodel_states)

Add an entry under `prefix` to `entries` for everything one model of a session saved, where
`saved_trajectories_of` gives its saved trajectories from the returned value of one sample,
the [`SessionTrajectories`](@ref) for a cognitive model and their `environment` for an
environment model, with `states`, `observations`, `actions` and `distribution_kind`, which
is `action_distributions` for a cognitive model and `observation_distributions` for an
environment model. There is one entry for each observation and action that was saved, named
after it alone, one for each distribution, under its kind, and one for each state, or for
each state of a submodel, which `submodel_states` names, as [`add_state_entries!`](@ref)
adds them. Each entry holds, for every sample, a vector over the timesteps. Used by
[`add_session_entries!`](@ref).
"""
function add_model_entries!(
    entries,
    returned_values,
    prefix::Tuple{Vararg{Symbol}},
    saved_trajectories_of,
    distribution_kind,
    submodel_states::NamedTuple,
)
    first_saved = saved_trajectories_of(first(returned_values))

    #Each observation and action that was saved, named after it alone
    for kind in (:observations, :actions)
        for name in saved_names(getproperty(first_saved, kind))
            add_entry!(
                entries,
                entry_name(prefix..., name),
                values_over_timesteps(returned_values, saved_trajectories_of, kind, name),
            )
        end
    end

    #Each distribution that was saved, under its kind
    for name in saved_names(getproperty(first_saved, distribution_kind))
        add_entry!(
            entries,
            entry_name(prefix..., distribution_kind, name),
            values_over_timesteps(
                returned_values, saved_trajectories_of, distribution_kind, name
            ),
        )
    end

    #Each state that was saved, named after it alone, and each state of a submodel, named after the submodel too
    for name in saved_names(first_saved.states)
        add_state_entries!(
            entries,
            (prefix..., name),
            values_over_timesteps(returned_values, saved_trajectories_of, :states, name),
            get(submodel_states, name, nothing),
        )
    end
    return entries
end

"""
    values_over_timesteps(returned_values, saved_trajectories_of, kind, name)

Return the values of `name` among what one model of a session saved of `kind`, its
`:states`, `:observations`, `:actions` or the kind of its distributions: for every sample
in `returned_values`, a vector with the value of each timestep, from the saved trajectories
that `saved_trajectories_of` gives. Used by [`add_model_entries!`](@ref).
"""
function values_over_timesteps(
    returned_values, saved_trajectories_of, kind::Symbol, name::Symbol
)
    return map(returned_values) do returned_value
        values_of_timesteps = getproperty(saved_trajectories_of(returned_value), kind)
        return [getproperty(value, name) for value in values_of_timesteps]
    end
end

"""
    add_state_entries!(entries, names, values_of_state, submodel_states)

Add an entry to `entries` for a state that was saved, named after `names`, the session and
the state, whose values `values_of_state` holds, a vector over the timesteps for every
sample. A state that holds the state of a submodel, which `submodel_states` names with the
states of its own submodels, as [`SessionTrajectories`](@ref) keeps them, gets an entry for
each of the submodel's states instead, named after the submodel too, as in
`P1.perception.expected_reward`, in the same way down through its submodels. Otherwise
`submodel_states` is `nothing`. Used by [`add_model_entries!`](@ref).
"""
function add_state_entries!(entries, names, values_of_state, ::Nothing)
    return add_entry!(entries, entry_name(names...), values_of_state)
end
function add_state_entries!(entries, names, values_of_state, submodel_states::NamedTuple)

    #The names of the submodel's states, from a sample that saved a timestep, or one entry when none did
    sample_with_timesteps = findfirst(!isempty, values_of_state)
    sample_with_timesteps === nothing &&
        return add_entry!(entries, entry_name(names...), values_of_state)
    for name in keys(first(values_of_state[sample_with_timesteps]))
        add_state_entries!(
            entries,
            (names..., name),
            map(values -> [getproperty(value, name) for value in values], values_of_state),
            get(submodel_states, name, nothing),
        )
    end
    return entries
end

"""
    saved_names(values_of_timesteps)

Return the names of what was saved of one kind, from `values_of_timesteps`, a vector with a
`NamedTuple` for each timestep, which has none when nothing of that kind was saved. Used by
[`add_model_entries!`](@ref), [`check_saved_names_not_reserved`](@ref) and
[`saves_anything`](@ref).
"""
function saved_names(values_of_timesteps::AbstractVector)
    return isempty(values_of_timesteps) ? () : keys(first(values_of_timesteps))
end

### BUILDING THE CHAIN ###

"""
    empty_entries()

Return the entries of a chain before any is added: the values of each entry under its key in
a `Dict`, which has no order, and the names of the entries in the order they are added. Used
by the functions that build a chain, such as [`sampled_session_trajectories`](@ref).
"""
empty_entries() = (; values=Dict{Any,AbstractMatrix}(), names=VarName[])

"""
    add_entry!(entries, name, values)

Add the entry `name` with `values`, one for each sample, to `entries`, and throw an
informative error if an entry has that name already, as when a state is named like a kind of
entry. Used by the functions that add entries, such as [`add_model_entries!`](@ref).
"""
function add_entry!(entries, name::VarName, values::AbstractMatrix)
    key = Parameter(name)
    if haskey(entries.values, key)
        throw(
            ArgumentError(
                "Two values would have the same name in the chain, $name, as when a saved state of a session is named like a kind of entry.",
            ),
        )
    end
    entries.values[key] = Matrix(values)
    push!(entries.names, name)
    return entries
end

"""
    chain_of_entries(entries, n_iterations, n_chains; iter_indices, chain_indices)

Return a `FlexiChain` with `entries`, in the order they were added, and with the samples
numbered by `iter_indices` and `chain_indices`. A `FlexiChain` keeps the order of the
dictionary it is made from, and a `Dict` has none, so the chain is indexed with the names in
their order afterwards, which gives a chain with the entries in that order. Used by the
functions that build a chain, such as [`sampled_session_trajectories`](@ref).
"""
function chain_of_entries(
    entries, n_iterations::Integer, n_chains::Integer; iter_indices, chain_indices
)
    chain = FlexiChain{VarName}(
        n_iterations, n_chains, entries.values; iter_indices, chain_indices
    )
    return chain[[Parameter(name) for name in entries.names]]
end

### CHECKS ###

"""
    check_returned_values(returned_values)

Throw an informative error if there are no returned values, or if a sample has `nothing` as
its returned value. Used by [`sampled_session_trajectories`](@ref) and
[`sampled_session_parameters`](@ref).
"""
function check_returned_values(returned_values::AbstractMatrix)
    isempty(returned_values) &&
        throw(ArgumentError("There are no returned values to make a chain of."))
    if any(isnothing, returned_values)
        throw(
            ArgumentError(
                "A sample has nothing as its returned value. The returned values must be what the model of the sessions returns for every sample, as returned(model, chain) gives them.",
            ),
        )
    end
    return nothing
end

"""
    check_returned_values_of_multiple_sessions(returned_value, sessions_info)
    check_returned_values_of_single_session(returned_value)

Throw an informative error if `returned_value`, the returned value of the first sample,
isn't what the models of several sessions return, [`turing_full_model`](@ref) and
[`turing_multiple_behavioral_sessions`](@ref), with the [`SessionTrajectories`](@ref) of
each session in a vector under `saved_trajectories`, for as many sessions as `sessions_info`
has, or what [`turing_behavioral_session`](@ref) returns, with those of the session under
`saved_trajectories`. Used by [`sampled_session_trajectories`](@ref) and
[`sampled_session_parameters`](@ref).
"""
function check_returned_values_of_multiple_sessions(
    returned_value, sessions_info::MultipleSessionsInfo
)
    if !(
        returned_value isa NamedTuple &&
        hasproperty(returned_value, :saved_trajectories) &&
        returned_value.saved_trajectories isa AbstractVector{<:SessionTrajectories}
    )
        throw(
            ArgumentError(
                "With a MultipleSessionsInfo, the returned values must be what the model of full_model or of multiple_sessions_model returns for each sample, but they are of type $(typeof(returned_value)). The returned values of a single session are given without a session info.",
            ),
        )
    end
    check_number_of_sessions(returned_value.saved_trajectories, sessions_info)
    return nothing
end
function check_returned_values_of_single_session(returned_value)
    if !(
        returned_value isa NamedTuple &&
        hasproperty(returned_value, :saved_trajectories) &&
        returned_value.saved_trajectories isa SessionTrajectories
    )
        throw(
            ArgumentError(
                "Without a session info, the returned values must be what the model of session_model returns for each sample, but they are of type $(typeof(returned_value)). The returned values of a full model or of several sessions are given with their MultipleSessionsInfo.",
            ),
        )
    end
    return nothing
end

"""
    check_number_of_sessions(trajectories_of_sessions, sessions_info)

Throw an informative error if `trajectories_of_sessions`, the saved trajectories of every
session in the returned value of one sample, has another number of sessions than
`sessions_info`. Used by [`check_returned_values_of_multiple_sessions`](@ref).
"""
function check_number_of_sessions(
    trajectories_of_sessions::AbstractVector, sessions_info::MultipleSessionsInfo
)
    if length(trajectories_of_sessions) != length(sessions_info.session_ids)
        throw(
            DimensionMismatch(
                "The returned values have $(length(trajectories_of_sessions)) sessions, but the session info has $(length(sessions_info.session_ids)).",
            ),
        )
    end
    return nothing
end

"""
    check_not_reserved(name, entries_under_environment, what_has_the_name)

Throw an informative error if `name`, the first part of the name of an entry of the
cognitive model, is `environment`, in a chain that has `entries_under_environment`, those of
the environment, under that name, where `what_has_the_name` says what of the cognitive model
has it. Used by [`check_saved_names_not_reserved`](@ref) and
[`check_parameter_names_not_reserved`](@ref).
"""
function check_not_reserved(
    name::Symbol,
    entries_under_environment::AbstractString,
    what_has_the_name::AbstractString,
)
    if name === :environment
        throw(
            ArgumentError(
                "The chain has $entries_under_environment under environment, but $what_has_the_name too.",
            ),
        )
    end
    return nothing
end

"""
    check_saved_names_not_reserved(saved_trajectories)

Throw an informative error if a state, an observation or an action that the cognitive model
saved in `saved_trajectories`, the [`SessionTrajectories`](@ref) of one sample, or their
fields with the initial timestep in front of the vectors, is named `environment`, when the
environment saved something too, which has its entries under that name. Used by
[`add_session_entries!`](@ref).
"""
function check_saved_names_not_reserved(saved_trajectories)
    saves_anything(saved_trajectories.environment) || return nothing
    for (kind, attribute) in
        ((:observations, "an observation"), (:actions, "an action"), (:states, "a state"))
        for name in saved_names(getproperty(saved_trajectories, kind))
            check_not_reserved(
                name,
                "the entries of the environment model",
                "the cognitive model has $attribute named environment",
            )
        end
    end
    return nothing
end

"""
    saves_anything(environment_trajectories)

Return whether `environment_trajectories`, what the environment of a session saved, as the
[`SessionTrajectories`](@ref) of the session keep it, has a value of any kind, so that the
chain has an entry for it. `NoEnvironment()`, for a session without its environment, has
none. Used by [`check_saved_names_not_reserved`](@ref).
"""
saves_anything(::NoEnvironment) = false
function saves_anything(environment_trajectories)
    return any(
        kind -> !isempty(saved_names(getproperty(environment_trajectories, kind))),
        (:states, :observations, :actions, :observation_distributions),
    )
end

"""
    check_parameter_names_not_reserved(returned_value)

Throw an informative error if a parameter of the cognitive model in `returned_value`, what a
model of the sessions returned for one sample, is named `environment`, when the sessions have
parameters of the environment model too, which have their entries under that name. Used by
[`sampled_session_parameters`](@ref).
"""
function check_parameter_names_not_reserved(returned_value::NamedTuple)
    parameters = parameters_in(returned_value)
    isempty(parameters.environment_parameters) && return nothing
    for name in keys(parameters.cognitive_parameters)
        check_not_reserved(
            name,
            "the parameters of the environment model",
            "the cognitive model has a parameter named environment",
        )
    end
    return nothing
end

### THE VARIABLES OF THE PARAMETER MODELS AND OF THE DOWNSTREAM MODEL, FROM THE CHAIN OF A FULL MODEL ###

#The variables of the parameter model of a full model, which it had when it ran on each sample, under parameters_model among the values of each, without that name, and after them what the parameter model computed beside the parameters, when it is given
function CognitiveModeling.variables_of_parameters_model(
    values_of_samples::AbstractMatrix{<:AbstractVector{<:Pair}},
    parameters_model,
    additional_outputs=nothing;
    iter_indices,
    chain_indices,
)
    prefix = VarName{:parameters_model}()
    names = [name for (name, value) in first(values_of_samples) if is_under(name, prefix)]
    if isempty(names) && additional_outputs === nothing
        throw(
            ArgumentError(
                "The parameter model of the full model, a $(nameof(typeof(parameters_model))), samples no variables, and nothing that it computed beside the parameters is read. sampled_session_parameters gives the parameters that it gave each session.",
            ),
        )
    end
    values_by_name = map(Dict, values_of_samples)
    entries = empty_entries()
    for name in names
        add_entry!(
            entries,
            without_prefix(name, prefix),
            map(values -> values[name], values_by_name),
        )
    end
    add_additional_output_entries!(
        entries, additional_outputs, map(name -> without_prefix(name, prefix), names)
    )
    return chain_of_entries(
        entries, size(values_of_samples)...; iter_indices, chain_indices
    )
end

"""
    add_additional_output_entries!(entries, additional_outputs, variable_names)

Add an entry under `additional_output` to `entries` for each entry of what a parameter model
computed beside the parameters, where `additional_outputs` has it for every sample, each a
`NamedTuple` with the same names, and add none when it is `nothing`. A variable of the
parameter model among `variable_names` that is under `additional_output` itself is an
informative error. Used by [`CognitiveModeling.variables_of_parameters_model`](@ref).
"""
add_additional_output_entries!(entries, ::Nothing, variable_names) = entries
function add_additional_output_entries!(
    entries, additional_outputs::AbstractMatrix, variable_names
)
    #A variable of the parameter model can't be under the name that the additional output is under
    output_prefix = VarName{:additional_output}()
    if any(name -> is_under(name, output_prefix), variable_names)
        throw(
            ArgumentError(
                "The chain has what the parameter model computed beside the parameters under additional_output, but the parameter model has a variable under that name too. sampled_parameters_model(model, chain; with_additional_output = false) gives the variables alone.",
            ),
        )
    end

    #Add each entry of the additional output, with its value for every sample, under the names of the first sample
    for name in keys(first(additional_outputs))
        add_entry!(
            entries,
            entry_name(:additional_output, name),
            map(output -> getproperty(output, name), additional_outputs),
        )
    end
    return entries
end

#The variables of the downstream model, which a full model has under downstream_model, without that name
function CognitiveModeling.variables_of_downstream_model(
    chain::FlexiChain{<:VarName}, downstream_model
)
    downstream_entries = entries_under(chain, :downstream_model)
    if isempty(downstream_entries)
        throw(
            ArgumentError(
                "The downstream model of the full model, a $(nameof(typeof(downstream_model))), samples no variables.",
            ),
        )
    end
    entries = empty_entries()
    for (name, values) in downstream_entries
        add_entry!(entries, name, values)
    end
    return chain_of_entries(entries, size(chain)...; numbering_of(chain)...)
end

"""
    entries_under(chain, prefix_name)

Return the entries of `chain`, a `FlexiChain` of a full model's variables, whose names are
under `prefix_name`, as pairs of the name without it and the values of every sample, in the
order of the chain. Used by [`variables_of_downstream_model`](@ref).
"""
function entries_under(chain::FlexiChain{<:VarName}, prefix_name::Symbol)
    prefix = VarName{prefix_name}()
    return [
        without_prefix(name, prefix) => Matrix(parent(chain[name])) for
        name in FlexiChains.parameters(chain) if is_under(name, prefix)
    ]
end

"""
    is_under(name, prefix)

Return whether `name`, the name of an entry, is under `prefix`, with the `VarName` of the
installed FlexiChains.jl. Used by [`entries_under`](@ref),
[`add_additional_output_entries!`](@ref) and
[`CognitiveModeling.variables_of_parameters_model`](@ref).
"""
is_under(name::VarName, prefix::VarName) = VarNameFunctions.subsumes(prefix, name)

"""
    without_prefix(name, prefix)

Return `name`, the name of an entry under `prefix`, without `prefix`, with the `VarName` of
the installed FlexiChains.jl. Used by [`entries_under`](@ref) and
[`CognitiveModeling.variables_of_parameters_model`](@ref).
"""
without_prefix(name::VarName, prefix::VarName) = VarNameFunctions.unprefix(name, prefix)

"""
    numbering_of(chain)

Return the numbers of the iterations and the chains of `chain`, a `FlexiChain`, as keyword
arguments of [`chain_of_entries`](@ref), so that a chain made from it is numbered the same
way. Used by [`variables_of_downstream_model`](@ref).
"""
function numbering_of(chain::FlexiChain)
    return (;
        iter_indices=FlexiChains.iter_indices(chain),
        chain_indices=FlexiChains.chain_indices(chain),
    )
end

### WHAT THE DOWNSTREAM MODEL RETURNED, AS A CHAIN ###

#The measurements of a RegressionDownstreamModel or of a MeasurementDownstreamModel, an entry for each measurement of each session, with the values of the rows of that session: a vector over its timesteps, or its value for a regression with a row for each session
function CognitiveModeling.sampled_downstream_values(
    downstream_values::AbstractMatrix,
    downstream_model::Union{
        PreparedRegressionDownstreamModel,PreparedMeasurementDownstreamModel
    },
    sessions_info::MultipleSessionsInfo;
    iter_indices::AbstractVector{<:Integer}=1:size(downstream_values, 1),
    chain_indices::AbstractVector{<:Integer}=1:size(downstream_values, 2),
)
    entries = empty_entries()
    rows_of_regressions = downstream_model.units
    for (session, session_id) in enumerate(sessions_info.session_ids)
        symbol_name_of_session = session_id_to_symbol(session_id)
        for name in keys(rows_of_regressions)
            rows = getproperty(rows_of_regressions, name)
            rows_of_session = findall(==(session), rows.session_of_each_unit)
            add_entry!(
                entries,
                entry_name(symbol_name_of_session, name),
                map(
                    values_of_sample -> values_of_rows(
                        values_of_sample,
                        name,
                        rows_of_session,
                        rows.timestep_of_each_unit,
                    ),
                    downstream_values,
                ),
            )
        end
    end
    return chain_of_entries(
        entries, size(downstream_values)...; iter_indices, chain_indices
    )
end

#What the parts of a CompositeDownstreamModel returned: the entries that each part gives on its own, under the name of the part
function CognitiveModeling.sampled_downstream_values(
    downstream_values::AbstractMatrix,
    downstream_model::CompositeDownstreamModel,
    sessions_info::MultipleSessionsInfo;
    iter_indices::AbstractVector{<:Integer}=1:size(downstream_values, 1),
    chain_indices::AbstractVector{<:Integer}=1:size(downstream_values, 2),
)
    entries = empty_entries()
    for (name, part) in pairs(downstream_model.parts)
        chain_of_part = CognitiveModeling.sampled_downstream_values(
            map(
                values_of_sample -> value_of_part(values_of_sample, name), downstream_values
            ),
            part,
            sessions_info;
            iter_indices,
            chain_indices,
        )
        prefix_of_part = entry_name(name)
        for entry in FlexiChains.parameters(chain_of_part)
            add_entry!(
                entries,
                with_prefix(entry, prefix_of_part),
                Matrix(parent(chain_of_part[entry])),
            )
        end
    end
    return chain_of_entries(
        entries, size(downstream_values)...; iter_indices, chain_indices
    )
end

"""
    value_of_part(values_of_sample, name)

Return what the part `name` of a [`CompositeDownstreamModel`](@ref) returned for one sample,
from `values_of_sample`, what the composite returned for it: a `NamedTuple` with what each
part returned, or `nothing` for a sample whose parameters turned invalid in a session, since
the downstream model doesn't run for it. Used by
[`CognitiveModeling.sampled_downstream_values`](@ref).
"""
value_of_part(::Nothing, name::Symbol) = nothing
function value_of_part(values_of_sample::NamedTuple, name::Symbol)
    return getproperty(values_of_sample, name)
end

"""
    with_prefix(name, prefix)

Return `name`, the name of an entry, under `prefix`, with the `VarName` of the installed
FlexiChains.jl. Used by [`CognitiveModeling.sampled_downstream_values`](@ref).
"""
with_prefix(name::VarName, prefix::VarName) = VarNameFunctions.prefix(name, prefix)

#What another downstream model returned, as one entry
function CognitiveModeling.sampled_downstream_values(
    downstream_values::AbstractMatrix,
    downstream_model,
    sessions_info::MultipleSessionsInfo;
    iter_indices::AbstractVector{<:Integer}=1:size(downstream_values, 1),
    chain_indices::AbstractVector{<:Integer}=1:size(downstream_values, 2),
)
    entries = empty_entries()
    add_entry!(entries, entry_name(:downstream_values), downstream_values)
    return chain_of_entries(
        entries, size(downstream_values)...; iter_indices, chain_indices
    )
end

"""
    values_of_rows(values_of_sample, name, rows_of_session, timestep_of_each_unit)

Return the values of the measurement `name` in `values_of_sample`, what a
`RegressionDownstreamModel` returned for one sample, at `rows_of_session`, the rows of one
session in the regression of the measurement: a vector over the timesteps of the session, or
the value of the session when `timestep_of_each_unit` is `nothing`, for a regression with a
row for each session. A sample whose parameters turned invalid in a session has `nothing`,
since the downstream model doesn't run for it. Used by
[`CognitiveModeling.sampled_downstream_values`](@ref).
"""
values_of_rows(::Nothing, name::Symbol, rows_of_session, timestep_of_each_unit) = nothing
function values_of_rows(
    values_of_sample::NamedTuple, name::Symbol, rows_of_session, ::Nothing
)
    return only(getproperty(values_of_sample, name)[rows_of_session])
end
function values_of_rows(
    values_of_sample::NamedTuple, name::Symbol, rows_of_session, ::AbstractVector
)
    return getproperty(values_of_sample, name)[rows_of_session]
end
