#A cognitive model and an environment model with names, which the tests of several files use. The inputs of an
#environment are the actions it receives, and its outputs the observations it gives
struct ModelWithAttributes <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::ModelWithAttributes)
    return ModelAttributes(;
        parameters=(:learning_rate, :action_noise),
        states=:expected_reward,
        inputs=:reward,
        outputs=:choice,
    )
end
struct EnvironmentWithAttributes <: AbstractEnvironmentModel end
function CognitiveModeling.attribute_names(environment::EnvironmentWithAttributes)
    return ModelAttributes(;
        parameters=:reward_probability, states=(), inputs=:choice, outputs=:reward
    )
end

@testset "Utility functions" begin
    include("check_model_methods.jl")
    include("read_stopping_criterion.jl")
    include("compare_names.jl")
    include("lazy_messages.jl")
    include("leave_out_outputs.jl")
    include("map_names.jl")
    include("selecting_models.jl")
    include("check_attributes_against_names.jl")
    include("check_parameters_in_domains.jl")
    include("check_domains_against_names.jl")
    include("check_default_parameters_against_names.jl")
    include("outputs_and_inputs_before_first_timestep.jl")
    include("complete_initial_state.jl")
    include("display_models.jl")
    include("bundle_submodel_parameters.jl")
    include("collect_submodel_names.jl")
    include("collect_submodel_state_domains.jl")
end
