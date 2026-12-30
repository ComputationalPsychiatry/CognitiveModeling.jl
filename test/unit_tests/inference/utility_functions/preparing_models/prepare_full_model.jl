#An environment whose parameter has a default value
struct GivesRewardByDefault <: AbstractEnvironmentModel end
function CognitiveModeling.attribute_names(::GivesRewardByDefault)
    return ModelAttributes(; parameters=:scale, states=(), inputs=:choice, outputs=:reward)
end
CognitiveModeling.default_parameters(::GivesRewardByDefault) = (; scale=1.0)

#A cognitive model with a parameter whose name starts as the names of the environment's parameters do in a full model
struct NamesParameterAsEnvironment <: AbstractCognitiveModel end
function CognitiveModeling.attribute_names(::NamesParameterAsEnvironment)
    return ModelAttributes(;
        parameters=:environment__bias, states=(), inputs=:reward, outputs=:choice
    )
end

#The sessions of the grouped table, with an environment or without one
function sessions_to_prepare(cognitive_model=SessionCounter(); keywords...)
    return MultipleSessionsInfo(
        cognitive_model,
        GROUPS_TABLE;
        observation_columns=:outcome,
        action_columns=:choice,
        session_columns=:id,
        who_starts=EnvironmentStarts(),
        keywords...,
    )
end

#A parameter model of one's own which reads the site of every session when it is prepared, as a model of another type
struct ReadsSites <: AbstractParametersModel end
struct HasSitesOfSessions <: AbstractParametersModel
    sites::Vector{Int}
end
function CognitiveModeling.prepare_parameters_model(
    ::ReadsSites, sessions_info::MultipleSessionsInfo
)
    return HasSitesOfSessions(
        map(first, CognitiveModeling.session_column_values(sessions_info, :site))
    )
end

#A downstream model of one's own which reads the number of timesteps that the sessions count, and the site of every session, which it reads when it is prepared, as a model of another type
struct ReadsCountAndSites <: AbstractDownstreamModel end
struct HasSitesToRegressOn <: AbstractDownstreamModel
    sites::Vector{Int}
end
function CognitiveModeling.trajectories_to_save(
    ::ReadsCountAndSites, sessions_info::MultipleSessionsInfo
)
    return (;
        save_cognitive_trajectories=SaveTrajectories(;
            states=:n_timesteps, save_initial_timestep=false
        ),
        save_environment_trajectories=SaveTrajectories(; save_initial_timestep=false),
    )
end
function CognitiveModeling.prepare_downstream_model(
    ::ReadsCountAndSites, sessions_info::MultipleSessionsInfo
)
    return HasSitesToRegressOn(
        map(first, CognitiveModeling.session_column_values(sessions_info, :site))
    )
end

#A downstream model whose trajectories_to_save returns a SaveTrajectories alone
struct ReturnsOneSaveTrajectories <: AbstractDownstreamModel end
function CognitiveModeling.trajectories_to_save(
    ::ReturnsOneSaveTrajectories, sessions_info::MultipleSessionsInfo
)
    return SaveTrajectories(; states=:n_timesteps)
end

#A downstream model of one's own which reads the choices of the sessions, and is prepared as it is
struct ReadsChoices <: AbstractDownstreamModel end
function CognitiveModeling.trajectories_to_save(
    ::ReadsChoices, sessions_info::MultipleSessionsInfo
)
    return (;
        save_cognitive_trajectories=SaveTrajectories(;
            outputs=:choice, save_initial_timestep=false
        ),
        save_environment_trajectories=SaveTrajectories(; save_initial_timestep=false),
    )
end

#A parameter model and a downstream model of one's own whose methods take the sessions without their type, also those for the sessions of a new table, which add 100 to the sites so that the tests see which method ran
struct ReadsSitesOfUntypedSessions <: AbstractParametersModel end
function CognitiveModeling.prepare_parameters_model(
    ::ReadsSitesOfUntypedSessions, sessions_info
)
    return HasSitesOfSessions(
        map(first, CognitiveModeling.session_column_values(sessions_info, :site))
    )
end
function CognitiveModeling.prepare_parameters_model(
    ::ReadsSitesOfUntypedSessions, sessions_info, previous_model
)
    return HasSitesOfSessions(
        map(first, CognitiveModeling.session_column_values(sessions_info, :site)) .+ 100
    )
end
struct ReadsCountOfUntypedSessions <: AbstractDownstreamModel end
function CognitiveModeling.trajectories_to_save(
    ::ReadsCountOfUntypedSessions, sessions_info
)
    return (;
        save_cognitive_trajectories=SaveTrajectories(;
            states=:n_timesteps, save_initial_timestep=false
        ),
        save_environment_trajectories=SaveTrajectories(; save_initial_timestep=false),
    )
end
function CognitiveModeling.prepare_downstream_model(
    ::ReadsCountOfUntypedSessions, sessions_info
)
    return HasSitesToRegressOn(
        map(first, CognitiveModeling.session_column_values(sessions_info, :site))
    )
end
function CognitiveModeling.prepare_downstream_model(
    ::ReadsCountOfUntypedSessions, sessions_info, previous_model
)
    return HasSitesToRegressOn(
        map(first, CognitiveModeling.session_column_values(sessions_info, :site)) .+ 100
    )
end

#Whether the sessions of a prepared full model, which come without their table, are those of the sessions it was given:
#the same data identifiers, and in each session the same data and the same settings of what it saves and runs
function has_sessions_of(prepared_sessions_info, sessions_info)
    return prepared_sessions_info.session_ids == sessions_info.session_ids && all(
        zip(prepared_sessions_info.sessions, sessions_info.sessions)
    ) do (prepared_session, session)
        return prepared_session.observations == session.observations &&
               prepared_session.actions == session.actions &&
               prepared_session.includes_environment == session.includes_environment &&
               prepared_session.save_cognitive_trajectories ===
               session.save_cognitive_trajectories &&
               prepared_session.save_environment_trajectories ===
               session.save_environment_trajectories
    end
end

@testset "prepare_full_model" begin
    sampled = IndependentParameters((; probability=1))

    @testset "It returns the parts of a full model, with the parameter model prepared for the sessions" begin
        sessions_info = sessions_to_prepare()
        by_session = SessionwiseFixedParameters((;
            S1=(; probability=0.1),
            S2=(; probability=0.2),
            S3=(; probability=0.3),
            S4=(; probability=0.4),
        ))
        prepared = CognitiveModeling.prepare_full_model(sessions_info, by_session)
        @test prepared isa CognitiveModeling.PreparedFullModel
        @test fieldnames(typeof(prepared)) == (
            :sessions_info,
            :parameters_model,
            :downstream_model,
            :unprepared_parameters_model,
            :unprepared_downstream_model,
        )
        #The two models are kept as they were before they were prepared too
        @test prepared.unprepared_parameters_model === by_session
        @test prepared.unprepared_downstream_model === NoDownstreamModel()
        @test prepared.parameters_model.parameters_by_session ==
            (; probability=[0.1, 0.2, 0.3, 0.4])
        @test prepared.downstream_model === NoDownstreamModel()
        @test has_sessions_of(prepared.sessions_info, sessions_info)
    end

    @testset "The prepared sessions come without the table, which the two models read when they were prepared" begin
        sessions_info = sessions_to_prepare()
        prepared = CognitiveModeling.prepare_full_model(sessions_info, ReadsSites())
        @test prepared.parameters_model.sites == [1, 1, 2, 2]
        @test prepared.sessions_info.table === CognitiveModeling.LeftOutTable()
        @test prepared.sessions_info.session_rows === nothing
        @test prepared.sessions_info.column_settings === sessions_info.column_settings
        #The sessions that were given keep their table
        @test sessions_info.table === GROUPS_TABLE
        #A model that reads a column of the prepared sessions, as while the full model runs, is told where to read it
        @test_throws ArgumentError(
            "The sessions of a full model come without their table while the model runs, so they have no column site. A parameter model or a downstream model reads the columns it needs once, when the full model is prepared, in a method of CognitiveModeling.prepare_parameters_model or CognitiveModeling.prepare_downstream_model, and keeps their values.",
        ) CognitiveModeling.session_column_values(prepared.sessions_info, :site)
        #Sessions that were given without a table are kept as they are
        without_table = MultipleSessionsInfo(
            sessions_info.sessions, sessions_info.session_ids
        )
        @test CognitiveModeling.without_table(without_table) === without_table
        @test CognitiveModeling.prepare_full_model(
            without_table, IndependentParameters((; probability=1))
        ).sessions_info === without_table
    end

    @testset "When the parameter model samples a parameter of the environment, named with the prefix environment__, every session runs its environment" begin
        sessions_info = sessions_to_prepare(; environment=GivesReward())
        @test !any(session -> session.includes_environment, sessions_info.sessions)
        prepared = CognitiveModeling.prepare_full_model(
            sessions_info, (sampled, IdenticalParameters((; environment__scale=1)))
        )
        @test all(session -> session.includes_environment, prepared.sessions_info.sessions)
        @test prepared.sessions_info.session_ids == sessions_info.session_ids
        #A parameter of the environment that is given, and not sampled, doesn't make them run it
        given = CognitiveModeling.prepare_full_model(
            sessions_info, (sampled, FixedParameters((; environment__scale=2.0)))
        )
        @test !any(session -> session.includes_environment, given.sessions_info.sessions)
    end

    @testset "The parameters that a parameter model gives are checked against those of the model" begin
        sessions_info = sessions_to_prepare()
        @test_throws "The parameter model, a IndependentParameters, gives the parameters (:bias,), which aren't in the attributes of a cognitive model of type SessionCounter. Its attributes have the parameters (:probability,)." CognitiveModeling.prepare_full_model(
            sessions_info, IndependentParameters((; probability=1, bias=2))
        )
        @test_throws "The parameter model, a NoParameters, doesn't give the parameters (:probability,) of a cognitive model of type SessionCounter, which have no default values." CognitiveModeling.prepare_full_model(
            sessions_info, NoParameters()
        )
        #One of one's own doesn't tell its parameters, so nothing is checked
        @test CognitiveModeling.prepare_full_model(
            sessions_info, ParametersModelOfOwn()
        ).parameters_model === ParametersModelOfOwn()
        #Sessions without an environment take no environment parameters
        @test_throws "The parameter model, a CompositeParameters, gives the parameters (:environment__scale,), whose names start with environment__, which marks the parameters of the environment model, but the sessions have no environment model." CognitiveModeling.prepare_full_model(
            sessions_info, (sampled, FixedParameters((; environment__scale=2.0)))
        )
        #With an environment, the error lists the parameters of both models, and says what the prefix is when it is left out
        with_environment = sessions_to_prepare(; environment=GivesReward())
        @test_throws "The parameter model, a IndependentParameters, gives the parameters (:bias,), which aren't in the attributes of a cognitive model of type SessionCounter or of an environment model of type GivesReward. The cognitive model has the parameters (:probability,), and the environment model the parameters (:environment__scale,), whose names start with environment__." CognitiveModeling.prepare_full_model(
            with_environment, IndependentParameters((; probability=1, bias=2))
        )
        @test_throws "A parameter of the environment model is named with the prefix environment__, as in environment__scale." CognitiveModeling.prepare_full_model(
            with_environment, IndependentParameters((; probability=1, scale=2))
        )
        #The name of a parameter of the cognitive model can't start with the prefix
        @test_throws "A cognitive model of type NamesParameterAsEnvironment has the parameters (:environment__bias,), whose names start with environment__, which marks the parameters of the environment model in a full model. Give them other names." CognitiveModeling.prepare_full_model(
            sessions_to_prepare(NamesParameterAsEnvironment()),
            IndependentParameters((; environment__bias=1)),
        )
    end

    @testset "An environment needs its parameters only when a session runs it, and a default value is enough" begin
        #No session runs the environment, since nothing is missing, so its parameter isn't needed
        not_running = sessions_to_prepare(; environment=GivesReward())
        @test CognitiveModeling.prepare_full_model(not_running, sampled).parameters_model ===
            sampled
        #A session with something missing runs it, and then the parameter must be given
        running = sessions_to_prepare(;
            environment=GivesReward(),
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )
        @test_throws "The parameter model, a IndependentParameters, doesn't give the parameters (:environment__scale,) of an environment model of type GivesReward, which have no default values." CognitiveModeling.prepare_full_model(
            running, sampled
        )
        with_default = sessions_to_prepare(;
            environment=GivesRewardByDefault(),
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )
        #These sessions save, so preparing them warns that nothing uses what they save
        prepared = @test_logs (:warn, r"^The sessions save trajectories") CognitiveModeling.prepare_full_model(
            with_default, sampled
        )
        @test prepared.parameters_model === sampled
    end

    @testset "Sessions that save anything without a downstream model to use it give a warning" begin
        saving = sessions_to_prepare(;
            environment=GivesRewardByDefault(),
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )
        @test_logs (
            :warn,
            "The sessions save trajectories, which adds a cost to each gradient, but there is no downstream model to use them. A fit is fastest with sessions that save nothing, and sampled_session_trajectories(model, chain; save_cognitive_trajectories, save_environment_trajectories) then gives the trajectories of every sample afterwards.",
        ) CognitiveModeling.prepare_full_model(saving, sampled)
        #Sessions that save nothing give none
        @test_logs CognitiveModeling.prepare_full_model(
            sessions_to_prepare(; environment=GivesReward()), sampled
        )
    end

    @testset "A tuple or a NamedTuple of parameter models is made into a composite of them" begin
        sessions_info = sessions_to_prepare()
        from_tuple = CognitiveModeling.prepare_full_model(
            sessions_info, (sampled, NoParameters())
        )
        @test from_tuple.parameters_model === CompositeParameters(sampled, NoParameters())
        from_named_tuple = CognitiveModeling.prepare_full_model(
            sessions_info, (; learning=sampled)
        )
        @test CognitiveModeling.part_names(from_named_tuple.parameters_model) ===
            (:learning,)
    end

    @testset "The parts must be of the right kind" begin
        sessions_info = sessions_to_prepare()
        @test_throws "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it has type Float64." CognitiveModeling.prepare_full_model(
            sessions_info, 2.0
        )
        #Priors given on their own are a NamedTuple, which would be made into a composite of the parameter models in it
        @test_throws "A parameter model must be a subtype of AbstractParametersModel, such as IndependentParameters(priors) with the priors in a NamedTuple, or FixedParameters(values) for given values, but it was given a NamedTuple whose probability has type Int64. A NamedTuple of parameter models is made into a CompositeParameters of them, each under its name." CognitiveModeling.prepare_full_model(
            sessions_info, (; probability=1)
        )
        @test_throws "The downstream model must be a subtype of AbstractDownstreamModel, or NoDownstreamModel() for none, but it has type Symbol." CognitiveModeling.prepare_full_model(
            sessions_info, sampled; downstream_model=:none
        )
    end
    @testset "Fixed values join the parameter model in a composite, and are checked against the model" begin
        sessions_info = sessions_to_prepare()
        own = ParametersModelOfOwn()
        fixed = FixedParameters((; probability=0.3))
        #Without parameters of its own, the fixed values are all there is
        prepared = CognitiveModeling.prepare_full_model(
            sessions_info, NoParameters(); fixed_parameters=(; probability=0.3)
        )
        @test prepared.parameters_model === fixed
        #A model of one's own keeps its place next to the fixed values, and the parts of a composite stay side by side
        prepared = CognitiveModeling.prepare_full_model(
            sessions_info, own; fixed_parameters=(; probability=0.3)
        )
        @test prepared.parameters_model.parts === (own, fixed)
        @test CognitiveModeling.with_fixed_parameters(
            CompositeParameters(own, own),
            (; probability=0.3),
            SessionCounter(),
            NoEnvironment(),
        ).parts === (own, own, fixed)
        #The parts of a composite keep their names, and the fixed values join without one
        @test CognitiveModeling.part_names(
            CognitiveModeling.with_fixed_parameters(
                CompositeParameters(own; other=own),
                (; probability=0.3),
                SessionCounter(),
                NoEnvironment(),
            ),
        ) === (nothing, :other, nothing)
        #Nothing fixed leaves the model as it is
        @test CognitiveModeling.with_fixed_parameters(
            own, (;), SessionCounter(), NoEnvironment()
        ) === own
        #The environment's parameters are fixed in the same way, under their names with the prefix, which doesn't make the sessions include it
        with_environment = sessions_to_prepare(; environment=GivesReward())
        prepared = CognitiveModeling.prepare_full_model(
            with_environment, sampled; fixed_parameters=(; environment__scale=2.0)
        )
        @test prepared.parameters_model ===
            CompositeParameters(sampled, FixedParameters((; environment__scale=2.0)))
        @test !any(session -> session.includes_environment, prepared.sessions_info.sessions)
        #A parameter is either fixed or given, a fixed one must be in the model's attributes, and sessions without an environment take none for it
        @test_throws "fixed_parameters fixes the parameters (:probability,), which the parameter model, a IndependentParameters, gives too. A parameter is either fixed or given by the parameter model." CognitiveModeling.prepare_full_model(
            sessions_info, sampled; fixed_parameters=(; probability=0.3)
        )
        @test_throws "fixed_parameters fixes the parameters (:bias,), which aren't in the attributes of a cognitive model of type SessionCounter. Its attributes have the parameters (:probability,)." CognitiveModeling.prepare_full_model(
            sessions_info, own; fixed_parameters=(; bias=1.0)
        )
        @test_throws "fixed_parameters fixes the parameters (:environment__scale,), whose names start with environment__, which marks the parameters of the environment model, but the sessions have no environment model." CognitiveModeling.prepare_full_model(
            sessions_info, sampled; fixed_parameters=(; environment__scale=1.0)
        )
        @test_throws "A parameter of the environment model is named with the prefix environment__, as in environment__scale." CognitiveModeling.prepare_full_model(
            with_environment, sampled; fixed_parameters=(; scale=1.0)
        )
    end
end

@testset "Preparing the parameter model again for the sessions of a new table" begin
    sessions_info = grouped_sessions(REGRESSION_TABLE)
    regression = HierarchicalRegressionParameters(
        (;
            probability=Regression(
                Intercept(1),
                ContinuousPredictor(:age, 2),
                CategoricalPredictor(:diagnosis, 3),
                VaryingEffects(:participant, Intercept(4)),
            ),
        );
        default_priors=DefaultRegressionPriors(; correlation=nothing),
    )
    grouped = HierarchicalGroupedParameters((;
        probability=HierarchicalParameter((; mean=1, sd=2); group_by=:diagnosis)
    ))
    prepared_regression = CognitiveModeling.prepare_parameters_model(
        regression, sessions_info
    )
    prepared_grouped = CognitiveModeling.prepare_parameters_model(grouped, sessions_info)

    @testset "The full model keeps the parameter model as it was before it was prepared, combined with the fixed values" begin
        prepared = CognitiveModeling.prepare_full_model(sessions_info, regression)
        @test prepared.unprepared_parameters_model === regression
        @test prepared.parameters_model.designs !== nothing
        with_fixed = CognitiveModeling.prepare_full_model(
            grouped_sessions(), NoParameters(); fixed_parameters=(; probability=0.5)
        )
        @test with_fixed.unprepared_parameters_model == FixedParameters((; probability=0.5))
    end

    @testset "The names that a prepared parameter model took from the table are those of its coefficients, its reference levels, its levels and its groups, each with its place" begin
        @test CognitiveModeling.names_from_table(prepared_regression) == [
            (:probability, :coefficient_priors) => (:intercept, :age, :diagnosis_control),
            (:probability, :reference_levels) => (; diagnosis="clinical"),
            (:probability, :levels_of_predictors) => (; diagnosis=["clinical", "control"]),
            (:probability, :varying_effects, :participant, :coefficient_sd_priors) =>
                (:intercept,),
            (:probability, :varying_effects, :participant, :reference_levels) => (;),
            (:probability, :varying_effects, :participant, :levels_of_predictors) => (;),
            (:probability, :varying_effects, :participant, :levels, :level_symbol_names) =>
                [:P1, :P2],
        ]
        @test CognitiveModeling.names_from_table(prepared_grouped) ==
            [(:probability, :group_symbol_names) => [:clinical, :control]]
        #A composite has those of its parts, each under the place of its part
        composite = CognitiveModeling.prepare_parameters_model(
            CognitiveModeling.as_parameters_model((
                FixedParameters((; other=1.0)), grouped
            )),
            sessions_info,
        )
        @test CognitiveModeling.names_from_table(composite) ==
            [(Symbol("2"), :probability, :group_symbol_names) => [:clinical, :control]]
        #The other parameter models take none, and neither does a model that isn't prepared
        @test isempty(
            CognitiveModeling.names_from_table(IndependentParameters((; probability=1)))
        )
        @test isempty(CognitiveModeling.names_from_table(regression))
        @test isempty(CognitiveModeling.names_from_table(HasSitesOfSessions([1, 2])))
    end

    @testset "A table with other predictors gives the parameter model the predictors of that table" begin
        other_ages = merge(REGRESSION_TABLE, (; age=[31, 31, 41, 41, 51, 61]))
        again = CognitiveModeling.prepare_parameters_model_again(
            regression, prepared_regression, grouped_sessions(other_ages)
        )
        @test again.designs.probability.design_columns.age == [31.0, 41.0, 51.0, 61.0]
        #The model that was prepared before keeps its own
        @test prepared_regression.designs.probability.design_columns.age ==
            [30.0, 40.0, 50.0, 60.0]
        #Sessions can be in other groups, as long as the groups are the same in the same order
        other_groups = merge(
            REGRESSION_TABLE,
            (;
                diagnosis=[
                    "clinical", "clinical", "control", "control", "control", "clinical"
                ],
            ),
        )
        regrouped = CognitiveModeling.prepare_parameters_model_again(
            grouped, prepared_grouped, grouped_sessions(other_groups)
        )
        @test prepared_grouped.groups.probability.group_of_each_session == [1, 2, 1, 2]
        @test regrouped.groups.probability.group_of_each_session == [1, 2, 2, 1]
    end

    @testset "The model keeps its levels and its groups for a new table, which can have fewer of them in any order, and a group or a level of a predictor that the model doesn't have is an error" begin
        prepare_again = CognitiveModeling.prepare_parameters_model_again
        #The groups in another order, since the first session is in the other group: every session is in its group of the model
        swapped = merge(
            REGRESSION_TABLE,
            (;
                diagnosis=[
                    "control", "control", "clinical", "clinical", "clinical", "control"
                ],
            ),
        )
        regrouped = prepare_again(grouped, prepared_grouped, grouped_sessions(swapped))
        @test regrouped.groups.probability.group_symbol_names == [:clinical, :control]
        @test regrouped.groups.probability.group_of_each_session == [2, 1, 1, 2]
        @test regrouped.groups.probability.group_priors ===
            prepared_grouped.groups.probability.group_priors
        #A table with one of the groups only has both, with every session in its own
        one_diagnosis = merge(REGRESSION_TABLE, (; diagnosis=fill("control", 6)))
        only_controls = prepare_again(
            grouped, prepared_grouped, grouped_sessions(one_diagnosis)
        )
        @test only_controls.groups.probability.n_groups == 2
        @test only_controls.groups.probability.group_of_each_session == [2, 2, 2, 2]
        #A group that the model doesn't have
        third_level = merge(
            REGRESSION_TABLE,
            (;
                diagnosis=[
                    "clinical", "clinical", "control", "control", "other", "control"
                ],
            ),
        )
        @test_throws ArgumentError(
            "The table has the value \"other\" in the column diagnosis, which isn't among the groups of probability in the model: clinical, control, those of the table that the model was made with. What the model estimated belongs to each of them, so a session of another one has nothing estimated for it.",
        ) prepare_again(grouped, prepared_grouped, grouped_sessions(third_level))

        #The levels of varying effects in another order: every session has its level of the model
        other_participants = merge(
            REGRESSION_TABLE, (; participant=["P2", "P2", "P1", "P1", "P2", "P2"])
        )
        again = prepare_again(
            regression, prepared_regression, grouped_sessions(other_participants)
        )
        levels = again.designs.probability.varying_effects.participant.levels
        @test levels.level_symbol_names == [:P1, :P2] && levels.n_levels == 2
        @test levels.level_of_each_unit == [2, 1, 2, 2]
        @test levels.new_levels === nothing

        #The levels of a categorical predictor in another order keep their coefficients and their reference level
        again = prepare_again(regression, prepared_regression, grouped_sessions(swapped))
        design = again.designs.probability
        @test keys(design.design_columns) === (:intercept, :age, :diagnosis_control)
        @test design.design_columns.diagnosis_control == [1.0, 0.0, 0.0, 1.0]
        @test design.reference_levels.diagnosis == "clinical"
        @test design.levels_of_predictors.diagnosis == ["clinical", "control"]
        #A table with one of the levels only has the column of the other, without a warning, since nothing is estimated from it
        again = @test_logs prepare_again(
            regression, prepared_regression, grouped_sessions(one_diagnosis)
        )
        @test again.designs.probability.design_columns.diagnosis_control == ones(4)
        #A level that the model doesn't have
        @test_throws ArgumentError(
            "The table has the value \"other\" in the column diagnosis, which isn't a level of the categorical predictor diagnosis of probability in the model. Its levels are [\"clinical\", \"control\"], those of the table that the model was made with, and each has the coefficient that was estimated for it, so a session of another level has none.",
        ) prepare_again(regression, prepared_regression, grouped_sessions(third_level))
        #A table without a column that the parameter model reads is the error of its preparation
        @test_throws "The table that the sessions were split from has no column age." prepare_again(
            regression, prepared_regression, grouped_sessions(GROUPS_TABLE)
        )
        #The levels and the groups to keep are those of a model that was prepared
        @test_throws "A HierarchicalRegressionParameters is prepared for the sessions of a new table with the model as it was prepared for the sessions of the first, whose levels it keeps, but it was given one that wasn't prepared, which has no designs." CognitiveModeling.prepare_parameters_model(
            regression, sessions_info, regression
        )
        @test_throws "A HierarchicalGroupedParameters is prepared for the sessions of a new table with the model as it was prepared for the sessions of the first, whose groups it keeps, but it was given one that wasn't prepared, which has no groups." CognitiveModeling.prepare_parameters_model(
            grouped, sessions_info, grouped
        )
    end

    @testset "A predictor that an interaction has itself, and the predictors and the groups of varying effects, keep what the model has" begin
        prepare_again = CognitiveModeling.prepare_parameters_model_again
        #P1 is clinical and P2 a control in all their sessions, so the participants can be grouped by diagnosis
        table = merge(
            REGRESSION_TABLE,
            (;
                diagnosis=[
                    "clinical", "clinical", "clinical", "clinical", "control", "control"
                ],
                age=[30, 30, 40, 40, 50, 60],
            ),
        )
        with_own_predictor = HierarchicalRegressionParameters(
            (;
                probability=Regression(
                    Intercept(1),
                    ContinuousPredictor(:age, 2),
                    Interaction((:age, CategoricalPredictor(:site)), 3),
                    VaryingEffects(
                        :participant,
                        Intercept(4),
                        CategoricalPredictor(:wave, 5);
                        group_by=:diagnosis,
                    ),
                ),
            );
            default_priors=DefaultRegressionPriors(; correlation=nothing),
        )
        #The wave differs within a participant, as a varying slope needs, where it is the same in all the sessions of one in the new table
        waves = merge(table, (; wave=[1, 1, 2, 2, 1, 2]))
        prepared = CognitiveModeling.prepare_parameters_model(
            with_own_predictor, grouped_sessions(waves)
        )
        design = prepared.designs.probability
        @test design.levels_of_predictors == (; age_by_site=(; site=[1, 2]))
        @test design.varying_effects.participant.levels_of_predictors == (; wave=[1, 2])

        #The new table has the sites in the other order, one wave, and a combination of age and site that is zero in every session
        other = merge(waves, (; site=[2, 2, 2, 2, 2, 2], wave=[2, 2, 2, 2, 2, 2]))
        again = prepare_again(with_own_predictor, prepared, grouped_sessions(other))
        design_again = again.designs.probability
        @test keys(design_again.design_columns) === keys(design.design_columns)
        @test design_again.design_columns.age_by_site_2 == [30.0, 40.0, 50.0, 60.0]
        @test design_again.levels_of_predictors == design.levels_of_predictors
        @test design_again.reference_levels == design.reference_levels
        varying = design_again.varying_effects.participant
        @test varying.design_columns.wave_2 == ones(4)
        @test varying.levels.groups == design.varying_effects.participant.levels.groups

        #A participant in another group than in the model is an error
        regrouped = merge(
            waves,
            (;
                diagnosis=[
                    "clinical", "clinical", "clinical", "clinical", "control", "clinical"
                ],
            ),
        )
        @test_throws ArgumentError(
            "HierarchicalRegressionParameters groups the varying effects participant of probability by (:diagnosis,), and the table has a session of P2 in the group clinical, but in the model P2 is in the group control, as in the table that the model was made with. The standard deviation of the deviations of a level is that of its group, so a level keeps its group.",
        ) prepare_again(with_own_predictor, prepared, grouped_sessions(regrouped))
    end

    @testset "A level of varying effects that the model doesn't have comes after the model's levels, in one of the model's groups" begin
        prepare_again = CognitiveModeling.prepare_parameters_model_again
        #The third session is of a participant that the model doesn't have, and the fourth of the second participant
        new_participant = merge(
            REGRESSION_TABLE, (; participant=["P1", "P1", "P1", "P1", "P3", "P2"])
        )
        again = @test_logs (
            :info,
            "The table has 1 level of the varying effects participant that the model doesn't have: P3. Nothing was estimated for a level that the model doesn't have, so its deviations are sampled for it from the distribution of the deviations of the levels, with the standard deviations that each sample has, as for a new level.",
        ) prepare_again(regression, prepared_regression, grouped_sessions(new_participant))
        levels = again.designs.probability.varying_effects.participant.levels
        #The model's levels stay as they are, and the session of the new one has the number after them
        @test levels.level_symbol_names == [:P1, :P2] && levels.n_levels == 2
        @test levels.level_of_each_unit == [1, 1, 3, 2]
        @test levels.new_levels == (; n_levels=1, level_symbol_names=[:P3], groups=nothing)
        @test CognitiveModeling.groups_of_every_level(levels) === nothing
        #The names that the model took from its table are compared without the new levels
        @test CognitiveModeling.names_from_table(again) ==
            CognitiveModeling.names_from_table(prepared_regression)
        #Another new table is given the levels of the model again, and not the new ones of the table before it
        back = @test_logs prepare_again(regression, again, sessions_info)
        @test back.designs.probability.varying_effects.participant.levels ==
            prepared_regression.designs.probability.varying_effects.participant.levels
        #Several new levels are numbered in the order of their first session
        only_new = merge(
            REGRESSION_TABLE, (; participant=["P9", "P9", "P3", "P3", "P9", "P1"])
        )
        levels = @test_logs (:info, r"2 levels .* doesn't have: P9 and P3\.") prepare_again(
            regression, prepared_regression, grouped_sessions(only_new)
        ).designs.probability.varying_effects.participant.levels
        @test levels.level_of_each_unit == [3, 4, 3, 1]
        @test levels.new_levels.level_symbol_names == [:P9, :P3]

        #With groups, a new level is in the group of its sessions, among the groups of the model: P1 is clinical and P2 a control
        table = merge(
            REGRESSION_TABLE,
            (;
                diagnosis=[
                    "clinical", "clinical", "clinical", "clinical", "control", "control"
                ],
            ),
        )
        grouped_effects = HierarchicalRegressionParameters(
            (;
                probability=Regression(
                    Intercept(1),
                    VaryingEffects(:participant, Intercept(4); group_by=:diagnosis),
                ),
            );
            default_priors=DefaultRegressionPriors(; correlation=nothing),
        )
        prepared = CognitiveModeling.prepare_parameters_model(
            grouped_effects, grouped_sessions(table)
        )
        new_control = merge(table, (; participant=["P1", "P1", "P1", "P1", "P2", "P3"]))
        levels = @test_logs (:info,) prepare_again(
            grouped_effects, prepared, grouped_sessions(new_control)
        ).designs.probability.varying_effects.participant.levels
        @test levels.level_of_each_unit == [1, 1, 2, 3]
        @test levels.groups ==
            prepared.designs.probability.varying_effects.participant.levels.groups
        @test levels.new_levels == (;
            n_levels=1,
            level_symbol_names=[:P3],
            groups=(;
                group_of_each_level=[2],
                n_groups=2,
                group_symbol_names=[:clinical, :control],
            ),
        )
        #The groups of every level have that of the new one after those of the model's
        @test CognitiveModeling.groups_of_every_level(levels) == (;
            group_of_each_level=[1, 2, 2],
            n_groups=2,
            group_symbol_names=[:clinical, :control],
        )
        @test CognitiveModeling.groups_of_every_level(
            prepared.designs.probability.varying_effects.participant.levels
        ) === prepared.designs.probability.varying_effects.participant.levels.groups

        #A new level whose sessions are in two groups
        in_two_groups = merge(
            table,
            (;
                participant=["P1", "P1", "P1", "P1", "P3", "P3"],
                diagnosis=[
                    "clinical", "clinical", "clinical", "clinical", "clinical", "control"
                ],
            ),
        )
        @test_throws ArgumentError(
            "HierarchicalRegressionParameters groups the varying effects participant of probability by (:diagnosis,), but the sessions of P3 are in the groups clinical, control. The sessions of one level of varying effects must all be in one group.",
        ) prepare_again(grouped_effects, prepared, grouped_sessions(in_two_groups))
        #A new level in a group that the model doesn't have
        in_new_group = merge(
            table,
            (;
                participant=["P1", "P1", "P1", "P1", "P2", "P3"],
                diagnosis=[
                    "clinical", "clinical", "clinical", "clinical", "control", "other"
                ],
            ),
        )
        @test_throws ArgumentError(
            "HierarchicalRegressionParameters groups the varying effects participant of probability by (:diagnosis,), and the table has P3, which the model doesn't have, in the group other, which isn't among the groups of the model: clinical, control, those of the table that the model was made with. The deviations of a level that the model doesn't have are sampled with the standard deviation of its group, and the model has none for another group.",
        ) prepare_again(grouped_effects, prepared, grouped_sessions(in_new_group))

        #The message names the first few levels, once for the same levels of varying effects of one name
        design_with(new_levels) =
            (; varying_effects=(; participant=(; levels=(; new_levels))))
        many = (;
            n_levels=7,
            level_symbol_names=[:P3, :P4, :P5, :P6, :P7, :P8, :P9],
            groups=nothing,
        )
        @test_logs (
            :info,
            "The table has 7 levels of the varying effects participant that the model doesn't have: P3, P4, P5, P6, P7 and 2 others. Nothing was estimated for a level that the model doesn't have, so its deviations are sampled for it from the distribution of the deviations of the levels, with the standard deviations that each sample has, as for a new level.",
        ) CognitiveModeling.inform_of_new_levels((;
            first=design_with(many), second=design_with(many), third=design_with(nothing)
        ))
    end

    @testset "The first difference between the names is described by its place, or by how many there are" begin
        before = Pair{Tuple{Vararg{Symbol}},Any}[(:probability, :group_symbol_names) => [
            :clinical, :control
        ]]
        other_place = Pair{Tuple{Vararg{Symbol}},Any}[(:scale, :group_symbol_names) => [
            :clinical, :control
        ]]
        @test CognitiveModeling.describe_first_difference(before, other_place) ==
            "the model has probability.group_symbol_names where the table gives scale.group_symbol_names"
        @test CognitiveModeling.describe_first_difference(
            before, vcat(before, other_place)
        ) == "the model has 1 of them and the table gives 2"
        @test CognitiveModeling.check_same_names_from_table(
            prepared_grouped, prepared_grouped, "parameter model"
        ) === nothing
    end

    @testset "A parameter model of one's own is prepared again from what it was before it was prepared" begin
        prepared = CognitiveModeling.prepare_parameters_model(ReadsSites(), sessions_info)
        @test prepared isa HasSitesOfSessions && prepared.sites == [1, 1, 2, 2]
        other_sites = merge(REGRESSION_TABLE, (; site=[3, 3, 4, 4, 5, 6]))
        @test CognitiveModeling.prepare_parameters_model_again(
            ReadsSites(), prepared, grouped_sessions(other_sites)
        ).sites == [3, 4, 5, 6]
        #Preparing what was prepared would keep the sites of the first table
        @test CognitiveModeling.prepare_parameters_model(
            prepared, grouped_sessions(other_sites)
        ).sites == [1, 1, 2, 2]
    end
end

@testset "What a downstream model reads and is prepared with" begin
    sampled = IndependentParameters((; probability=1))
    saved_counts = SaveTrajectories(; states=:n_timesteps, save_initial_timestep=false)

    @testset "A downstream model reads nothing and is prepared as it is, unless it has methods of its own" begin
        sessions_info = sessions_to_prepare()
        @test CognitiveModeling.trajectories_to_save(NoDownstreamModel(), sessions_info) ===
            (;
            save_cognitive_trajectories=SaveTrajectories(),
            save_environment_trajectories=SaveTrajectories(),
        )
        @test CognitiveModeling.prepare_downstream_model(
            NoDownstreamModel(), sessions_info
        ) === NoDownstreamModel()
        #Without anything to read, the sessions are those that were given, and nothing warns
        prepared = @test_logs CognitiveModeling.prepare_full_model(sessions_info, sampled)
        @test has_sessions_of(prepared.sessions_info, sessions_info)
    end

    @testset "The sessions of a full model save what the downstream model reads, with a warning when they weren't made to" begin
        sessions_info = sessions_to_prepare()
        @test CognitiveModeling.saves_nothing(
            first(sessions_info.sessions).save_cognitive_trajectories
        )
        prepared = @test_logs (
            :warn,
            "The downstream model, a ReadsCountAndSites, reads trajectories that the sessions weren't made to save, so the sessions of the full model save them too: of the cognitive model, the states n_timesteps. Saving adds a cost to each gradient. Sessions that are made to save them, with save_cognitive_trajectories and save_environment_trajectories, give no warning.",
        ) CognitiveModeling.prepare_full_model(
            sessions_info, sampled; downstream_model=ReadsCountAndSites()
        )
        @test all(
            session -> session.save_cognitive_trajectories === saved_counts,
            prepared.sessions_info.sessions,
        )
        #The sessions that were given are as they were
        @test CognitiveModeling.saves_nothing(
            first(sessions_info.sessions).save_cognitive_trajectories
        )
        @test sessions_info.table === GROUPS_TABLE

        #Sessions that are made to save it are kept as they are, without a warning
        saving = sessions_to_prepare(; save_cognitive_trajectories=saved_counts)
        prepared_saving = @test_logs CognitiveModeling.prepare_full_model(
            saving, sampled; downstream_model=ReadsCountAndSites()
        )
        @test has_sessions_of(prepared_saving.sessions_info, saving)

        #What the sessions save already stays, beside what the downstream model reads
        saving_choices = sessions_to_prepare(;
            save_cognitive_trajectories=SaveTrajectories(; outputs=:choice)
        )
        prepared_both = @test_logs (:warn, r"^The downstream model, a ReadsCountAndSites") CognitiveModeling.prepare_full_model(
            saving_choices, sampled; downstream_model=ReadsCountAndSites()
        )
        @test first(prepared_both.sessions_info.sessions).save_cognitive_trajectories ===
            SaveTrajectories(; states=:n_timesteps, outputs=:choice)
    end

    @testset "The downstream model is prepared for the sessions, and kept as it was before too" begin
        prepared = @test_logs (:warn, r"^The downstream model") CognitiveModeling.prepare_full_model(
            sessions_to_prepare(), sampled; downstream_model=ReadsCountAndSites()
        )
        @test prepared.downstream_model isa HasSitesToRegressOn
        @test prepared.downstream_model.sites == [1, 1, 2, 2]
        @test prepared.unprepared_downstream_model === ReadsCountAndSites()
    end

    @testset "A downstream model is prepared again for the sessions of a new table, from what it was before" begin
        prepared = CognitiveModeling.prepare_downstream_model(
            ReadsCountAndSites(), sessions_to_prepare()
        )
        other_sites = merge(GROUPS_TABLE, (; site=[3, 3, 4, 4, 5, 6]))
        @test CognitiveModeling.prepare_downstream_model_again(
            ReadsCountAndSites(), prepared, grouped_sessions(other_sites)
        ).sites == [3, 4, 5, 6]
    end

    @testset "Methods of one's own can take the sessions without their type, as the defaults do" begin
        prepared = @test_logs (
            :warn, r"^The downstream model, a ReadsCountOfUntypedSessions"
        ) CognitiveModeling.prepare_full_model(
            sessions_to_prepare(),
            ReadsSitesOfUntypedSessions();
            downstream_model=ReadsCountOfUntypedSessions(),
        )
        @test prepared.parameters_model isa HasSitesOfSessions
        @test prepared.parameters_model.sites == [1, 1, 2, 2]
        @test prepared.downstream_model isa HasSitesToRegressOn
        @test prepared.downstream_model.sites == [1, 1, 2, 2]
        @test all(
            session -> session.save_cognitive_trajectories === saved_counts,
            prepared.sessions_info.sessions,
        )

        #For the sessions of a new table, their methods with a third argument are the ones that run
        other_sites = merge(GROUPS_TABLE, (; site=[3, 3, 4, 4, 5, 6]))
        @test CognitiveModeling.prepare_parameters_model_again(
            ReadsSitesOfUntypedSessions(),
            prepared.parameters_model,
            grouped_sessions(other_sites),
        ).sites == [103, 104, 105, 106]
        @test CognitiveModeling.prepare_downstream_model_again(
            ReadsCountOfUntypedSessions(),
            prepared.downstream_model,
            grouped_sessions(other_sites),
        ).sites == [103, 104, 105, 106]

        #The defaults give a model without methods of its own as it is, whatever the sessions are given as
        @test CognitiveModeling.prepare_parameters_model(sampled, nothing) === sampled
        @test CognitiveModeling.prepare_downstream_model(
            ReturnsOneSaveTrajectories(), nothing
        ) === ReturnsOneSaveTrajectories()
    end

    @testset "What trajectories_to_save returns must be a NamedTuple with a SaveTrajectories for each model" begin
        @test_throws ArgumentError(
            "trajectories_to_save of a downstream model of type ReturnsOneSaveTrajectories returned $(repr(SaveTrajectories(; states=:n_timesteps))), but it must return a NamedTuple with a SaveTrajectories for each model, such as (; save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward), save_environment_trajectories = SaveTrajectories()).",
        ) CognitiveModeling.prepare_full_model(
            sessions_to_prepare(), sampled; downstream_model=ReturnsOneSaveTrajectories()
        )
        @test CognitiveModeling.check_trajectories_to_save(
            (;
                save_cognitive_trajectories=saved_counts,
                save_environment_trajectories=SaveTrajectories(),
            ),
            ReadsCountAndSites(),
        ) === nothing
    end

    @testset "What a downstream model reads is described for each model that it reads something of, kind by kind" begin
        @test CognitiveModeling.describe_selections(
            SaveTrajectories(;
                states=(:surprise, :perception => :expected_reward), outputs=:choice
            ),
        ) == "the states surprise, perception.expected_reward and the outputs choice"
        @test CognitiveModeling.describe_selections(
            SaveTrajectories(;
                states=SaveEverything(),
                inputs=:reward,
                output_distributions=SaveEverything(),
            ),
        ) == "every state, the inputs reward and every output distribution"
        @test CognitiveModeling.describe_trajectories_to_save((;
            save_cognitive_trajectories=saved_counts,
            save_environment_trajectories=SaveTrajectories(; outputs=:reward),
        )) ==
            "of the cognitive model, the states n_timesteps; of the environment model, the outputs reward"
    end
end

@testset "Several downstream models in a CompositeDownstreamModel" begin
    sampled = IndependentParameters((; probability=1))
    counts_and_choices = CompositeDownstreamModel(;
        counts=ReadsCountAndSites(), choices=ReadsChoices()
    )
    saved_counts_and_choices = SaveTrajectories(;
        states=:n_timesteps, outputs=:choice, save_initial_timestep=false
    )

    @testset "It keeps its parts under their names, in the order they are given" begin
        @test counts_and_choices isa AbstractDownstreamModel
        @test counts_and_choices.parts ===
            (; counts=ReadsCountAndSites(), choices=ReadsChoices())
        @test CompositeDownstreamModel((; choices=ReadsChoices())).parts ===
            (; choices=ReadsChoices())
        @test_throws ArgumentError(
            "The part priors of CompositeDownstreamModel is of type $(typeof(sampled)), but every part must be a downstream model, a subtype of AbstractDownstreamModel.",
        ) CompositeDownstreamModel(; counts=ReadsCountAndSites(), priors=sampled)
        @test_throws ArgumentError(
            "A CompositeDownstreamModel needs at least one part, such as CompositeDownstreamModel(; rating = RegressionDownstreamModel(regression)). A full model without a downstream model has NoDownstreamModel().",
        ) CompositeDownstreamModel()
    end

    @testset "A NamedTuple of downstream models is made into one, and a tuple of them is refused" begin
        @test CognitiveModeling.as_downstream_model((; choices=ReadsChoices())) ===
            CompositeDownstreamModel(; choices=ReadsChoices())
        #A downstream model is returned as it is, and so is anything else, for prepare_full_model to check
        @test CognitiveModeling.as_downstream_model(ReadsChoices()) === ReadsChoices()
        @test CognitiveModeling.as_downstream_model(:none) === :none
        @test_throws ArgumentError(
            "Several downstream models are given in a NamedTuple, each under a name, such as downstream_model = (; rating = rating_model, symptoms = symptoms_model), so that the variables of each are named under its name, but they were given in a tuple of 2.",
        ) CognitiveModeling.as_downstream_model((ReadsCountAndSites(), ReadsChoices()))
    end

    @testset "The sessions save what any of its parts reads" begin
        sessions_info = sessions_to_prepare()
        @test CognitiveModeling.trajectories_to_save(counts_and_choices, sessions_info) ===
            (;
            save_cognitive_trajectories=saved_counts_and_choices,
            save_environment_trajectories=SaveTrajectories(),
        )
        #A part that reads nothing leaves what the others read as it is
        @test CognitiveModeling.trajectories_to_save(
            CompositeDownstreamModel(; none=NoDownstreamModel(), choices=ReadsChoices()),
            sessions_info,
        ).save_cognitive_trajectories ===
            SaveTrajectories(; outputs=:choice, save_initial_timestep=false)
        #What a part returns is checked as that of a downstream model which isn't a part
        @test_throws ArgumentError(
            "trajectories_to_save of a downstream model of type ReturnsOneSaveTrajectories returned $(repr(SaveTrajectories(; states=:n_timesteps))), but it must return a NamedTuple with a SaveTrajectories for each model, such as (; save_cognitive_trajectories = SaveTrajectories(; states = :expected_reward), save_environment_trajectories = SaveTrajectories()).",
        ) CognitiveModeling.trajectories_to_save(
            CompositeDownstreamModel(;
                choices=ReadsChoices(), wrong=ReturnsOneSaveTrajectories()
            ),
            sessions_info,
        )
    end

    @testset "Each part is prepared for the sessions, and prepared again for those of a new table" begin
        prepared = CognitiveModeling.prepare_downstream_model(
            counts_and_choices, sessions_to_prepare()
        )
        @test prepared isa CompositeDownstreamModel
        @test keys(prepared.parts) === (:counts, :choices)
        @test prepared.parts.counts.sites == [1, 1, 2, 2]
        @test prepared.parts.choices === ReadsChoices()
        other_sites = merge(GROUPS_TABLE, (; site=[3, 3, 4, 4, 5, 6]))
        again = CognitiveModeling.prepare_downstream_model_again(
            counts_and_choices, prepared, grouped_sessions(other_sites)
        )
        @test keys(again.parts) === (:counts, :choices)
        @test again.parts.counts.sites == [3, 4, 5, 6]
        @test again.parts.choices === ReadsChoices()
    end

    @testset "It supports new tables when every part does, and the names that a part took from the table have the name of the part in their place" begin
        table = merge(GROUPS_TABLE, (; rating=[0.9, 0.5, 0.4, 0.6, 0.8, 0.7]))
        #Pair stands in for a distribution, with first for the outcome of the regression and second for its other parameter
        regression_model = RegressionDownstreamModel(
            Regression(
                Intercept(1),
                CategoricalPredictor(:diagnosis, 4);
                name=:rating,
                transformation=DistributionFamily(
                    Pair, (; first=RegressionOutcome(), second=5)
                ),
            ),
        )
        @test CognitiveModeling.supports_new_tables(
            CompositeDownstreamModel(; none=NoDownstreamModel(), ratings=regression_model)
        )
        @test !CognitiveModeling.supports_new_tables(
            CompositeDownstreamModel(; ratings=regression_model, choices=ReadsChoices())
        )
        prepared_regression = CognitiveModeling.prepare_downstream_model(
            regression_model, grouped_sessions(table)
        )
        names_of_part = CognitiveModeling.names_from_table(prepared_regression)
        @test !isempty(names_of_part)
        @test CognitiveModeling.names_from_table(
            CompositeDownstreamModel(; ratings=prepared_regression, choices=ReadsChoices())
        ) == [(:ratings, place...) => names for (place, names) in names_of_part]
    end

    @testset "A full model takes them in a NamedTuple, prepares each part, and has its sessions save what they read" begin
        sessions_info = sessions_to_prepare()
        prepared = @test_logs (
            :warn,
            "The downstream model, a CompositeDownstreamModel, reads trajectories that the sessions weren't made to save, so the sessions of the full model save them too: of the cognitive model, the states n_timesteps and the outputs choice. Saving adds a cost to each gradient. Sessions that are made to save them, with save_cognitive_trajectories and save_environment_trajectories, give no warning.",
        ) CognitiveModeling.prepare_full_model(
            sessions_info,
            sampled;
            downstream_model=(; counts=ReadsCountAndSites(), choices=ReadsChoices()),
        )
        @test prepared.downstream_model isa CompositeDownstreamModel
        @test prepared.downstream_model.parts.counts.sites == [1, 1, 2, 2]
        @test prepared.downstream_model.parts.choices === ReadsChoices()
        @test prepared.unprepared_downstream_model === counts_and_choices
        @test all(
            session -> session.save_cognitive_trajectories === saved_counts_and_choices,
            prepared.sessions_info.sessions,
        )
        #For the sessions of a new table, each part is prepared again
        other_sites = merge(GROUPS_TABLE, (; site=[3, 3, 4, 4, 5, 6]))
        again = @test_logs CognitiveModeling.prepare_full_model_again(
            prepared, condition_sessions(prepared.sessions_info, other_sites)
        )
        @test again.downstream_model.parts.counts.sites == [3, 4, 5, 6]
        @test again.unprepared_downstream_model === counts_and_choices
        #A tuple has no names for the variables of its parts, and every part must be a downstream model
        @test_throws "Several downstream models are given in a NamedTuple, each under a name" CognitiveModeling.prepare_full_model(
            sessions_info, sampled; downstream_model=(ReadsCountAndSites(), ReadsChoices())
        )
        @test_throws "The part priors of CompositeDownstreamModel is of type" CognitiveModeling.prepare_full_model(
            sessions_info, sampled; downstream_model=(; priors=sampled)
        )
    end
end

@testset "A prepared full model with other sessions, without its downstream model, and for a new table" begin
    saved_counts = SaveTrajectories(; states=:n_timesteps, save_initial_timestep=false)
    prepared = @test_logs (:warn, r"^The downstream model") CognitiveModeling.prepare_full_model(
        sessions_to_prepare(), ReadsSites(); downstream_model=ReadsCountAndSites()
    )

    @testset "with_sessions_info gives it other sessions, without their table, and keeps both models as they were prepared" begin
        saved_choices = SaveTrajectories(; outputs=:choice)
        other_sessions = sessions_to_prepare(; save_cognitive_trajectories=saved_choices)
        copy = CognitiveModeling.with_sessions_info(prepared, other_sessions)
        @test copy.sessions_info.table === CognitiveModeling.LeftOutTable()
        @test all(
            session -> session.save_cognitive_trajectories === saved_choices,
            copy.sessions_info.sessions,
        )
        @test copy.parameters_model === prepared.parameters_model
        @test copy.downstream_model === prepared.downstream_model
        @test copy.unprepared_parameters_model === ReadsSites()
        @test copy.unprepared_downstream_model === ReadsCountAndSites()
        #The model it was copied from keeps its sessions
        @test all(
            session -> session.save_cognitive_trajectories === saved_counts,
            prepared.sessions_info.sessions,
        )
    end

    @testset "with_sessions_info makes the sessions run their environment when the parameter model samples a parameter of it" begin
        sessions_info = sessions_to_prepare(; environment=GivesReward())
        sampling_scale = CognitiveModeling.prepare_full_model(
            sessions_info,
            (
                IndependentParameters((; probability=1)),
                IdenticalParameters((; environment__scale=1)),
            ),
        )
        @test !any(session -> session.includes_environment, sessions_info.sessions)
        copy = CognitiveModeling.with_sessions_info(sampling_scale, sessions_info)
        @test all(session -> session.includes_environment, copy.sessions_info.sessions)
    end

    @testset "without_downstream_model leaves the downstream model out, prepared and as it was before" begin
        left_out = CognitiveModeling.without_downstream_model(prepared)
        @test left_out.downstream_model === NoDownstreamModel()
        @test left_out.unprepared_downstream_model === NoDownstreamModel()
        @test left_out.parameters_model === prepared.parameters_model
        @test left_out.unprepared_parameters_model === ReadsSites()
        @test left_out.sessions_info === prepared.sessions_info
        #The model it was copied from keeps its downstream model
        @test prepared.downstream_model isa HasSitesToRegressOn
    end

    @testset "prepare_full_model_again prepares both models for the sessions of a new table, which are kept without it" begin
        other_sites = merge(GROUPS_TABLE, (; site=[3, 3, 4, 4, 5, 6]))
        #The table is read with the settings of the prepared sessions, which save what the downstream model reads already, so nothing warns
        again = @test_logs CognitiveModeling.prepare_full_model_again(
            prepared, condition_sessions(prepared.sessions_info, other_sites)
        )
        @test again.parameters_model.sites == [3, 4, 5, 6]
        @test again.downstream_model.sites == [3, 4, 5, 6]
        @test again.unprepared_parameters_model === ReadsSites()
        @test again.unprepared_downstream_model === ReadsCountAndSites()
        @test again.sessions_info.table === CognitiveModeling.LeftOutTable()
        @test all(
            session -> session.save_cognitive_trajectories === saved_counts,
            again.sessions_info.sessions,
        )
        #The model that was prepared first is as it was
        @test prepared.parameters_model.sites == [1, 1, 2, 2]
        @test prepared.downstream_model.sites == [1, 1, 2, 2]
    end

    @testset "prepare_full_model_again keeps the groups of the model, and refuses a table with a group that the model doesn't have" begin
        grouped = HierarchicalGroupedParameters((;
            probability=HierarchicalParameter((; mean=1, sd=2); group_by=:diagnosis)
        ))
        prepared_grouped = CognitiveModeling.prepare_full_model(
            sessions_to_prepare(), grouped
        )
        other_order = merge(
            GROUPS_TABLE,
            (;
                diagnosis=[
                    "control", "control", "clinical", "clinical", "control", "clinical"
                ]
            ),
        )
        again = CognitiveModeling.prepare_full_model_again(
            prepared_grouped,
            condition_sessions(prepared_grouped.sessions_info, other_order),
        )
        groups = again.parameters_model.groups.probability
        @test groups.group_symbol_names ==
            prepared_grouped.parameters_model.groups.probability.group_symbol_names
        @test groups.group_of_each_session == [2, 1, 2, 1]
        other_group = merge(
            GROUPS_TABLE,
            (;
                diagnosis=["clinical", "clinical", "control", "control", "other", "control"]
            ),
        )
        @test_throws "The table has the value \"other\" in the column diagnosis, which isn't among the groups of probability in the model: clinical, control" CognitiveModeling.prepare_full_model_again(
            prepared_grouped,
            condition_sessions(prepared_grouped.sessions_info, other_group),
        )
    end
end
