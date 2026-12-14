using CognitiveModeling
using Test
using Distributions: Distributions
using JLArrays: JLArray
using KernelAbstractions
using Logging: NullLogger, with_logger
using Random: Random, AbstractRNG, Xoshiro
using StaticArrays: SVector

#The code that the suites share, the package in test/common: the models of the tests, each with the environment it runs
#with. Its distributions of Distributions.jl load with Distributions.jl
using CommonTestFunctionality

#What a simulation calls for each session and each timestep. The kernels call these directly, since simulate_session
#saves in vectors that grow, which a kernel can't hold
using CognitiveModeling:
    initial_state,
    merge_default_parameters,
    bundle_parameters,
    simulate_timestep_both_models,
    output_before_first_timestep,
    input_before_first_timestep,
    get_timestep_size,
    timestep_model

#The backend that the kernels run on: the CPU backend of KernelAbstractions.jl, which compiles a kernel the way the
#backends of GPUs do, so that what a GPU can't compile fails here too, on a machine without one. Everything below reaches
#the backend through this name and on_backend, so that the same tests can run on a GPU
const BACKEND = KernelAbstractions.CPU()

#An array with the values of `array`, on the backend
function on_backend(array::AbstractArray)
    return copyto!(KernelAbstractions.allocate(BACKEND, eltype(array), size(array)), array)
end

#Runs a kernel on the backend over n work items and waits for it, without the warnings of the compiler of the kernels,
#which warns of every error path that it leaves as a trap
function run_kernel(kernel!, arguments...; n)
    with_logger(NullLogger()) do
        kernel!(BACKEND)(arguments...; ndrange=n)
        return KernelAbstractions.synchronize(BACKEND)
    end
    return nothing
end

#The known failure among `known_failures` that has a case, or nothing. A known failure has the limit that stops its
#cases, their names, and only_sometimes = true when it stops them on some systems or for some models only
function known_failure(known_failures, case_name)
    index = findfirst(failure -> case_name in failure.cases, known_failures)
    return index === nothing ? nothing : known_failures[index]
end

#Tests that sessions give the same in a kernel as in Julia, with a function for each, which takes the arguments and
#the number of sessions. The test of a case with a known failure is marked broken, so that the suite passes while the
#limit is there, and a change that lifts it shows up as an unexpected pass. When the failure only stops its cases
#sometimes, the test is skipped, since it is neither required nor expected to fail
function test_same_in_kernel_as_in_julia(
    in_kernel, in_julia, arguments, n_sessions, failure
)
    if failure === nothing
        @test in_kernel(arguments, n_sessions) ≈ in_julia(arguments, n_sessions)
    elseif get(failure, :only_sometimes, false)
        @test_skip in_kernel(arguments, n_sessions) ≈ in_julia(arguments, n_sessions)
    else
        @test_broken in_kernel(arguments, n_sessions) ≈ in_julia(arguments, n_sessions)
    end
end

include("work_item_generator.jl")

@testset "GPU kernels" begin
    include("simulations_in_kernels.jl")
    include("log_densities_in_kernels.jl")
    include("single_timesteps.jl")
end
