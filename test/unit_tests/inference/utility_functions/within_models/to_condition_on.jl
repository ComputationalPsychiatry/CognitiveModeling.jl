@testset "Values to condition on" begin
    distributions = (; choice=NormalByHand(0.0, 1.0), bet=NoValue())

    @testset "is_value_to_condition_on" begin
        @test CognitiveModeling.is_value_to_condition_on(1.0) &&
            CognitiveModeling.is_value_to_condition_on(true)
        @test !CognitiveModeling.is_value_to_condition_on(ImputedMissingValue()) &&
            !CognitiveModeling.is_value_to_condition_on(NoValue())
        @test CognitiveModeling.is_value_to_condition_on(1.0) &&
            !CognitiveModeling.is_value_to_condition_on(NoValue()) &&
            !CognitiveModeling.is_value_to_condition_on(ImputedMissingValue()) &&
            !CognitiveModeling.is_value_to_condition_on(UnimputedMissingValue()) &&
            !CognitiveModeling.is_value_to_condition_on(SimulatedMissingValue())
    end

    @testset "The names to condition on are those with values in the data, and no observation is without an environment" begin
        session_info = SessionInfo(
            ScoringModel(),
            (; reward=[1.0, 0.0]),
            (; choice=[true, false]);
            who_starts=EnvironmentStarts(),
        )
        @test CognitiveModeling.action_names_to_condition_on(session_info) ===
            Val((:choice,))
        @test CognitiveModeling.observation_names_to_condition_on(session_info) === Val(())
        with_environment = SessionInfo(
            ScoringModel(),
            (; reward=[1.0, 0.0]),
            (; choice=[true, ImputedMissingValue()]);
            impute_missing_actions=true,
            who_starts=EnvironmentStarts(),
            environment=ScoringEnvironment(),
        )
        @test CognitiveModeling.action_names_to_condition_on(with_environment) ===
            Val((:choice,))
        @test CognitiveModeling.observation_names_to_condition_on(with_environment) ===
            Val((:reward,))
        #An action whose column can only hold the marker for a missing value has no values to condition on
        @test CognitiveModeling.action_names_to_condition_on(
            SessionInfo(
                ScoringModel(),
                (; reward=[1.0, 0.0]),
                (; choice=[ImputedMissingValue(), ImputedMissingValue()]);
                impute_missing_actions=true,
                who_starts=EnvironmentStarts(),
                environment=ScoringEnvironment(),
            ),
        ) === Val(())
    end

    @testset "An output is conditioned on at a timestep when the data has a value, and such a value where the model gave nothing is an error" begin
        RowValueStatus = CognitiveModeling.RowValueStatus

        #The status of each value of a row, as that of a column which holds the entry
        statuses_of(data) = map(
            value ->
                RowValueStatus{CognitiveModeling.latent_markers_in(typeof(value))}(
                    CognitiveModeling.status_of_value(value)
                ),
            Tuple(data),
        )
        find_outputs(data, distributions, model) =
            CognitiveModeling.find_outputs_to_condition_on(
                statuses_of(data), data, distributions, EveryOutputGiven(), model
            )
        @test find_outputs((; choice=0.5, bet=NoValue()), distributions, ScoringModel()) ===
            (; choice=true, bet=false)
        @test find_outputs(
            (; choice=ImputedMissingValue(), bet=ImputedMissingValue()),
            distributions,
            ScoringModel(),
        ) === (; choice=false, bet=false)
        @test CognitiveModeling.find_outputs_to_condition_on(
            (), (;), (;), EveryOutputGiven(), ScoringModel()
        ) === (;)
        @test_throws "A cognitive model of type ScoringModel gave no output bet on a timestep where the data has 2.0 for it." find_outputs(
            (; choice=0.5, bet=2.0), distributions, ScoringModel()
        )

        #The same error for an output that the model leaves out, with one flag or with one of its own, and none without a value in the data for it
        both_given = (; choice=NormalByHand(0.0, 1.0), bet=NormalByHand(0.0, 1.0))
        find_outputs_left_out(data, no_output) =
            CognitiveModeling.find_outputs_to_condition_on(
                statuses_of(data), data, both_given, no_output, ScoringModel()
            )
        for no_output in (true, (; bet=true))
            @test_throws "gave no output bet on a timestep where the data has 2.0 for it." find_outputs_left_out(
                (; choice=NoValue(), bet=2.0), no_output
            )
            @test find_outputs_left_out((; choice=NoValue(), bet=NoValue()), no_output) ===
                (; choice=false, bet=false)
        end
        @test find_outputs_left_out((; choice=0.5, bet=2.0), false) ===
            (; choice=true, bet=true)
        @test find_outputs_left_out((; choice=0.5, bet=NoValue()), (; bet=true)) ===
            (; choice=true, bet=false)

        #A value that is imputed or simulated has a filler in the row, which isn't a value to condition on, also where the model gave nothing
        to_impute = RowValueStatus{ImputedMissingValue}(CognitiveModeling.VALUE_TO_IMPUTE)
        to_simulate = RowValueStatus{SimulatedMissingValue}(
            CognitiveModeling.VALUE_TO_SIMULATE
        )
        in_data = RowValueStatus{ImputedMissingValue}(CognitiveModeling.VALUE_IN_DATA)
        @test CognitiveModeling.find_outputs_to_condition_on(
            (to_impute, to_simulate),
            (; choice=0.5, bet=2.0),
            distributions,
            EveryOutputGiven(),
            ScoringModel(),
        ) === (; choice=false, bet=false)
        @test CognitiveModeling.find_outputs_to_condition_on(
            (in_data, to_impute),
            (; choice=0.5, bet=2.0),
            distributions,
            EveryOutputGiven(),
            ScoringModel(),
        ) === (; choice=true, bet=false)

        #A value with a status is one to condition on only when it is in the data, and isn't a marker of another kind
        @test CognitiveModeling.is_value_to_condition_on(in_data, 0.5)
        @test !CognitiveModeling.is_value_to_condition_on(to_impute, 0.5) &&
            !CognitiveModeling.is_value_to_condition_on(to_simulate, 0.5) &&
            !CognitiveModeling.is_value_to_condition_on(
                RowValueStatus{Union{}}(CognitiveModeling.VALUE_NOT_IMPUTED),
                UnimputedMissingValue(),
            ) &&
            !CognitiveModeling.is_value_to_condition_on(
                RowValueStatus{Union{}}(CognitiveModeling.VALUE_NOT_GIVEN), NoValue()
            ) &&
            !CognitiveModeling.is_value_to_condition_on(
                RowValueStatus{Union{}}(CognitiveModeling.VALUE_IN_DATA), NoInitialValue()
            )

        #The same for the observations an environment gives
        @test find_outputs(
            (; reward=1.0), (; reward=NormalByHand(0.0, 1.0)), ScoringEnvironment()
        ) === (; reward=true)
        @test_throws "An environment model of type ScoringEnvironment gave no output reward on a timestep where the data has 1.0 for it." find_outputs(
            (; reward=1.0), (; reward=NoValue()), ScoringEnvironment()
        )
    end

    @testset "The distributions are stored in vectors typed by the first timestep, which are widened when a later one differs" begin
        to_score = CognitiveModeling.output_distributions_to_score
        initial = CognitiveModeling.initialize_output_distributions_for_conditioning(
            (; choice=NormalByHand(0.0, 1.0), bet=NoValue()), 3
        )
        @test initial.vectors.choice isa Vector{NormalByHand{Float64}} &&
            initial.vectors.bet isa Vector{Union{}}
        @test initial.n_stored === (; choice=0, bet=0)
        stored = CognitiveModeling.store_output_distributions_for_conditioning(
            initial,
            (; choice=NormalByHand(0.0, 1.0), bet=NoValue()),
            (; choice=true, bet=false),
        )
        @test stored.vectors.choice[1] == NormalByHand(0.0, 1.0)
        @test stored.n_stored === (; choice=1, bet=0)
        stored = CognitiveModeling.store_output_distributions_for_conditioning(
            stored,
            (; choice=NormalByHand(1.0, 1.0), bet=NormalByHand(2.0, 0.5)),
            (; choice=false, bet=true),
        )
        @test stored.vectors.bet isa Vector{NormalByHand{Float64}} &&
            stored.vectors.bet[1] == NormalByHand(2.0, 0.5)
        @test stored.n_stored === (; choice=1, bet=1)
        #A distribution of another type widens the vector
        stored = CognitiveModeling.store_output_distributions_for_conditioning(
            stored,
            (; choice=NormalByHand(1.0f0, 1.0f0), bet=NormalByHand(2.0, 0.5)),
            (; choice=true, bet=false),
        )

        #Only the distributions that were stored are scored
        distributions = to_score(stored)
        @test distributions.choice isa
            Vector{Union{NormalByHand{Float64},NormalByHand{Float32}}}
        @test distributions.choice == [NormalByHand(0.0, 1.0), NormalByHand(1.0f0, 1.0f0)]
        @test distributions.bet == [NormalByHand(2.0, 0.5)]
        @test isempty(to_score(initial).bet)
    end

    @testset "The vectors of distributions have a place for every timestep, so that storing them never moves a vector" begin
        distributions = (; choice=NormalByHand(0.0, 1.0))
        stored = CognitiveModeling.initialize_output_distributions_for_conditioning(
            distributions, 100
        )
        vector = stored.vectors.choice
        for _ in 1:100
            stored = CognitiveModeling.store_output_distributions_for_conditioning(
                stored, distributions, (; choice=true)
            )
        end
        distributions_to_score = CognitiveModeling.output_distributions_to_score(stored)
        @test distributions_to_score.choice === vector && length(vector) == 100
    end
end
