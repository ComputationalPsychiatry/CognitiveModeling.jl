### NAMES OF THE ENTRIES, WITH FLEXICHAINS 0.6 ###

#FlexiChains.jl 0.6, which Turing.jl needs, names its entries with the VarName of AbstractPPL.jl, made with the macro @varname.
#This file can go when Turing.jl moves to VarNames.jl and FlexiChains.jl 0.7
using FlexiChains: @varname

"""
    entry_name(names::Symbol...)

Return the name of an entry in the chain, which reads `names` one after the other, as in
`P1.choice` or `P1.environment.observation_distributions.reward`, made with the macro of the
installed FlexiChains.jl. Used by [`add_model_entries!`](@ref) and
[`add_parameter_entries!`](@ref).
"""
entry_name(first_name::Symbol) = @varname($first_name)
entry_name(first_name::Symbol, second_name::Symbol) = @varname($first_name.$second_name)
function entry_name(first_name::Symbol, second_name::Symbol, third_name::Symbol)
    @varname($first_name.$second_name.$third_name)
end
function entry_name(
    first_name::Symbol, second_name::Symbol, third_name::Symbol, fourth_name::Symbol
)
    @varname($first_name.$second_name.$third_name.$fourth_name)
end
function entry_name(
    first_name::Symbol,
    second_name::Symbol,
    third_name::Symbol,
    fourth_name::Symbol,
    fifth_name::Symbol,
)
    @varname($first_name.$second_name.$third_name.$fourth_name.$fifth_name)
end
function entry_name(
    first_name::Symbol,
    second_name::Symbol,
    third_name::Symbol,
    fourth_name::Symbol,
    fifth_name::Symbol,
    sixth_name::Symbol,
)
    @varname($first_name.$second_name.$third_name.$fourth_name.$fifth_name.$sixth_name)
end

#The functions of AbstractPPL.jl for names under a prefix, through FlexiChains.jl, which loads AbstractPPL.jl
const VarNameFunctions = FlexiChains.AbstractPPL

"""
    is_under(name, prefix)

Return whether `name`, the name of an entry, is under `prefix`, with the `VarName` of the
installed FlexiChains.jl. Used by [`entries_under`](@ref).
"""
is_under(name::VarName, prefix::VarName) = VarNameFunctions.subsumes(prefix, name)

"""
    without_prefix(name, prefix)

Return `name`, the name of an entry under `prefix`, without `prefix`, with the `VarName` of
the installed FlexiChains.jl. Used by [`entries_under`](@ref).
"""
without_prefix(name::VarName, prefix::VarName) = VarNameFunctions.unprefix(name, prefix)

"""
    with_prefix(name, prefix_name)

Return `name`, the name of an entry, under `prefix_name`, a `Symbol`, with the `VarName` of
the installed FlexiChains.jl. Used by [`variables_of_parameters_models`](@ref).
"""
function with_prefix(name::VarName, prefix_name::Symbol)
    return VarNameFunctions.prefix(name, VarName{prefix_name}())
end
