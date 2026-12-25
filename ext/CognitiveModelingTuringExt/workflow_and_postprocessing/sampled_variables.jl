### THE TRAJECTORIES AND THE PARAMETERS OF FITTED SESSIONS, READ FROM A CHAIN ###

#Makes a copy of the model whose sessions save what the SaveTrajectories select, reruns it on every sample of the chain, and makes a chain of the trajectories the sessions saved
function CognitiveModeling.sampled_session_trajectories(
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain;
    save_cognitive_trajectories::SaveTrajectories=SaveTrajectories(),
    save_environment_trajectories::SaveTrajectories=SaveTrajectories(),
    with_initial_timestep::Bool=true,
    sample_new_variables::Bool=false,
    rng::AbstractRNG=default_rng(),
)
    saving_model = without_downstream_model(
        with_session_info(
            model,
            info -> with_save_trajectories(
                info, save_cognitive_trajectories, save_environment_trajectories
            ),
            "sampled_session_trajectories",
        ),
    )
    returned_values = returned_for_samples(saving_model, chain; sample_new_variables, rng)
    numbering = sample_numbering(chain)
    info = info_of(saving_model)
    if info isa SessionInfo
        return sampled_session_trajectories(
            returned_values; with_initial_timestep, numbering...
        )
    else
        return sampled_session_trajectories(
            returned_values, info; with_initial_timestep, numbering...
        )
    end
end

#Reruns a full model without its downstream model, several sessions or a single session on every sample of the chain, and makes a chain of the parameters each session was given
function CognitiveModeling.sampled_session_parameters(
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain;
    sample_new_variables::Bool=false,
    rng::AbstractRNG=default_rng(),
)
    #A model of one's own has no session info to name the parameters by, so what it returns is given instead
    if !is_session_model(model)
        throw(
            ArgumentError(
                "sampled_session_parameters(model, chain) takes a model made by full_model, multiple_sessions_model or session_model, but this one is made by $(model.f). For a model of one's own, give sampled_session_parameters what returned(model, chain) gives instead.",
            ),
        )
    end
    returned_values = returned_for_samples(
        without_downstream_model(model), chain; sample_new_variables, rng
    )
    numbering = sample_numbering(chain)
    info = info_of(model)
    if info isa SessionInfo
        return sampled_session_parameters(returned_values; numbering...)
    else
        return sampled_session_parameters(returned_values, info; numbering...)
    end
end

#Makes a copy of the model whose sessions save the state that the posterior of each selection of models is read from, without its downstream model, reruns it on every sample of the chain, and reads the posterior from what the sessions saved
function CognitiveModeling.model_selection_posterior(
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain;
    sample_new_variables::Bool=false,
    rng::AbstractRNG=default_rng(),
)
    #A model of one's own has no session info to read the selection from, so what it returns is given instead
    if !is_session_model(model)
        throw(
            ArgumentError(
                "model_selection_posterior(model, chain) takes a model made by full_model, multiple_sessions_model or session_model, but this one is made by $(model.f). Give it the values that returned(model, chain) gives and the session info instead.",
            ),
        )
    end
    saving_model = without_downstream_model(
        with_session_info(model, with_selection_states_saved, "model_selection_posterior")
    )
    return model_selection_posterior(
        returned_for_samples(saving_model, chain; sample_new_variables, rng),
        info_of(saving_model),
    )
end

#A chain of another kind is an error, which says what the functions take
function CognitiveModeling.sampled_session_trajectories(
    model::DynamicPPL.Model, chain; keywords...
)
    return throw_not_flexichain("sampled_session_trajectories(model, chain)", chain)
end
function CognitiveModeling.sampled_session_parameters(
    model::DynamicPPL.Model, chain; keywords...
)
    return throw_not_flexichain("sampled_session_parameters(model, chain)", chain)
end
function CognitiveModeling.model_selection_posterior(
    model::DynamicPPL.Model, chain; keywords...
)
    return throw_not_flexichain("model_selection_posterior(model, chain)", chain)
end

"""
    throw_not_flexichain(call, chain)

Throw an `ArgumentError` which says that `call`, a function of a model and a chain, takes a
`FlexiChain`, and the type of `chain`, which isn't one. Used by the functions that read a
fit, such as `sampled_session_trajectories`.
"""
function throw_not_flexichain(call::AbstractString, chain)
    return throw(
        ArgumentError(
            "$call takes a FlexiChain, but the chain is of type $(nameof(typeof(chain)))."
        ),
    )
end

"""
    is_session_model(model)

Return whether `model` is a Turing.jl model made by `turing_full_model`,
`turing_multiple_behavioral_sessions` or `turing_behavioral_session`. Used by the functions
that read a fit, by those that predict from it, and by those that change the data of a
model's sessions, such as `condition_sessions`.
"""
function is_session_model(model::DynamicPPL.Model)
    return model.f === CognitiveModeling.turing_full_model ||
           model.f === CognitiveModeling.turing_multiple_behavioral_sessions ||
           model.f === CognitiveModeling.turing_behavioral_session
end

### HELPERS FOR READING AND SIMULATING FITTED SESSIONS ###

"""
    with_session_info(model, change, function_name)

Return a copy of `model`, a Turing.jl model made by `turing_full_model`,
`turing_multiple_behavioral_sessions` or `turing_behavioral_session`, whose session info is
what `change` makes of its own: a `SessionInfo` for a single session, and a
`MultipleSessionsInfo` for several. Its other arguments, its keyword arguments and whether
it is marked thread-safe stay as they are. Any other model is an error, which names
`function_name`, the function that was called. Used by `sampled_session_trajectories`,
`model_selection_posterior`, `condition_sessions` and `with_sessions_simulated`, which
`decondition_sessions` calls.
"""
function with_session_info(
    model::DynamicPPL.Model{F,argnames,defaultnames,missings,Targs,Tdefaults,Ctx,Threaded},
    change,
    function_name::AbstractString,
) where {F,argnames,defaultnames,missings,Targs,Tdefaults,Ctx,Threaded}
    args = model.args
    if model.f === CognitiveModeling.turing_behavioral_session
        new_args = merge(args, (; session_info=change(args.session_info)))
    elseif model.f === CognitiveModeling.turing_multiple_behavioral_sessions
        new_args = merge(args, (; sessions_info=change(args.sessions_info)))
    elseif model.f === CognitiveModeling.turing_full_model
        #The sessions of a full model run their environment when its parameters are sampled, as when the model was made, and its two models stay as they were prepared
        prepared_full_model = args.prepared_full_model::PreparedFullModel
        new_args = merge(
            args,
            (;
                prepared_full_model=with_sessions_info(
                    prepared_full_model, change(prepared_full_model.sessions_info)
                ),
            ),
        )
    else
        throw(
            ArgumentError(
                "$function_name(model, chain; save_cognitive_trajectories) takes a model made by full_model, multiple_sessions_model or session_model, but this one is made by $(model.f). For a model of one's own, give sampled_session_trajectories what returned(model, chain) gives instead.",
            ),
        )
    end
    return DynamicPPL.Model{Threaded,missings}(
        model.f, new_args, model.defaults, model.context
    )
end

#The functions that read or simulate a fit again run the model for what the parameter model and the sessions give, which the downstream model comes after, so it is left out: it would run for nothing, and throw when it reads a state that the sessions of the copy don't save
"""
    without_downstream_model(model)

Return a copy of `model`, a Turing.jl model made by `turing_full_model`, with
[`NoDownstreamModel`](@ref) in the place of its downstream model, prepared and as it was
before, as [`CognitiveModeling.without_downstream_model`](@ref) leaves it out of the
prepared parts, and everything else the same, also whether it is marked thread-safe, or
`model` itself when it is made by `turing_multiple_behavioral_sessions` or
`turing_behavioral_session`, which have none. Used by the functions that read a fit, such as
`sampled_session_trajectories`.
"""
function without_downstream_model(model::DynamicPPL.Model)
    model.f === CognitiveModeling.turing_full_model || return model
    prepared_full_model = model.args.prepared_full_model::PreparedFullModel
    return with_prepared_full_model(
        model, CognitiveModeling.without_downstream_model(prepared_full_model)
    )
end

"""
    with_prepared_full_model(model, prepared_full_model)

Return a copy of `model`, a Turing.jl model made by `turing_full_model`, with
`prepared_full_model`, a `PreparedFullModel`, in place of its own, and everything else the
same: its keyword arguments, its context and whether it is marked thread-safe. Used by
`without_downstream_model` and `condition_sessions`.
"""
function with_prepared_full_model(
    model::DynamicPPL.Model{F,argnames,defaultnames,missings,Targs,Tdefaults,Ctx,Threaded},
    prepared_full_model::PreparedFullModel,
) where {F,argnames,defaultnames,missings,Targs,Tdefaults,Ctx,Threaded}
    return DynamicPPL.Model{Threaded,missings}(
        model.f, merge(model.args, (; prepared_full_model)), model.defaults, model.context
    )
end

"""
    info_of(model)

Return the session info that `model` runs, a model made by `turing_full_model`,
`turing_multiple_behavioral_sessions` or `turing_behavioral_session`, or by
`with_session_info`: the `SessionInfo` of a single session, or the `MultipleSessionsInfo` of
several. Used by the functions that read a fit, by those that predict from it, and by those
that change the data of a model's sessions, such as `condition_sessions`.
"""
function info_of(model::DynamicPPL.Model)
    if model.f === CognitiveModeling.turing_behavioral_session
        return model.args.session_info
    elseif model.f === CognitiveModeling.turing_full_model
        return model.args.prepared_full_model.sessions_info
    else
        return model.args.sessions_info
    end
end

#A chain has what a model sampled under the names that the model gave it: one variable with every session, for a parameter with a value for each session. A copy of the model for a new table asks for a part of such a variable, such as the value of its third session. FlexiChains.jl finds a part of a variable by rebuilding the whole sample, which fails for a sample with imputed values at different timesteps of different sessions (DynamicPPL 0.42, fixed on its main branch). So each sample is given to the model as a dictionary from the names of the chain to their values, in which DynamicPPL.jl finds a part of a variable without rebuilding anything. DynamicPPL.jl 0.43 has the fix, and makes returned with InitFromParams public, which this can then call in place of the internal functions
"""
    returned_for_samples(model, chain; sample_new_variables=false, rng=default_rng())

Return a matrix with what `model` returns for every sample of `chain`, iterations down and
chains across, with the values of the sample for the variables of the model, also for a
variable that is a part of one of the chain, such as the value of one session in the
variable with every session. A variable that the chain has no value for is an error, from
[`NoValueInChain`](@ref), and with `sample_new_variables = true` it is sampled from the
model with `rng`, given the values of the sample for the others, as Turing.jl's `predict`
samples it. Used by the functions that read a fit, such as `sampled_session_parameters`.
"""
function returned_for_samples(
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain;
    sample_new_variables::Bool=false,
    rng::AbstractRNG=default_rng(),
)
    runs = runs_of_samples(
        rng, model, chain, sample_new_variables, () -> DynamicPPL.OnlyAccsVarInfo()
    )
    return map(first, runs)
end

"""
    returned_and_values_for_samples(model, chain; sample_new_variables=false,
                                    rng=default_rng())

Return a matrix with what `model` returns for every sample of `chain`, as
[`returned_for_samples`](@ref) does, together with the values of the variables of the model
in that sample, as a pair of the two, with the values in a vector of pairs of the names of
the variables and their values. Used by `sampled_parameters_model` for a copy of a full
model for a new table.
"""
function returned_and_values_for_samples(
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain;
    sample_new_variables::Bool=false,
    rng::AbstractRNG=default_rng(),
)
    #The values of the variables are recorded as the model runs, untransformed
    runs = runs_of_samples(
        rng,
        model,
        chain,
        sample_new_variables,
        () -> DynamicPPL.OnlyAccsVarInfo((DynamicPPL.RawValueAccumulator(false),)),
    )
    return map(runs) do (returned_value, varinfo)
        return (returned_value, collect(pairs(DynamicPPL.get_raw_values(varinfo))))
    end
end

"""
    runs_of_samples(rng, model, chain, sample_new_variables, new_varinfo)

Return a matrix with what `DynamicPPL.init!!` returns for every sample of `chain`, what
`model` returns and the varinfo that `new_varinfo()` made for the sample, when the model runs
with the values of the sample as [`returned_for_samples`](@ref) describes. Used by
[`returned_for_samples`](@ref) and [`returned_and_values_for_samples`](@ref).
"""
function runs_of_samples(
    rng::AbstractRNG,
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain,
    sample_new_variables::Bool,
    new_varinfo,
)
    #A variable that the chain has no value for is an error, or is sampled from its prior given the rest, in a method for each, so that the model runs with one type of initialization
    when_chain_has_no_value = if sample_new_variables
        DynamicPPL.InitFromPrior()
    else
        NoValueInChain()
    end
    return runs_of_samples(rng, model, chain, when_chain_has_no_value, new_varinfo)
end
function runs_of_samples(
    rng::AbstractRNG,
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain,
    when_chain_has_no_value::DynamicPPL.AbstractInitStrategy,
    new_varinfo,
)
    #The values of each variable of the chain, for every sample
    names = collect(Turing.FlexiChains.parameters(chain))
    values_of_names = map(name -> chain[name], names)
    n_iterations, n_chains = size(chain)
    return [
        begin
            values_of_sample = Dict{VarName,Any}(
                name => values[i, j] for (name, values) in zip(names, values_of_names)
            )
            DynamicPPL.init!!(
                rng,
                model,
                new_varinfo(),
                DynamicPPL.InitFromParams(values_of_sample, when_chain_has_no_value),
                DynamicPPL.UnlinkAll(),
            )
        end for i in 1:n_iterations, j in 1:n_chains
    ]
end

#Without sample_new_variables, a variable that the chain has no value for is an error that says how to sample it, where DynamicPPL.jl would only say that no value was given
"""
    NoValueInChain()

How a variable that the chain has no value for is initialized when a fit is read without
`sample_new_variables = true`: it throws an `ArgumentError` which names the variable and
says how to sample it. Used by [`runs_of_samples`](@ref).
"""
struct NoValueInChain <: DynamicPPL.AbstractInitStrategy end
function DynamicPPL.init(
    ::AbstractRNG, name::VarName, ::Distributions.Distribution, ::NoValueInChain
)
    return throw(
        ArgumentError(
            "The chain has no value for $name, a variable of the model, as a copy of the model for a new table can have for its new sessions and levels. With sample_new_variables = true, such a variable is sampled from the model, given the values of the sample for the others.",
        ),
    )
end

"""
    sample_numbering(chain)

Return the numbers of the iterations and the chains of `chain`, a `FlexiChain`, as keyword
arguments, so that the chain of the trajectories or the parameters is numbered the same way.
Used by the functions that return a chain of what the sessions gave, such as
`sampled_session_trajectories` and `sampled_downstream_values`.
"""
function sample_numbering(chain::Turing.FlexiChains.FlexiChain)
    return (;
        iter_indices=Turing.FlexiChains.iter_indices(chain),
        chain_indices=Turing.FlexiChains.chain_indices(chain),
    )
end

### THE VARIABLES OF THE PARAMETER MODELS AND OF THE DOWNSTREAM MODEL, READ FROM A CHAIN ###

#Reads the variables of the parameter model of a full model from the chain, which has them under parameters_model, and adds what the parameter model computed beside the parameters, when it computed anything, unless that is left out. A copy of the model for a new table can have other variables than the chain: the values of its sessions under the numbers that they have in the model, and those of what the model doesn't have, such as a new participant, which it has when it runs on every sample of the chain
function CognitiveModeling.sampled_parameters_model(
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain;
    with_additional_output::Bool=true,
    sample_new_variables::Bool=false,
    rng::AbstractRNG=default_rng(),
)
    check_is_full_model(model, "sampled_parameters_model")
    parameters_model = model.args.prepared_full_model.parameters_model

    #The downstream model comes after the parameter model, so the model runs without it
    model_without_downstream = without_downstream_model(model)
    if !isempty(Turing.FlexiChains.iter_indices(chain)) &&
        !has_parameters_model_variables_of_chain(
        model_without_downstream, chain, sample_new_variables, rng
    )
        runs = returned_and_values_for_samples(
            model_without_downstream, chain; sample_new_variables, rng
        )
        additional_outputs = if with_additional_output
            additional_outputs_of(map(first, runs))
        else
            nothing
        end
        return CognitiveModeling.variables_of_parameters_model(
            map(last, runs),
            parameters_model,
            additional_outputs;
            sample_numbering(chain)...,
        )
    end
    additional_outputs = if with_additional_output
        additional_outputs_of_samples(model, chain; sample_new_variables, rng)
    else
        nothing
    end
    return CognitiveModeling.variables_of_parameters_model(
        chain, parameters_model, additional_outputs
    )
end

#Whether a model has the variables of the chain is seen on the first sample, with a copy of the random number generator, so that what is sampled afterwards is what the other functions sample with the same generator
"""
    has_parameters_model_variables_of_chain(model, chain, sample_new_variables, rng)

Return whether the variables of the parameter model of `model`, a Turing.jl model made by
`turing_full_model`, are those that `chain` has under `parameters_model`, as they are for
the model that the chain was sampled from, which is seen by running the model on the first
sample of the chain, with a copy of `rng`. A copy of the model for a new table can have
others: the values of its sessions under the numbers that they have in the model, and the
deviations of levels of varying effects that the model doesn't have. Used by
`sampled_parameters_model`.
"""
function has_parameters_model_variables_of_chain(
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain,
    sample_new_variables::Bool,
    rng::AbstractRNG,
)
    prefix = VarName{:parameters_model}()
    first_sample = chain[iter = 1:1, chain = 1:1]
    values_of_model = last(
        only(
            returned_and_values_for_samples(
                model, first_sample; sample_new_variables, rng=copy(rng)
            ),
        ),
    )
    names_of_model = Set(
        name for (name, value) in values_of_model if DynamicPPL.subsumes(prefix, name)
    )
    names_of_chain = Set(
        name for
        name in Turing.FlexiChains.parameters(chain) if DynamicPPL.subsumes(prefix, name)
    )
    return names_of_model == names_of_chain
end

"""
    additional_outputs_of_samples(model, chain; sample_new_variables=false,
                                  rng=default_rng())

Return what the parameter model of `model`, a Turing.jl model made by `turing_full_model`,
computed beside the parameters, for every sample of `chain`, the `additional_output` of the
`parameters_model_output` that the model returns, or `nothing` when it computed nothing else.
The model is rerun without its downstream model, first on one sample, which says whether
there is anything to read, and only then on every sample, with `sample_new_variables` and
`rng` as [`returned_for_samples`](@ref) takes them. Used by `sampled_parameters_model`.
"""
function additional_outputs_of_samples(
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain;
    sample_new_variables::Bool=false,
    rng::AbstractRNG=default_rng(),
)
    #A chain without samples has nothing to read
    isempty(Turing.FlexiChains.iter_indices(chain)) && return nothing

    #The downstream model comes after the parameter model, so what that computed is the same without it
    model_without_downstream = without_downstream_model(model)

    #Rerun the model on the first sample, which says whether the parameter model computed anything else
    first_sample = chain[iter = 1:1, chain = 1:1]
    first_returned_value = first(
        returned_for_samples(
            model_without_downstream, first_sample; sample_new_variables, rng
        ),
    )
    isempty(first_returned_value.parameters_model_output.additional_output) &&
        return nothing

    #Rerun it on every sample, and take what the parameter model computed in each
    return additional_outputs_of(
        returned_for_samples(model_without_downstream, chain; sample_new_variables, rng)
    )
end

"""
    additional_outputs_of(returned_values)

Return what the parameter model computed beside the parameters in each of `returned_values`,
what a model made by `turing_full_model` returned for every sample, the `additional_output`
of each `parameters_model_output`, or `nothing` when it computed nothing else. Used by
[`additional_outputs_of_samples`](@ref) and `sampled_parameters_model`.
"""
function additional_outputs_of(returned_values::AbstractMatrix)
    isempty(first(returned_values).parameters_model_output.additional_output) &&
        return nothing
    return map(
        returned_value -> returned_value.parameters_model_output.additional_output,
        returned_values,
    )
end

#Reads the variables of the downstream model of a full model from the chain, which has them under downstream_model
function CognitiveModeling.sampled_downstream_model(
    model::DynamicPPL.Model, chain::Turing.FlexiChains.FlexiChain
)
    check_is_full_model(model, "sampled_downstream_model")
    return CognitiveModeling.variables_of_downstream_model(
        chain, model.args.prepared_full_model.downstream_model
    )
end

#Runs a full model with its downstream model on every sample of the chain, and makes a chain of what the downstream model returned, with the measurements of each session apart for a RegressionDownstreamModel
function CognitiveModeling.sampled_downstream_values(
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain;
    sample_new_variables::Bool=false,
    rng::AbstractRNG=default_rng(),
)
    check_is_full_model(model, "sampled_downstream_values")
    returned_values = returned_for_samples(model, chain; sample_new_variables, rng)
    prepared_full_model = model.args.prepared_full_model::PreparedFullModel
    return sampled_downstream_values(
        map(returned_value -> returned_value.downstream_values, returned_values),
        prepared_full_model.downstream_model,
        prepared_full_model.sessions_info;
        sample_numbering(chain)...,
    )
end

#A chain of another kind is an error, which says what the functions take
function CognitiveModeling.sampled_downstream_values(
    model::DynamicPPL.Model, chain; keywords...
)
    return throw_not_flexichain("sampled_downstream_values(model, chain)", chain)
end
function CognitiveModeling.sampled_parameters_model(
    model::DynamicPPL.Model, chain; keywords...
)
    return throw_not_flexichain("sampled_parameters_model(model, chain)", chain)
end
function CognitiveModeling.sampled_downstream_model(model::DynamicPPL.Model, chain)
    return throw_not_flexichain("sampled_downstream_model(model, chain)", chain)
end

"""
    check_is_full_model(model, function_name)

Throw an informative error if `model` isn't a Turing.jl model made by `turing_full_model`,
the only model that `function_name` takes. Used by `sampled_parameters_model`,
`sampled_downstream_model` and `sampled_downstream_values`.
"""
function check_is_full_model(model::DynamicPPL.Model, function_name::AbstractString)
    if model.f !== CognitiveModeling.turing_full_model
        throw(
            ArgumentError(
                "$function_name(model, chain) takes a model made by full_model, but this one is made by $(model.f).",
            ),
        )
    end
    return nothing
end
