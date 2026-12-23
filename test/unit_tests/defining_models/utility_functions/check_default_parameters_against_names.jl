#A model with a default value under the name of one of its parameters, one with a default under another name, and one whose default values aren't in a NamedTuple
struct ModelWithDefaultToCheck <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::ModelWithDefaultToCheck)
    return ModelAttributes(;
        parameters=(:learning_rate, :inverse_temperature),
        states=(),
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.default_parameters(model::ModelWithDefaultToCheck)
    return (; inverse_temperature=1.0)
end
struct ModelWithMisnamedDefault <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::ModelWithMisnamedDefault)
    return ModelAttributes(;
        parameters=(:learning_rate, :inverse_temperature),
        states=(),
        inputs=:reward,
        outputs=:choice,
    )
end
function CognitiveModeling.default_parameters(model::ModelWithMisnamedDefault)
    return (; inverse_temperature=1.0, learning_rte=0.1)
end
struct ModelWithDefaultsInVector <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(model::ModelWithDefaultsInVector)
    return ModelAttributes(;
        parameters=:learning_rate, states=(), inputs=:reward, outputs=:choice
    )
end
CognitiveModeling.default_parameters(model::ModelWithDefaultsInVector) = [0.1]

#A submodel with a default value under a name that isn't one of its parameters, a model which holds it, and a model which holds it one submodel further down
struct ResponseWithMisnamedDefault <: AbstractSubmodel end
function CognitiveModeling.attribute_names(model::ResponseWithMisnamedDefault)
    return ModelAttributes(;
        parameters=:inverse_temperature, states=(), inputs=(), outputs=()
    )
end
function CognitiveModeling.default_parameters(model::ResponseWithMisnamedDefault)
    return (; temperature=1.0)
end
struct HoldsResponseWithMisnamedDefault <: AbstractCognitiveModel
    response::ResponseWithMisnamedDefault
end
CognitiveModeling.submodel_fields(model::HoldsResponseWithMisnamedDefault) = (:response,)
function CognitiveModeling.attribute_names(model::HoldsResponseWithMisnamedDefault)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end
struct MiddleWithMisnamedDefault <: AbstractSubmodel
    response::ResponseWithMisnamedDefault
end
CognitiveModeling.submodel_fields(model::MiddleWithMisnamedDefault) = (:response,)
function CognitiveModeling.attribute_names(model::MiddleWithMisnamedDefault)
    return ModelAttributes(; parameters=(), states=(), inputs=(), outputs=())
end
struct HoldsMiddleWithMisnamedDefault <: AbstractCognitiveModel
    learner::MiddleWithMisnamedDefault
end
CognitiveModeling.submodel_fields(model::HoldsMiddleWithMisnamedDefault) = (:learner,)
function CognitiveModeling.attribute_names(model::HoldsMiddleWithMisnamedDefault)
    return ModelAttributes(; parameters=(), states=(), inputs=:reward, outputs=:choice)
end

@testset "Checking the default values of the parameters against a model's names" begin
    model = ModelWithDefaultToCheck()

    @testset "Default values under the names of the model's parameters pass, and so do none" begin
        @test CognitiveModeling.check_defaults_fit_model(
            model, CognitiveModeling.default_parameters(model)
        ) === nothing
        @test CognitiveModeling.check_defaults_fit_model(model, (;)) === nothing
        @test CognitiveModeling.check_defaults_fit_model(
            model, (; learning_rate=0.1, inverse_temperature=1.0)
        ) === nothing
    end

    @testset "A default value under another name is an error, which names the model and the parameters in its attributes" begin
        @test_throws ArgumentError(
            "default_parameters of a cognitive model of type ModelWithDefaultToCheck has values for (:learning_rte,), but the parameters in its attributes are (:learning_rate, :inverse_temperature).",
        ) CognitiveModeling.check_defaults_fit_model(model, (; learning_rte=0.1))
        #Every name of the default values is in the error, also those that are parameters
        @test_throws ArgumentError(
            "default_parameters of a cognitive model of type ModelWithMisnamedDefault has values for (:inverse_temperature, :learning_rte), but the parameters in its attributes are (:learning_rate, :inverse_temperature).",
        ) CognitiveModeling.check_default_parameter_names(ModelWithMisnamedDefault())
    end

    @testset "Default values that aren't in a NamedTuple are an error, which says what the function must return" begin
        @test_throws ArgumentError(
            "default_parameters of a cognitive model of type ModelWithDefaultsInVector returns [0.1], but it must return a NamedTuple with the default value of each parameter that has one, such as (; learning_rate = 0.1).",
        ) CognitiveModeling.check_default_parameter_names(ModelWithDefaultsInVector())
        @test_throws "default_parameters of a cognitive model of type ModelWithDefaultToCheck returns (0.1, 1.0), but it must return a NamedTuple" CognitiveModeling.check_defaults_fit_model(
            model, (0.1, 1.0)
        )
    end

    @testset "The default values of a model are checked with those of its submodels, each against its own parameters" begin
        @test CognitiveModeling.check_default_parameter_names(model) === nothing
        misnamed = ArgumentError(
            "default_parameters of a submodel of type ResponseWithMisnamedDefault has values for (:temperature,), but the parameters in its attributes are (:inverse_temperature,).",
        )
        response = ResponseWithMisnamedDefault()
        @test_throws misnamed CognitiveModeling.check_default_parameter_names(response)
        @test_throws misnamed CognitiveModeling.check_default_parameter_names(
            HoldsResponseWithMisnamedDefault(response)
        )
        #A submodel of a submodel is checked too
        @test_throws misnamed CognitiveModeling.check_default_parameter_names(
            HoldsMiddleWithMisnamedDefault(MiddleWithMisnamedDefault(response))
        )
    end

    @testset "The check of default values that fit is decided when the code is compiled" begin
        CognitiveModeling.check_default_parameter_names(model)
        @test (@allocated CognitiveModeling.check_default_parameter_names(model)) == 0
        @test @inferred(CognitiveModeling.check_default_parameter_names(model)) === nothing
    end
end
