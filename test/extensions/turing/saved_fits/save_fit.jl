#The first process of the test of saved fits: fits a full model, reads its results, and saves the chain, the model and
#the results in the folder it is given, in each format
#    julia --project=test/extensions/turing test/extensions/turing/saved_fits/save_fit.jl <folder>
include(joinpath(@__DIR__, "definitions.jl"))
folder = only(ARGS)

#The fit, whose chain keeps the state of the sampler, so that sampling can go on from it
model = model_of_saved_fit()
chain = sample(Xoshiro(4), model, NUTS(), 50; progress=false, save_state=true)

#What the analysis reads of the fit, and the samples that follow when sampling goes on from where it ended
results = results_of_saved_fit(model, chain)
resumed_parameters = parameters_of_resumed_sampling(model, chain)

#Each object in a file of its own in each format, so that an error names the object
saved = (; chain, model, results..., resumed_parameters)
for format in FORMATS_OF_SAVED_FIT, (name, object) in pairs(saved)
    format.write(file_of_saved_fit(folder, name, format), object)
end
