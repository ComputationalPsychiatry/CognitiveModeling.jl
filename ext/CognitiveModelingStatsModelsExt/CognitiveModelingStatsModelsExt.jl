module CognitiveModelingStatsModelsExt

using CognitiveModeling
using CognitiveModeling: Regression, with_prior, as_tuple
using StatsModels: FormulaTerm, Term, ConstantTerm, InteractionTerm, FunctionTerm

#The formula form of Regression, in a file named as the file of the type in the package
include("regression.jl")

end
