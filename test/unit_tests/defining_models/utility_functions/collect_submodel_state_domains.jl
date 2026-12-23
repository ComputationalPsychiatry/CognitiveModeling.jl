#A model with a domain for a state of its own and two submodels, of which one has a domain for its state and the other none
struct PerceptionWithStateDomain <: AbstractSubmodel end
function CognitiveModeling.attribute_names(model::PerceptionWithStateDomain)
    return ModelAttributes(; parameters=(), states=:expected_reward, inputs=(), outputs=())
end
function CognitiveModeling.state_domains(model::PerceptionWithStateDomain)
    return (; expected_reward=Domain(; lower=0, upper=1))
end
struct ResponseWithoutStateDomain <: AbstractSubmodel end
function CognitiveModeling.attribute_names(model::ResponseWithoutStateDomain)
    return ModelAttributes(; parameters=(), states=:n_choices, inputs=(), outputs=())
end
struct ModelWithStateDomainsToCollect <: AbstractCognitiveModel
    perception::PerceptionWithStateDomain
    response::ResponseWithoutStateDomain
end
function CognitiveModeling.submodel_fields(model::ModelWithStateDomainsToCollect)
    return (:perception, :response)
end
function CognitiveModeling.attribute_names(model::ModelWithStateDomainsToCollect)
    return ModelAttributes(;
        parameters=(), states=(:strategy, :n_timesteps), inputs=:reward, outputs=:choice
    )
end
function CognitiveModeling.state_domains(model::ModelWithStateDomainsToCollect)
    return (; strategy=Domain(; possible_values=(:explore, :exploit)))
end

#A model without a domain of its own, whose submodel holds the submodel that has one
struct SubmodelHoldingPerception <: AbstractSubmodel
    perception::PerceptionWithStateDomain
end
CognitiveModeling.submodel_fields(model::SubmodelHoldingPerception) = (:perception,)
function CognitiveModeling.attribute_names(model::SubmodelHoldingPerception)
    return ModelAttributes(; parameters=(), states=(), inputs=(), outputs=())
end
struct ModelWithNestedStateDomains <: AbstractCognitiveModel
    learner::SubmodelHoldingPerception
    response::ResponseWithoutStateDomain
end
function CognitiveModeling.submodel_fields(model::ModelWithNestedStateDomains)
    return (:learner, :response)
end
function CognitiveModeling.attribute_names(model::ModelWithNestedStateDomains)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end

@testset "The domains of the states of a model with submodels" begin
    strategies = Domain(; possible_values=(:explore, :exploit))
    expected_rewards = Domain(; lower=0, upper=1)
    perception = PerceptionWithStateDomain()
    response = ResponseWithoutStateDomain()

    @testset "The model's own domains come first, and then those of each submodel that has any, under its name" begin
        model = ModelWithStateDomainsToCollect(perception, response)
        @test CognitiveModeling.collected_state_domains(model) ===
            (; strategy=strategies, perception=(; expected_reward=expected_rewards))
        #The submodels on their own, where one without a domain has no entry
        @test CognitiveModeling.state_domains_of_submodels(
            CognitiveModeling.submodels(model)
        ) === (; perception=(; expected_reward=expected_rewards))
    end

    @testset "A submodel is read on its own, and a model without domains or submodels has none" begin
        @test CognitiveModeling.collected_state_domains(perception) ===
            (; expected_reward=expected_rewards)
        @test CognitiveModeling.collected_state_domains(response) === (;)
        @test CognitiveModeling.state_domains_of_submodels((;)) === (;)
    end

    @testset "The domains of a submodel of a submodel are under the names of both, as its state is" begin
        nested = ModelWithNestedStateDomains(
            SubmodelHoldingPerception(perception), response
        )
        @test CognitiveModeling.collected_state_domains(nested) ===
            (; learner=(; perception=(; expected_reward=expected_rewards)))
    end
end
