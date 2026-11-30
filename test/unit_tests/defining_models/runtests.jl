@testset "Defining models" begin
    include("types.jl")
    include("functions_to_extend.jl")
    include("functions_to_call.jl")
    include("model_mixture_and_selection.jl")
    include("utility_functions/runtests.jl")
end
