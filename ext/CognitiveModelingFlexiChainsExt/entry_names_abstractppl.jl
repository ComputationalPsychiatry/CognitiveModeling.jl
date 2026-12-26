### NAMES OF THE ENTRIES, WITH FLEXICHAINS 0.6 ###

#FlexiChains.jl 0.6, which Turing.jl needs, names its entries with the VarName of AbstractPPL.jl, made with the macro @varname.
#This file can go when Turing.jl moves to VarNames.jl and FlexiChains.jl 0.7
using FlexiChains: @varname

#The macro takes the names written out, so there is a method for each number of names
"""
    entry_name(names::Symbol...)

Return the name of an entry in the chain, which reads `names` one after the other, as in
`P1.choice` or `P1.environment.observation_distributions.reward`, made with the macro of the
installed FlexiChains.jl, for one to six names. Used by the functions that add entries, such
as [`add_model_entries!`](@ref).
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
