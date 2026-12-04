# Ideas

Ideas that may be worth doing later, kept here so they aren't lost. None of them is planned:
the plan is the roadmap in [issue #11](https://github.com/ComputationalPsychiatry/CognitiveModeling.jl/issues/11).

## Skip the update of a model that a selection has ruled out

A `ModelSelection` keeps running a model whose parameters have turned invalid, from the last
state in which they were valid, and gives what it returns a weight of zero, so that the
outputs of the selection keep their types. A function such as
`timestep_model_while_invalid(model, context)`, which calls `timestep_model` by default, would
let a model whose update is costly, such as a hierarchical Gaussian filter, skip that update
while it is ruled out.

- Both methods of a model must return the same types, and a model that samples within its
  timesteps must sample the same variables in both.
- A model that samples within its timesteps would need a version of the function for
  Turing.jl too.
- A compiled tape of ReverseDiff.jl follows the branch it was recorded on, but compiled tapes
  are only safe with simple models anyway.

## Split the CI job of Mooncake.jl in reverse mode

The CI job that tests automatic differentiation of Turing.jl models with Mooncake.jl in
reverse mode took 44 to 66 minutes in December 2026, under a limit of 90 minutes. Almost all
of that time goes to Mooncake.jl building its rules for each case. If it keeps growing, the
cases could be split between two jobs.
