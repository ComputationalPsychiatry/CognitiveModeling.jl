#What both processes of the test of saved fits define, as the script of an analysis does: a cognitive model of one's
#own, functions of one's own that the parameter model keeps, the data, and the full model made from them. A process
#that reads a fit needs the definitions that the process which saved it had, and the same packages loaded
using CognitiveModeling
using CognitiveModeling: Regression
using Random: Xoshiro
using Serialization: serialize, deserialize
using JLD2: jldsave, load
using Turing

include(joinpath(@__DIR__, "checks.jl"))

#A cognitive model of one's own, whose type and methods a saved model refers to: it learns the expected reward with a
#learning rate, and chooses by it
struct LearnerOfSavedFit <: AbstractCognitiveModel end
function CognitiveModeling.initialize_state(
    model::LearnerOfSavedFit, context::InitializationContext
)
    return (; expected_reward=0.5)
end
function CognitiveModeling.timestep_model(model::LearnerOfSavedFit, context::ModelContext)
    V₋₁ = context.previous_state.expected_reward
    Vₜ = V₋₁ + context.parameters.learning_rate * (context.input.reward - V₋₁)
    Pₜ = BernoulliLogit(context.parameters.inverse_temperature * (Vₜ - 0.5))
    return ModelOutput((; choice=Pₜ), (; expected_reward=Vₜ))
end
function CognitiveModeling.attribute_names(model::LearnerOfSavedFit)
    return ModelAttributes(;
        parameters=(:learning_rate, :inverse_temperature),
        states=:expected_reward,
        inputs=:reward,
        outputs=:choice,
    )
end

#A function of one's own with a name, which the regression of the learning rate keeps as its transformation
logistic(outcome) = 1 / (1 + exp(-outcome))

#The data of three participants, with a predictor that differs between them
function table_of_saved_fit()
    return (;
        participant=repeat(["P1", "P2", "P3"]; inner=20),
        age=repeat([-1.0, 0.0, 1.0]; inner=20),
        reward=float.(rand(Xoshiro(1), Bool, 60)),
        choice=rand(Xoshiro(2), Bool, 60),
    )
end

#The full model, whose parameter model has the named function as one transformation, and a function without a name as
#the other
function model_of_saved_fit()
    sessions_info = MultipleSessionsInfo(
        LearnerOfSavedFit(),
        table_of_saved_fit();
        observation_columns=:reward,
        action_columns=:choice,
        session_columns=:participant,
        who_starts=EnvironmentStarts(),
    )
    parameters_model = HierarchicalRegressionParameters((;
        learning_rate=Regression(
            Intercept(Normal(0, 1)),
            ContinuousPredictor(:age, Normal(0, 1));
            transformation=logistic,
        ),
        inverse_temperature=Regression(
            Intercept(Normal(1, 0.5)); transformation=outcome -> exp(outcome)
        ),
    ))
    return full_model(TuringBackend(), sessions_info, parameters_model)
end

#What the analysis reads of the fit: the trajectories of a state, the parameters of the sessions, predicted choices, and
#the parameters of the sessions in more samples, from where the sampler ended. Each is made with a seed, so that
#another process gets the same from the same chain
function results_of_saved_fit(model, chain)
    return (;
        trajectories=sampled_session_trajectories(
            model,
            chain;
            save_cognitive_trajectories=SaveTrajectories(;
                states=:expected_reward, save_initial_timestep=false
            ),
        ),
        parameters=sampled_session_parameters(model, chain),
        predictions=sampled_session_trajectories(
            decondition_sessions(model),
            chain;
            sample_new_variables=true,
            rng=Xoshiro(6),
            save_cognitive_trajectories=SaveTrajectories(;
                outputs=:choice, save_initial_timestep=false
            ),
        ),
    )
end
function parameters_of_resumed_sampling(model, chain)
    resumed = sample(
        Xoshiro(9), model, NUTS(), 20; progress=false, initial_state=only(loadstate(chain))
    )
    return sampled_session_parameters(model, resumed)
end

#The values of the last sample of a chain, to start a sampler from. This reads the chain with FlexiChains.jl's own
#function, where everything else here uses those of Turing.jl and of the package
function last_sample_of(chain)
    return InitFromParams(
        Turing.FlexiChains.parameters_at(chain; iter=first(size(chain)), chain=1)
    )
end

#How each format writes an object to a file and reads it again, and the ending of its files
const FORMATS_OF_SAVED_FIT = (;
    Serialization=(;
        ending="jls",
        write=(file, object) -> serialize(file, object),
        read=file -> deserialize(file),
    ),
    JLD2=(;
        ending="jld2",
        write=(file, object) -> jldsave(file; object),
        read=file -> load(file, "object"),
    ),
)
file_of_saved_fit(folder, name, format) = joinpath(folder, "$name.$(format.ending)")
