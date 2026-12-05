# Ideas

Ideas that may be worth doing later, kept here so they aren't lost. None of them is planned:
the plan is the roadmap in [issue #11](https://github.com/ComputationalPsychiatry/CognitiveModeling.jl/issues/11).

## Split the CI job of Mooncake.jl in reverse mode

The CI job that tests automatic differentiation of Turing.jl models with Mooncake.jl in
reverse mode took 44 to 66 minutes in December 2026, under a limit of 90 minutes. Almost all
of that time goes to Mooncake.jl building its rules for each case. If it keeps growing, the
cases could be split between two jobs.
