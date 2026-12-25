### THE ERROR OF A FUNCTION THAT READS THE SAMPLED VARIABLES OF A FIT, WITHOUT A METHOD FOR ITS ARGUMENTS ###

"""
    throw_no_sampled_method(function_name, arguments)

Throw the error that [`no_sampled_method_error`](@ref) makes for a call of `function_name`,
one of the functions that read the sampled variables of a fit, when it has no method for
`arguments`, with whether the package's extension for FlexiChains.jl is loaded. Used by
[`sampled_session_trajectories`](@ref), [`sampled_session_parameters`](@ref),
[`sampled_parameters_model`](@ref) and [`sampled_downstream_model`](@ref) when no other
method takes their arguments.
"""
function throw_no_sampled_method(function_name::AbstractString, arguments::Tuple)
    flexichains_extension = Base.get_extension(
        @__MODULE__, :CognitiveModelingFlexiChainsExt
    )
    return throw(
        no_sampled_method_error(function_name, arguments, flexichains_extension !== nothing)
    )
end

"""
    no_sampled_method_error(function_name, arguments, flexichains_loaded)

Return the `ArgumentError` for a call of `function_name` without a method for `arguments`:
one which says to load FlexiChains.jl when `flexichains_loaded` is `false`, and one which
names the types of `arguments` otherwise. Used by [`throw_no_sampled_method`](@ref).
"""
function no_sampled_method_error(
    function_name::AbstractString, arguments::Tuple, flexichains_loaded::Bool
)
    if !flexichains_loaded
        return ArgumentError(
            "$function_name gives a FlexiChain of FlexiChains.jl, which needs FlexiChains.jl to be loaded. Load it with using FlexiChains, or load the package of an inference backend which loads it, such as Turing.jl.",
        )
    end
    return ArgumentError(
        "There is no $function_name method for arguments of the types $(map(typeof, arguments)). Each inference backend has methods for its own models and chains, which need its package to be loaded.",
    )
end

### THE VARIABLES OF THE PARTS OF A FULL MODEL, READ FROM A CHAIN OF FlexiChains.jl ###

"""
    variables_of_parameters_model(chain, parameters_model, additional_outputs=nothing)
    variables_of_parameters_model(values_of_samples, parameters_model,
                                  additional_outputs=nothing; iter_indices, chain_indices)

Return the variables under `parameters_model` in `chain`, a `FlexiChain` of a full model's
variables, without that name, as [`sampled_parameters_model`](@ref) gives them, with the
samples of `chain`. `additional_outputs` has what the parameter model computed beside the
parameters for every sample, each a `NamedTuple`, as the full model returns it, whose
entries are added under `additional_output`, or `nothing` to add none. The type of
`parameters_model` is named in the error when it has no variables in `chain` and nothing is
added. With `values_of_samples` in place of a chain, a matrix with the values that the
variables of a model had in each sample, as a vector of pairs of their names and values, the
variables are those under `parameters_model` among them, as a copy of a full model for a new
table has them, in a chain with the iterations and the chains that `iter_indices` and
`chain_indices` number. The package's extension for FlexiChains.jl has its methods, and each
inference backend calls them from its method of `sampled_parameters_model`.
"""
function variables_of_parameters_model end

"""
    variables_of_downstream_model(chain, downstream_model)

Return the variables under `downstream_model` in `chain`, a `FlexiChain` of a full model's
variables, without that name, as [`sampled_downstream_model`](@ref) gives them, with the
samples of `chain`. The type of `downstream_model` is named in the error when it has no
variables in `chain`. The package's extension for FlexiChains.jl has its method, and each
inference backend calls it from its method of `sampled_downstream_model`.
"""
function variables_of_downstream_model end
