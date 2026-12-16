### MODEL FOR A SINGLE TIMESTEP ###

"""
    turing_run_timestep_both_models(session_info, t, cognitive_parameters,
                               environment_parameters, previous)

Turing.jl model which runs timestep `t` of a session from `previous`, the values of the
timestep before, and returns the values of this one: what the next one starts from, together
with what the session saves and scores. They are arranged as a simulation arranges them. The
cognitive model's are at the top: its `state`, the `observation` it received, its `action`,
the `action_distribution` it gave, and `actions_to_condition_on_at_timestep`, together with
`parameters_valid`, whether the parameters of both models are valid on this timestep, as
[`combine_parameters_valid`](@ref) combines them. The environment's are under
`environment`, in its own names: its `state`, its `observation`, the `action` it received,
the `observation_distribution` it gave, and `observations_to_condition_on_at_timestep`.
Without an environment, `environment` only has a `state`, which is `nothing`.

Each model runs as [`turing_run_timestep_one_model`](@ref), the environment's under the
prefix `environment`. Without an environment, the observation comes from the data: the
model acts on this timestep's observation when the environment starts, and on the previous
one when the agent starts. With an environment, the environment gives the observation in
response to the action, before the model acts when the environment starts, and after when
the agent starts. Used by [`turing_run_all_timesteps`](@ref).
"""
Turing.@model function turing_run_timestep_both_models(
    session_info::SessionInfo{<:Any,NoEnvironment},
    t,
    cognitive_parameters,
    environment_parameters,
    previous,
)
    data_observation = select_row_values(
        session_info.observations,
        statuses_of_row(session_info.observations, t),
        t,
        session_info.row_type_of_observations,
    )

    #The model acts on this timestep's observation when the environment starts, and on the previous one when the agent starts
    observation = if session_info.who_starts isa EnvironmentStarts
        data_observation
    else
        previous.observation
    end
    cognitive ~ to_submodel(
        turing_run_timestep_one_model(
            session_info.cognitive_model,
            ModelContext(
                observation,
                previous.state,
                previous.action,
                cognitive_parameters,
                get_timestep_size(session_info.timestep_sizes, t),
                default_rng(),
                session_info.who_starts,
            ),
            session_info.actions,
            session_info.row_type_of_actions,
            t,
        ),
        false,
    )

    #The next timestep starts from this timestep's observation in the data. The observation and the action can have one of two types, so they go in through build_named_entry
    return merge(
        (; state=cognitive.new_state),
        build_named_entry(Val(:observation), data_observation),
        build_named_entry(Val(:action), cognitive.output),
        (;
            action_distribution=cognitive.output_distribution,
            actions_to_condition_on_at_timestep=cognitive.outputs_to_condition_on,
            parameters_valid=cognitive.parameters_valid,
            environment=(; state=nothing),
        ),
    )
end

Turing.@model function turing_run_timestep_both_models(
    session_info::SessionInfo{<:Any,<:AbstractTimestepModel},
    t,
    cognitive_parameters,
    environment_parameters,
    previous,
)
    timestep_size = get_timestep_size(session_info.timestep_sizes, t)
    who_starts = session_info.who_starts

    #When the environment starts, it gives this timestep's observation, in its own names, in response to the previous action as the action map passes it on
    if who_starts isa EnvironmentStarts
        environment ~ to_submodel(
            prefix(
                turing_run_timestep_one_model(
                    session_info.environment,
                    ModelContext(
                        map_names(previous.action, session_info.action_map),
                        previous.environment.state,
                        previous.environment.observation,
                        environment_parameters,
                        timestep_size,
                        default_rng(),
                        who_starts,
                    ),
                    session_info.environment_observations,
                    session_info.row_type_of_environment_observations,
                    t,
                ),
                @varname(environment),
            ),
            false,
        )
        environment_observation = environment.output
        observation = map_names(environment_observation, session_info.observation_map)
    else
        observation = previous.observation
    end

    #Run the cognitive model on the observation
    cognitive ~ to_submodel(
        turing_run_timestep_one_model(
            session_info.cognitive_model,
            ModelContext(
                observation,
                previous.state,
                previous.action,
                cognitive_parameters,
                timestep_size,
                default_rng(),
                who_starts,
            ),
            session_info.actions,
            session_info.row_type_of_actions,
            t,
        ),
        false,
    )
    action = cognitive.output
    environment_action = map_names(action, session_info.action_map)

    #When the agent starts, the environment responds to the action, as the action map passes it on, with the next observation in its own names
    if who_starts isa AgentStarts
        environment ~ to_submodel(
            prefix(
                turing_run_timestep_one_model(
                    session_info.environment,
                    ModelContext(
                        environment_action,
                        previous.environment.state,
                        previous.environment.observation,
                        environment_parameters,
                        timestep_size,
                        default_rng(),
                        who_starts,
                    ),
                    session_info.environment_observations,
                    session_info.row_type_of_environment_observations,
                    t,
                ),
                @varname(environment),
            ),
            false,
        )
        environment_observation = environment.output
        observation = map_names(environment_observation, session_info.observation_map)
    end

    #Collect the environment's values, in its own names. The observations and the actions can have one of two types, so they go in through build_named_entry
    environment_timestep_values = merge(
        (; state=environment.new_state),
        build_named_entry(Val(:observation), environment_observation),
        build_named_entry(Val(:action), environment_action),
        (;
            observation_distribution=environment.output_distribution,
            observations_to_condition_on_at_timestep=environment.outputs_to_condition_on,
        ),
    )

    #Collect the cognitive model's values at the top, with the environment's under environment
    return merge(
        (; state=cognitive.new_state),
        build_named_entry(Val(:observation), observation),
        build_named_entry(Val(:action), action),
        (;
            action_distribution=cognitive.output_distribution,
            actions_to_condition_on_at_timestep=cognitive.outputs_to_condition_on,
            parameters_valid=combine_parameters_valid(
                cognitive.parameters_valid, environment.parameters_valid
            ),
        ),
        build_named_entry(Val(:environment), environment_timestep_values),
    )
end

#The row is read here, since it can have one of several types when the data holds a marker, which the compiler splits within a function but not across a model's arguments
"""
    turing_run_timestep_one_model(model, context, data_columns, row_type, t)

Turing.jl model for one model's part of timestep `t`, the same for a cognitive model and an
environment model: `model` runs on `context` with [`turing_timestep_model`](@ref), and its
outputs are then taken from row `t` of `data_columns`, the data for them, read with the
status of each of its values, from [`statuses_of_row`](@ref), as one of the types of its
rows in `row_type`, the [`RowType`](@ref) from the session's [`SessionInfo`](@ref), where it
has values, imputed from what the model gave where they are [`ImputedMissingValue`](@ref),
as [`turing_impute_missing_values`](@ref) does, and are the marker that the data has for
them otherwise, such as `UnimputedMissingValue()` or `NoValue()`. It returns the output, the
model's new state, the distribution it gave for the output and which outputs to condition on
at the timestep, as [`find_outputs_to_condition_on`](@ref) gives it, so that their values
can be scored against the distributions at the end of the session, and whether the model's
parameters are valid, as it gave it in its [`ModelOutput`](@ref). The new state is what
[`state_after_outputs`](@ref) gives once the outputs are known. When the model is a
selection of models whose selected model the fit sums out, the logarithm of the probability
in the [`LogProbabilityOfValidModels`](@ref) that it gives for `parameters_valid` is added
to the log density. The row is read here and not given. Used by
[`turing_run_timestep_both_models`](@ref).
"""
Turing.@model function turing_run_timestep_one_model(
    model, context, data_columns, row_type, t
)
    #Read the status of each value of this timestep's row of the data for the model's outputs, which says whether it is in the data, sampled, or a marker that the models receive, and the row by them, as one of the types of its rows
    statuses = statuses_of_row(data_columns, t)
    data_output = select_row_values(data_columns, statuses, t, row_type)

    #Run the model's timestep with the Turing version, so that a model can sample within it, and check that it returned a ModelOutput
    model_output ~ to_submodel(turing_timestep_model(model, context), false)
    model_output = check_model_output(model_output, model)

    #A selection of models whose selected model the fit sums out gives the probability that one of its models which can give the outputs gives them, which is added here for the model of the session. A selection that holds it takes it into its weights instead
    log_probability = log_probability_of_valid_models(model_output.parameters_valid)
    if log_probability !== nothing
        Turing.@addlogprob! log_probability
    end

    #Take the outputs from the data where it has them, and impute those that are missing from the distributions the model gave
    if has_missing_value(statuses, data_output)
        output ~ to_submodel(
            turing_impute_missing_values(
                statuses, data_output, model_output.output_distribution
            ),
            false,
        )
    else
        output = data_output
    end

    #Find which outputs have values in the data to condition on, which the session scores against the distributions the model gave, all at once at its end
    outputs_to_condition_on = find_outputs_to_condition_on(
        statuses, data_output, model_output.output_distribution, model
    )

    #A state which depends on the outputs once they are known, as the posterior probability of each model of a selection whose selected model the fit sums out, is updated with them
    new_state = state_after_outputs(
        model, model_output.new_state, model_output.output_distribution, output
    )

    #Return the outputs, the model's new state, the distributions it gave, which outputs to condition on and whether the parameters are valid. The outputs can have one of two types, so they go in through build_named_entry
    return merge(
        build_named_entry(Val(:output), output),
        (;
            new_state=new_state,
            output_distribution=model_output.output_distribution,
            outputs_to_condition_on=outputs_to_condition_on,
            parameters_valid=model_output.parameters_valid,
        ),
    )
end
