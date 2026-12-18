# GPUs

The code that runs a model on a timestep can be compiled for a GPU: inside a kernel written
with [KernelAbstractions.jl](https://github.com/JuliaGPU/KernelAbstractions.jl), which the
packages of the GPUs run, such as CUDA.jl, AMDGPU.jl, Metal.jl and oneAPI.jl, and in a
broadcast over arrays on a GPU. A kernel runs one function for many work items at once,
such as one session for each, which is also how a probabilistic programming language that
runs on GPUs would run the models. Reactant.jl compiles a whole function for a GPU instead,
without kernels: see [Automatic differentiation and Reactant](@ref).

Every commit is tested in `test/gpu`, on the CPU backend of KernelAbstractions.jl. It
compiles a kernel the way the backends of the GPUs do, so that what a GPU can't compile
fails there too, and the tests need no GPU. The suite doesn't run on a GPU yet. It

- simulates every pair of a model and an environment of the tests, from the shared package
  in `test/common`, among them the models with submodels and the selections of models, with
  either starting, in a kernel with one session for each work item, with the distributions
  written by hand and with those of Distributions.jl, and compares each with the same loop
  in Julia;
- computes the log density of the actions of sessions in a kernel, as a fit does, from
  observations and actions in arrays on the device;
- runs sessions with [`simulate_timestep`](@ref) in a kernel, with its checks of the names
  and of the domains of the parameters;
- broadcasts `simulate_timestep` over sessions on the arrays of JLArrays.jl, which are the
  type of a GPU's arrays on the CPU.

The models of the Turing.jl extension aren't tested in kernels. The CPU backend that
compiles a kernel as a GPU's does came with KernelAbstractions.jl 0.10, which can't be
installed together with Turing.jl 0.49, so whether a Turing.jl model compiles for a GPU is
not known.

## What a kernel needs

- **A loop of its own over the timesteps.** [`simulate_session`](@ref) saves in vectors
  that grow, which a kernel can't hold. A kernel calls `simulate_timestep` on each
  timestep, with the state and the output that the timestep before returned, and keeps what
  it needs in arrays on the device.
- **Plain data.** What a kernel is given, and what the models make in it, is plain data:
  numbers, tuples and `NamedTuple`s of them, and static arrays, such as those of
  StaticArrays.jl. A `Vector` can't be made in a kernel, and a `Symbol` can't be given to
  one, so a parameter that is a vector is given as a static vector.
- **Types that are known when it is compiled.** An output that is there on some timesteps
  only is [`NoValue`](@ref) on the others, which changes the types of the values in the loop
  over the timesteps. A kernel runs a simulation where one of the two models leaves outputs
  out with one flag, the `no_output` of its [`ModelOutput`](@ref): one `Bool` for every
  output, or one for a single output. With more flags, the types are more than the compiler
  follows.
- **No warnings.** `simulate_timestep` warns when the parameters turn invalid, which a
  kernel can't do. For a model whose parameters can turn invalid, write
  `warn_on_invalid_parameters = false` out in the call, which leaves the warning out of
  the kernel. The returned flag still says whether they are valid.
- **A random number generator of the device.** `Random.default_rng()` inside a kernel is
  the generator that the backend gives each work item.
- **Numbers of a type that the GPU has.** A GPU without `Float64`, such as those of Apple,
  runs a model whose numbers all have the type of its parameters, so without `Float64`
  literals such as `0.5`.

An error inside a kernel, such as that of a parameter outside its domain, stops the kernel
with the error of the backend, which doesn't have the message.

## Known limits

The tests of these are marked broken in `test/gpu`, so that the suite passes while the
limit is there, and a change that lifts it shows up as an unexpected pass. The tests of a
limit that depends on the system are skipped. Last checked with Julia
1.13.4 and KernelAbstractions 0.10.9.

| What | In a kernel |
|---|---|
| A parameter that is a `Symbol` | can't be given to a kernel, which takes plain data |
| A [`FixedObservationsEnvironment`](@ref) | can't be given to a kernel, since its observations are vectors |
| A model with vectors among its states and outputs, which makes a `Vector` on every timestep | doesn't compile, also with the multivariate normal distribution of Distributions.jl |
| A state that is a `Vector` which the model changes in place | only runs when the compiler can do without the `Vector`, which depends on the system and on who starts, so it isn't tested either way |
| A model that leaves outputs out with a `no_output` flag for each of several, and both models leaving outputs out | doesn't compile, since the types of a timestep's values change while the simulation runs, in more ways than the compiler follows. One flag in one of the models runs |
