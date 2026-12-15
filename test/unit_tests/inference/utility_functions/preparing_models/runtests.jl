@testset "Preparing models" begin
    include("prepare_full_model.jl")
    include("prepare_session_data.jl")
    include("data_columns.jl")
    include("split_table_into_sessions.jl")
    include("rows_of_data.jl")
    include("include_environment_in_session.jl")
    include("check_session_identifiers.jl")
    include("read_session_columns.jl")
    include("display_sessions.jl")
end
