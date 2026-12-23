#A model with a domain for a state, an input and an output of its own
struct ModelWithDomainsOfEveryKind <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::ModelWithDomainsOfEveryKind)
    return ModelAttributes(;
        parameters=(), states=(:expected_reward, :strategy), inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.state_domains(model::ModelWithDomainsOfEveryKind)
    return (; expected_reward=Domain(; lower=0, upper=1))
end
function CognitiveModeling.input_domains(model::ModelWithDomainsOfEveryKind)
    return (; reward=Domain(; lower=0, upper=1))
end
function CognitiveModeling.output_domains(model::ModelWithDomainsOfEveryKind)
    return (; choice=Domain(; possible_values=(1, 2)))
end

#A submodel with a domain under a name that isn't one of its states, a model which holds it, and a model which holds it one submodel further down
struct PerceptionWithMisnamedStateDomain <: AbstractSubmodel end
function CognitiveModeling.attribute_names(model::PerceptionWithMisnamedStateDomain)
    return ModelAttributes(; parameters=(), states=:expected_reward, inputs=(), outputs=())
end
function CognitiveModeling.state_domains(model::PerceptionWithMisnamedStateDomain)
    return (; value=Domain(; lower=0))
end
struct HoldsMisnamedPerception <: AbstractCognitiveModel
    perception::PerceptionWithMisnamedStateDomain
end
CognitiveModeling.submodel_fields(model::HoldsMisnamedPerception) = (:perception,)
function CognitiveModeling.attribute_names(model::HoldsMisnamedPerception)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end
struct MiddleWithMisnamedPerception <: AbstractSubmodel
    perception::PerceptionWithMisnamedStateDomain
end
CognitiveModeling.submodel_fields(model::MiddleWithMisnamedPerception) = (:perception,)
function CognitiveModeling.attribute_names(model::MiddleWithMisnamedPerception)
    return ModelAttributes(; parameters=(), states=(), inputs=(), outputs=())
end
struct HoldsMiddleWithMisnamedPerception <: AbstractCognitiveModel
    learner::MiddleWithMisnamedPerception
end
CognitiveModeling.submodel_fields(model::HoldsMiddleWithMisnamedPerception) = (:learner,)
function CognitiveModeling.attribute_names(model::HoldsMiddleWithMisnamedPerception)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end

@testset "Checking the domains of the inputs, the outputs and the states against a model's names" begin
    model = ModelWithDomainsOfEveryKind()

    @testset "Domains under the names of the model's own inputs, outputs or states pass, and so do no domains" begin
        @test CognitiveModeling.check_data_domains_fit_model(
            model, CognitiveModeling.state_domains(model), :states
        ) === nothing
        @test CognitiveModeling.check_data_domains_fit_model(
            model, CognitiveModeling.input_domains(model), :inputs
        ) === nothing
        @test CognitiveModeling.check_data_domains_fit_model(
            model, CognitiveModeling.output_domains(model), :outputs
        ) === nothing
        for attribute in (:states, :inputs, :outputs)
            @test CognitiveModeling.check_data_domains_fit_model(model, (;), attribute) ===
                nothing
        end
    end

    @testset "A domain under another name is an error, which names the function that gave it, the model and the names in its attributes" begin
        @test_throws ArgumentError(
            "state_domains of a cognitive model of type ModelWithDomainsOfEveryKind has domains for (:value,), but the states in its attributes are (:expected_reward, :strategy).",
        ) CognitiveModeling.check_data_domains_fit_model(
            model, (; value=Domain(; lower=0)), :states
        )
        @test_throws ArgumentError(
            "input_domains of a cognitive model of type ModelWithDomainsOfEveryKind has domains for (:reward, :cue), but the inputs in its attributes are (:reward,).",
        ) CognitiveModeling.check_data_domains_fit_model(
            model, (; reward=Domain(; lower=0), cue=Domain(; lower=0)), :inputs
        )
        @test_throws ArgumentError(
            "output_domains of a cognitive model of type ModelWithDomainsOfEveryKind has domains for (:rating,), but the outputs in its attributes are (:choice,).",
        ) CognitiveModeling.check_data_domains_fit_model(
            model, (; rating=Domain(; lower=0)), :outputs
        )
        #The domain of a state isn't one of an input
        @test_throws "input_domains of a cognitive model of type ModelWithDomainsOfEveryKind has domains for (:expected_reward,)" CognitiveModeling.check_data_domains_fit_model(
            model, CognitiveModeling.state_domains(model), :inputs
        )
    end

    @testset "Domains that aren't Domains in a NamedTuple are an error, which says what the function must return" begin
        @test_throws ArgumentError(
            "state_domains of a cognitive model of type ModelWithDomainsOfEveryKind returns (expected_reward = (0, 1),), but it must return a NamedTuple with a Domain under the name of each of its states that has a domain, such as (; choice = Domain(; possible_values = (1, 2))).",
        ) CognitiveModeling.check_data_domains_fit_model(
            model, (; expected_reward=(0, 1)), :states
        )
        @test_throws "output_domains of a cognitive model of type ModelWithDomainsOfEveryKind returns [1, 2], but it must return a NamedTuple with a Domain under the name of each of its outputs that has a domain" CognitiveModeling.check_data_domains_fit_model(
            model, [1, 2], :outputs
        )
    end

    @testset "The function that gives the domains of each kind is named in the errors" begin
        @test CognitiveModeling.domains_function_name(:inputs) == "input_domains"
        @test CognitiveModeling.domains_function_name(:outputs) == "output_domains"
        @test CognitiveModeling.domains_function_name(:states) == "state_domains"
    end

    @testset "The domains of the states of a model are checked with those of its submodels, each against its own states" begin
        @test CognitiveModeling.check_state_domains_fit_model(model) === nothing
        misnamed = ArgumentError(
            "state_domains of a submodel of type PerceptionWithMisnamedStateDomain has domains for (:value,), but the states in its attributes are (:expected_reward,).",
        )
        perception = PerceptionWithMisnamedStateDomain()
        @test_throws misnamed CognitiveModeling.check_state_domains_fit_model(perception)
        @test_throws misnamed CognitiveModeling.check_state_domains_fit_model(
            HoldsMisnamedPerception(perception)
        )
        #A submodel of a submodel is checked too
        @test_throws misnamed CognitiveModeling.check_state_domains_fit_model(
            HoldsMiddleWithMisnamedPerception(MiddleWithMisnamedPerception(perception))
        )
    end

    @testset "The check of domains that fit is decided when the code is compiled" begin
        CognitiveModeling.check_state_domains_fit_model(model)
        @test (@allocated CognitiveModeling.check_state_domains_fit_model(model)) == 0
        @test @inferred(CognitiveModeling.check_state_domains_fit_model(model)) === nothing
    end
end
