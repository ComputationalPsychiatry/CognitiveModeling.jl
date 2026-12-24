### THE TRAJECTORIES OF FITTED SESSIONS SIMULATED AGAIN ###

#The copy of the model and the numbering of the samples are made by the helpers in get_sampled_variables.jl

#Makes a copy of the model whose sessions are simulated and save what the SaveTrajectories select, without its downstream model, simulates them for every sample of the chain, as Turing.jl's predict would, and makes a chain of the trajectories they saved. Turing.jl's predict gives a chain of the simulated variables, not what the model returns, which has the trajectories of the sessions, so the model runs once for every sample, and what it returns is kept
function CognitiveModeling.predict_session_trajectories(
    rng::AbstractRNG,
    model::DynamicPPL.Model,
    chain::Turing.FlexiChains.FlexiChain;
    save_cognitive_trajectories::SaveTrajectories=SaveTrajectories(),
    save_environment_trajectories::SaveTrajectories=SaveTrajectories(),
)
    #The sessions are simulated under names apart from the fit's, so that everything within them is drawn again, with the parameters of each sample
    predictive_model = without_downstream_model(
        with_sessions_simulated(
            model,
            info -> decondition_sessions(
                with_save_trajectories(
                    info, save_cognitive_trajectories, save_environment_trajectories
                ),
            ),
            "predict_session_trajectories",
        ),
    )
    returned_values = returned_for_samples(rng, predictive_model, chain)
    numbering = sample_numbering(chain)
    session_info = info_of(predictive_model)
    if session_info isa SessionInfo
        return sampled_session_trajectories(returned_values; numbering...)
    else
        return sampled_session_trajectories(returned_values, session_info; numbering...)
    end
end

#A chain of another kind is an error, which says what the function takes
function CognitiveModeling.predict_session_trajectories(
    rng::AbstractRNG, model::DynamicPPL.Model, chain; keywords...
)
    return throw_not_flexichain("predict_session_trajectories(model, chain)", chain)
end

function CognitiveModeling.predict_session_trajectories(
    model::DynamicPPL.Model, chain; keywords...
)
    return predict_session_trajectories(default_rng(), model, chain; keywords...)
end

### THE PARAMETERS OF SESSIONS THAT A CHAIN HAS NO VALUES FOR ###

#Runs a full model without its downstream model, several sessions or a single session for every sample of the chain, with the values of the sample and everything else drawn, as predict draws it, and makes a chain of the parameters each session was given
function CognitiveModeling.predict_session_parameters(
    rng::AbstractRNG, model::DynamicPPL.Model, chain::Turing.FlexiChains.FlexiChain
)
    if !is_session_model(model)
        throw(
            ArgumentError(
                "predict_session_parameters(model, chain) takes a model made by full_model, multiple_sessions_model or session_model, but this one is made by $(model.f).",
            ),
        )
    end
    returned_values = returned_for_samples(rng, without_downstream_model(model), chain)
    numbering = sample_numbering(chain)
    session_info = info_of(model)
    if session_info isa SessionInfo
        return sampled_session_parameters(returned_values; numbering...)
    else
        return sampled_session_parameters(returned_values, session_info; numbering...)
    end
end

#A chain of another kind is an error, which says what the function takes
function CognitiveModeling.predict_session_parameters(
    rng::AbstractRNG, model::DynamicPPL.Model, chain
)
    return throw_not_flexichain("predict_session_parameters(model, chain)", chain)
end

function CognitiveModeling.predict_session_parameters(model::DynamicPPL.Model, chain)
    return predict_session_parameters(default_rng(), model, chain)
end

### WHAT THE DOWNSTREAM MODEL RETURNS, WITH WHAT A CHAIN HAS NO VALUES FOR ###

#Runs a full model for every sample of the chain, with the values of the sample and everything else drawn, as predict draws it, and keeps what its downstream model returned: a matrix with the iterations down and the chains across
function CognitiveModeling.predict_downstream_values(
    rng::AbstractRNG, model::DynamicPPL.Model, chain::Turing.FlexiChains.FlexiChain
)
    check_is_full_model(model, "predict_downstream_values")
    return map(
        returned_value -> returned_value.downstream_values,
        returned_for_samples(rng, model, chain),
    )
end

#A chain of another kind is an error, which says what the function takes
function CognitiveModeling.predict_downstream_values(
    rng::AbstractRNG, model::DynamicPPL.Model, chain
)
    return throw_not_flexichain("predict_downstream_values(model, chain)", chain)
end

function CognitiveModeling.predict_downstream_values(model::DynamicPPL.Model, chain)
    return predict_downstream_values(default_rng(), model, chain)
end
