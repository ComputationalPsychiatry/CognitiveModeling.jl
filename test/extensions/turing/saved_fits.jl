#A fit that was saved is read in another Julia process than the one that made it, often days later, and the analysis
#goes on from it. Within one process everything reads back, also what a new process can't read, so two scripts run in
#processes of their own: the first fits a full model and saves the chain, the model and the results, and the second
#defines the same models, reads the files and continues the analysis. The scripts are in the folder saved_fits
@testset "Saved fits" begin
    include(joinpath(@__DIR__, "saved_fits", "checks.jl"))
    folder = mktempdir()

    #The process that fits and saves
    saving = run_script_in_new_process(
        joinpath(@__DIR__, "saved_fits", "save_fit.jl"), folder
    )
    saving.succeeded || println(saving.output)
    @test saving.succeeded

    #The process that reads and continues, which writes whether each of its checks held
    reading = run_script_in_new_process(
        joinpath(@__DIR__, "saved_fits", "read_fit.jl"), folder
    )
    checks_file = joinpath(folder, "checks.jls")
    (reading.succeeded && isfile(checks_file)) || println(reading.output)
    @test reading.succeeded
    checks = isfile(checks_file) ? deserialize(checks_file) : Dict{String,Bool}()
    all(values(checks)) || println(reading.output)

    #With Julia's Serialization, the way that the documentation describes, everything goes on as in the first process
    @testset "Saved with Serialization, $check" for check in CHECKS_OF_A_READ_FIT
        @test get(checks, "Serialization: $check", false)
    end
    @testset "Saved with Serialization, $CHECK_RESUMED_SAMPLING" begin
        @test get(checks, "Serialization: $CHECK_RESUMED_SAMPLING", false)
    end

    #With JLD2.jl, everything is read and the analysis continues, but the state of the sampler is read as another type
    #than it was saved with, which the sampler doesn't take, so sampling can't go on from it. The test is marked broken,
    #so that it shows when a release of JLD2.jl reads the state as it was saved
    @testset "Saved with JLD2, $check" for check in CHECKS_OF_A_READ_FIT
        @test get(checks, "JLD2: $check", false)
    end
    @testset "Saved with JLD2, $CHECK_RESUMED_SAMPLING" begin
        @test_broken get(checks, "JLD2: $CHECK_RESUMED_SAMPLING", false)
    end
end
