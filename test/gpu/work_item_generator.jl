### A RANDOM NUMBER GENERATOR FOR ONE WORK ITEM OF A KERNEL ###
#A kernel can't hold Julia's own generators, and the generator that a backend gives each work item can't be seeded so
#that it samples what a generator in Julia samples. This one keeps its state in one element of an array on the device, so
#that a kernel and the same loop in Julia sample the same numbers from the same seeds. It is xorshift64*, and Julia's
#normal numbers are sampled from its bits
struct WorkItemGenerator{Tstates} <: AbstractRNG
    states::Tstates
    index::Int
end

#The next 64 bits, which moves the state on
@inline function next_bits!(rng::WorkItemGenerator)
    state = @inbounds rng.states[rng.index]
    state ⊻= state >> 12
    state ⊻= state << 25
    state ⊻= state >> 27
    @inbounds rng.states[rng.index] = state
    return state * 0x2545F4914F6CDD1D
end

#A number from 0 to 1, whole numbers, and the bits that Julia samples normal numbers from
function Random.rand(
    rng::WorkItemGenerator, ::Random.SamplerTrivial{Random.CloseOpen01{Float64}}
)
    return Float64(next_bits!(rng) >> 11) * 2.0^-53
end
Random.rand(rng::WorkItemGenerator, ::Random.SamplerType{UInt64}) = next_bits!(rng)
Random.rng_native_52(::WorkItemGenerator) = UInt64

#A seed for each of n work items, none of them zero, which the generator would never leave
function generator_seeds(n)
    return UInt64[0x9E3779B97F4A7C15 * UInt64(i) + 0x0123456789ABCDEF for i in 1:n]
end
