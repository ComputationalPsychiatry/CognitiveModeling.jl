### COLUMNS OF A DESIGN THAT THE SESSIONS GIVE WHEN THE MODEL RUNS ###

#The sessions also give a downstream model the states and the parameters of their environment model, which it names with the prefix that the parameters of the environment have in a parameter model. What the environment receives and gives are the actions and the observations of the sessions, which the cognitive model names
"""
    OfEnvironment(kind)

The kind of attribute that a state or a parameter of the environment model of the sessions
is, among what the sessions give a downstream model: `kind`, a [`StateKind`](@ref) or a
[`ParameterKind`](@ref), of the environment model, where the kind alone is that of the
cognitive model. A downstream model names such an attribute with
[`ENVIRONMENT_PARAMETER_PREFIX`](@ref), as in `environment__n_timesteps`. Returned by
[`kind_of_session_name`](@ref).
"""
struct OfEnvironment{Tkind<:Union{StateKind,ParameterKind}} <: AbstractAttributeKind
    kind::Tkind
end

#The predictors of a regression of data in a downstream model can be what the sessions of the full model give it: a state, an observation or an action of a timestep, or a parameter of a session. Those values aren't in the table, and they differ between the evaluations of the model, so the design has, in the place of such a column, how to read it, and the model of an inference backend reads it on every evaluation
#The name is in the type, so that the compiler knows the type of the values that are read from the NamedTuple of a timestep, which can have values of other types beside it
"""
    ColumnFromSessions(kind, name)

A column that a regression reads from what the sessions give when the model runs, in the
place of a vector of values from the table: the state, the observation, the action or the
parameter `name`, as `kind` says, an [`AbstractAttributeKind`](@ref). With an
[`OfEnvironment`](@ref) it is a state or a parameter of the environment model, and `name`
is its name in that model, without the prefix. For a regression with a row for each
timestep, a unit has the value of its timestep, and for one with a row for each session, a
parameter has the value of the session, and a state, an observation or an action a vector
with the value of every timestep of the session. It is one of the columns that a
[`FunctionOfColumns`](@ref) makes its column of. Made by [`column_from_sessions`](@ref), and
read by [`values_of_each_unit`](@ref).
"""
struct ColumnFromSessions{Tkind<:AbstractAttributeKind,name}
    kind::Tkind

    function ColumnFromSessions(kind::AbstractAttributeKind, name::Symbol)
        return new{typeof(kind),name}(kind)
    end
end

#Every column that is made when the model runs is a function of other columns, whichever function makes it: the preprocessing of a predictor, the product of an interaction or the coding of a level
"""
    FunctionOfColumns(columns, function_of_values, name)

A column of the design of a regression which `function_of_values` makes of `columns` when
the model runs, a tuple of columns of which at least one comes from the sessions. Each is a
vector of values from the table, a [`ColumnFromSessions`](@ref), whose values are read as
the sessions give them, or another `FunctionOfColumns`, whose column is made first, and
`function_of_values` takes the values of each and returns a number for each unit: the
preprocessing of a predictor, `identity` for a predictor without one,
[`product_of_values`](@ref) for an interaction, or a [`CodingOfLevel`](@ref) for a
coefficient of a categorical predictor. `name` is the name of the predictor or of the
coefficient. Made by [`read_predictor_values`](@ref), [`product_of_columns`](@ref) and
[`coding_columns_from_sessions`](@ref), and read by [`fill_design_column`](@ref).
"""
struct FunctionOfColumns{Tcolumns<:Tuple,Tfunction}
    columns::Tcolumns
    function_of_values::Tfunction
    name::Symbol
end

"""
    names_given_by_sessions(sessions_info)

Return the names of what the sessions in `sessions_info` give a downstream model when a
full model runs, which the predictors of a regression of data can be, in a `NamedTuple`:
the `parameters` and the `states` of the cognitive model, its inputs and its outputs as the
`observations` and the `actions` of the sessions, and the parameters and the states of the
environment model as `environment_parameters` and `environment_states`, under their names
in that model, which are empty for sessions without an environment model. Each is from
[`get_attribute_names`](@ref). Used by a downstream model with regressions, for the units of
its regressions, and by a [`MeasurementDownstreamModel`](@ref).
"""
function names_given_by_sessions(sessions_info::MultipleSessionsInfo)
    first_session = first(sessions_info.sessions)
    attribute_names = get_attribute_names(first_session.cognitive_model)

    #Sessions without an environment model have nothing of it to give
    names_of_environment = if has_environment(first_session)
        get_attribute_names(first_session.environment)
    else
        (; parameters=(), states=())
    end
    return (;
        parameters=attribute_names.parameters,
        states=attribute_names.states,
        observations=attribute_names.inputs,
        actions=attribute_names.outputs,
        environment_parameters=names_of_environment.parameters,
        environment_states=names_of_environment.states,
    )
end

"""
    kind_of_session_name(names_from_sessions, name)

Return what `name` is among `names_from_sessions`, the names of what the sessions give a
downstream model, from [`names_given_by_sessions`](@ref): a [`ParameterKind`](@ref), a
[`StateKind`](@ref), an [`ObservationKind`](@ref) or an [`ActionKind`](@ref) of the
cognitive model, an [`OfEnvironment`](@ref) with a `ParameterKind` or a `StateKind` for a
parameter or a state of the environment model, which is named with
[`ENVIRONMENT_PARAMETER_PREFIX`](@ref), or `nothing` when it isn't among them. Used by
[`column_from_sessions`](@ref) and [`find_measured_in_sessions`](@ref).
"""
function kind_of_session_name(names_from_sessions::NamedTuple, name::Symbol)
    name in names_from_sessions.parameters && return ParameterKind()
    name in names_from_sessions.states && return StateKind()
    name in names_from_sessions.observations && return ObservationKind()
    name in names_from_sessions.actions && return ActionKind()

    #A name with the prefix of the environment model is one of its parameters or of its states
    is_environment_parameter_name(name) || return nothing
    name_in_environment = name_without_environment_prefix(name)
    if name_in_environment in names_from_sessions.environment_parameters
        return OfEnvironment(ParameterKind())
    end
    if name_in_environment in names_from_sessions.environment_states
        return OfEnvironment(StateKind())
    end
    return nothing
end

"""
    name_in_model(kind, name)

Return the name that `name`, the name under which a downstream model reads an attribute of
`kind`, an [`AbstractAttributeKind`](@ref), has in the model of the attribute: without
[`ENVIRONMENT_PARAMETER_PREFIX`](@ref) for an [`OfEnvironment`](@ref), and as it is for an
attribute of the cognitive model. Used by [`column_from_sessions`](@ref),
[`find_measured_in_sessions`](@ref), [`levels_from_domain`](@ref) and
[`check_given_levels_are_possible_values`](@ref).
"""
name_in_model(::AbstractAttributeKind, name::Symbol) = name
name_in_model(::OfEnvironment, name::Symbol) = name_without_environment_prefix(name)

"""
    name_as_read(kind, name)

Return the name under which a downstream model reads the attribute `name` of `kind`, an
[`AbstractAttributeKind`](@ref): with [`ENVIRONMENT_PARAMETER_PREFIX`](@ref) for an
[`OfEnvironment`](@ref), whose `name` is that in the environment model, and as it is for an
attribute of the cognitive model. Used by the errors about a column that the sessions give.
"""
name_as_read(::AbstractAttributeKind, name::Symbol) = name
name_as_read(::OfEnvironment, name::Symbol) = environment_parameter_name(name)

"""
    model_of_kind(kind, session_info)

Return the model of `session_info`, the [`SessionInfo`](@ref) of a session, that has the
attributes of `kind`, an [`AbstractAttributeKind`](@ref): its environment model for an
[`OfEnvironment`](@ref), and its cognitive model otherwise. Used by
[`column_from_sessions`](@ref), [`find_measured_in_sessions`](@ref),
[`levels_from_domain`](@ref) and [`check_given_levels_are_possible_values`](@ref).
"""
function model_of_kind(::AbstractAttributeKind, session_info::SessionInfo)
    return session_info.cognitive_model
end
model_of_kind(::OfEnvironment, session_info::SessionInfo) = session_info.environment

"""
    is_parameter_kind(kind)

Return whether `kind`, an [`AbstractAttributeKind`](@ref), is that of a parameter, of the
cognitive model or of the environment model, which has one value in a session. Used by
[`column_from_sessions`](@ref), [`coding_columns_from_sessions`](@ref) and
[`find_measured_in_sessions`](@ref).
"""
is_parameter_kind(::AbstractAttributeKind) = false
is_parameter_kind(::ParameterKind) = true
is_parameter_kind(::OfEnvironment{ParameterKind}) = true

"""
    is_state_kind(kind)

Return whether `kind`, an [`AbstractAttributeKind`](@ref), is that of a state, of the
cognitive model or of the environment model. Used by [`column_from_sessions`](@ref) and
[`find_measured_in_sessions`](@ref).
"""
is_state_kind(::AbstractAttributeKind) = false
is_state_kind(::StateKind) = true
is_state_kind(::OfEnvironment{StateKind}) = true

"""
    describe_kind_with_article(kind)

Return what one attribute of `kind` is, an [`AbstractAttributeKind`](@ref), as text for the
errors, such as `"a state"`. Used by the errors about a column that the sessions give.
"""
describe_kind_with_article(::ParameterKind) = "a parameter"
describe_kind_with_article(::StateKind) = "a state"
describe_kind_with_article(::ObservationKind) = "an observation"
describe_kind_with_article(::ActionKind) = "an action"
describe_kind_with_article(kind::OfEnvironment) = describe_kind_with_article(kind.kind)

"""
    describe_model_of_kind(kind)

Return which model the attributes of `kind` are of, an [`AbstractAttributeKind`](@ref), as
text for the errors: `"the environment model"` for an [`OfEnvironment`](@ref), and
`"the cognitive model"` otherwise. Used by the errors about a column that the sessions
give.
"""
describe_model_of_kind(::AbstractAttributeKind) = "the cognitive model"
describe_model_of_kind(::OfEnvironment) = "the environment model"

"""
    describe_kind_of_model(kind)

Return what one attribute of `kind` is, an [`AbstractAttributeKind`](@ref), with its model,
as text for the errors, such as `"a state of the cognitive model"`, from
[`describe_kind_with_article`](@ref) and [`describe_model_of_kind`](@ref). Used by the
errors about a column that the sessions give.
"""
function describe_kind_of_model(kind::AbstractAttributeKind)
    return "$(describe_kind_with_article(kind)) of $(describe_model_of_kind(kind))"
end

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
model of the sessions, or, with [`ENVIRONMENT_PARAMETER_PREFIX`](@ref), a parameter or a
state of their environment model, among the `names_from_sessions` of `units`, the units of
the regression, and `nothing` when it isn't, or when the units have no such names, as those
of the regression of a parameter. An observation or an action is read from the sessions
also when the table has a column of its name, which is where the sessions have theirs from,
so that it has the values of the sessions when those are simulated. A parameter or a state
whose name a column of the table has too is an error, which starts with `reader`, a
description of what reads it, such as `"RegressionDownstreamModel predicts rating from"`,
and so is the state of one model of a selection whose selected model a fit sums out, as
[`check_state_is_of_session`](@ref) describes. Used by [`read_predictor_values`](@ref),
[`build_coding_columns`](@ref) and [`check_is_column_of_table`](@ref).
"""
function column_from_sessions(units::RegressionUnits, column::Symbol, reader::String)
    names_from_sessions = units.names_from_sessions
    names_from_sessions === nothing && return nothing
    kind = kind_of_session_name(names_from_sessions, column)
    kind === nothing && return nothing
    if is_state_kind(kind)
        check_state_is_of_session(
            model_of_kind(kind, first(units.sessions_info.sessions)),
            name_in_model(kind, column),
            reader,
            kind,
        )
    end

    #A column of the table with the name of a parameter or of a state leaves it open which of the two is meant
    table = units.sessions_info.table
    if (is_parameter_kind(kind) || is_state_kind(kind)) &&
        table isa NamedTuple &&
        haskey(table, column)
        throw(
            ArgumentError(
                "$reader $column, which is both a column of the table and $(describe_kind_of_model(kind)). Rename the column of the table, so that the name says which of the two is meant.",
            ),
        )
    end
    return ColumnFromSessions(kind, name_in_model(kind, column))
end

"""
    describe_environment_name_not_found(sessions_info, names_from_sessions, name)

Return what is amiss with `name`, a name that a downstream model reads and that isn't among
`names_from_sessions`, the names of what the sessions in `sessions_info` give it, when it
has to do with the environment model, as the end of the message of an error, and `nothing`
otherwise: a name with [`ENVIRONMENT_PARAMETER_PREFIX`](@ref) when the sessions have no
environment model, or when the environment model has neither a state nor a parameter of the
name, and a state or a parameter of the environment model that is named without the prefix.
Used by [`check_is_column_of_table`](@ref) and [`find_measured_in_sessions`](@ref).
"""
function describe_environment_name_not_found(
    sessions_info::MultipleSessionsInfo, names_from_sessions::NamedTuple, name::Symbol
)
    (; environment_parameters, environment_states) = names_from_sessions
    prefix = ENVIRONMENT_PARAMETER_PREFIX
    if is_environment_parameter_name(name)
        if !has_environment(first(sessions_info.sessions))
            return "which starts with $prefix, the prefix of a state or a parameter of the environment model, but the sessions have no environment model."
        end
        return "which starts with $prefix, the prefix of a state or a parameter of the environment model, but the environment model has neither under the name $(name_without_environment_prefix(name)): its states are $environment_states and its parameters $environment_parameters. What the environment model receives and gives are the actions and the observations of the sessions, which are named as the cognitive model names them, without the prefix."
    end

    #A name of the environment model without the prefix
    described = if name in environment_states
        "a state"
    elseif name in environment_parameters
        "a parameter"
    else
        return nothing
    end
    return "which is $described of the environment model, and is read from it with the prefix $prefix, as $(environment_parameter_name(name))."
end

#A fit that sums the selected model of a selection out runs every model of the selection, each on the hypothesis that it is the selected one, and weighs them by their posterior probabilities. The state of one of the models is then not the state of the session, and a regression on it would take that model to be the selected one
"""
    check_state_is_of_session(model, column, reader, kind=StateKind())

Throw an `ArgumentError` if `column`, a state of `model` that a regression reads, is the
state of one of the models of a [`ModelSelection`](@ref) whose selected model a fit sums
out, with [`MarginalizedFitting`](@ref), or its selected model, which it then doesn't have.
The other states of such a selection, the posterior probability of each model and the
models that are ruled out, and every state of any other model, are states of the session.
`model` is the cognitive model, or the environment model for a `kind` that is an
[`OfEnvironment`](@ref), whose states the error names as they are read, from
[`name_as_read`](@ref). The error starts with `reader`, a description of what reads the
state. Used by [`column_from_sessions`](@ref) and [`find_measured_in_sessions`](@ref).
"""
function check_state_is_of_session(
    model, column::Symbol, reader::String, kind::AbstractAttributeKind=StateKind()
)
    return nothing
end
function check_state_is_of_session(
    selection::SelectionWith{<:AbstractSelectionTiming,MarginalizedFitting},
    column::Symbol,
    reader::String,
    kind::AbstractAttributeKind=StateKind(),
)
    if column === :selected_model
        throw(
            ArgumentError(
                "$reader $(name_as_read(kind, column)), the selected model of a ModelSelection, but the fit sums the selected model out, with MarginalizedFitting(), so the sessions have none. The state $(name_as_read(kind, :log_model_selection_posterior)) has the posterior probability of each model, and with SampledFitting() the fit samples the selected model.",
            ),
        )
    end
    column in keys(selection.models) || return nothing
    return throw(
        ArgumentError(
            "$reader $(name_as_read(kind, column)), the state of one of the models of a ModelSelection whose selected model the fit sums out, with MarginalizedFitting(). The sessions then run every model on the hypothesis that it is the selected one, and the fit weighs the models by their posterior probabilities, so a regression on the state of one of them would take that model to be selected in every session. Give the selection SampledFitting(), so that the fit samples the selected model, or write a downstream model of your own that mixes over the models.",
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
    product_of_columns(columns, name)

Return the product of `columns`, a tuple with the columns that the coefficient `name` of an
interaction multiplies: the vector of their products for every unit when all of them are
vectors of values, and a [`FunctionOfColumns`](@ref) with [`product_of_values`](@ref) when
one of them is made when the model runs, which is multiplied then. Used by
[`build_interaction_columns`](@ref).
"""
function product_of_columns(columns::Tuple{Vararg{AbstractVector}}, name::Symbol)
    return product_of_values(columns...)
end
function product_of_columns(columns::Tuple, name::Symbol)
    return FunctionOfColumns(columns, product_of_values, name)
end

"""
    product_of_values(values...)

Return the product of `values`, vectors with a number for each unit, for every unit: the
column of a coefficient of an interaction. Used by [`product_of_columns`](@ref), and as the
function of the [`FunctionOfColumns`](@ref) of such a coefficient.
"""
function product_of_values(values::AbstractVector...)
    return reduce((first_values, second_values) -> first_values .* second_values, values)
end

### A CATEGORICAL PREDICTOR THAT THE SESSIONS GIVE ###

#The levels of a categorical predictor are known when its design is built, where the values that the sessions give aren't. So its levels are those that it is given, or the possible values that the cognitive model says it can take, and each of its coefficients has a column that is made of its values when the model runs
"""
    CodingOfLevel(column_names, name, level, reference_level, value_of_reference_level,
                  levels, checks_levels, levels_are_given, levels_of_environment,
                  preprocessing)

The function of the [`FunctionOfColumns`](@ref) of the coefficient of `level`, a level of
the categorical predictor `name` with a column that the sessions give, which makes its
column of the values of the predictor's columns for every unit when the model runs. With one
column, `column_names` is `nothing`, and with several it has their names, and the level of a
unit is the `NamedTuple` of its values of the columns under them. The levels first go
through `preprocessing`, the preprocessing of the predictor, which must return a vector with
the level of each unit, and the column has 1 for a unit with `level`,
`value_of_reference_level` for one with `reference_level`, which is `nothing` when every
level has a coefficient, and 0 for any other. `levels` has every level: those that the
predictor was given when `levels_are_given` is `true`, and otherwise the possible values
that the model of its column gives it, the environment model when `levels_of_environment`
is `true` and the cognitive model otherwise. With `checks_levels`, a level that isn't one of
them is an error, with the message from [`describe_level_not_among_levels`](@ref), which the
first coefficient of a predictor checks for all of them. Made by
[`coding_columns_from_sessions`](@ref).
"""
struct CodingOfLevel{column_names,Tlevel,Treference_level,Tlevels<:Tuple,Tpreprocessing}
    name::Symbol
    level::Tlevel
    reference_level::Treference_level
    value_of_reference_level::Float64
    levels::Tlevels
    checks_levels::Bool
    levels_are_given::Bool
    levels_of_environment::Bool
    preprocessing::Tpreprocessing

    #The names of the columns are in the type, so that the NamedTuple of the values of a unit has a type that the compiler knows
    function CodingOfLevel(
        column_names::Union{Nothing,Tuple{Vararg{Symbol}}},
        name::Symbol,
        level,
        reference_level,
        value_of_reference_level::Real,
        levels::Tuple,
        checks_levels::Bool,
        levels_are_given::Bool,
        levels_of_environment::Bool,
        preprocessing,
    )
        return new{
            column_names,
            typeof(level),
            typeof(reference_level),
            typeof(levels),
            typeof(preprocessing),
        }(
            name,
            level,
            reference_level,
            value_of_reference_level,
            levels,
            checks_levels,
            levels_are_given,
            levels_of_environment,
            preprocessing,
        )
    end
end
#The values of one column are the levels of the units before the preprocessing
function (coding::CodingOfLevel{nothing})(values::AbstractVector)
    return column_of_level(coding, values)
end
#The level of a unit is the NamedTuple of its values of the columns
function (coding::CodingOfLevel{column_names})(
    values_of_columns::AbstractVector...
) where {column_names}
    level_of_each_unit = map(
        (values...) -> NamedTuple{column_names}(values), values_of_columns...
    )
    return column_of_level(coding, level_of_each_unit)
end

"""
    column_of_level(coding, values)

Return the column of the coefficient of the level of `coding`, a [`CodingOfLevel`](@ref),
for units whose levels before the preprocessing are in `values`, as `CodingOfLevel`
describes. Used by `CodingOfLevel`.
"""
function column_of_level(coding::CodingOfLevel, values::AbstractVector)

    #The level of each unit is what the preprocessing makes of its values
    level_of_each_unit = coding.preprocessing(values)
    if !(level_of_each_unit isa AbstractVector) ||
        length(level_of_each_unit) != length(values)
        throw(
            ArgumentError(
                "The preprocessing of the categorical predictor $(coding.name) of a regression takes a vector with the value of each of the $(length(values)) units of the regression when the model runs, and must return a vector with the level of each of them, but it returned $(summary(level_of_each_unit)).",
            ),
        )
    end
    return map(level_of_each_unit) do level_of_unit
        if coding.checks_levels && !any(isequal(level_of_unit), coding.levels)
            throw(ArgumentError(describe_level_not_among_levels(coding, level_of_unit)))
        end
        return coding_value(
            level_of_unit,
            coding.level,
            coding.reference_level,
            coding.value_of_reference_level,
        )
    end
end

"""
    describe_level_not_among_levels(coding, level_of_unit)

Return the message of the error for `level_of_unit`, the level of a unit when the model
runs, which isn't one of the levels of `coding`, a [`CodingOfLevel`](@ref): those that its
predictor was given, or the possible values that the model of its column gives it. Used by
`CodingOfLevel`.
"""
function describe_level_not_among_levels(coding::CodingOfLevel, level_of_unit)
    name = coding.name
    levels = coding.levels
    if !coding.levels_are_given
        model =
            coding.levels_of_environment ? "the environment model" : "the cognitive model"
        return "The categorical predictor $name of a regression got the value $(repr(level_of_unit)) from the sessions, which isn't one of the possible values that $model gives it, $levels. The levels of a categorical predictor that the sessions give are the possible values in its domain, so the domain must have every value that it takes."
    end
    if coding.preprocessing === identity
        return "The categorical predictor $name of a regression has the value $(repr(level_of_unit)) when the model runs, which isn't one of the levels that it was given, $levels. Its levels must have every value that it takes."
    end
    return "The categorical predictor $name of a regression has the level $(repr(level_of_unit)) after its preprocessing when the model runs, which isn't one of the levels that it was given, $levels. Its levels must have every value that its preprocessing returns."
end

"""
    domains_of_kind(kind, model)

Return the [`Domain`](@ref)s that `model` gives its attributes of `kind`, an
[`AbstractAttributeKind`](@ref), in a `NamedTuple` under their names: those of its states,
from [`get_state_domains`](@ref), of its parameters, from
[`get_parameter_domains`](@ref), of its inputs, from [`input_domains`](@ref), for the
observations, or of its outputs, from [`output_domains`](@ref), for the actions. `model` is
the cognitive model, or the environment model for an [`OfEnvironment`](@ref), as
[`model_of_kind`](@ref) gives it. Used by [`levels_from_domain`](@ref).
"""
domains_of_kind(::StateKind, model) = get_state_domains(model)
domains_of_kind(::ParameterKind, model) = get_parameter_domains(model)
domains_of_kind(::ObservationKind, model) = input_domains(model)
domains_of_kind(::ActionKind, model) = output_domains(model)
domains_of_kind(kind::OfEnvironment, model) = domains_of_kind(kind.kind, model)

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
domain_function_of_kind(kind::OfEnvironment) = domain_function_of_kind(kind.kind)

"""
    levels_from_domain(units, kind, column, reader)

Return the levels of a categorical predictor without levels of its own that the sessions of
`units` give, the state, the observation, the action or the parameter `column`, as `kind`
says: the possible values of the [`Domain`](@ref) that its model gives it, the cognitive
model or, for an [`OfEnvironment`](@ref), the environment model, in a vector, in their
order. A predictor without a domain, or with one that has no possible values, is an error,
which starts with `reader`, a description of what reads it, and says to give the predictor
its levels or which function gives them. Used by [`coding_columns_from_sessions`](@ref).
"""
function levels_from_domain(units::RegressionUnits, kind, column::Symbol, reader::String)
    model = model_of_kind(kind, first(units.sessions_info.sessions))
    name = name_in_model(kind, column)
    domain = get(domains_of_kind(kind, model), name, nothing)
    if domain === nothing || domain.possible_values === nothing
        given = domain === nothing ? "no domain" : "a domain without possible values"
        throw(
            ArgumentError(
                "$reader $column as a categorical predictor, which is $(describe_kind_of_model(kind)). Without levels of its own, its levels are the possible values that the model gives it, since its values are only known when the model runs, but the model gives it $given. Give the predictor its levels, as in levels = (:explore, :exploit), or add a method of CognitiveModeling.$(domain_function_of_kind(kind)) for the model which returns them, as in (; $name = Domain(; possible_values = (:explore, :exploit))).",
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
unit: a vector of values from the table as it is, and for a [`FunctionOfColumns`](@ref) what
its function makes of the values of its columns, read by [`values_of_each_unit`](@ref),
which must be a number for every unit. Used by [`fill_design_columns`](@ref).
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
    column::FunctionOfColumns,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
)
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
    values = column.function_of_values(values_of_columns...)
    check_is_column_of_numbers(values, column, length(session_of_each_unit))
    return values
end

"""
    values_of_each_unit(column, parameters_model_output, saved_trajectories,
                        session_of_each_unit, timestep_of_each_unit)

Return the values of `column`, one of the columns that a [`FunctionOfColumns`](@ref) makes
its column of, for every unit: a vector of values from the table as it is, for a
[`ColumnFromSessions`](@ref) the values that [`values_from_sessions`](@ref) reads, as the
sessions give them, and for a `FunctionOfColumns` the column that
[`fill_design_column`](@ref) makes of it. Used by [`fill_design_column`](@ref).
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
function values_of_each_unit(
    column::FunctionOfColumns,
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit::Union{Nothing,AbstractVector{Int}},
)
    return fill_design_column(
        column,
        parameters_model_output,
        saved_trajectories,
        session_of_each_unit,
        timestep_of_each_unit,
    )
end

"""
    check_is_column_of_numbers(values, column, n_units)

Throw an `ArgumentError` if `values`, what the function of `column`, a
[`FunctionOfColumns`](@ref), returned, isn't a vector with a number for each of `n_units`
units, with the message from [`describe_column_not_of_numbers`](@ref). Used by
[`fill_design_column`](@ref).
"""
function check_is_column_of_numbers(values, column::FunctionOfColumns, n_units::Integer)
    values isa AbstractVector{<:Real} && length(values) == n_units && return nothing
    return throw(ArgumentError(describe_column_not_of_numbers(column, values, n_units)))
end

"""
    describe_column_not_of_numbers(column, values, n_units)

Return the message of the error for `values`, what the function of `column`, a
[`FunctionOfColumns`](@ref), returned when it isn't a number for each of `n_units` units:
for a predictor of one column that the sessions give, what the column is and how a
preprocessing makes a number of the vector of its values on every timestep, and for a
predictor of several columns, how many it is made of. Used by
[`check_is_column_of_numbers`](@ref).
"""
function describe_column_not_of_numbers(
    column::FunctionOfColumns{<:Tuple{ColumnFromSessions{<:Any,name}}},
    values,
    n_units::Integer,
) where {name}
    kind = only(column.columns).kind
    return "The predictor $(name_as_read(kind, name)) of a regression is $(describe_kind_of_model(kind)), and needs a number for each of the $n_units units of the regression, but after its preprocessing it is $(summary(values)). A state, an observation or an action has a vector with the value of every timestep for each session in a regression with a row for each session, which the preprocessing of the predictor makes a number of, as in preprocessing = trajectories -> last.(trajectories)."
end
function describe_column_not_of_numbers(column::FunctionOfColumns, values, n_units::Integer)
    return "The predictor $(column.name) of a regression is what its preprocessing makes of $(length(column.columns)) columns, of which the sessions give some when the model runs, and needs a number for each of the $n_units units of the regression, but its preprocessing returned $(summary(values))."
end

"""
    values_from_sessions(kind, Val(name), parameters_model_output, saved_trajectories,
                         session_of_each_unit, timestep_of_each_unit)

Return the value of `name` for every unit of a regression, in a vector, read from what the
sessions gave, as `kind` says, an [`AbstractAttributeKind`](@ref): the
parameter of the unit's session from `parameters_model_output`, or the state, the
observation or the action of the unit's timestep from `saved_trajectories`. With an
[`OfEnvironment`](@ref) it is the parameter or the state of the environment model, from its
parameters in `parameters_model_output` and from its trajectories in `saved_trajectories`.
For a regression with a row for each session, where `timestep_of_each_unit` is `nothing`, a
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
    ::OfEnvironment{ParameterKind},
    ::Val{name},
    parameters_model_output::ParametersModelOutput,
    saved_trajectories::AbstractVector,
    session_of_each_unit::AbstractVector{Int},
    timestep_of_each_unit,
) where {name}
    return getproperty(parameters_model_output.environment_parameters, name)[session_of_each_unit]
end
function values_from_sessions(
    kind::Union{StateKind,ObservationKind,ActionKind,OfEnvironment{StateKind}},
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
    kind::Union{StateKind,ObservationKind,ActionKind,OfEnvironment{StateKind}},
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
observations for an [`ObservationKind`](@ref), its actions for an [`ActionKind`](@ref), and
the states of its environment model for an [`OfEnvironment`](@ref) with a `StateKind`, each
a vector with a `NamedTuple` for every timestep. Used by [`values_from_sessions`](@ref).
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
function trajectory_of_kind(
    ::OfEnvironment{StateKind}, session_trajectories::SessionTrajectories
)
    return session_trajectories.environment.states
end

### WHAT THE SESSIONS SAVE OF THEIR ENVIRONMENT FOR A DOWNSTREAM MODEL ###

"""
    save_environment_states_read(names_from_sessions, names_read)

Return the [`SaveTrajectories`](@ref) of the environment model for a downstream model that
reads `names_read`: one that saves those of them that are states of the environment model,
as [`kind_of_session_name`](@ref) finds them among `names_from_sessions`, the names of what
the sessions give, under their names in that model and without the initial timestep, or one
that saves nothing when none is. Used by the methods of [`trajectories_to_save`](@ref) of
[`RegressionDownstreamModel`](@ref) and [`MeasurementDownstreamModel`](@ref).
"""
function save_environment_states_read(names_from_sessions::NamedTuple, names_read)
    states = Tuple(
        name_without_environment_prefix(name) for name in names_read if
        kind_of_session_name(names_from_sessions, name) isa OfEnvironment{StateKind}
    )
    isempty(states) && return SaveTrajectories()
    return SaveTrajectories(; states, save_initial_timestep=false)
end
