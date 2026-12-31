@testset "Inference" begin
    include("types.jl")
    include("functions_to_call.jl")
    include("full_model.jl")
    include("parameter_models.jl")
    include("regression_downstream_model.jl")
    include("measurement_downstream_model.jl")
    include("utility_functions/runtests.jl")
    include("workflow_and_postprocessing/runtests.jl")
end
