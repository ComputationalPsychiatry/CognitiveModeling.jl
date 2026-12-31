### SEVERAL DOWNSTREAM MODELS, ONE AFTER THE OTHER ###

"""
    CompositeDownstreamModel(; named_parts...)

The downstream model of a full model which runs several downstream models after the
sessions, one after the other, in the order they are given, such as a
[`RegressionDownstreamModel`](@ref) of a rating and a downstream model of one's own for a
recording. Each part is given by keyword, and its variables are named under its keyword,
such as `downstream_model.rating.slope` for a part given as `rating`. Each part is prepared
for the sessions, and the sessions save the trajectories that any of them reads. It returns
a `NamedTuple` with what each part returned, under the name of the part. The parts are kept
in the field `parts`, a `NamedTuple`. A `NamedTuple` of downstream models given to a full
model as its `downstream_model` is made into one.

# Examples
```julia
using CognitiveModeling: Regression
using StatsModels: @formula

#A regression of a rating, and one of a symptom score with a row for each session
rating_model = RegressionDownstreamModel(Regression(@formula(rating ~ 1 + expected_reward)))
symptoms_model = RegressionDownstreamModel(;
    per_session = Regression(@formula(symptoms ~ 1 + learning_rate))
)
downstream_model = CompositeDownstreamModel(; rating = rating_model, symptoms = symptoms_model)

#The same, given to a full model as a NamedTuple
model = full_model(
    TuringBackend(),
    sessions_info,
    parameters_model;
    downstream_model = (; rating = rating_model, symptoms = symptoms_model),
)
```
"""
struct CompositeDownstreamModel{Tparts<:NamedTuple} <: AbstractDownstreamModel
    parts::Tparts

    #Checks that there is a part, and that every part is a downstream model
    function CompositeDownstreamModel(parts::Tparts) where {Tparts<:NamedTuple}
        if isempty(parts)
            throw(
                ArgumentError(
                    "A CompositeDownstreamModel needs at least one part, such as CompositeDownstreamModel(; rating = RegressionDownstreamModel(regression)). A full model without a downstream model has NoDownstreamModel().",
                ),
            )
        end
        for (name, part) in pairs(parts)
            if !(part isa AbstractDownstreamModel)
                throw(
                    ArgumentError(
                        "The part $name of CompositeDownstreamModel is of type $(typeof(part)), but every part must be a downstream model, a subtype of AbstractDownstreamModel.",
                    ),
                )
            end
        end
        return new{Tparts}(parts)
    end
end

#Takes the parts as keyword arguments, each under its name
function CompositeDownstreamModel(; named_parts...)
    return CompositeDownstreamModel(NamedTuple(named_parts))
end

"""
    as_downstream_model(downstream_model)

Return `downstream_model` as one downstream model: a `NamedTuple` of downstream models as a
[`CompositeDownstreamModel`](@ref) of them, with each part under its name, which its
variables are then named under. Anything else is returned as it is, for
[`prepare_full_model`](@ref) to check. A `NamedTuple` with something other than a downstream
model in it is an error, and so is a tuple, whose parts have no names for their variables.
Used by [`prepare_full_model`](@ref).
"""
as_downstream_model(downstream_model) = downstream_model
as_downstream_model(named_parts::NamedTuple) = CompositeDownstreamModel(named_parts)
function as_downstream_model(parts::Tuple)
    return throw(
        ArgumentError(
            "Several downstream models are given in a NamedTuple, each under a name, such as downstream_model = (; rating = rating_model, symptoms = symptoms_model), so that the variables of each are named under its name, but they were given in a tuple of $(length(parts)).",
        ),
    )
end

#A composite supports new tables when every part does
function supports_new_tables(downstream_model::CompositeDownstreamModel)
    return all(supports_new_tables, values(downstream_model.parts))
end

#Each part is prepared for the sessions, and keeps its name
function prepare_downstream_model(
    downstream_model::CompositeDownstreamModel, sessions_info::MultipleSessionsInfo
)
    return CompositeDownstreamModel(
        map(part -> prepare_downstream_model(part, sessions_info), downstream_model.parts)
    )
end

#For the sessions of a new table, each part is prepared with what it was prepared with before, and keeps its name
function prepare_downstream_model(
    downstream_model::CompositeDownstreamModel,
    sessions_info::MultipleSessionsInfo,
    previous_model::CompositeDownstreamModel,
)
    return CompositeDownstreamModel(
        map(
            (part, part_of_previous_model) ->
                prepare_downstream_model(part, sessions_info, part_of_previous_model),
            downstream_model.parts,
            previous_model.parts,
        ),
    )
end

#The sessions save what any of the parts reads. What each part asks for is checked as that of a downstream model which isn't a part
function trajectories_to_save(
    downstream_model::CompositeDownstreamModel, sessions_info::MultipleSessionsInfo
)
    save_cognitive_trajectories = SaveTrajectories()
    save_environment_trajectories = SaveTrajectories()
    for part in values(downstream_model.parts)
        to_save = trajectories_to_save(part, sessions_info)
        check_trajectories_to_save(to_save, part)
        save_cognitive_trajectories = combine_save_trajectories(
            save_cognitive_trajectories, to_save.save_cognitive_trajectories
        )
        save_environment_trajectories = combine_save_trajectories(
            save_environment_trajectories, to_save.save_environment_trajectories
        )
    end
    return (; save_cognitive_trajectories, save_environment_trajectories)
end
