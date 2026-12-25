### COMBINING WHAT TWO SaveTrajectories SELECT ###

"""
    combine_save_trajectories(first_selection, second_selection)

Return the [`SaveTrajectories`](@ref) which saves what either of `first_selection` and
`second_selection` saves: the names of each kind that one of them selects, in the order of
the first and then those that only the second has, everything of a kind when one of them
saves everything of it, and the initial timestep when one of them saves it. The states are
combined with [`combine_state_selections`](@ref), and the other kinds with
[`combine_selections`](@ref). One that saves nothing leaves the other as it is, whether or
not it would save the initial timestep. Used by
[`with_trajectories_of_downstream_model`](@ref).
"""
function combine_save_trajectories(
    first_selection::SaveTrajectories, second_selection::SaveTrajectories
)
    #A selection that saves nothing has nothing of the initial timestep to save either
    saves_nothing(second_selection) && return first_selection
    saves_nothing(first_selection) && return second_selection
    return combine_selected_kinds(first_selection, second_selection)
end

"""
    combine_selected_kinds(first_selection, second_selection)

Return the [`SaveTrajectories`](@ref) with the selections of each kind of two that both save
something, combined kind by kind, which saves the initial timestep when one of them does.
Used by [`combine_save_trajectories`](@ref).
"""
function combine_selected_kinds(
    ::SaveTrajectories{
        Tfirst_states,
        Tfirst_inputs,
        Tfirst_outputs,
        Tfirst_output_distributions,
        Tfirst_save_initial_timestep,
    },
    ::SaveTrajectories{
        Tsecond_states,
        Tsecond_inputs,
        Tsecond_outputs,
        Tsecond_output_distributions,
        Tsecond_save_initial_timestep,
    },
) where {
    Tfirst_states,
    Tfirst_inputs,
    Tfirst_outputs,
    Tfirst_output_distributions,
    Tfirst_save_initial_timestep,
    Tsecond_states,
    Tsecond_inputs,
    Tsecond_outputs,
    Tsecond_output_distributions,
    Tsecond_save_initial_timestep,
}
    #The selections are read from the types, where the states of a submodel are kept as a tuple of its name and its selection
    return SaveTrajectories{
        combine_state_selections(Tfirst_states, Tsecond_states),
        combine_selections(Tfirst_inputs, Tsecond_inputs),
        combine_selections(Tfirst_outputs, Tsecond_outputs),
        combine_selections(Tfirst_output_distributions, Tsecond_output_distributions),
        Tfirst_save_initial_timestep || Tsecond_save_initial_timestep,
    }()
end

"""
    combine_selections(first_names, second_names)

Return the selection of one kind which has every name of two selections, as a
[`SaveTrajectories`](@ref) keeps them: the names of the first, and then those of the second
which the first doesn't have, or [`SaveEverything`](@ref) when one of them is. Used by
[`combine_selected_kinds`](@ref).
"""
combine_selections(::SaveEverything, ::SaveEverything) = SaveEverything()
combine_selections(::SaveEverything, ::Tuple) = SaveEverything()
combine_selections(::Tuple, ::SaveEverything) = SaveEverything()
function combine_selections(first_names::Tuple, second_names::Tuple)
    return (first_names..., filter(name -> !(name in first_names), second_names)...)
end

"""
    combine_state_selections(first_states, second_states)

Return the selection of states which has every state of two selections, as a
[`SaveTrajectories`](@ref) keeps them, where an entry is the name of a state that is saved
whole, or a `Tuple` of the name of a submodel and the selection of its states: the entries
of the first, each combined with the entry of the same name in the second, which
[`selected_state_name`](@ref) finds, with [`combine_state_entries`](@ref), and then the
entries that only the second has, or [`SaveEverything`](@ref) when one of them is. Used by
[`combine_selected_kinds`](@ref) and [`combine_state_entries`](@ref).
"""
combine_state_selections(::SaveEverything, ::SaveEverything) = SaveEverything()
combine_state_selections(::SaveEverything, ::Tuple) = SaveEverything()
combine_state_selections(::Tuple, ::SaveEverything) = SaveEverything()
function combine_state_selections(first_states::Tuple, second_states::Tuple)
    combined = Any[first_states...]
    for entry in second_states
        index = findfirst(
            existing -> selected_state_name(existing) === selected_state_name(entry),
            combined,
        )
        if index === nothing
            push!(combined, entry)
        else
            combined[index] = combine_state_entries(combined[index], entry)
        end
    end
    return Tuple(combined)
end

"""
    combine_state_entries(first_entry, second_entry)

Return the entry of a selection of states which saves what two entries of the same name
save: the name when one of them saves the state whole, and otherwise the name of the
submodel with the states of both, from [`combine_state_selections`](@ref). Used by
[`combine_state_selections`](@ref).
"""
combine_state_entries(first_entry::Symbol, second_entry) = first_entry
combine_state_entries(first_entry::Tuple, second_entry::Symbol) = second_entry
function combine_state_entries(first_entry::Tuple, second_entry::Tuple)
    return (
        first(first_entry), combine_state_selections(last(first_entry), last(second_entry))
    )
end
