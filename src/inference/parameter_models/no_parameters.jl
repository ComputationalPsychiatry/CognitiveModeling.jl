### NO PARAMETERS ###

"""
    NoParameters()

The parameter model of a full model which gives no parameters, so that each parameter takes
the value the model gives it in [`default_parameters`](@ref).
"""
struct NoParameters <: AbstractParametersModel end

#It gives no parameters, and estimates nothing
parameter_names(::NoParameters) = ()
estimates_parameters(::NoParameters) = false
supports_other_tables(::NoParameters) = true
