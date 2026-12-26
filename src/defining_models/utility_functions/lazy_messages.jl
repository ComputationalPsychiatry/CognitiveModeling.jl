### PARTS OF ERROR MESSAGES THAT ARE MADE WHEN THE MESSAGE IS SHOWN ###
#The message of an error that is thrown while a model runs is a lazy string, as in ArgumentError(lazy"..."), which keeps its parts and makes the text when the error is shown. The code that throws it then has no calls that make strings, so that it also compiles for a GPU and for a trimmed executable, and takes no time when nothing is thrown
"""
    LazilyMade(f, arguments::Tuple)

A part of an error message which is made when the message is shown: it prints as what
`f(arguments...)` returns. [`lazily`](@ref) makes it.
"""
struct LazilyMade{F,T<:Tuple}
    f::F
    arguments::T
end

"""
    lazily(f, arguments...)

Return a part for the lazy string of an error message, which prints as what
`f(arguments...)` returns, and only calls `f` when the message is shown, as in
`lazy"The model has no state named \$(lazily(repr, name))."`. Used for the calls that make a
string themselves, such as `repr` and [`describe_model`](@ref), in the messages of the
errors that are thrown while a model runs.
"""
lazily(f::F, arguments::Vararg{Any,N}) where {F,N} = LazilyMade(f, arguments)

#Prints what the function returns, which is when the message is shown
Base.print(io::IO, part::LazilyMade) = print(io, part.f(part.arguments...))
