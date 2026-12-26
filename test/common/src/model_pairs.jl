### EACH COGNITIVE MODEL WITH THE ENVIRONMENT IT RUNS WITH ###
#The pairs that the models' own tests simulate, and that the test cases are made from, with every kind of
#distributions, and helpers to simulate them and to read what each model received

#Each cognitive model with the environment it runs with, as functions of a kind of distributions, and their parameters
const MODEL_PAIRS = [
    (;
        name="Baseline",
        model=Baseline,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithoutParameters",
        model=WithoutParameters,
        environment=WithoutParametersEnvironment,
        cognitive_parameters=(;),
        environment_parameters=(;),
    ),
    (;
        name="WithoutStates",
        model=WithoutStates,
        environment=WithoutStatesEnvironment,
        cognitive_parameters=(; inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithoutInputs",
        model=WithoutInputs,
        environment=_ -> WithoutOutputsEnvironment(),
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(;),
    ),
    (;
        name="WithoutOutputs",
        model=_ -> WithoutOutputs(),
        environment=WithoutInputsEnvironment,
        cognitive_parameters=(; learning_rate=0.3),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="ManyAttributes",
        model=ManyAttributes,
        environment=ManyAttributesEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0, noise=0.2),
        environment_parameters=(; reward_probability=0.8, noise=0.2, bonus_size=0.5),
    ),
    (;
        name="VectorAttributes",
        model=VectorAttributes,
        environment=VectorAttributesEnvironment,
        cognitive_parameters=(; learning_rates=[0.2, 0.3, 0.4], noise=0.2),
        environment_parameters=(; payoffs=[0.4, 0.6, 0.8], noise=0.1),
    ),
    (;
        name="NamedTupleAttributes",
        model=NamedTupleAttributes,
        environment=NamedTupleAttributesEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0, rate=2.0),
        environment_parameters=(; reward_probability=0.8, cue_mean=0.6, cue_noise=0.1),
    ),
    (;
        name="ContinuousOutput",
        model=ContinuousOutput,
        environment=ContinuousInputEnvironment,
        cognitive_parameters=(; learning_rate=0.3, noise=0.2),
        environment_parameters=(; reward_scale=0.8, reward_noise=0.2),
    ),
    (;
        name="SymbolOutput",
        model=SymbolOutput,
        environment=SymbolInputEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithSymbolParameter, learning",
        model=WithSymbolParameter,
        environment=BaselineEnvironment,
        cognitive_parameters=(;
            learning_rate=0.3, inverse_temperature=2.0, strategy=:learning
        ),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithSymbolParameter, guessing",
        model=WithSymbolParameter,
        environment=BaselineEnvironment,
        cognitive_parameters=(;
            learning_rate=0.3, inverse_temperature=2.0, strategy=:guessing
        ),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithDiscreteParameter, learning",
        model=WithDiscreteParameter,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0, learns=true),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithDiscreteParameter, not learning",
        model=WithDiscreteParameter,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0, learns=false),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithDefaultParameters",
        model=WithDefaultParameters,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithDomains",
        model=WithDomains,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithStoppingCriterion",
        model=WithStoppingCriterion,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.95),
    ),
    (;
        name="DependsOnPreviousOutput",
        model=DependsOnPreviousOutput,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0, stickiness=1.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="UsesTimestepSize",
        model=UsesTimestepSize,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
        keywords=(; timestep_sizes=collect(range(0.5, 1.5; length=10))),
    ),
    (;
        name="InitialStateFromParameter",
        model=InitialStateFromParameter,
        environment=BaselineEnvironment,
        cognitive_parameters=(;
            learning_rate=0.3, inverse_temperature=2.0, initial_value=0.2
        ),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="SampledInitialState",
        model=SampledInitialState,
        environment=BaselineEnvironment,
        cognitive_parameters=(;
            learning_rate=0.3, inverse_temperature=2.0, initial_value=0.2, initial_noise=0.1
        ),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="SamplingWithinTimestep",
        model=SamplingWithinTimestep,
        environment=BaselineEnvironment,
        cognitive_parameters=(;
            learning_rate=0.3, inverse_temperature=2.0, update_noise=0.1
        ),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="OutputNotEveryTimestep",
        model=OutputNotEveryTimestep,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="LeavesOutputsOut, one flag",
        model=distributions -> LeavesOutputsOut(Baseline(distributions), 2),
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="LeavesOutputsOut, separate flags",
        model=distributions ->
            LeavesOutputsOut(ManyAttributes(distributions), (; choice=2, confidence=3)),
        environment=distributions -> LeavesOutputsOutEnvironment(
            ManyAttributesEnvironment(distributions), (; bonus=3)
        ),
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0, noise=0.2),
        environment_parameters=(; reward_probability=0.8, noise=0.2, bonus_size=0.5),
    ),
    (;
        name="WithInvalidParameters",
        model=WithInvalidParameters,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="StateChangedInPlace",
        model=StateChangedInPlace,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="StateChangedInPlaceSavedWithDeepcopy",
        model=StateChangedInPlaceSavedWithDeepcopy,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="StateChangesType",
        model=StateChangesType,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="StateWithoutInitialValue",
        model=StateWithoutInitialValue,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithSubmodels",
        model=WithSubmodels,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithSubmodels, with prefixes",
        model=distributions -> WithSubmodels(distributions; prefixes=true),
        environment=BaselineEnvironment,
        cognitive_parameters=(;
            perception__learning_rate=0.3, response__inverse_temperature=2.0
        ),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithNestedSubmodels",
        model=WithNestedSubmodels,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="WithSubmodelChangedInPlace",
        model=WithSubmodelChangedInPlace,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="MethodsFromSupertype",
        model=MethodsFromSupertype,
        environment=BaselineEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="Baseline with WithoutStatesEnvironment",
        model=Baseline,
        environment=WithoutStatesEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="Baseline with WithSubmodelsEnvironment",
        model=Baseline,
        environment=WithSubmodelsEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="Baseline with OutputNotEveryTimestepEnvironment",
        model=Baseline,
        environment=OutputNotEveryTimestepEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="Baseline with LeavesOutputsOutEnvironment",
        model=Baseline,
        environment=distributions ->
            LeavesOutputsOutEnvironment(BaselineEnvironment(distributions), 2),
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="Baseline with fixed observations, some missing",
        model=Baseline,
        environment=environment_with_missing_rewards,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(;),
        keywords=(; action_map=NameMap()),
    ),
    (;
        name="VectorAttributes with fixed observations",
        model=VectorAttributes,
        environment=environment_with_fixed_reward_vectors,
        cognitive_parameters=(; learning_rates=[0.2, 0.3, 0.4], noise=0.2),
        environment_parameters=(;),
        keywords=(; action_map=NameMap()),
    ),
    (;
        name="VectorAttributes with fixed observations, some missing",
        model=VectorAttributes,
        environment=environment_with_missing_reward_vectors,
        cognitive_parameters=(; learning_rates=[0.2, 0.3, 0.4], noise=0.2),
        environment_parameters=(;),
        keywords=(; action_map=NameMap()),
    ),
    (;
        name="NamedTupleAttributes with fixed observations",
        model=NamedTupleAttributes,
        environment=environment_with_fixed_feedback,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0, rate=2.0),
        environment_parameters=(;),
        keywords=(; action_map=NameMap()),
    ),
    (;
        name="Baseline with WithStoppingCriterionEnvironment",
        model=Baseline,
        environment=WithStoppingCriterionEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8, last_timestep=6),
    ),
    (;
        name="Baseline with NoOutputBeforeFirstInputEnvironment",
        model=Baseline,
        environment=NoOutputBeforeFirstInputEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
    ),
    (;
        name="Baseline with SamplingWithinTimestepEnvironment",
        model=Baseline,
        environment=SamplingWithinTimestepEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; drift_noise=0.1, reward_noise=0.2),
    ),
    (;
        name="Baseline with OtherNamesEnvironment",
        model=Baseline,
        environment=OtherNamesEnvironment,
        cognitive_parameters=(; learning_rate=0.3, inverse_temperature=2.0),
        environment_parameters=(; reward_probability=0.8),
        keywords=(;
            observation_map=NameMap(:payoff => :reward),
            action_map=NameMap(:choice => :lever),
        ),
    ),
    (;
        name="EveryFeature",
        model=EveryFeature,
        environment=EveryFeatureEnvironment,
        cognitive_parameters=(;
            learning_rate=0.3,
            stickiness=1.0,
            initial_value=0.4,
            learning_rates=[0.2, 0.3, 0.4],
            rating_noise=0.2,
            initial_noise=0.1,
            update_noise=0.05,
            rate=2.0,
        ),
        environment_parameters=(;
            reward_probability=0.7,
            payoffs=[0.4, 0.6, 0.8],
            noise=0.2,
            cue_mean=0.5,
            drift_noise=0.05,
        ),
        keywords=(;
            timestep_sizes=collect(range(0.5, 1.5; length=10)),
            action_map=NameMap(:choice => :choice, :rating => :rating, :option => :option),
        ),
    ),
    (;
        name="EveryFeatureWithoutSampling",
        model=EveryFeatureWithoutSampling,
        environment=EveryFeatureEnvironment,
        cognitive_parameters=(;
            learning_rate=0.3,
            stickiness=1.0,
            initial_value=0.4,
            learning_rates=[0.2, 0.3, 0.4],
            rating_noise=0.2,
        ),
        environment_parameters=(;
            reward_probability=0.7,
            payoffs=[0.4, 0.6, 0.8],
            noise=0.2,
            cue_mean=0.5,
            drift_noise=0.05,
        ),
        keywords=(; timestep_sizes=collect(range(0.5, 1.5; length=10))),
    ),
]

#The pair of a name
pair_named(name) = only(filter(pair -> pair.name == name, MODEL_PAIRS))

#Selections of the baseline and the model without states, each with the baseline's environment, in every form, and
#selections of two models with more than one output each. They are beside the pairs above, which every suite goes
#through, since a simulated selection samples its model, so that its log likelihood isn't that of the distributions it
#gave. The inference cases of full models use them
function selection_of_two_models(distributions, markers...)
    return ModelSelection(
        (; learner=Baseline(distributions), reactive=WithoutStates(distributions)),
        markers...,
    )
end
const PARAMETERS_OF_SELECTION_OF_TWO_MODELS = (;
    selection_probabilities=[0.7, 0.3],
    learner__learning_rate=0.3,
    learner__inverse_temperature=2.0,
    reactive__inverse_temperature=1.5,
)
const SELECTION_PAIR = (;
    name="ModelSelection",
    model=distributions -> selection_of_two_models(distributions),
    environment=BaselineEnvironment,
    cognitive_parameters=PARAMETERS_OF_SELECTION_OF_TWO_MODELS,
    environment_parameters=(; reward_probability=0.8),
)
const SAMPLED_SELECTION_PAIR = (;
    name="ModelSelection with SampledFitting",
    model=distributions -> selection_of_two_models(distributions, SampledFitting()),
    environment=BaselineEnvironment,
    cognitive_parameters=PARAMETERS_OF_SELECTION_OF_TWO_MODELS,
    environment_parameters=(; reward_probability=0.8),
)
const SELECTION_PER_TIMESTEP_PAIR = (;
    name="ModelSelection per timestep",
    model=distributions -> selection_of_two_models(distributions, SelectedPerTimestep()),
    environment=BaselineEnvironment,
    cognitive_parameters=PARAMETERS_OF_SELECTION_OF_TWO_MODELS,
    environment_parameters=(; reward_probability=0.8),
)
const SAMPLED_SELECTION_PER_TIMESTEP_PAIR = (;
    name="ModelSelection per timestep with SampledFitting",
    model=distributions ->
        selection_of_two_models(distributions, SelectedPerTimestep(), SampledFitting()),
    environment=BaselineEnvironment,
    cognitive_parameters=PARAMETERS_OF_SELECTION_OF_TWO_MODELS,
    environment_parameters=(; reward_probability=0.8),
)

#Selections of two models with more than one output each, the model with three of each attribute, with that model's
#environment: one which learns slowly and responds with little noise, and one which learns fast and responds with more.
#The outputs of each of their timesteps are from the same model, so they are scored together
function selection_with_several_outputs(distributions, markers...)
    return ModelSelection(
        (; careful=ManyAttributes(distributions), hasty=ManyAttributes(distributions)),
        markers...,
    )
end
const PARAMETERS_OF_SELECTION_WITH_SEVERAL_OUTPUTS = (;
    selection_probabilities=[0.6, 0.4],
    careful__learning_rate=0.2,
    careful__inverse_temperature=3.0,
    careful__noise=0.2,
    hasty__learning_rate=0.6,
    hasty__inverse_temperature=1.0,
    hasty__noise=0.4,
)
const SELECTION_WITH_SEVERAL_OUTPUTS_PAIR = (;
    name="ModelSelection with several outputs",
    model=distributions -> selection_with_several_outputs(distributions),
    environment=ManyAttributesEnvironment,
    cognitive_parameters=PARAMETERS_OF_SELECTION_WITH_SEVERAL_OUTPUTS,
    environment_parameters=(; reward_probability=0.8, noise=0.2, bonus_size=0.5),
)
const SELECTION_PER_TIMESTEP_WITH_SEVERAL_OUTPUTS_PAIR = (;
    name="ModelSelection per timestep with several outputs",
    model=distributions ->
        selection_with_several_outputs(distributions, SelectedPerTimestep()),
    environment=ManyAttributesEnvironment,
    cognitive_parameters=PARAMETERS_OF_SELECTION_WITH_SEVERAL_OUTPUTS,
    environment_parameters=(; reward_probability=0.8, noise=0.2, bonus_size=0.5),
)

#The pairs whose distributions all have means, which simulate without randomness with them
const PAIRS_WITH_MEANS = filter(
    pair -> !(
        pair.name in (
            "NamedTupleAttributes",
            "NamedTupleAttributes with fixed observations",
            "SymbolOutput",
            "EveryFeature",
        )
    ),
    MODEL_PAIRS,
)

#The input that a model received on each timestep, from what the other model gave, saved with timestep 0 first. The model
#that moves second on a timestep receives what the other gave on the same timestep, and the model that moves first what
#the other gave on the timestep before, which on the first timestep is what was given before it
function inputs_received(saved, moves_first::Bool)
    n_timesteps = length(saved) - 1
    return moves_first ? saved[1:n_timesteps] : saved[2:end]
end

#The timesteps of a simulation as the log likelihoods by hand take them, from the inputs received on each timestep, and
#the outputs saved with timestep 0 first
function timesteps_of(inputs, outputs, timestep_sizes)
    return [
        (; input=inputs[t], output=outputs[t + 1], timestep_size=timestep_sizes[t]) for
        t in eachindex(inputs)
    ]
end

#The size of each timestep that was simulated, from the keywords of a simulation
function sizes_of_timesteps(keywords, n_timesteps)
    sizes = get(keywords, :timestep_sizes, 1)
    return sizes isa AbstractVector ? sizes[1:n_timesteps] : fill(sizes, n_timesteps)
end

#Simulates a pair with a kind of distributions, saving everything of both models, with as many of the pair's sizes of
#timesteps as there are timesteps, and with any other keywords of simulate_session. Returns the fields of the
#trajectories with the initial timestep in front of each vector, as with_initial_timestep gives them, so that timestep 0
#is first, which is how the helpers above take what was saved
function simulate_pair(
    pair, distributions, who_starts; n_steps=10, rng=Xoshiro(1), simulation_keywords...
)
    keywords = get(pair, :keywords, (;))
    if haskey(keywords, :timestep_sizes)
        keywords = merge(keywords, (; timestep_sizes=sizes_of_timesteps(keywords, n_steps)))
    end
    return with_initial_timestep(
        simulate_session(
            pair.model(distributions),
            pair.environment(distributions);
            who_starts,
            n_steps,
            cognitive_parameters=pair.cognitive_parameters,
            environment_parameters=pair.environment_parameters,
            rng,
            save_cognitive_trajectories=SaveTrajectories(SaveEverything()),
            save_environment_trajectories=SaveTrajectories(SaveEverything()),
            keywords...,
            simulation_keywords...,
        ),
    )
end

#The values of each name on every timestep, from a vector of NamedTuples, as the columns of a session's data
function columns(values)
    names = keys(first(values))
    return NamedTuple{names}(map(name -> [value[name] for value in values], names))
end

#Who starts, and its name in the names of tests and cases
const WHO_STARTS = (
    (EnvironmentStarts(), "environment starts"), (AgentStarts(), "agent starts")
)
