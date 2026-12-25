#The methods that say what is missing when nothing else takes the arguments of a function that reads the sampled
#variables of a fit. FlexiChains.jl is loaded here, so the error without it is made directly
@testset "The functions that read the sampled variables of a fit" begin
    @testset "Arguments that no method takes are an error, which names their types" begin
        @test_throws "There is no sampled_session_trajectories method for arguments of the types (Float64, Symbol). Each inference backend has methods for its own models and chains, which need its package to be loaded." sampled_session_trajectories(
            1.0, :chain
        )
        @test_throws "There is no sampled_session_parameters method for arguments of the types (Float64,)." sampled_session_parameters(
            1.0
        )
        @test_throws "There is no sampled_parameters_model method for arguments of the types (Float64, Symbol)." sampled_parameters_model(
            1.0, :chain
        )
        @test_throws "There is no sampled_downstream_model method for arguments of the types (Float64, Symbol)." sampled_downstream_model(
            1.0, :chain
        )
        @test_throws "There is no sampled_downstream_values method for arguments of the types (Float64, Symbol)." sampled_downstream_values(
            1.0, :chain
        )
        #The keywords of a call don't change the error
        @test_throws "There is no sampled_session_trajectories method" sampled_session_trajectories(
            1.0; save_cognitive_trajectories=SaveTrajectories()
        )
    end

    @testset "Without FlexiChains.jl, the error says to load it" begin
        without_flexichains = CognitiveModeling.no_sampled_method_error(
            "sampled_session_parameters", (1.0,), false
        )
        @test without_flexichains isa ArgumentError
        @test without_flexichains.msg ==
            "sampled_session_parameters gives a FlexiChain of FlexiChains.jl, which needs FlexiChains.jl to be loaded. Load it with using FlexiChains, or load the package of an inference backend which loads it, such as Turing.jl."
        @test CognitiveModeling.no_sampled_method_error(
            "sampled_session_parameters", (1.0,), true
        ).msg ==
            "There is no sampled_session_parameters method for arguments of the types (Float64,). Each inference backend has methods for its own models and chains, which need its package to be loaded."
    end
end
