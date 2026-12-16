# Trimming

A simulation can be compiled into an executable with `juliac`, of
[JuliaC.jl](https://github.com/JuliaLang/JuliaC.jl), and trimmed: with `--trim=safe`, the
executable holds only the code that its entry point can reach, which keeps it small. Every
call in that code must then be resolved when the executable is built, since a method that
is only chosen when the code runs may not be in it. The build fails on a call that isn't,
with an error of its verifier. Trimming is experimental in Julia, and what the verifier
accepts changes between the versions of Julia.

Every commit is tested in trimmed executables, by a suite of its own in `test/trimming`,
which builds them with JuliaC.jl. Since trimming is experimental, the suite runs on GitHub
in a workflow of its own, which doesn't block a merge when it fails. One executable holds
everything that
can be trimmed, and each number that it gives is compared with the number that the same
code gives in Julia:

- the simulation cases that the test suites share, in
  `test/common/src/simulation_cases.jl`, with the distributions that are written by hand,
  which sample from a seeded `Xoshiro`: each model of the tests simulated with its
  environment by [`simulate_session`](@ref), with either starting, among them models with
  submodels, with domains, with a stopping criterion and with parameters that turn
  invalid, the baseline model with each setting of a simulation, such as timestep sizes, a
  selection of what is saved and an environment of fixed observations, selections of two
  models, per session and per timestep, and models simulated on single observations with
  [`simulate_timestep`](@ref);
- the Rescorla-Wagner model of the docstrings, whose choice is a `BernoulliLogit` of
  Distributions.jl, simulated with `simulate_timestep` and with `simulate_session`;
- the log likelihood of given choices of that model, added up by hand with
  [`CognitiveModeling.initialize_state`](@ref), [`CognitiveModeling.timestep_model`](@ref)
  and `logpdf`, as the model of an inference backend adds it up.

Fitting with an inference backend, such as Turing.jl, hasn't been tried in a trimmed
executable.

## What can't be trimmed

The suite builds each of these into an executable of its own, in `runtests.jl` of
`test/trimming`, whose test is marked broken, so that the suite passes while the reason
holds, and a fix shows up as an unexpected pass.

| What | Why | Instead |
|---|---|---|
| An [`InstantiatedModel`](@ref), with [`simulate_session!`](@ref), [`simulate_timestep!`](@ref) and [`reset!`](@ref) | it keeps its state, its previous output and its trajectories in fields without a type, so that it can hold any model, and the calls with what is read from them are chosen when the code runs | `simulate_session` and `simulate_timestep`, which take and return the state |
| A simulation that saves outputs which a model leaves out on some timesteps, with `no_output` in its [`ModelOutput`](@ref) | the vectors of what is saved change their type at the first timestep where an output is left out, so the compiler doesn't know the types of what the loop over the timesteps carries | a [`SaveTrajectories`](@ref) without the outputs that are left out, or a model that gives every output on every timestep |
| A model that leaves outputs out with a `no_output` flag for each of several, both models leaving outputs out, and a [`FixedObservationsEnvironment`](@ref) whose observations aren't always given | the values have different types from one timestep to the next, in more ways than the compiler follows | one flag in one of the models, or a model that gives every output on every timestep |
| A model with a submodel that has a submodel of its own | the function that completes the initial state calls itself for the submodels of a submodel, and the compiler doesn't follow it to the end | submodels without submodels of their own |
| `deepcopy` in a model's method of [`CognitiveModeling.prepare_state_for_saving`](@ref) | `deepcopy` copies an object through calls that are chosen when the code runs | `copy`, or a new object with the values |
| A [`ModelSelection`](@ref) that is made within the code that the executable runs | its constructor puts names that it reads from its models in its type, looks up which methods its models have, and can warn, each with calls that are chosen when the code runs | a selection that is made at the top level of the program, as a constant, which `juliac` runs while it builds |

A state that starts as [`NoInitialValue`](@ref), and has a type of its own from the first
timestep on, can be trimmed.

## Errors in a trimmed executable

An error that isn't caught in a trimmed executable is printed by Julia's runtime, without
the code that writes its message. The errors of the checks that run with a model keep the
parts of their message and make the sentence when the error is shown, so in a trimmed
executable such an error prints those parts, with the values among them, and not the
sentence.

## Writing a model that can be trimmed

- Keep the type of each output and each state from one timestep to the next. Give every
  output on every timestep, or leave them out together, with one `Bool` as the `no_output`
  of the [`ModelOutput`](@ref), and don't save them.
- Simulate with `simulate_session` and `simulate_timestep`.
- Make a `ModelSelection` at the top level of the program, as a constant.
- Copy a state that is changed in place with `copy`, not with `deepcopy`.
- Write the program as JuliaC.jl describes: with an entry point, `@main`, which prints to
  `Core.stdout`.

## Running the suite

The suite needs a C compiler, which `juliac` links the executables with:

```bash
julia --project=test/trimming -e 'using Pkg; Pkg.instantiate()'
julia --project=test/trimming test/trimming/runtests.jl
```

It prints each reason above with the first error that the verifier gives for it. When the
executable of what can be trimmed isn't built, it prints the first errors of the verifier,
each with the place in the package or the tests that the call is reached from, and the run
that leads to it.
