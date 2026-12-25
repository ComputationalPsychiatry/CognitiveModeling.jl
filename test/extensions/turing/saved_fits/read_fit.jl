#The second process of the test of saved fits: reads what the first saved in the folder it is given, continues the
#analysis with it, and writes whether each check held to checks.jls in the folder, for the suite to test
#    julia --project=test/extensions/turing test/extensions/turing/saved_fits/read_fit.jl <folder>
include(joinpath(@__DIR__, "definitions.jl"))
folder = only(ARGS)

#Whether each check held, under the format and the name of the check. A check that throws didn't hold, and its error is
#printed, which the suite shows
checks = Dict{String,Bool}()
function record_check!(holds, checks, format_name, check_name)
    checks["$format_name: $check_name"] = try
        holds()
    catch error
        println("$format_name, $check_name: ", sprint(showerror, error))
        false
    end
    return checks
end

for (format_name, format) in pairs(FORMATS_OF_SAVED_FIT)
    read_object(name) = format.read(file_of_saved_fit(folder, name, format))

    #Everything that was saved is read first, and the other checks need it
    record_check!(checks, format_name, CHECK_EVERYTHING_IS_READ) do
        foreach(
            read_object,
            (:chain, :model, :trajectories, :parameters, :predictions, :resumed_parameters),
        )
        return true
    end
    checks["$format_name: $CHECK_EVERYTHING_IS_READ"] || continue
    chain = read_object(:chain)
    saved_results = (;
        trajectories=read_object(:trajectories),
        parameters=read_object(:parameters),
        predictions=read_object(:predictions),
    )

    #The analysis continues with the model made again from the code, as when only the chain was saved, and with the
    #model that was read: the functions of the package give what they gave in the process that saved the fit
    for (which_model, model) in (
        MODELS_OF_A_READ_FIT.made_again => model_of_saved_fit(),
        MODELS_OF_A_READ_FIT.read => read_object(:model),
    )
        results = try
            results_of_saved_fit(model, chain)
        catch error
            println("$format_name, $which_model: ", sprint(showerror, error))
            nothing
        end
        for (result_name, description) in pairs(RESULTS_OF_A_READ_FIT)
            record_check!(checks, format_name, "$which_model, $description") do
                return results !== nothing &&
                       isequal(results[result_name], saved_results[result_name])
            end
        end
    end
    model = read_object(:model)

    #Turing.jl's own functions take what was read
    record_check!(checks, format_name, CHECK_TURING_TAKES_WHAT_WAS_READ) do
        returned_values = returned(model, chain)
        predictions = predict(Xoshiro(5), decondition_sessions(model), chain)
        return size(returned_values) == size(chain) && size(predictions) == size(chain)
    end

    #More samples from the last sample, with a sampler that adapts again
    record_check!(checks, format_name, CHECK_SAMPLING_FROM_LAST_SAMPLE) do
        again = sample(
            Xoshiro(9),
            model,
            NUTS(),
            20;
            progress=false,
            initial_params=last_sample_of(chain),
        )
        return size(again, 1) == 20
    end

    #More samples from where the sampler ended, which are those that the first process got from there
    record_check!(checks, format_name, CHECK_RESUMED_SAMPLING) do
        return isequal(
            parameters_of_resumed_sampling(model, chain), read_object(:resumed_parameters)
        )
    end
end
serialize(joinpath(folder, "checks.jls"), checks)
