### PASSING VALUES ON UNDER OTHER NAMES ###
"""
    map_names(x, name_map)

Return what the receiver gets of the outputs `x`: all of `x` without a map, and with a
[`NameMap`](@ref) the outputs it takes, under the names it gives them. Used on each timestep
of a simulation, by [`simulate_timestep_both_models`](@ref), for the initial timestep by
[`collect_initial_timestep_values`](@ref), for the inputs and the outputs of each model of a
[`ModelSelection`](@ref), by [`context_of_model`](@ref) and
[`outputs_in_names_of_selection`](@ref), and for the actions in the data that the environment of
a session receives, by [`decide_whether_environment_is_included`](@ref).
"""
map_names(x, ::Nothing) = x

#The names are in the type, so both the selection and the new names are known at compile time
function map_names(x::NamedTuple, ::NameMap{Tgiven,Treceived}) where {Tgiven,Treceived}
    return NamedTuple{Treceived}(values(NamedTuple{Tgiven}(x)))
end

"""
    map_names_back(x, name_map)

Return the values `x`, which are under the names that a [`NameMap`](@ref) gives, under the
names it takes, and all of `x` without a map: what [`map_names`](@ref) does, the other way.
Used for the previous output of each model of a [`ModelSelection`](@ref), which the model
receives under its own names, by [`context_of_model`](@ref).
"""
map_names_back(x, ::Nothing) = x

#The names are in the type, as for map_names
function map_names_back(x::NamedTuple, ::NameMap{Tgiven,Treceived}) where {Tgiven,Treceived}
    return NamedTuple{Tgiven}(values(NamedTuple{Treceived}(x)))
end
