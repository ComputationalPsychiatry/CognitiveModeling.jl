### COLUMNS OF A DESIGN THAT THE SESSIONS GIVE WHEN THE MODEL RUNS ###

#The predictors of a regression of data in a downstream model can be what the sessions of the full model give it: a state, an observation or an action of a timestep, or a parameter of a session. Those values aren't in the table, and they differ between the evaluations of the model, so the design has, in the place of such a column, how to read it, and the model of an inference backend reads it on every evaluation
#The name is in the type, so that the compiler knows the type of the values that are read from the NamedTuple of a timestep, which can have values of other types beside it
"""
    ColumnFromSessions(kind, name, preprocessing=identity)

A column of the design of a regression whose values are read from the sessions when the
model runs, in the place of a vector of values from the table: the state, the observation,
the action or the parameter `name`, as `kind` says, an [`AbstractAttributeKind`](@ref). For
a regression with a row for each timestep, a unit has the value of its timestep, and for
one with a row for each session, a parameter has the value of the session, and a state, an
observation or an action a vector with the value of every timestep of the session.
`preprocessing` is the function of the predictor, which takes the vector with the value of
every unit and returns the values that the column has, a number for each unit. Made by
[`column_from_sessions`](@ref), and read by [`fill_design_column`](@ref).
"""
struct ColumnFromSessions{Tkind<:AbstractAttributeKind,name,Tpreprocessing}
    kind::Tkind
    preprocessing::Tpreprocessing

    function ColumnFromSessions(
        kind::AbstractAttributeKind, name::Symbol, preprocessing=identity
    )
        return new{typeof(kind),name,typeof(preprocessing)}(kind, preprocessing)
    end
end

"""
    ProductOfColumns(columns)

A column of the design of a regression which is the product of `columns`, a tuple of columns
of which at least one is read from the sessions when the model runs, a
[`ColumnFromSessions`](@ref): the column of an interaction of a predictor that the sessions
give. Made by [`product_of_columns`](@ref), and read by [`fill_design_column`](@ref).
"""
struct ProductOfColumns{Tcolumns<:Tuple}
    columns::Tcolumns
end

"""
    FunctionOfColumns(columns, preprocessing, name)

A column of the design of a regression which a function makes of several columns, of which
at least one is read from the sessions when the model runs: the column of the continuous
predictor `name` of several columns. `columns` is a tuple with a
[`ColumnFromSessions`](@ref) for a column that the sessions give and a vector of values for
one of the table, and `preprocessing` the function of the predictor, which takes a vector
for each and returns the values of the column, a number for each unit. Made by
[`read_predictor_values`](@ref), and read by [`fill_design_column`](@ref).
"""
struct FunctionOfColumns{Tcolumns<:Tuple,Tpreprocessing}
    columns::Tcolumns
    preprocessing::Tpreprocessing
    name::Symbol
end

"""
    names_given_by_sessions(sessions_info)

Return the names of what the sessions in `sessions_info` give a downstream model when a
full model runs, which the predictors of a regression of data can be, in a `NamedTuple`:
the `parameters` and the `states` of the cognitive model, and its inputs and its outputs as
the `observations` and the `actions` of the sessions, from [`get_attribute_names`](@ref).
Used by a downstream model with regressions, for the units of its regressions.
"""
function names_given_by_sessions(sessions_info::MultipleSessionsInfo)
    attribute_names = get_attribute_names(first(sessions_info.sessions).cognitive_model)
    return (;
        parameters=attribute_names.parameters,
        states=attribute_names.states,
        observations=attribute_names.inputs,
        actions=attribute_names.outputs,
    )
end

"""
    kind_of_session_name(names_from_sessions, name)

Return what `name` is among `names_from_sessions`, the names of what the sessions give a
downstream model, from [`names_given_by_sessions`](@ref): a [`ParameterKind`](@ref), a
[`StateKind`](@ref), an [`ObservationKind`](@ref) or an [`ActionKind`](@ref), or `nothing`
when it isn't among them. Used by [`column_from_sessions`](@ref).
"""
function kind_of_session_name(names_from_sessions::NamedTuple, name::Symbol)
    name in names_from_sessions.parameters && return ParameterKind()
    name in names_from_sessions.states && return StateKind()
    name in names_from_sessions.observations && return ObservationKind()
    name in names_from_sessions.actions && return ActionKind()
    return nothing
end

"""
    describe_kind_with_article(kind)

Return what one attribute of `kind` is, an [`AbstractAttributeKind`](@ref), as text for the
errors, such as `"a state"`. Used by the errors about a column that the sessions give.
"""
describe_kind_with_article(::ParameterKind) = "a parameter"
describe_kind_with_article(::StateKind) = "a state"
describe_kind_with_article(::ObservationKind) = "an observation"
describe_kind_with_article(::ActionKind) = "an action"

"""
    describe_kind_with_the(kind)

Return what the attribute of `kind` is, an [`ObservationKind`](@ref) or an
[`ActionKind`](@ref), as text for the errors and the messages about one of them, such as
`"the observation"`. Used by [`units_without_value`](@ref).
"""
describe_kind_with_the(::ObservationKind) = "the observation"
describe_kind_with_the(::ActionKind) = "the action"

"""
    data_of_kind(kind, session_info)

Return the data of `kind` in `session_info`, the [`SessionInfo`](@ref) of a session: its
observations for an [`ObservationKind`](@ref) and its actions for an [`ActionKind`](@ref),
each a `NamedTuple` with a column for every name. Used by [`units_without_value`](@ref).
"""
function data_of_kind(::ObservationKind, session_info::SessionInfo)
    return session_info.observations
end
data_of_kind(::ActionKind, session_info::SessionInfo) = session_info.actions

"""
    column_from_sessions(units, column, reader)

Return a [`ColumnFromSessions`](@ref) when `column`, the name that a predictor of a
regression reads, is a parameter, a state, an observation or an action of the cognitive
model of the sessions, among the `names_from_sessions` of `units`, the units of the
regression, and `nothing` when it isn't, or when the units have no such names, as those of
the regression of a parameter. An observation or an action is read from the sessions also
when the table has a column of its name, which is where the sessions have theirs from, so
that it has the values of the sessions when those are simulated. A parameter or a state
whose name a column of the table has too is an error, which starts with `reader`, a
description of what reads it, such as `"RegressionDownstreamModel predicts rating from"`,
and so is the state of one model of a selection whose selected model a fit sums out, as
[`check_state_is_of_session`](@ref) describes. Used by [`read_predictor_values`](@ref),
[`build_contrast_columns`](@ref) and [`check_is_column_of_table`](@ref).
"""
function column_from_sessions(units::RegressionUnits, column::Symbol, reader::String)
    names_from_sessions = units.names_from_sessions
    names_from_sessions === nothing && return nothing
    kind = kind_of_session_name(names_from_sessions, column)
    kind === nothing && return nothing
    if kind isa StateKind
        check_state_is_of_session(
            first(units.sessions_info.sessions).cognitive_model, column, reader
        )
    end

    #A column of the table with the name of a parameter or of a state leaves it open which of the two is meant
    table = units.sessions_info.table
    if kind isa Union{ParameterKind,StateKind} &&
        table isa NamedTuple &&
        haskey(table, column)
        throw(
            ArgumentError(
                "$reader $column, which is both a column of the table and $(describe_kind_with_article(kind)) of the cognitive model. Rename the column of the table, so that the name says which of the two is meant.",
            ),
        )
    end
    return ColumnFromSessions(kind, column)
end

#A fit that sums the selected model of a selection out runs every model of the selection, each on the hypothesis that it is the selected one, and weighs them by their posterior probabilities. The state of one of the models is then not the state of the session, and a regression on it would take that model to be the selected one
"""
    check_state_is_of_session(cognitive_model, column, reader)

Throw an `ArgumentError` if `column`, a state of `cognitive_model` that a regression reads,
is the state of one of the models of a [`ModelSelection`](@ref) whose selected model a fit
sums out, with [`MarginalizedFitting`](@ref), or its selected model, which it then doesn't
have. The other states of such a selection, the posterior probability of each model and the
models that are ruled out, and every state of any other model, are states of the session.
The error starts with `reader`, a description of what reads the state. Used by
[`column_from_sessions`](@ref).
"""
check_state_is_of_session(cognitive_model, column::Symbol, reader::String) = nothing
function check_state_is_of_session(
    selection::SelectionWith{<:AbstractSelectionTiming,MarginalizedFitting},
    column::Symbol,
    reader::String,
)
    if column === :selected_model
        throw(
            ArgumentError(
                "$reader selected_model, the selected model of a ModelSelection, but the fit sums the selected model out, with MarginalizedFitting(), so the sessions have none. The state log_model_selection_posterior has the posterior probability of each model, and with SampledFitting() the fit samples the selected model.",
            ),
        )
    end
    column in keys(selection.models) || return nothing
    return throw(
        ArgumentError(
            "$reader $column, the state of one of the models of a ModelSelection whose selected model the fit sums out, with MarginalizedFitting(). The sessions then run every model on the hypothesis that it is the selected one, and the fit weighs the models by their posterior probabilities, so a regression on the state of one of them would take that model to be selected in every session. Give the selection SampledFitting(), so that the fit samples the selected model, or write a downstream model of your own that mixes over the models.",
        ),
    )
end

#The observations and the actions of the sessions are in the table under the names of its columns, which can be other names than the model has for them. A predictor is what the sessions have, so that it follows them when they are simulated, and is named as the model names it
"""
    columns_of_session_data(sessions_info)

Return the columns of the table that the sessions in `sessions_info` read their observations
and their actions from, each as a pair of the name of the column and a description of what
it holds, such as `:outcome => "observation reward"`, from the column settings that the
sessions were read with. Sessions without column settings have none. Used by
[`check_is_column_of_table`](@ref).
"""
function columns_of_session_data(sessions_info::MultipleSessionsInfo)
    described_columns = Pair{Symbol,String}[]
    column_settings = sessions_info.column_settings
    column_settings === nothing && return described_columns
    cognitive_model = first(sessions_info.sessions).cognitive_model
    kinds = (
        ("observation", column_settings.observation_columns, ObservationKind()),
        ("action", column_settings.action_columns, ActionKind()),
    )
    for (word, columns, kind) in kinds
        for (name, specification) in pairs(column_map(columns, cognitive_model, kind))
            for column in columns_used(specification)
                push!(described_columns, column => "$word $name")
            end
        end
    end
    return described_columns
end

"""
    with_preprocessing(column, preprocessing)

Return `column`, a [`ColumnFromSessions`](@ref), with `preprocessing`, the function of its
predictor, which is applied to its values when they are read. Used by
[`read_predictor_values`](@ref) and [`contrast_columns_from_sessions`](@ref).
"""
function with_preprocessing(
    column::ColumnFromSessions{<:Any,name}, preprocessing
) where {name}
    return ColumnFromSessions(column.kind, name, preprocessing)
end

"""
    product_of_columns(columns)

Return the product of `columns`, a tuple with the columns that an interaction multiplies:
the vector of their products for every unit when all of them are vectors of values, and a
[`ProductOfColumns`](@ref) when one of them is read from the sessions, which is multiplied
when the model runs. Used by [`build_interaction_columns`](@ref).
"""
function product_of_columns(columns::Tuple{Vararg{AbstractVector}})
    return reduce((first_column, second_column) -> first_column .* second_column, columns)
end
product_of_columns(columns::Tuple) = ProductOfColumns(columns)

### A CATEGORICAL PREDICTOR THAT THE SESSIONS GIVE ###

#The levels of a categorical predictor are known when its design is built, where the values that the sessions give aren't. So its levels are those that it is given, or the possible values that the cognitive model says it can take, and each of its coefficients has a column that is made of its values when the model runs
"""
    ContrastOfLevel(name, level, reference_level, value_of_reference_level, levels,
                    checks_levels, levels_are_given, preprocessing)

The function which makes the column of the coefficient of `level`, a level of the
categorical predictor `name` with a column that the sessions give, of the values of its
columns for every unit when the model runs, as the preprocessing of a
[`ColumnFromSessions`](@ref) or in a [`ContrastOfColumns`](@ref). The values first go
through `preprocessing`, the preprocessing of the predictor, which must return a vector with
the level of each unit, and the column has 1 for a unit with `level`,
`value_of_reference_level` for one with `reference_level`, which is `nothing` when every
level has a coefficient, and 0 for any other. `levels` has every level: those that the
predictor was given when `levels_are_given` is `true`, and otherwise the possible values
that the cognitive model gives it. With `checks_levels`, a level that isn't one of them is
an error, with the message from [`describe_level_not_among_levels`](@ref), which the first
coefficient of a predictor checks for all of them. Made by
[`contrast_columns_from_sessions`](@ref).
"""
struct ContrastOfLevel{Tlevel,Treference_level,Tlevels<:Tuple,Tpreprocessing}
    name::Symbol
    level::Tlevel
    reference_level::Treference_level
    value_of_reference_level::Float64
    levels::Tlevels
    checks_levels::Bool
    levels_are_given::Bool
    preprocessing::Tpreprocessing
end
function (contrast::ContrastOfLevel)(values::AbstractVector)

    #The level of each unit is what the preprocessing makes of its values
    level_of_each_unit = contrast.preprocessing(values)
    if !(level_of_each_unit isa AbstractVector) ||
        length(level_of_each_unit) != length(values)
        throw(
            ArgumentError(
                "The preprocessing of the categorical predictor $(contrast.name) of a regression takes a vector with the value of each of the $(length(values)) units of the regression when the model runs, and must return a vector with the level of each of them, but it returned $(summary(level_of_each_unit)).",
            ),
        )
    end
    return map(level_of_each_unit) do level_of_unit
        if contrast.checks_levels && !any(isequal(level_of_unit), contrast.levels)
            throw(ArgumentError(describe_level_not_among_levels(contrast, level_of_unit)))
        end
        return contrast_value(
            level_of_unit,
            contrast.level,
            contrast.reference_level,
            contrast.value_of_reference_level,
        )
    end
end

"""
    describe_level_not_among_levels(contrast, level_of_unit)

Return the message of the error for `level_of_unit`, the level of a unit when the model
runs, which isn't one of the levels of `contrast`, a [`ContrastOfLevel`](@ref): those that
its predictor was given, or the possible values that the cognitive model gives it. Used by
`ContrastOfLevel`.
"""
function describe_level_not_among_levels(contrast::ContrastOfLevel, level_of_unit)
    name = contrast.name
    levels = contrast.levels
    if !contrast.levels_are_given
        return "The categorical predictor $name of a regression got the value $(repr(level_of_unit)) from the sessions, which isn't one of the possible values that the cognitive model gives it, $levels. The levels of a categorical predictor that the sessions give are the possible values in its domain, so the domain must have every value that it takes."
    end
    if contrast.preprocessing === identity
        return "The categorical predictor $name of a regression has the value $(repr(level_of_unit)) when the model runs, which isn't one of the levels that it was given, $levels. Its levels must have every value that it takes."
    end
    return "The categorical predictor $name of a regression has the level $(repr(level_of_unit)) after its preprocessing when the model runs, which isn't one of the levels that it was given, $levels. Its levels must have every value that its preprocessing returns."
end

"""
    ContrastOfColumns(names, columns, contrast)

A column of the design of a regression which is the column of the coefficient of a level of
a categorical predictor of several columns, named `names`, of which at least one is read
from the sessions when the model runs. `columns` is a tuple with a
[`ColumnFromSessions`](@ref) for a column that the sessions give and a vector of values for
one of the table, and the level of a unit is the `NamedTuple` of its values of the columns
under their names, which `contrast`, a [`ContrastOfLevel`](@ref), makes the values of the
column of. Made by [`contrast_columns_from_sessions`](@ref), and read by
[`fill_design_column`](@ref).
"""
struct ContrastOfColumns{names,Tcolumns<:Tuple,Tcontrast<:ContrastOfLevel}
    columns::Tcolumns
    contrast::Tcontrast

    #The names of the columns are in the type, so that the NamedTuple of the values of a unit has a type that the compiler knows
    function ContrastOfColumns(
        names::Tuple{Vararg{Symbol}}, columns::Tuple, contrast::ContrastOfLevel
    )
        return new{names,typeof(columns),typeof(contrast)}(columns, contrast)
    end
end

"""
    domains_of_kind(kind, cognitive_model)

Return the [`Domain`](@ref)s that `cognitive_model` gives its attributes of `kind`, an
[`AbstractAttributeKind`](@ref), in a `NamedTuple` under their names: those of its states,
from [`get_state_domains`](@ref), of its parameters, from
[`get_parameter_domains`](@ref), of its inputs, from [`input_domains`](@ref), for the
observations, or of its outputs, from [`output_domains`](@ref), for the actions. Used by
[`levels_from_domain`](@ref).
"""
domains_of_kind(::StateKind, cognitive_model) = get_state_domains(cognitive_model)
function domains_of_kind(::ParameterKind, cognitive_model)
    return get_parameter_domains(cognitive_model)
end
domains_of_kind(::ObservationKind, cognitive_model) = input_domains(cognitive_model)
domains_of_kind(::ActionKind, cognitive_model) = output_domains(cognitive_model)

"""
    domain_function_of_kind(kind)

Return the name of the function that a model gives the domains of its attributes of `kind`
with, an [`AbstractAttributeKind`](@ref), such as `"state_domains"`, for the errors. Used
by [`levels_from_domain`](@ref).
"""
domain_function_of_kind(::StateKind) = "state_domains"
domain_function_of_kind(::ParameterKind) = "parameter_domains"
domain_function_of_kind(::ObservationKind) = "input_domains"
domain_function_of_kind(::ActionKind) = "output_domains"

"""
    levels_from_domain(units, kind, column, reader)

Return the levels of a categorical predictor without levels of its own that the sessions of
`units` give, the state, the observation, the action or the parameter `column`, as `kind`
says: the possible values of the [`Domain`](@ref) that the cognitive model gives it, in a
vector, in their order. A predictor without a domain, or with one that has no possible
values, is an error, which starts with `reader`, a description of what reads it, and says
to give the predictor its levels or which function gives them. Used by
[`contrast_columns_from_sessions`](@ref).
"""
function levels_from_domain(units::RegressionUnits, kind, column::Symbol, reader::String)
    cognitive_model = first(units.sessions_info.sessions).cognitive_model
    domain = get(domains_of_kind(kind, cognitive_model), column, nothing)
    if domain === nothing || domain.possible_values === nothing
        given = domain === nothing ? "no domain" : "a domain without possible values"
        throw(
            ArgumentError(
                "$reader $column as a categorical predictor, which is $(describe_kind_with_article(kind)) of the cognitive model. Without levels of its own, its levels are the possible values that the model gives it, since its values are only known when the model runs, but the model gives it $given. Give the predictor its levels, as in levels = (:explore, :exploit), or add a method of CognitiveModeling.$(domain_function_of_kind(kind)) for the model which returns them, as in (; $column = Domain(; possible_values = (:explore, :exploit))).",
            ),
        )
    end
    return collect(domain.possible_values)
end

### READING THEM WHEN THE MODEL RUNS ###

"""
    fill_design_columns(design_columns, parameters_model_output, saved_trajectories,
                        session_of_each_unit, timestep_of_each_unit)

Return `design_columns`, the columns of the design of a regression under the names of its
coefficients, each as a vector with a value for every unit, with those that the sessions
give read from `parameters_model_output`, the [`ParametersModelOutput`](@ref) of the
parameter model, and from `saved_trajectories`, a vector with the
[`SessionTrajectories`](@ref) of each session, by [`fill_design_column`](@ref).
`session_of_each_unit` has the number of the session of each unit, and
`timestep_of_each_unit` that of its timestep, or is `nothing` for a regression with a row
for each session. Used by the model that an inference backend makes of a downstream model
with regressions, on every evaluation.
"""
function fill_design_columns(
    design_columns::NamedTuple,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
)
    return map(
        column -> fill_design_column(
            column,
            parameters_model_output,
            saved_trajectories,
            session_of_each_unit,
            timestep_of_each_unit,
        ),
        design_columns,
    )
end

"""
    fill_design_column(column, parameters_model_output, saved_trajectories,
                       session_of_each_unit, timestep_of_each_unit)

Return `column`, a column of the design of a regression, as a vector with a value for every
unit: a vector of values from the table as it is, a [`ColumnFromSessions`](@ref) with the
values that [`values_from_sessions`](@ref) reads, after its preprocessing, which must give a
number for every unit, a [`FunctionOfColumns`](@ref) with what its function makes of its
columns, a [`ContrastOfColumns`](@ref) with what its contrast makes of the levels of the
units in its columns, read by [`values_of_each_unit`](@ref), and a
[`ProductOfColumns`](@ref) with the product of its columns. Used by
[`fill_design_columns`](@ref).
"""
function fill_design_column(
    column::AbstractVector,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
)
    return column
end
function fill_design_column(
    column::ColumnFromSessions{<:Any,name},
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
) where {name}
    values = column.preprocessing(
        values_from_sessions(
            column.kind,
            Val(name),
            parameters_model_output,
            saved_trajectories,
            session_of_each_unit,
            timestep_of_each_unit,
        ),
    )
    check_is_column_of_numbers(values, column, length(session_of_each_unit))
    return values
end
function fill_design_column(
    column::FunctionOfColumns,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
)
    filled = map(
        part -> fill_design_column(
            part,
            parameters_model_output,
            saved_trajectories,
            session_of_each_unit,
            timestep_of_each_unit,
        ),
        column.columns,
    )
    values = column.preprocessing(filled...)
    check_is_column_of_numbers(values, column, length(session_of_each_unit))
    return values
end
function fill_design_column(
    column::ContrastOfColumns{names},
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
) where {names}
    values_of_columns = map(
        part -> values_of_each_unit(
            part,
            parameters_model_output,
            saved_trajectories,
            session_of_each_unit,
            timestep_of_each_unit,
        ),
        column.columns,
    )

    #The level of a unit is the NamedTuple of its values of the columns
    level_of_each_unit = map((values...) -> NamedTuple{names}(values), values_of_columns...)
    return column.contrast(level_of_each_unit)
end
function fill_design_column(
    column::ProductOfColumns,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
)
    filled = map(
        part -> fill_design_column(
            part,
            parameters_model_output,
            saved_trajectories,
            session_of_each_unit,
            timestep_of_each_unit,
        ),
        column.columns,
    )
    return reduce((first_column, second_column) -> first_column .* second_column, filled)
end

"""
    values_of_each_unit(column, parameters_model_output, saved_trajectories,
                        session_of_each_unit, timestep_of_each_unit)

Return the values of `column`, a column of a categorical predictor of several columns, for
every unit, as they are: a vector of values from the table as it is, and for a
[`ColumnFromSessions`](@ref) the values that [`values_from_sessions`](@ref) reads. Used by
[`fill_design_column`](@ref) for a [`ContrastOfColumns`](@ref).
"""
function values_of_each_unit(
    column::AbstractVector,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
)
    return column
end
function values_of_each_unit(
    column::ColumnFromSessions{<:Any,name},
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
) where {name}
    return values_from_sessions(
        column.kind,
        Val(name),
        parameters_model_output,
        saved_trajectories,
        session_of_each_unit,
        timestep_of_each_unit,
    )
end

"""
    check_is_column_of_numbers(values, column, n_units)

Throw an `ArgumentError` if `values`, what the preprocessing of `column`, a
[`ColumnFromSessions`](@ref) or a [`FunctionOfColumns`](@ref), returned, isn't a vector
with a number for each of `n_units` units. Used by [`fill_design_column`](@ref).
"""
function check_is_column_of_numbers(values, column::FunctionOfColumns, n_units::Integer)
    values isa AbstractVector{<:Real} && length(values) == n_units && return nothing
    return throw(
        ArgumentError(
            "The predictor $(column.name) of a regression is what its preprocessing makes of $(length(column.columns)) columns, of which the sessions give some when the model runs, and needs a number for each of the $n_units units of the regression, but its preprocessing returned $(summary(values)).",
        ),
    )
end
function check_is_column_of_numbers(
    values, column::ColumnFromSessions{<:Any,name}, n_units::Integer
) where {name}
    values isa AbstractVector{<:Real} && length(values) == n_units && return nothing
    return throw(
        ArgumentError(
            "The predictor $name of a regression is $(describe_kind_with_article(column.kind)) of the cognitive model, and needs a number for each of the $n_units units of the regression, but after its preprocessing it is $(summary(values)). A state, an observation or an action has a vector with the value of every timestep for each session in a regression with a row for each session, which the preprocessing of the predictor makes a number of, as in preprocessing = trajectories -> last.(trajectories).",
        ),
    )
end

"""
    values_from_sessions(kind, Val(name), parameters_model_output, saved_trajectories,
                         session_of_each_unit, timestep_of_each_unit)

Return the value of `name` for every unit of a regression, in a vector, read from what the
sessions gave, as `kind` says, an [`AbstractAttributeKind`](@ref): the
parameter of the unit's session from `parameters_model_output`, or the state, the
observation or the action of the unit's timestep from `saved_trajectories`. For a
regression with a row for each session, where `timestep_of_each_unit` is `nothing`, a
state, an observation or an action is a vector with its value on every timestep of the
session. Used by [`fill_design_column`](@ref).
"""
function values_from_sessions(
    ::ParameterKind,
    ::Val{name},
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit,
) where {name}
    return getproperty(parameters_model_output.cognitive_parameters, name)[session_of_each_unit]
end
function values_from_sessions(
    kind::Union{StateKind,ObservationKind,ActionKind},
    ::Val{name},
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::AbstractVector{Int},
) where {name}
    return map(session_of_each_unit, timestep_of_each_unit) do session, timestep
        return getproperty(
            trajectory_of_kind(kind, saved_trajectories[session])[timestep], name
        )
    end
end
function values_from_sessions(
    kind::Union{StateKind,ObservationKind,ActionKind},
    ::Val{name},
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    ::Nothing,
) where {name}
    return map(session_of_each_unit) do session
        return map(
            values_of_timestep -> getproperty(values_of_timestep, name),
            trajectory_of_kind(kind, saved_trajectories[session]),
        )
    end
end

"""
    trajectory_of_kind(kind, session_trajectories)

Return the trajectory of `kind` in `session_trajectories`, the
[`SessionTrajectories`](@ref) of a session: its states for a [`StateKind`](@ref), its
observations for an [`ObservationKind`](@ref) and its actions for an [`ActionKind`](@ref),
each a vector with a `NamedTuple` for every timestep. Used by
[`values_from_sessions`](@ref).
"""
function trajectory_of_kind(::StateKind, session_trajectories::SessionTrajectories)
    return session_trajectories.states
end
function trajectory_of_kind(::ObservationKind, session_trajectories::SessionTrajectories)
    return session_trajectories.observations
end
function trajectory_of_kind(::ActionKind, session_trajectories::SessionTrajectories)
    return session_trajectories.actions
end
