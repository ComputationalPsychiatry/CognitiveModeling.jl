### THE TIMESTEP OF EACH MODEL OF A SELECTION ###

"""
    turing_timestep_of_each_model(::Val{names}, models, model, context, ruled_out)

Turing.jl model which runs a timestep of each of `models`, a tuple of the models of `model`,
a [`ModelSelection`](@ref), named in `names`, on the context that [`context_of_model`](@ref)
makes of `context`, run under the model's name, so that a model which samples within its
timesteps has its variables, named like `timesteps[3].learner.noise`: with
[`turing_invalid_timestep`](@ref) for a model that `ruled_out`, a tuple with whether the
selection has ruled out each model before the timestep, says is ruled out, from the second
timestep on, as [`runs_invalid_timestep`](@ref) says, and with
[`turing_timestep_model`](@ref) otherwise. Each model has a statement of its own, in a
method for each number of models up to [`MOST_MODELS_WRITTEN_OUT`](@ref), and with more
models the first is taken off until that many are left. It returns what
[`timestep_of_each_model`](@ref) returns for a simulation: what each model gave for the
outputs, under the names of the selection, and which of them each leaves out, in tuples, the
state of each model under its name, and whether the parameters of each are valid, in a
tuple. Used by the methods of `turing_timestep_model` of a selection.
"""
Turing.@model function turing_timestep_of_each_model(
    ::Val{names}, models::Tuple, model, context, ruled_out::Tuple
) where {names}
    name = first(names)
    submodel = first(models)
    context_of_submodel = context_of_model(model, Val(name), context)

    #Run the model on its own context, under its name, with turing_invalid_timestep when the selection has ruled it out, and check that it returned a ModelOutput
    if runs_invalid_timestep(context_of_submodel, first(ruled_out))
        output ~ to_submodel(
            prefix(turing_invalid_timestep(submodel, context_of_submodel), VarName{name}()),
            false,
        )
    else
        output ~ to_submodel(
            prefix(turing_timestep_model(submodel, context_of_submodel), VarName{name}()),
            false,
        )
    end
    output = check_model_output(output, submodel)

    #Run the other models, and put what this one gave before theirs
    others ~ to_submodel(
        turing_timestep_of_each_model(
            Val(Base.tail(names)), Base.tail(models), model, context, Base.tail(ruled_out)
        ),
        false,
    )
    return (;
        outputs=(
            outputs_in_names_of_selection(model, Val(name), output.output_distribution),
            others.outputs...,
        ),
        no_outputs=(
            no_output_in_names_of_selection(
                model, Val(name), output.no_output, output.output_distribution
            ),
            others.no_outputs...,
        ),
        new_state=merge(named_state(Val(name), output.new_state), others.new_state),
        parameters_valid=(output.parameters_valid, others.parameters_valid...),
    )
end

Turing.@model function turing_timestep_of_each_model(
    ::Val{()}, models::Tuple{}, model, context, ruled_out::Tuple{}
)
    return (; outputs=(), no_outputs=(), new_state=(;), parameters_valid=())
end

"""
    MOST_MODELS_WRITTEN_OUT

The largest number of models of a [`ModelSelection`](@ref) for which
[`turing_initial_state_of_each_model`](@ref) and [`turing_timestep_of_each_model`](@ref)
have a method with a statement for each model.
"""
const MOST_MODELS_WRITTEN_OUT = 8

#A Turing.jl model which calls itself, as the two above do for the models after the first, hides the types of what it returns from the compiler, and a session then looks up what to call on every timestep while it runs. So the two have a method for each number of models up to MOST_MODELS_WRITTEN_OUT, made here, in which each model has a statement of its own
for n_models_written_out in 2:MOST_MODELS_WRITTEN_OUT
    indices = 1:n_models_written_out
    states = [Symbol(:state_, index) for index in indices]
    outputs = [Symbol(:output_, index) for index in indices]
    checked_outputs = [Symbol(:checked_output_, index) for index in indices]
    contexts = [Symbol(:context_, index) for index in indices]

    @eval Turing.@model function turing_initial_state_of_each_model(
        ::Val{names}, models::NTuple{$n_models_written_out,Any}, context
    ) where {names}

        #The state of each model, from the Turing.jl version of its initialize_state, run under its name
        $(
            [
                :(
                    $(states[index]) ~ to_submodel(
                        prefix(
                            turing_initial_state_in_selection(
                                models[$index],
                                InitializationContext(context, names[$index]),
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
        ::Val{names},
        models::NTuple{$n_models_written_out,Any},
        model,
        context,
        ruled_out::NTuple{$n_models_written_out,Any},
    ) where {names}

        #The context of each model
        $(
            [
                :(
                    $(contexts[index]) = context_of_model(
                        model, Val(names[$index]), context
                    )
                ) for index in indices
            ]...
        )

        #Run each model on its own context, under its name, with turing_invalid_timestep when the selection has ruled it out
        $(
            [
                :(
                    if runs_invalid_timestep($(contexts[index]), ruled_out[$index])
                        $(outputs[index]) ~ to_submodel(
                            prefix(
                                turing_invalid_timestep(models[$index], $(contexts[index])),
                                VarName{names[$index]}(),
                            ),
                            false,
                        )
                    else
                        $(outputs[index]) ~ to_submodel(
                            prefix(
                                turing_timestep_model(models[$index], $(contexts[index])),
                                VarName{names[$index]}(),
                            ),
                            false,
                        )
                    end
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

        #What each model gave for the outputs, under the names of the selection, which of them it leaves out, the state of each under its name, and whether the parameters of each are valid
        return (;
            outputs=(
                $(
                    [
                        :(outputs_in_names_of_selection(
                            model,
                            Val(names[$index]),
                            $(checked_outputs[index]).output_distribution,
                        )) for index in indices
                    ]...
                ),
            ),
            no_outputs=(
                $(
                    [
                        :(no_output_in_names_of_selection(
                            model,
                            Val(names[$index]),
                            $(checked_outputs[index]).no_output,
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
