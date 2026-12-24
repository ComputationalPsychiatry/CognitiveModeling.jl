module CognitiveModelingCommonRLInterfaceExt

using CognitiveModeling
#The reset! of CommonRLInterface.jl is called with its module's name, since the package exports a reset! of its own
using CommonRLInterface: CommonRLInterface, observe, act!, terminated, clone, provided

include("common_rl_environment.jl")

end
