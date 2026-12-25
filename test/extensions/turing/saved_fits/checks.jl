#What the test of saved fits checks of a fit that another Julia process reads, in each format, by the names that the
#process which reads it records them under and the suite tests them by
const CHECK_EVERYTHING_IS_READ = "the chain, the model and the results are read"

#The analysis continues with the model made again from the code, as when only the chain was saved, and with the model
#that was read, and the functions of the package give what they gave in the process that saved the fit
const MODELS_OF_A_READ_FIT = (;
    made_again="with the model made again", read="with the model that was read"
)
const RESULTS_OF_A_READ_FIT = (;
    trajectories="the trajectories from the chain are the saved ones",
    parameters="the parameters of the sessions are the saved ones",
    predictions="the predictions with the same seed are the saved ones",
)
const CHECK_TURING_TAKES_WHAT_WAS_READ = "Turing.jl's returned and predict take the model and the chain that were read"
const CHECK_SAMPLING_FROM_LAST_SAMPLE = "sampling starts again from the last sample of the chain"
const CHECKS_OF_A_READ_FIT = (
    CHECK_EVERYTHING_IS_READ,
    (
        "$model, $result" for model in MODELS_OF_A_READ_FIT for
        result in RESULTS_OF_A_READ_FIT
    )...,
    CHECK_TURING_TAKES_WHAT_WAS_READ,
    CHECK_SAMPLING_FROM_LAST_SAMPLE,
)

#From the sampler state that the chain keeps, sampling goes on as it would have in the process that saved it. JLD2.jl
#0.6 writes a type within the state of the NUTS sampler without a part of it, so the state is read as another type,
#which the sampler doesn't take, and this holds with Serialization only
const CHECK_RESUMED_SAMPLING = "sampling resumes from the sampler state in the chain, with the samples that the first process got"
