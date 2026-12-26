### SCRIPTS RUN IN A JULIA PROCESS OF THEIR OWN ###
#Within one Julia process, anything that was saved reads back, also what a new process can't read, such as a function
#that only the first process defined. So what a suite tests of saved files, it tests with scripts that run in processes
#of their own: one that saves, and one that reads what the first saved
"""
    run_script_in_new_process(script, arguments...)

Run `script`, the path of a Julia script, with `arguments` in a new Julia process, which has
the flags of the process that calls it, as `Base.julia_cmd` gives them, such as its bounds
checks and its coverage, and its active environment. Return a `NamedTuple` with `succeeded`,
whether the process ended without an error, and `output`, what it printed with its errors,
as text. Used by the tests of saved fits of each inference backend.
"""
function run_script_in_new_process(script::AbstractString, arguments::AbstractString...)
    #The new process has the environment of this one, and its flags
    project = dirname(Base.active_project())
    command = `$(Base.julia_cmd()) --startup-file=no --color=no --project=$project $script $arguments`

    #What it prints and its errors go to one file, in the order they were written
    output_file = tempname()
    process = open(output_file, "w") do io
        return run(pipeline(ignorestatus(command); stdout=io, stderr=io))
    end
    return (; succeeded=success(process), output=read(output_file, String))
end
