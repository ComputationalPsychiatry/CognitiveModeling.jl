### A TIMESTEP OF ONE MODEL, FOR simulate_timestep AND simulate_timestep! ###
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
