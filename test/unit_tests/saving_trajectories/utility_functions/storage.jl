@testset "Storing what is saved" begin
    @testset "The storage has the type of the first value, with an element for each timestep" begin
        storage = CognitiveModeling.initialize_storage(0.5, 3)
        @test storage isa Vector{Float64} && length(storage) == 3 && storage[1] == 0.5
    end

    @testset "A value of the storage's type is stored in place, and another type moves the values to a wider vector" begin
        storage = CognitiveModeling.initialize_storage(0.5, 3)
        @test CognitiveModeling.store_value!(storage, 0.25, 2) === storage
        @test storage[2] == 0.25
        wider = CognitiveModeling.store_value!(storage, NoValue(), 3)
        @test wider isa Vector{Union{Float64,NoValue}} && wider !== storage
        @test wider[1] == 0.5 && wider[2] == 0.25 && wider[3] === NoValue()
    end

    @testset "The first value stored gives a storage without a type its type" begin
        storage = CognitiveModeling.store_value!(Vector{Union{}}(undef, 3), 0.5, 1)
        @test storage isa Vector{Float64} && length(storage) == 3 && storage[1] == 0.5
    end
end
