## The error of a function that reads the sampled variables of a fit, without a method for its arguments ##

"""
    throw_no_sampled_method(function_name, arguments)

Throw the error that [`no_sampled_method_error`](@ref) makes for a call of `function_name`,
one of the functions that read the sampled variables of a fit, when it has no method for
`arguments`, with whether the package's extension for FlexiChains.jl is loaded. Used by
[`sampled_session_trajectories`](@ref) and [`sampled_session_parameters`](@ref) when no
other method takes their arguments.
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
