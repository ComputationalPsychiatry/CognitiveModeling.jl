using CognitiveModeling
#The regression of one parameter and one measurement of a downstream model, which are public but not exported
using CognitiveModeling: Regression, Measurement
using Test

#Packages that trigger extensions. CommonRLInterface.jl exports a reset! of its own, so only its name is brought in.
#The Turing.jl extension is tested in an environment of its own, in extensions/turing
using CommonRLInterface: CommonRLInterface
using FlexiChains: FlexiChains
using Tables: Tables

#The code that the suites share, the package in common/: the models of the tests, with their pairs, and the cases
using CommonTestFunctionality

@testset "CognitiveModeling.jl" begin
    include("code_quality/runtests.jl")
    include("common/test/runtests.jl")
    include("unit_tests/runtests.jl")
    include("extensions/runtests.jl")
end
