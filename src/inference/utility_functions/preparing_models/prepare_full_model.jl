### PREPARING THE PARTS OF A FULL MODEL ###

"""
    prepare_full_model(sessions_info::MultipleSessionsInfo, parameters_model;
                       downstream_model=NoDownstreamModel(), fixed_parameters=(;))

Prepare the parts of a full model once, before an inference backend makes its model of
them, and return them as a [`PreparedFullModel`](@ref): the sessions without their table,
the parameter model and the downstream model prepared for the sessions, and the two models
as they were before, which [`prepare_full_model_again`](@ref) prepares for the sessions of
another table. Useful for an inference backend, whose full model takes what it returns, so
that what doesn't change between the evaluations of the model is worked out once, and the
table is read here and nowhere after.

The parameter model gives the parameters of the cognitive model and those of the environment
model, whose names start with `environment__`, as in `environment__reward_probability`. Its
[`ParametersModelOutput`](@ref) splits them with [`split_parameters_of_models`](@ref), and
the full model gives the environment model its own without the prefix. A parameter model can
be given as a tuple of parameter models, or a `NamedTuple` of them, which is made into a
[`CompositeParameters`](@ref) of them by [`as_parameters_model`](@ref), with each part of a
`NamedTuple` under its name. It checks that the parameter model and the downstream model are
of the right kind, and that no parameter of the cognitive model has a name that starts with
`environment__`. The values in `fixed_parameters`, such as
`(; initial_value = 0.3, environment__reward_probability = 0.7)`, are given to every session
for the parameters they name: the parameter model is combined with them in a
[`CompositeParameters`](@ref), so a parameter is either fixed or given by the parameter
model. It checks the fixed parameters, and those that the parameter model gives when
[`CognitiveModeling.parameter_names`](@ref) knows them, against those of the cognitive model
and of the environment model: a parameter that isn't in the attributes of either is an
error, and so is one in their attributes which is neither given nor has a default value,
unless it is a parameter of an environment that no session runs. It prepares the parameter
model for the sessions with [`CognitiveModeling.prepare_parameters_model`](@ref), and the
downstream model with [`CognitiveModeling.prepare_downstream_model`](@ref). The sessions
that the parameter model leaves out, from [`sessions_to_leave_out`](@ref), aren't among the
returned sessions, such as those without a predictor of a
[`HierarchicalRegressionParameters`](@ref) whose `drop_missing_predictor_rows` is `true` or
`nothing`. When the parameter model estimates a parameter of the environment, every session
with an environment includes it in the returned sessions, which also save the trajectories
that the downstream model reads, from [`CognitiveModeling.trajectories_to_save`](@ref), with
a warning when they weren't made to save them. It warns when the sessions save anything and
there is no downstream model to use what they save.
"""
function prepare_full_model(
    sessions_info::MultipleSessionsInfo,
    parameters_model;
    downstream_model=NoDownstreamModel(),
    fixed_parameters::NamedTuple=(;),
)

    #A tuple or a NamedTuple of parameter models is made into a composite of them
    parameters_model = as_parameters_model(parameters_model)

    #Check that each part is of the right kind
    check_is_parameters_model(parameters_model)
    check_is_downstream_model(downstream_model)

    #The names of the environment's parameters start with a prefix, which the names of the cognitive model's parameters can't start with
    first_session = first(sessions_info.sessions)
    check_no_environment_prefix(first_session.cognitive_model)

    #Combine the parameter model with the values that are fixed, which every session then gets next to the parameters the model gives
    parameters_model = with_fixed_parameters(
        parameters_model,
        fixed_parameters,
        first_session.cognitive_model,
        first_session.environment,
    )

    #The sessions that the parameter model can't give parameters are left out, before anything is prepared for them
    sessions_info = without_sessions_left_out(parameters_model, sessions_info)

    #When the environment's parameters are sampled, every session runs its environment, so that its observations inform them
    sessions_info = include_environments_if_estimated(parameters_model, sessions_info)

    #Check the parameters that the parameter model gives against those of the models. An environment that no session runs doesn't need its parameters
    first_session = first(sessions_info.sessions)
    check_given_parameters(
        parameters_model,
        first_session.cognitive_model,
        first_session.environment,
        any(session -> session.includes_environment, sessions_info.sessions),
    )

    #Saving adds a cost to every evaluation of a model, which nothing in it uses without a downstream model
    warn_if_saving_without_downstream_model(sessions_info, downstream_model)

    #The sessions save the trajectories that the downstream model reads, beside what they save already
    sessions_info = with_trajectories_of_downstream_model(sessions_info, downstream_model)

    #Prepare the two models for the sessions, which read what they need from the table here, and keep them as they were before too, so that they can be prepared again when the sessions get another table. The sessions are kept without the table
    return PreparedFullModel(
        sessions_info,
        prepare_parameters_model(parameters_model, sessions_info),
        prepare_downstream_model(downstream_model, sessions_info),
        parameters_model,
        downstream_model,
    )
end

### THE SESSIONS THAT THE PARAMETER MODEL LEAVES OUT ###

#A parameter model can need something of every session that some sessions lack, such as a predictor of a regression. Those sessions are left out before the sessions and the two models are prepared, so that everything that follows is made for the sessions that are fitted
"""
    sessions_to_leave_out(parameters_model, sessions_info)

Return the places, among the sessions in `sessions_info`, of those that a full model leaves
out because `parameters_model` can't give them parameters, in a vector: none for most
parameter models, the sessions without a value of a column that the regressions of a
[`HierarchicalRegressionParameters`](@ref) read, when its `drop_missing_predictor_rows` is
`true` or `nothing`, and those of every part of a [`CompositeParameters`](@ref). Used by
[`without_sessions_left_out`](@ref).
"""
sessions_to_leave_out(parameters_model, sessions_info::MultipleSessionsInfo) = Int[]

"""
    without_sessions_left_out(parameters_model, sessions_info)

Return `sessions_info` without the sessions that `parameters_model` leaves out, from
[`sessions_to_leave_out`](@ref), or as it is when it leaves none out. It is an error when it
leaves every session out. Used by [`prepare_full_model`](@ref), and by
[`condition_sessions`](@ref) for the sessions of another table.
"""
function without_sessions_left_out(parameters_model, sessions_info::MultipleSessionsInfo)
    left_out = sessions_to_leave_out(parameters_model, sessions_info)
    isempty(left_out) && return sessions_info
    if length(left_out) == n_sessions(sessions_info)
        throw(
            ArgumentError(
                "The parameter model leaves every one of the $(n_sessions(sessions_info)) sessions out of the full model, so there is no session to fit.",
            ),
        )
    end
    return without_sessions(sessions_info, left_out)
end

### A PREPARED FULL MODEL WITH OTHER SESSIONS ###

#The functions that read or simulate a fit again, and those that give the sessions values, change the sessions and nothing that was read from the table, so the two models stay as they were prepared
"""
    with_sessions_info(prepared_full_model, sessions_info)

Return a copy of `prepared_full_model`, a [`PreparedFullModel`](@ref), with the sessions in
`sessions_info` in place of its own, without their table, and with both models as they were
prepared. The sessions include their environment when the parameter model estimates a
parameter of it, as [`include_environments_if_estimated`](@ref) decides, as when the model
was prepared. Useful for an inference backend's functions that change the sessions of a full
model, such as [`decondition_sessions`](@ref).
"""
function with_sessions_info(
    prepared_full_model::PreparedFullModel, sessions_info::MultipleSessionsInfo
)
    return PreparedFullModel(
        include_environments_if_estimated(
            prepared_full_model.parameters_model, sessions_info
        ),
        prepared_full_model.parameters_model,
        prepared_full_model.downstream_model,
        prepared_full_model.unprepared_parameters_model,
        prepared_full_model.unprepared_downstream_model,
    )
end

#The functions that read or simulate a fit again run the model for what the parameter model and the sessions give, which the downstream model comes after, so it is left out: it would run for nothing, and throw when it reads a state that the sessions of the copy don't save
"""
    without_downstream_model(prepared_full_model)

Return a copy of `prepared_full_model`, a [`PreparedFullModel`](@ref), with
[`NoDownstreamModel`](@ref) in the place of its downstream model, prepared and as it was
before, and everything else the same. Useful for an inference backend's functions that run a
full model again for what its parameter model and its sessions give, such as
[`sampled_session_trajectories`](@ref).
"""
function without_downstream_model(prepared_full_model::PreparedFullModel)
    return PreparedFullModel(
        prepared_full_model.sessions_info,
        prepared_full_model.parameters_model,
        NoDownstreamModel(),
        prepared_full_model.unprepared_parameters_model,
        NoDownstreamModel(),
    )
end

### PREPARING A FULL MODEL AGAIN FOR THE SESSIONS OF ANOTHER TABLE ###

"""
    check_models_take_other_sessions(prepared_full_model, sessions_info)

Throw an `ArgumentError` if the sessions in `sessions_info`, which were read from another
table than `prepared_full_model` was made with, aren't the sessions of the model in their
order, and its parameter model or its downstream model can only be given those, as
[`supports_other_tables`](@ref) says. Used by [`condition_sessions`](@ref).
"""
function check_models_take_other_sessions(
    prepared_full_model::PreparedFullModel, sessions_info::MultipleSessionsInfo
)
    sessions_info.session_numbers isa OwnSessionNumbers && return nothing
    models = (
        "parameter model" => prepared_full_model.unprepared_parameters_model,
        "downstream model" => prepared_full_model.unprepared_downstream_model,
    )
    for (kind, model) in models
        supports_other_tables(model) && continue
        throw(
            ArgumentError(
                "The table doesn't have the sessions of the model in their order, but the $kind, a $(nameof(typeof(model))), takes the values of its sessions by their place, so it can only be given the sessions it was made with, in their order. A model of one's own takes other sessions when the model that the inference backend makes of it names the variables of its sessions after their numbers, as CognitiveModeling.supports_other_tables describes.",
            ),
        )
    end
    return nothing
end

#The two models read their predictors, and the groups and the rows of the sessions, from the table when they are prepared, so a model whose sessions get another table would otherwise keep those of the first
"""
    prepare_full_model_again(prepared_full_model, sessions_info)

Return a [`PreparedFullModel`](@ref) for the sessions in `sessions_info`, which were read
from another table than those of `prepared_full_model`, with the parameter model and the
downstream model that it keeps as they were before they were prepared, prepared for these
sessions with [`prepare_parameters_model_again`](@ref) and
[`prepare_downstream_model_again`](@ref). The sessions include their environment when the
parameter model estimates a parameter of it, and save the trajectories that the downstream
model reads, as when [`prepare_full_model`](@ref) prepared the model, and are kept without
their table. Used by the method of [`condition_sessions`](@ref) for a
[`PreparedFullModel`](@ref) and a table, which an inference backend's method for its full
model calls.
"""
function prepare_full_model_again(
    prepared_full_model::PreparedFullModel, sessions_info::MultipleSessionsInfo
)
    unprepared_parameters_model = prepared_full_model.unprepared_parameters_model
    unprepared_downstream_model = prepared_full_model.unprepared_downstream_model

    #The sessions run their environment when its parameters are sampled, and save what the downstream model reads, as when the model was first prepared
    sessions_info = include_environments_if_estimated(
        unprepared_parameters_model, sessions_info
    )
    sessions_info = with_trajectories_of_downstream_model(
        sessions_info, unprepared_downstream_model
    )

    #Both models are prepared for the sessions of this table, which must give them the names that the first table gave them
    return PreparedFullModel(
        sessions_info,
        prepare_parameters_model_again(
            unprepared_parameters_model, prepared_full_model.parameters_model, sessions_info
        ),
        prepare_downstream_model_again(
            unprepared_downstream_model, prepared_full_model.downstream_model, sessions_info
        ),
        unprepared_parameters_model,
        unprepared_downstream_model,
    )
end

### THE TRAJECTORIES THAT THE DOWNSTREAM MODEL READS ###

#A downstream model reads what the sessions save, so it says what it reads, and the sessions save that, where they would otherwise have to be made to save it by hand. Saving adds a cost to every evaluation, so the user is told
"""
    with_trajectories_of_downstream_model(sessions_info, downstream_model)

Return `sessions_info` with sessions that save the trajectories that `downstream_model`
reads, as [`trajectories_to_save`](@ref) gives them, beside what they save already, combined
with [`combine_save_trajectories`](@ref), or `sessions_info` itself when its sessions save
them already. It warns when the sessions then save more than they were made to, with what
the downstream model reads. Used by [`prepare_full_model`](@ref) and
[`prepare_full_model_again`](@ref).
"""
function with_trajectories_of_downstream_model(
    sessions_info::MultipleSessionsInfo, downstream_model
)
    to_save = trajectories_to_save(downstream_model, sessions_info)
    check_trajectories_to_save(to_save, downstream_model)

    #What the sessions save with those of the downstream model, where every session saves the same
    first_session = first(sessions_info.sessions)
    save_cognitive_trajectories = combine_save_trajectories(
        first_session.save_cognitive_trajectories, to_save.save_cognitive_trajectories
    )
    save_environment_trajectories = combine_save_trajectories(
        first_session.save_environment_trajectories, to_save.save_environment_trajectories
    )
    if save_cognitive_trajectories === first_session.save_cognitive_trajectories &&
        save_environment_trajectories === first_session.save_environment_trajectories
        return sessions_info
    end
    @warn "The downstream model, a $(nameof(typeof(downstream_model))), reads trajectories that the sessions weren't made to save, so the sessions of the full model save them too: $(describe_trajectories_to_save(to_save)). Saving adds a cost to each gradient. Sessions that are made to save them, with save_cognitive_trajectories and save_environment_trajectories, give no warning."
    return MultipleSessionsInfo(
        sessions_info; save_cognitive_trajectories, save_environment_trajectories
    )
end

"""
    check_trajectories_to_save(to_save, downstream_model)

Throw an informative error if `to_save`, what [`trajectories_to_save`](@ref) returned for
`downstream_model`, isn't a `NamedTuple` with a [`SaveTrajectories`](@ref) under
`save_cognitive_trajectories` and one under `save_environment_trajectories`. Used by
[`with_trajectories_of_downstream_model`](@ref).
"""
function check_trajectories_to_save(
    ::NamedTuple{
        (:save_cognitive_trajectories, :save_environment_trajectories),
        <:Tuple{SaveTrajectories,SaveTrajectories},
    },
    downstream_model,
)
    return nothing
end
function check_trajectories_to_save(to_save, downstream_model)
    return throw(
        ArgumentError(
            "trajectories_to_save of a downstream model of type $(nameof(typeof(downstream_model))) returned $(repr(to_save)), but it must return a NamedTuple with a SaveTrajectories for each model, such as (; save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward), save_environment_trajectories = SaveTrajectories()).",
        ),
    )
end

"""
    describe_trajectories_to_save(to_save)

Return a description of the trajectories that a downstream model reads, as warnings write
it, from what [`trajectories_to_save`](@ref) returned: for each model that it reads
something of, what [`describe_selections`](@ref) gives, as in
`of the cognitive model, the states expected_reward`. Used by
[`with_trajectories_of_downstream_model`](@ref).
"""
function describe_trajectories_to_save(to_save::NamedTuple)
    described = String[]
    for (model, save_trajectories) in (
        ("cognitive model", to_save.save_cognitive_trajectories),
        ("environment model", to_save.save_environment_trajectories),
    )
        saves_nothing(save_trajectories) && continue
        push!(described, "of the $model, $(describe_selections(save_trajectories))")
    end
    return join(described, "; ")
end

"""
    describe_selections(save_trajectories)

Return what `save_trajectories`, a [`SaveTrajectories`](@ref), selects, on one line, with
the kinds that it selects something of: `the states expected_reward and the outputs choice`,
with `every` for a kind that it saves everything of, as in `every state`. Used by
[`describe_trajectories_to_save`](@ref).
"""
function describe_selections(save_trajectories::SaveTrajectories)
    described = String[]
    for (kind, kinds, selection) in (
        ("state", "states", save_trajectories.states),
        ("input", "inputs", save_trajectories.inputs),
        ("output", "outputs", save_trajectories.outputs),
        (
            "output distribution",
            "output distributions",
            save_trajectories.output_distributions,
        ),
    )
        if selection isa SaveEverything
            push!(described, "every $kind")
        elseif !isempty(selection)
            push!(described, "the $kinds $(join(selected_names_to_show(selection), ", "))")
        end
    end
    return join(described, ", ", " and ")
end

"""
    prepare_parameters_model_again(unprepared_parameters_model, prepared_parameters_model,
                                   sessions_info)

Return `unprepared_parameters_model`, the parameter model of a full model as
[`prepare_full_model`](@ref) keeps it, prepared with [`prepare_parameters_model`](@ref) for
the sessions in `sessions_info`, which were read from another table than those that
`prepared_parameters_model` was prepared for. The built-in parameter models keep the levels
and the groups that they took from the first table, so that the other table can have fewer
of them, in any order. The names that the parameter model then has from the table must be
those it had before, as [`check_same_names_from_table`](@ref) checks, which they are for a
model that keeps them, and which a parameter model of one's own must take from the other
table again. Used by [`prepare_full_model_again`](@ref).
"""
function prepare_parameters_model_again(
    unprepared_parameters_model,
    prepared_parameters_model,
    sessions_info::MultipleSessionsInfo,
)
    prepared_again = prepare_parameters_model(
        unprepared_parameters_model, sessions_info, prepared_parameters_model
    )
    check_same_names_from_table(
        prepared_parameters_model, prepared_again, "parameter model"
    )
    return prepared_again
end

"""
    prepare_downstream_model_again(unprepared_downstream_model, prepared_downstream_model,
                                   sessions_info)

Return `unprepared_downstream_model`, the downstream model of a full model as
[`prepare_full_model`](@ref) keeps it, prepared with [`prepare_downstream_model`](@ref) for
the sessions in `sessions_info`, which were read from another table than those that
`prepared_downstream_model` was prepared for. A [`RegressionDownstreamModel`](@ref) keeps
the levels and the groups that it took from the first table, so that the other table can
have fewer of them, in any order. The names that the downstream model then has from the
table must be those it had before, as [`check_same_names_from_table`](@ref) checks, which
they are for a model that keeps them, and which a downstream model of one's own must take
from the other table again. Used by [`prepare_full_model_again`](@ref).
"""
function prepare_downstream_model_again(
    unprepared_downstream_model,
    prepared_downstream_model,
    sessions_info::MultipleSessionsInfo,
)
    prepared_again = prepare_downstream_model(
        unprepared_downstream_model, sessions_info, prepared_downstream_model
    )
    check_same_names_from_table(
        prepared_downstream_model, prepared_again, "downstream model"
    )
    return prepared_again
end

#The variables of a parameter model are named and numbered after the levels and the groups that it finds in the table, so a copy of a model for a table with others would have other variables than the model, and than a chain of it. The parameter models of the package keep those of the model, so this holds for them, and it is checked for every model
"""
    check_same_names_from_table(previous_model, prepared_again, kind)

Throw an `ArgumentError` if `prepared_again`, a parameter model or a downstream model
prepared for the sessions of another table, took other names from that table than
`previous_model`, the same model prepared for the sessions of the first table, as
[`names_from_table`](@ref) gives those of each: other coefficients, reference levels, levels
of predictors or of varying effects, or groups, or the same in another order. The parameter
models of the package keep theirs for another table, so they pass, and a model of one's own
which takes them from the table again has to find the same. The error names the first that
differs, and `kind`, which the model is, as in `"parameter model"`. Used by
[`prepare_parameters_model_again`](@ref) and [`prepare_downstream_model_again`](@ref).
"""
function check_same_names_from_table(previous_model, prepared_again, kind::String)
    names_of_previous_model = names_from_table(previous_model)
    names_again = names_from_table(prepared_again)
    isequal(names_of_previous_model, names_again) && return nothing
    return throw(
        ArgumentError(
            "The table gives the $kind other names than the table that the model was made with: $(describe_first_difference(names_of_previous_model, names_again)). The variables of the model are named and numbered after the levels and the groups that it took from that table, so a copy of the model for another table has to have the same ones in the same order. The models of the package keep them for another table, and a model of one's own that takes them from the table again has to find the same.",
        ),
    )
end

"""
    describe_first_difference(names_of_previous_model, names_again)

Return a description of the first place where `names_again` differs from
`names_of_previous_model`, both from [`names_from_table`](@ref): the place, such as
`learning_rate.varying_effects.participant.levels.level_symbol_names`, what the model has
there, and what the table gives. Used by [`check_same_names_from_table`](@ref).
"""
function describe_first_difference(names_of_previous_model::Vector, names_again::Vector)
    for (before, again) in zip(names_of_previous_model, names_again)
        isequal(before, again) && continue
        place = join(first(before), ".")
        if !isequal(first(before), first(again))
            return "the model has $place where the table gives $(join(first(again), "."))"
        end
        return "$place is $(last(before)) in the model and $(last(again)) from the table"
    end
    return "the model has $(length(names_of_previous_model)) of them and the table gives $(length(names_again))"
end

"""
    names_from_table(prepared_parameters_model)

Return the names that `prepared_parameters_model`, a parameter model prepared for sessions,
or a downstream model, took from the table of the sessions, which name and number the
variables of its model, as a
vector with the place of each in the prepared model and what is there: the names of the
coefficients of each regression of a [`HierarchicalRegressionParameters`](@ref), which
include the levels of its categorical predictors, its reference levels, the levels and the
groups of its varying effects, the groups of each parameter of a
[`HierarchicalGroupedParameters`](@ref), those of every part of a
[`CompositeParameters`](@ref), and those of the regressions of a
[`RegressionDownstreamModel`](@ref). Every other model takes none. Used by
[`check_same_names_from_table`](@ref).
"""
function names_from_table(prepared_parameters_model)
    names = Pair{Tuple{Vararg{Symbol}},Any}[]
    collect_names_from_table!(names, (), prepared_parameters_model)
    return names
end

"""
    collect_names_from_table!(names, place, prepared)

Add to `names` the names that `prepared`, a prepared parameter model or a part of what it
was prepared with, took from the table of its sessions, each as a pair of its place and what
is there, where `place` is a tuple with the names that lead to `prepared`, and return
`names`. What a parameter model was prepared with is searched through its `NamedTuple`s,
tuples and arrays, for the names of its coefficients and its reference levels, and for the
names of its levels and its groups. The levels of varying effects that a model doesn't
have, under `new_levels`, are left out: they are what another table has beside the levels
of the model. Used by [`names_from_table`](@ref).
"""
function collect_names_from_table!(
    names::Vector, place::Tuple, parameters_model::HierarchicalRegressionParameters
)
    collect_names_from_table!(names, place, parameters_model.designs)
    return names
end
function collect_names_from_table!(
    names::Vector, place::Tuple, parameters_model::HierarchicalGroupedParameters
)
    collect_names_from_table!(names, place, parameters_model.groups)
    return names
end
function collect_names_from_table!(
    names::Vector, place::Tuple, parameters_model::CompositeParameters
)
    collect_names_from_table!(names, place, parameters_model.parts)
    return names
end
function collect_names_from_table!(
    names::Vector, place::Tuple, downstream_model::RegressionDownstreamModel
)
    collect_names_from_table!(names, place, downstream_model.regressions)
    return names
end
function collect_names_from_table!(names::Vector, place::Tuple, prepared::NamedTuple)
    for (name, entry) in pairs(prepared)
        name === :new_levels && continue
        place_of_entry = (place..., name)
        if name === :coefficient_priors || name === :coefficient_sd_priors
            #The coefficients are named after their terms and the levels of their categorical predictors
            push!(names, place_of_entry => keys(entry))
        elseif name === :reference_levels ||
            name === :levels_of_predictors ||
            name === :level_symbol_names ||
            name === :group_symbol_names
            push!(names, place_of_entry => entry)
        else
            collect_names_from_table!(names, place_of_entry, entry)
        end
    end
    return names
end
function collect_names_from_table!(
    names::Vector, place::Tuple, prepared::Union{Tuple,AbstractArray}
)
    for (index, entry) in pairs(prepared)
        collect_names_from_table!(names, (place..., Symbol(index)), entry)
    end
    return names
end

#The values of the predictors and the level of every session are numbers, which may differ between tables
function collect_names_from_table!(names::Vector, place::Tuple, ::AbstractArray{<:Number})
    return names
end
collect_names_from_table!(names::Vector, place::Tuple, prepared) = names

"""
    sessions_save_anything(sessions_info)

Return whether the `SaveTrajectories` of either model of any session in `sessions_info`
selects anything. Used by [`warn_if_saving_without_downstream_model`](@ref), which warns
when the sessions save trajectories that nothing in the model uses.
"""
function sessions_save_anything(sessions_info::MultipleSessionsInfo)
    for session in sessions_info.sessions
        if !saves_nothing(session.save_cognitive_trajectories) ||
            !saves_nothing(session.save_environment_trajectories)
            return true
        end
    end
    return false
end

#The trajectories are read after a fit with sampled_session_trajectories instead, from sessions that save nothing
"""
    warn_if_saving_without_downstream_model(sessions_info, downstream_model)

Warn when a session in `sessions_info` saves anything and `downstream_model` is
[`NoDownstreamModel`](@ref). Used by [`prepare_full_model`](@ref).
"""
function warn_if_saving_without_downstream_model(
    sessions_info::MultipleSessionsInfo, downstream_model
)
    downstream_model isa NoDownstreamModel || return nothing
    sessions_save_anything(sessions_info) || return nothing
    @warn "The sessions save trajectories, which adds a cost to each gradient, but there is no downstream model to use them. A fit is fastest with sessions that save nothing, and sampled_session_trajectories(model, chain; save_cognitive_trajectories, save_environment_trajectories) then gives the trajectories of every sample afterwards."
    return nothing
end

"""
    with_fixed_parameters(parameters_model, fixed_parameters, cognitive_model, environment)

Return `parameters_model`, a parameter model, combined with the values in
`fixed_parameters`, which every session gets for the parameters they name: a
[`CompositeParameters`](@ref) of its parts, which keep their names, and a
[`FixedParameters`](@ref) without a name, or `parameters_model` itself when no values are
fixed. It is an error when a fixed parameter isn't in the attributes of `cognitive_model`,
or, with the prefix `environment__`, in those of `environment`, as
[`check_parameters_of_models`](@ref) checks, and when `parameters_model` gives it too, which
is checked here when [`parameter_names`](@ref) knows its parameters, and when the full model
runs otherwise. Used by [`prepare_full_model`](@ref).
"""
function with_fixed_parameters(
    parameters_model, fixed_parameters::NamedTuple, cognitive_model, environment
)
    isempty(fixed_parameters) && return parameters_model

    #A fixed parameter must be one of the cognitive model, or, with the prefix of the environment's parameters, one of the environment model
    check_parameters_of_models(
        keys(fixed_parameters), cognitive_model, environment, "fixed_parameters fixes"
    )

    #A parameter is either fixed or given by the parameter model
    given_names = parameter_names(parameters_model)
    if given_names !== nothing
        shared_names = Tuple(name for name in keys(fixed_parameters) if name in given_names)
        if !isempty(shared_names)
            throw(
                ArgumentError(
                    "fixed_parameters fixes the parameters $shared_names, which the parameter model, a $(nameof(typeof(parameters_model))), gives too. A parameter is either fixed or given by the parameter model.",
                ),
            )
        end
    end

    #Without parameters of its own, the fixed values are all there is. Otherwise they join the model, or the parts of a composite, which keep their names
    parameters_model isa NoParameters && return FixedParameters(fixed_parameters)
    return add_part_without_name(parameters_model, FixedParameters(fixed_parameters))
end

"""
    check_parameters_of_models(names, cognitive_model, environment, what_gives_them)

Throw an informative error if a name in `names`, the names of parameters that the sessions
of a full model are given, isn't one in the attributes of `cognitive_model`, from
[`get_attribute_names`](@ref), with those of its submodels, or the name of one in those of
`environment`, the environment model, after the prefix `environment__`, as
[`environment_parameter_name`](@ref) gives it. For sessions without an environment, where
`environment` is `NoEnvironment()`, a name with the prefix is an error. The error begins
with `what_gives_them`, as in `"fixed_parameters fixes"`, lists the parameters of the
models, those of the environment with the prefix, and says what the prefix is when a name is
that of a parameter of the environment without it. Used by [`with_fixed_parameters`](@ref)
and [`check_given_parameters`](@ref).
"""
function check_parameters_of_models(
    names, cognitive_model::AbstractTimestepModel, environment, what_gives_them::String
)
    cognitive_names = get_attribute_names(cognitive_model).parameters
    environment_names = names_of_environment_parameters(environment)

    #A parameter of an environment, when the sessions have none
    if environment isa NoEnvironment
        names_for_environment = Tuple(
            name for name in names if is_environment_parameter_name(name)
        )
        if !isempty(names_for_environment)
            throw(
                ArgumentError(
                    "$what_gives_them the parameters $names_for_environment, whose names start with $ENVIRONMENT_PARAMETER_PREFIX, which marks the parameters of the environment model, but the sessions have no environment model.",
                ),
            )
        end
    end

    #Every name must be that of a parameter of one of the models
    unknown_names = Tuple(
        name for name in names if !(name in cognitive_names) && !(name in environment_names)
    )
    isempty(unknown_names) && return nothing
    parameters_of_models = if environment isa NoEnvironment
        "which aren't in the attributes of $(describe_model(cognitive_model)). Its attributes have the parameters $cognitive_names."
    else
        "which aren't in the attributes of $(describe_model(cognitive_model)) or of $(describe_model(environment)). The cognitive model has the parameters $cognitive_names, and the environment model the parameters $environment_names, whose names start with $ENVIRONMENT_PARAMETER_PREFIX."
    end

    #A parameter of the environment, without the prefix
    without_prefix = Tuple(
        name for
        name in unknown_names if environment_parameter_name(name) in environment_names
    )
    prefix_missing = if isempty(without_prefix)
        ""
    else
        " A parameter of the environment model is named with the prefix $ENVIRONMENT_PARAMETER_PREFIX, as in $(environment_parameter_name(first(without_prefix)))."
    end
    return throw(
        ArgumentError(
            "$what_gives_them the parameters $unknown_names, $parameters_of_models$prefix_missing",
        ),
    )
end

"""
    names_of_environment_parameters(environment)

Return the names of the parameters of `environment`, the environment model of the sessions
of a full model, as its parameter model gives them: each name in its attributes, from
[`get_attribute_names`](@ref), with those of its submodels, after the prefix
`environment__`, as [`environment_parameter_name`](@ref) gives it. Sessions without an
environment, where `environment` is `NoEnvironment()`, have none. Used by
[`check_parameters_of_models`](@ref).
"""
function names_of_environment_parameters(environment::AbstractTimestepModel)
    return map(environment_parameter_name, get_attribute_names(environment).parameters)
end
names_of_environment_parameters(::NoEnvironment) = ()

"""
    check_no_environment_prefix(cognitive_model)

Throw an informative error if a parameter of `cognitive_model`, from
[`get_attribute_names`](@ref), with those of its submodels, has a name that starts with the
prefix `environment__`, which marks the parameters of the environment model in a full model,
as [`is_environment_parameter_name`](@ref) says. Used by [`prepare_full_model`](@ref).
"""
function check_no_environment_prefix(cognitive_model::AbstractTimestepModel)
    names_with_prefix = Tuple(
        name for name in get_attribute_names(cognitive_model).parameters if
        is_environment_parameter_name(name)
    )
    isempty(names_with_prefix) && return nothing
    return throw(
        ArgumentError(
            "$(uppercasefirst(describe_model(cognitive_model))) has the parameters $names_with_prefix, whose names start with $ENVIRONMENT_PARAMETER_PREFIX, which marks the parameters of the environment model in a full model. Give them other names.",
        ),
    )
end

"""
    check_is_parameters_model(parameters_model)
    check_is_downstream_model(downstream_model)

Throw an informative error if `parameters_model` isn't a subtype of
[`AbstractParametersModel`](@ref), such as the priors on their own, or if
`downstream_model` isn't a subtype of [`AbstractDownstreamModel`](@ref). Used by
[`prepare_full_model`](@ref).
"""
check_is_parameters_model(::AbstractParametersModel) = nothing
function check_is_parameters_model(parameters_model)
    return throw(
        ArgumentError(
            "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it has type $(typeof(parameters_model)).",
        ),
    )
end
check_is_downstream_model(::AbstractDownstreamModel) = nothing
function check_is_downstream_model(downstream_model)
    return throw(
        ArgumentError(
            "The downstream model must be a subtype of AbstractDownstreamModel, or NoDownstreamModel() for none, but it has type $(typeof(downstream_model)).",
        ),
    )
end

"""
    check_given_parameters(parameters_model, cognitive_model, environment, environment_runs)

Throw an informative error if `parameters_model`, a parameter model, gives a parameter that
isn't in the attributes of `cognitive_model` or, with the prefix `environment__`, of
`environment`, the environment model, as [`check_parameters_of_models`](@ref) checks, or if
it doesn't give one in the attributes of `cognitive_model` that has no default value in
[`default_parameters`](@ref) of the model or of its submodels, or, when `environment_runs`
is `true`, one of `environment` that has none. For sessions without an environment,
`environment` is `NoEnvironment()`. Nothing is checked when [`parameter_names`](@ref)
doesn't know the parameters. Used by [`prepare_full_model`](@ref).
"""
function check_given_parameters(
    parameters_model::AbstractParametersModel,
    cognitive_model::AbstractTimestepModel,
    environment,
    environment_runs::Bool,
)
    given_names = parameter_names(parameters_model)
    given_names === nothing && return nothing

    #Every parameter that is given must be one of the cognitive model or of the environment model
    check_parameters_of_models(
        given_names,
        cognitive_model,
        environment,
        "The parameter model, a $(nameof(typeof(parameters_model))), gives",
    )

    #Every parameter of the cognitive model must be given, or have a default value, and so must those of the environment model when it runs
    check_given_or_default(parameters_model, given_names, cognitive_model, identity)
    if environment_runs
        check_given_or_default(
            parameters_model, given_names, environment, environment_parameter_name
        )
    end
    return nothing
end

"""
    check_given_or_default(parameters_model, given_names, model, name_in_full_model)

Throw an informative error if a parameter in the attributes of `model`, a cognitive model or
an environment model, from [`get_attribute_names`](@ref), with those of its submodels, isn't
in `given_names`, the parameters that `parameters_model` gives, under the name that
`name_in_full_model` gives it, and has no default value in [`default_parameters`](@ref) of
the model or of its submodels. The names of the environment's parameters are given with
[`environment_parameter_name`](@ref). Used by [`check_given_parameters`](@ref).
"""
function check_given_or_default(
    parameters_model, given_names, model::AbstractTimestepModel, name_in_full_model
)
    default_names = keys(collected_default_parameters(model))
    missing_names = Tuple(
        name_in_full_model(name) for name in get_attribute_names(model).parameters if
        !(name_in_full_model(name) in given_names) && !(name in default_names)
    )
    isempty(missing_names) && return nothing
    return throw(
        ArgumentError(
            "The parameter model, a $(nameof(typeof(parameters_model))), doesn't give the parameters $missing_names of $(describe_model(model)), which have no default values.",
        ),
    )
end
