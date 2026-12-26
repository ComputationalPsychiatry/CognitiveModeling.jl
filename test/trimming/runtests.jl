using CognitiveModeling
using Test
using JuliaC: ImageRecipe, LinkRecipe, compile_products, link_products

#The code that the suites share, the package in test/common: the models of the tests and the simulation cases
using CommonTestFunctionality

#The runs beside the shared simulation cases, which every entry file includes too
const EXTRA_RUNS_FILE = joinpath(@__DIR__, "extra_runs.jl")
include(EXTRA_RUNS_FILE)

### WHAT AN EXECUTABLE HOLDS ###
#The suite builds executables with juliac, trimmed with --trim=safe: the code that the entry point can't reach is left
#out, and the build fails when a call can't be resolved before the code runs. Each executable is built from an entry
#file that the suite writes, which holds runs. A run is a simulation, or another use of the package, that gives one
#number: it has a name, the lines that define it at the top level of the entry file, which juliac runs while it builds,
#the call that gives its number within the entry point, and a function that gives the same number here

#The shared simulation cases, with the distributions written by hand, which sample from a generator that is seeded on
#every run. The cases with the means of the distributions go through the same code, and are trimmed or not as these
#are, so they are left out. Those of selections with a model that has a stopping criterion and no method of
#invalid_timestep warn of it when they are made
function cases_with(distributions)
    return @test_logs (:warn, r"no method of CognitiveModeling.invalid_timestep") match_mode =
        :any simulation_cases(distributions)
end
const SIMULATION_CASES = cases_with(ByHand())

#The run of a shared simulation case: the sum of every number that it saved. The entry file makes the cases at its top
#level, as here, and keeps the function and the point of each under names of their own, whose types the compiler knows
function run_of_case(index, case)
    run = case.run
    x = Vector{Float64}(case.x)
    return (;
        name=case.name,
        definitions="""
        const RUN_$index = SIMULATION_CASES[$index].run
        const X_$index = Vector{Float64}(SIMULATION_CASES[$index].x)
        """,
        call="sum_of_reals(RUN_$index(X_$index))",
        number=() -> sum_of_reals(run(x)),
    )
end

#The run of a function without arguments of extra_runs.jl
run_of_function(name, f) = (; name, definitions="", call="$(nameof(f))()", number=f)

const RUNS = [
    [run_of_case(index, case) for (index, case) in enumerate(SIMULATION_CASES)]
    run_of_function(
        "The Rescorla-Wagner model of the docstrings, with Distributions.jl, on single rewards",
        rescorla_wagner_on_single_rewards,
    )
    run_of_function(
        "The Rescorla-Wagner model of the docstrings, with Distributions.jl, in a session",
        rescorla_wagner_in_a_session,
    )
    run_of_function(
        "The log likelihood of the Rescorla-Wagner model of the docstrings, added up by hand",
        rescorla_wagner_log_likelihood,
    )
    run_of_function("A ModelSelection made within the run", selection_made_within_the_run)
]

### KNOWN FAILURES ###
#A name of a shared case in both orders of who starts
function in_both_orders(names...)
    return [
        "$name, $starts" for name in names for
        starts in ("environment starts", "agent starts")
    ]
end

# What can't be trimmed, by its reason, with the runs that it stops. An executable is built or not as a whole, so the
# runs of each reason are built into an executable of their own, whose test is marked broken: the suite passes while
# the reason holds, and when the executable builds, the unexpected pass says so, and the runs belong with the others.
# The documentation page on trimming lists the same reasons, so update both together.
const KNOWN_FAILURES = [
    (;
        name="An InstantiatedModel",
        reason="An InstantiatedModel keeps its state, its previous output and its trajectories in fields without a type, so that it can hold any model. What is read from them is only known when the code runs, so the calls with them can't be resolved when the executable is built. simulate_session and simulate_timestep are their counterparts with known types",
        runs=[
            in_both_orders(
                "An agent and an environment",
                "An agent and an environment saving the states only",
                "An agent and an environment simulated twice",
                "An agent and an environment reset before the second simulation",
                "An agent which changes its state in place and an environment",
                "An agent which saves its state with deepcopy and an environment",
                "An agent with submodels and an environment",
                "EveryFeature as an agent with an environment",
                "EveryFeatureWithoutSampling as an agent with an environment",
            )
            "An agent with submodels on single observations"
            "An agent on single observations, with its trajectories"
            "An agent on single observations, without its trajectories"
            "An agent with domains on single observations"
        ],
    ),
    (;
        name="Values that change type between timesteps",
        reason="A model that gives NoValue in place of a distribution on some timesteps, or that leaves its outputs out with a no_output flag for each of several, gives values of different types from one timestep to the next, in more ways than the compiler follows. A simulation that saves outputs that are left out on some timesteps, also with one flag for every output, makes the vectors of what it saves of another type once one is left out. The compiler then doesn't know the types of what the loop over the timesteps carries, and the calls with them are decided when the code runs. A simulation of models that leave every output out together, with one flag, and that saves no outputs, can be trimmed",
        runs=in_both_orders(
            "OutputNotEveryTimestep",
            "LeavesOutputsOut, one flag",
            "LeavesOutputsOut, separate flags",
            "Baseline with LeavesOutputsOutEnvironment",
            "Baseline with OutputNotEveryTimestepEnvironment",
            "Baseline with OutputNotEveryTimestepEnvironment saving the states only",
            "Baseline with fixed observations that aren't always given",
            "EveryFeature",
            "EveryFeature saving the states only",
            "EveryFeature continuing from a given state and action",
            "EveryFeatureWithoutSampling",
            "EveryFeatureWithoutSampling saving the states only",
            "EveryFeatureWithoutSampling continuing from a given state and action",
        ),
    ),
    (;
        name="A submodel within a submodel",
        reason="The initial state of a model with submodels is completed by a function that calls itself for the submodels of a submodel. The compiler doesn't follow it to the end, so the call for the inner submodel is decided when the code runs",
        runs=in_both_orders("WithNestedSubmodels"),
    ),
    (;
        name="A state saved with deepcopy",
        reason="A model whose prepare_state_for_saving copies its state with deepcopy: deepcopy copies a vector through a call that is decided when the code runs. A model can copy its state with copy, or build a new one",
        runs=in_both_orders("StateChangedInPlaceSavedWithDeepcopy"),
    ),
    (;
        name="A ModelSelection made within the run",
        reason="The constructor of a ModelSelection puts names that it reads from its models in its type, looks up which of its models have methods of their own of stopping_criterion and invalid_timestep, and can warn, each with calls that are decided when the code runs. A selection that is made at the top level of the entry file, which juliac runs while it builds, is trimmed, as the shared cases of selections are",
        runs=["A ModelSelection made within the run"],
    ),
]

#The runs with the given names, in the order of RUNS, and whether a run is stopped by a known failure
runs_named(names) = filter(run -> run.name in names, RUNS)
is_known_failure(run) = any(failure -> run.name in failure.runs, KNOWN_FAILURES)

### BUILDING AN EXECUTABLE ###
#Writes the entry file of an executable of the runs: what every run needs and the definitions of each at the top
#level, and an entry point that prints the number of each run on a line of its own. Returns the line of the call of
#the first run, after which the calls of the others follow in order
function write_entry_file(file, runs)
    lines = String[
        "using CognitiveModeling",
        "using CommonTestFunctionality",
        "include($(repr(EXTRA_RUNS_FILE)))",
        "const SIMULATION_CASES = simulation_cases(ByHand())",
    ]
    for run in runs
        append!(lines, split(run.definitions, '\n'; keepempty=false))
    end
    push!(lines, "function (@main)(ARGS)")
    line_of_first_call = length(lines) + 1
    for run in runs
        push!(lines, "    println(Core.stdout, $(run.call))")
    end
    append!(lines, ["    return 0", "end"])
    write(file, join(lines, '\n'), '\n')
    return line_of_first_call
end

#Builds the runs into an executable in a temporary folder, with the environment of this suite, and returns whether it
#was built, the executable, how long the build took, what juliac printed, which holds the errors of the verifier when
#the build failed, and the entry file with the line of the call of its first run, by which an error is traced to a run
function build_executable(runs)
    folder = mktempdir()
    entry_file = joinpath(folder, "entry_point.jl")
    line_of_first_call = write_entry_file(entry_file, runs)
    executable = joinpath(folder, "trimmed")
    log_file = joinpath(folder, "build.log")
    image = ImageRecipe(;
        output_type="--output-exe",
        file=entry_file,
        project=@__DIR__,
        trim_mode="safe",
        quiet=true,
    )
    start = time()
    built = open(log_file, "w") do log
        redirect_stdio(; stdout=log, stderr=log) do
            try
                compile_products(image)
                link_products(LinkRecipe(; image_recipe=image, outname=executable))
                true
            catch error
                #What juliac printed when a step failed is in the log already, and its own error goes after it
                showerror(log, error)
                false
            end
        end
    end
    return (;
        built,
        executable,
        seconds=round(Int, time() - start),
        log=read(log_file, String),
        entry_file,
        line_of_first_call,
    )
end

### READING THE ERRORS OF THE VERIFIER ###
#The errors that the verifier of the trimming printed, each with the statement whose call it couldn't resolve, the
#innermost place in the package or its tests that the call is reached from, and the run whose call in the entry point
#leads to it, when its line is among the frames
function verifier_errors(build, runs)
    repository = normpath(joinpath(@__DIR__, "..", ".."))
    errors = @NamedTuple{statement::String, place::String, run::String}[]
    for block in split(build.log, r"^Error #\d+: "m)[2:end]
        statement = first(split(block, '\n'))
        #A path within the home folder is printed from ~
        frames = [
            (path=expanduser(frame[1]), line=parse(Int, frame[2])) for
            frame in eachmatch(r"^\s+@ \S+ (\S+):(\d+)"m, block)
        ]
        in_repository = findfirst(frame -> startswith(frame.path, repository), frames)
        place = if in_repository === nothing
            ""
        else
            frame = frames[in_repository]
            "$(relpath(frame.path, repository)):$(frame.line)"
        end
        in_entry_point = findfirst(frame -> frame.path == build.entry_file, frames)
        run = if in_entry_point === nothing
            ""
        else
            index = frames[in_entry_point].line - build.line_of_first_call + 1
            index in eachindex(runs) ? runs[index].name : ""
        end
        push!(errors, (; statement, place, run))
    end
    return errors
end

#Prints why a build failed: how many errors the verifier found, and some of them, or the end of what juliac printed
#when the verifier found none. One call that can't be resolved leaves the calls with its result unresolved too, up to
#the entry point, so the errors that are reached from the package come first, then those from its tests, which are
#where the others start
function print_build_failure(build, runs; most=5)
    errors = verifier_errors(build, runs)
    if isempty(errors)
        println(
            "  juliac failed without an error of the verifier. The end of what it printed:"
        )
        foreach(
            line -> println("    ", line), last(split(build.log, '\n'; keepempty=false), 20)
        )
        return nothing
    end
    println("  The verifier of the trimming found ", length(errors), " errors, among them:")
    sort!(
        errors;
        by=error -> if startswith(error.place, "src") || startswith(error.place, "ext")
            1
        elseif !isempty(error.place)
            2
        else
            3
        end,
    )
    for error in first(errors, most)
        println("    ", first(error.statement, 150))
        isempty(error.place) || println("      reached from ", error.place)
        isempty(error.run) || println("      in the run \"", error.run, "\"")
    end
    return nothing
end

#The numbers that an executable printed, one for each of its runs, or nothing when it failed as it ran, after
#printing the end of what it wrote about that
function numbers_printed_by(executable)
    output = IOBuffer()
    errors = IOBuffer()
    process = run(pipeline(ignorestatus(`$executable`); stdout=output, stderr=errors))
    if !success(process)
        println("  The executable failed as it ran. The end of what it printed:")
        foreach(
            line -> println("    ", line),
            last(split(String(take!(errors)), '\n'; keepempty=false), 10),
        )
        return nothing
    end
    return [
        parse(Float64, line) for line in split(String(take!(output)), '\n'; keepempty=false)
    ]
end

@testset "Trimming" begin
    @testset "Every known failure names runs that exist, and no run has two" begin
        for failure in KNOWN_FAILURES
            @test all(name -> any(run -> run.name == name, RUNS), failure.runs)
        end
        @test allunique(reduce(vcat, [failure.runs for failure in KNOWN_FAILURES]))
    end

    #Every run that no known failure stops, in one executable
    trimmable = filter(!is_known_failure, RUNS)
    @testset "What can be trimmed is built into one executable, which gives the numbers that Julia gives" begin
        build = build_executable(trimmable)
        println(
            "The executable of the ",
            length(trimmable),
            " runs that can be trimmed: ",
            build.built ? "built" : "not built",
            " in ",
            build.seconds,
            " s.",
        )
        @test build.built
        if build.built
            numbers = numbers_printed_by(build.executable)
            @test numbers !== nothing && length(numbers) == length(trimmable)
            if numbers !== nothing && length(numbers) == length(trimmable)
                @testset "$(run.name)" for (index, run) in enumerate(trimmable)
                    @test numbers[index] ≈ run.number()
                end
            end
        else
            print_build_failure(build, trimmable)
        end
    end

    #The runs of each known failure, in an executable of their own, which isn't built until the reason is gone
    @testset "Known failure: $(failure.name)" for failure in KNOWN_FAILURES
        runs = runs_named(failure.runs)
        build = build_executable(runs)
        @test_broken build.built
        println(
            "Known failure: ",
            failure.name,
            " (",
            length(runs),
            length(runs) == 1 ? " run, " : " runs, ",
            build.built ? "built" : "not built",
            " in ",
            build.seconds,
            " s). ",
            failure.reason,
            ".",
        )
        build.built || print_build_failure(build, runs; most=1)
    end
end
