### STAND-INS FOR THE VALUES THAT A COMPILER TRACES ###
#A stand-in for the traced Bool of a compiler like Reactant.jl: ifelse takes it as a condition, and !, & and | combine it
#with others and with Bools, but nothing branches on it, so a simulation that gets one is masked
struct TracedBoolStandIn
    value::Bool
end
function Base.ifelse(condition::TracedBoolStandIn, value_if_true, value_if_false)
    return ifelse(condition.value, value_if_true, value_if_false)
end
Base.:!(flag::TracedBoolStandIn) = TracedBoolStandIn(!flag.value)
function Base.:&(first::TracedBoolStandIn, second::TracedBoolStandIn)
    return TracedBoolStandIn(first.value & second.value)
end
Base.:&(first::TracedBoolStandIn, second::Bool) = TracedBoolStandIn(first.value & second)
Base.:&(first::Bool, second::TracedBoolStandIn) = TracedBoolStandIn(first & second.value)
function Base.:|(first::TracedBoolStandIn, second::TracedBoolStandIn)
    return TracedBoolStandIn(first.value | second.value)
end
Base.:|(first::TracedBoolStandIn, second::Bool) = TracedBoolStandIn(first.value | second)
Base.:|(first::Bool, second::TracedBoolStandIn) = TracedBoolStandIn(first | second.value)

#A stand-in for the traced number of the model that a ModelSelection selects, as when Reactant.jl compiles a simulation
#that samples it: a number that isn't a real number, so nothing checks it, and which compared with a number gives a
#TracedBoolStandIn, so that a selection keeps what the selected model gave with ifelse
struct TracedIndexStandIn <: Number
    value::Int
end
function Base.:(==)(index::TracedIndexStandIn, number::Integer)
    return TracedBoolStandIn(index.value == number)
end
function Base.:-(index::TracedIndexStandIn, number::Integer)
    return TracedIndexStandIn(index.value - number)
end
