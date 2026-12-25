### TYPES FOR DATA WHERE A VALUE WASN'T RECORDED ###

"""
    ImputedMissingValue()

Stand-in for an action or an observation that happened on a timestep but isn't in the data,
and which fitting imputes, as one entry of a column or a `NamedTuple`, such as
`(; choice = ImputedMissingValue())`. Whether it is an action or an observation is given by
where it is.

Fitting imputes a missing action by sampling it from the model's action distribution on that
timestep. It imputes a missing observation from what an environment model gives for the
observation on that timestep: as a latent variable with that distribution, or as the value
of a [`Deterministic`](@ref). A value that isn't in the data and isn't to be imputed is
[`UnimputedMissingValue`](@ref) instead, and one that a model simulates instead of being
fitted to is [`SimulatedMissingValue`](@ref). [`NoValue`](@ref) is different: it says that
nothing was done or observed on the timestep. Unlike `missing`, arithmetic on it is an
error. By default, a [`SessionInfo`](@ref) replaces `missing` in the data by it.
"""
struct ImputedMissingValue end

"""
    SimulatedMissingValue()

Stand-in for an action or an observation that a model simulates instead of being fitted to,
as one entry of a column or a `NamedTuple`, such as `(; choice = SimulatedMissingValue())`.
The sessions that [`decondition_sessions`](@ref) gives have it in place of every action, and
of every observation when the session has an environment model.

Fitting treats it as an [`ImputedMissingValue`](@ref): it samples an action from the model's
action distribution on that timestep, and an observation from what the environment model
gives, but the inference backend names the variable apart from that of an imputed value. In
a session whose data can hold it, an output of the environment that the observation map
doesn't pass on is simulated in the same way, on every timestep.
"""
struct SimulatedMissingValue end

#Both are sampled from what a model gives in the same way, and only the names of their variables differ, so that the variables of a simulation are never given the values that a fit imputed
"""
    LatentValueMarker

The markers of a value that isn't in the data and that fitting samples from what a model
gives: [`ImputedMissingValue`](@ref), which it imputes, and [`SimulatedMissingValue`](@ref),
which it simulates. Used wherever the data of a session is read for them.
"""
const LatentValueMarker = Union{ImputedMissingValue,SimulatedMissingValue}

"""
    UnimputedMissingValue()

Stand-in for an action or an observation that happened on a timestep but isn't in the data,
and which fitting doesn't impute, as one entry of a column or a `NamedTuple`, such as
`(; reward = UnimputedMissingValue())`.

Nothing is sampled or scored for it, and the models receive it as it is: a cognitive model
as its observation, or as its previous action on the next timestep, and an environment model
as the action it responds to. A model which is fitted to such data must handle it, as it
does the other subtypes of [`AbstractNoValue`](@ref). Useful for a session without an
environment model whose data lacks some observations, and for missing actions which
shouldn't become latent variables. A [`SessionInfo`](@ref) puts it in place of the missing
observations with `impute_missing_observations = false`, and of the missing actions with
`impute_missing_actions = false`.
"""
struct UnimputedMissingValue <: AbstractNoValue end
