#The extensions of the code that the suites share, for Distributions.jl and for Turing.jl: every pair of models simulates
#with the distributions of Distributions.jl, which the shared inference cases score in sessions of every pair
@testset "The models of the tests with the distributions of Distributions.jl" begin
    @test Base.get_extension(CommonTestFunctionality, :CommonTestFunctionalityTuringExt) isa
        Module
    @test Base.get_extension(
        CommonTestFunctionality, :CommonTestFunctionalityDistributionsExt
    ) isa Module
    @testset "$(pair.name), $(nameof(typeof(who_starts)))" for pair in MODEL_PAIRS,
        who_starts in (EnvironmentStarts(), AgentStarts())

        simulation = simulate_pair(pair, DistributionsJl(), who_starts)
        @test simulation.n_timesteps >= 1
        @test length(simulation.actions) == simulation.n_timesteps + 1
    end
end

#The status of each value of a row of data, as that of a column which holds the value, or the marker in its place, which
#the imputation of a timestep takes beside the row
function statuses_of_values(data::NamedTuple)
    return map(
        value -> CognitiveModeling.RowValueStatus{
            CognitiveModeling.latent_markers_in(typeof(value))
        }(
            CognitiveModeling.status_of_value(value)
        ),
        Tuple(data),
    )
end
