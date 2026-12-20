using Pkg
Pkg.activate("..")

include("../results.jl")
include("../models.jl")


using .Results
using .Models:
    Model,
    LDRModel,
    SDDPModel,
    SumBreakpoints,
    CombinatorialBreakpoints,
    Expectation,
    CVaR,
    StoppingRule,
    IterationLimit,
    InSampleSimulationScheme,
    OutOfSampleSimulationScheme
using .Problem: InflowVariable,
    FCFCutsApproximation,
    HydroDispatchProblem,
    Hydro,
    Thermal,
    InflowVariable,
    TruncatedNormal

mutable struct LabConfig
    parameters::Dict{Symbol, Any}
end

const CONFIG = LabConfig(Dict{Symbol, Any}())
CONFIG.parameters[:lab_path] = nothing
CONFIG.parameters[:lab_built] = false
CONFIG.parameters[:lab_problem] = nothing
CONFIG.parameters[:lab_includes_sddp_config] = false

include("../builder_utils.jl")

function build_main_dict_for_three_stages()
    problem = HydroDispatchProblem(
        3,
        [Hydro(1, 100, 0, 300, 100)],
        [Thermal(1, 50, 300)],
        Dict(
            1 => 70,
            2 => 70,
            3 => 80
        ),
        Dict(
            1 => [
                nothing,
                InflowVariable(:inflow2, Main.Problem.TruncatedNormal(60, 20, (0,120)), 1, 2),
                InflowVariable(:inflow2, Main.Problem.TruncatedNormal(60, 20, (0,120)), 1, 2)
            ]
        ),
        FCFCutsApproximation([1.0; 1.0; 1.0;;], [1,2,3])
    )
    model = LDRModel(problem, 5, Vector{CombinatorialBreakpoints}())

    args = Dict(
        "min_iterations" => 10,
        "max_iterations" => 12800,
        "solver" => "HiGHS"
    )


    expected_result = Dict{String, Any}("cuts" => Dict{String, Vector}("intercept" => [1, 2, 3], "coefficients" => [[1, 1, 1]]), "truncation" => Dict{String, Any}[Dict("bounds" => Dict{String, Any}[Dict("stage" => 2, "value" => [0.0, 120.0]), Dict("stage" => 3, "value" => [0.0, 120.0])], "id" => 1)], "engine" => Dict{String, Any}("kind" => "SDDPEngine", "params" => Dict{String, Dict{String}}("simulation" => Dict{String, Any}("num_simulated_series" => 1000, "parallel_scheme" => Dict{String, Any}("kind" => "Serial", "params" => Dict{Any, Any}())), "policy" => Dict{String, Dict{String, Any}}("convergence" => Dict("max_iterations" => args["max_iterations"], "min_iterations" => args["min_iterations"], "stopping_criteria" => Dict{String, Any}("kind" => "IterationLimit", "params" => Dict("num_iterations" => 12800))), "risk_measure" => Dict("kind" => "Expectation", "params" => Dict{Any, Any}()), "parallel_scheme" => Dict("kind" => "Serial", "params" => Dict{Any, Any}())), "solver" => Dict{String, Any}("name" => args["solver"], "attributes" => Dict{Any, Any}()))), "inputs" => Dict{String, Any}("path" => "data", "files" => Dict("constraints" => "constraints.jsonc", "scenarios" => "scenarios.jsonc", "system" => "system.jsonc")))
    actual_result = build_main_dict(
        model;
        min_iterations = args["min_iterations"],
        max_iterations = args["max_iterations"],
        solver = args["solver"]
    )
    @assert expected_result == actual_result

    create_lab_config(model)
end

function get_bounds_for_three_stages_two_normals()
    stages = 3
    inflow_variables = [
                nothing,
                InflowVariable(:inflow2, Main.Problem.TruncatedNormal(60, 20, (0,120)), 1, 2),
                InflowVariable(:inflow2, Main.Problem.TruncatedNormal(60, 20, (2,29)), 1, 2)
            ]
    actual_bounds_result, actual_stages_result = get_bounds(stages, inflow_variables)
    expected_bound_result = [[0.,120.], [2.,29.]]
    expected_stages_result = [2,3]
    @assert actual_bounds_result == expected_bound_result
    @assert actual_stages_result == expected_stages_result
end

function build_stopping_criteria_dict_for_iteration_limit()
    stopping_rule = IterationLimit(1234567)
    actual_result_iteration_limit = build_stopping_criteria_dict(stopping_rule)
    expected_result_iteration_limit = Dict(
        "kind" => "IterationLimit",
        "params" => Dict(
            "num_iterations" => 1234567
        )
    )

    @assert actual_result_iteration_limit == expected_result_iteration_limit
end

function build_stopping_criteria_dict_for_all_models()
    problem = HydroDispatchProblem(
        0,
        Vector{Hydro}(),
        Vector{Thermal}(),
        Dict{Int,Float64}(),
        Dict{Int,Vector{Union{InflowVariable,Nothing}}}(),
        FCFCutsApproximation(Matrix{Float64}(undef, 0, 0), Vector{Float64}())
    )
    ldr_model = LDRModel(problem, 0, Vector{CombinatorialBreakpoints}())
    actual_result_ldr = build_stopping_criteria_dict(ldr_model)
    expected_result_ldr = Dict(
        "kind" => "IterationLimit",
        "params" => Dict(
            "num_iterations" => 12800
        )
    )

    @assert actual_result_ldr == expected_result_ldr

    sddp_model = SDDPModel(problem, 0, 0, InSampleSimulationScheme(), [IterationLimit(1234567)], Expectation())
    actual_result_sddp = build_stopping_criteria_dict(sddp_model)
    expected_result_sddp = Dict(
        "kind" => "IterationLimit",
        "params" => Dict(
            "num_iterations" => 12800
        )
    )

    @assert actual_result_sddp == expected_result_sddp
end

function get_simulation_count_for_all_models()
    problem = HydroDispatchProblem(
        0,
        Vector{Hydro}(),
        Vector{Thermal}(),
        Dict{Int,Float64}(),
        Dict{Int,Vector{Union{InflowVariable,Nothing}}}(),
        FCFCutsApproximation(Matrix{Float64}(undef, 0, 0), Vector{Float64}())
    )
    ldr_model = LDRModel(problem, 0, Vector{CombinatorialBreakpoints}())
    actual_result_ldr = get_simulation_count(ldr_model)
    expected_result_ldr = 1000

    @assert actual_result_ldr == expected_result_ldr

    sddp_model = SDDPModel(problem, 0, 1234987, InSampleSimulationScheme(), Vector{StoppingRule}(), Expectation())
    actual_result_sddp = get_simulation_count(sddp_model)
    expected_result_sddp = 1234987

    @assert actual_result_sddp == expected_result_sddp
end

function get_cuts_one_hydro_ten_cuts()
    coefficients = [11.; 32.; 11.; 76.; 33.; 44.; 11.; 0.; 87.; 100.;;]
    intercept = [1., 2., 7., 6., 5., 4., 3., 0., 1., 12345.]
    future_cost_function = FCFCutsApproximation(coefficients, intercept)
    actual_coefficients_result, actual_intercept_result = get_cuts(future_cost_function)
    expected_coefficients_result = [[11., 32., 11., 76., 33., 44., 11., 0., 87., 100.]]
    expected_intercepts_result = intercept
    @assert expected_coefficients_result == actual_coefficients_result
    @assert expected_intercepts_result == actual_intercept_result
end

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# Small problem used by most of the tests below: 1 hydro, 1 thermal, stage 1
# deterministic and every other stage with the same truncated normal inflow.
function make_problem(; stages = 3, hydros = [Hydro(1, 100, 0, 300, 100)])
    distribution = Main.Problem.TruncatedNormal(60, 20, (0, 120))
    inflow_variables = Dict(
        hydro.id => Union{InflowVariable,Nothing}[
            i == 1 ? nothing : InflowVariable(:inflow2, distribution, hydro.id, 2)
            for i in 1:stages
        ]
        for hydro in hydros
    )
    return HydroDispatchProblem(
        stages,
        hydros,
        [Thermal(1, 50, 300)],
        Dict(i => 70.0 + i for i in 1:stages),
        inflow_variables,
        FCFCutsApproximation([1.0; 2.0;;], [10.0, 20.0])
    )
end

function throws(f)
    try
        f()
    catch
        return true
    end
    return false
end

# ---------------------------------------------------------------------------
# get_cuts
# ---------------------------------------------------------------------------

function get_cuts_two_hydros_three_cuts()
    coefficients = [1. 10.; 2. 20.; 3. 30.]
    intercept = [5., 6., 7.]
    actual_coefficients, actual_intercept = get_cuts(FCFCutsApproximation(coefficients, intercept))

    # one vector per hydro (column), one entry per cut (row)
    @assert actual_coefficients == [[1., 2., 3.], [10., 20., 30.]]
    @assert actual_intercept == intercept
end

# ---------------------------------------------------------------------------
# get_bounds
# ---------------------------------------------------------------------------

function get_bounds_all_nothing()
    inflow_variables = Union{Nothing, InflowVariable}[nothing, nothing, nothing]
    actual_bounds, actual_stages = get_bounds(3, inflow_variables)
    @assert isempty(actual_bounds)
    @assert isempty(actual_stages)
end

function get_bounds_skips_nothing_in_the_middle()
    inflow_variables = Union{Nothing, InflowVariable}[
        InflowVariable(:inflow1, Main.Problem.TruncatedNormal(10, 1, (1, 2)), 1, 1),
        nothing,
        InflowVariable(:inflow3, Main.Problem.TruncatedNormal(10, 1, (3, 4)), 1, 3)
    ]
    actual_bounds, actual_stages = get_bounds(3, inflow_variables)
    @assert actual_bounds == [[1., 2.], [3., 4.]]
    @assert actual_stages == [1, 3]
end

# ---------------------------------------------------------------------------
# get_risk_measure
# ---------------------------------------------------------------------------

function get_risk_measure_for_all_models()
    problem = make_problem()
    expected_expectation = Dict("kind" => "Expectation", "params" => Dict())

    @assert get_risk_measure(Expectation()) == expected_expectation

    cvar = CVaR(0.3, 0.7)
    expected_cvar = Dict(
        "kind" => "CVaR",
        "params" => Dict("alpha" => cvar.alpha, "lambda" => cvar.lambda)
    )
    @assert get_risk_measure(cvar) == expected_cvar

    # LDR models always use the expectation
    ldr_model = LDRModel(problem, 0, Vector{CombinatorialBreakpoints}())
    @assert get_risk_measure(ldr_model) == expected_expectation

    # SDDP models forward to their own risk measure
    sddp_expectation = SDDPModel(problem, 0, 0, InSampleSimulationScheme(), Vector{StoppingRule}(), Expectation())
    @assert get_risk_measure(sddp_expectation) == expected_expectation

    sddp_cvar = SDDPModel(problem, 0, 0, InSampleSimulationScheme(), Vector{StoppingRule}(), cvar)
    @assert get_risk_measure(sddp_cvar) == expected_cvar
end

# ---------------------------------------------------------------------------
# get_branchings_count
# ---------------------------------------------------------------------------

function get_branchings_count_for_all_models()
    problem = make_problem()
    ldr_model = LDRModel(problem, 0, Vector{CombinatorialBreakpoints}())
    @assert get_branchings_count(ldr_model) == 100

    sddp_model = SDDPModel(problem, 37, 0, InSampleSimulationScheme(), Vector{StoppingRule}(), Expectation())
    @assert get_branchings_count(sddp_model) == 37
end

# ---------------------------------------------------------------------------
# get_monthly_date / get_identity_matrix / build_distribution_dict
# ---------------------------------------------------------------------------

function get_monthly_date_default_and_custom_start()
    @assert get_monthly_date(1) == "2026-01-01"
    @assert get_monthly_date(2) == "2026-02-01"
    @assert get_monthly_date(12) == "2026-12-01"
    # crosses the year boundary
    @assert get_monthly_date(13) == "2027-01-01"
    @assert get_monthly_date(3; start = Date(2030, 11, 1)) == "2031-01-01"
end

function get_identity_matrix_sizes()
    @assert get_identity_matrix(1) == [[1.0]]
    @assert get_identity_matrix(3) == [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]]
    @assert length(get_identity_matrix(5)) == 5
end

function build_distribution_dict_for_truncated_normal()
    distribution = Main.Problem.TruncatedNormal(60, 20, (0, 120))
    actual_result = build_distribution_dict(4, distribution)
    expected_result = Dict(
        "season" => 4,
        "kind" => "Normal",
        "parameters" => [distribution.mean, distribution.standard_deviation]
    )
    @assert actual_result == expected_result
end

# ---------------------------------------------------------------------------
# build_graph_dict
# ---------------------------------------------------------------------------

function build_graph_dict_for_three_stages()
    graph = build_graph_dict(3)

    expected_nodes = [
        Dict("id" => 1, "stage" => 1, "start_datetime" => "2026-01-01", "end_datetime" => "2026-02-01"),
        Dict("id" => 2, "stage" => 2, "start_datetime" => "2026-02-01", "end_datetime" => "2026-03-01"),
        Dict("id" => 3, "stage" => 3, "start_datetime" => "2026-03-01", "end_datetime" => "2026-04-01")
    ]
    # N stages -> N - 1 edges, linking each stage to the next one
    expected_edges = [
        Dict("source" => 1, "target" => 2, "probability" => 1.0, "discount_rate" => 0.0),
        Dict("source" => 2, "target" => 3, "probability" => 1.0, "discount_rate" => 0.0)
    ]
    @assert graph["nodes"] == expected_nodes
    @assert graph["edges"] == expected_edges
end

function build_graph_dict_for_single_stage_has_no_edges()
    graph = build_graph_dict(1)
    @assert length(graph["nodes"]) == 1
    @assert isempty(graph["edges"])
end

# ---------------------------------------------------------------------------
# build_cuts_dict
# ---------------------------------------------------------------------------

function build_cuts_dict_puts_cuts_only_in_last_stage()
    cuts_dict = build_cuts_dict(make_problem(stages = 3))

    @assert length(cuts_dict) == 3
    @assert [cut["node"] for cut in cuts_dict] == ["1", "2", "3"]
    for cut in cuts_dict
        @assert cut["multi_cuts"] == []
        @assert cut["risk_set_cuts"] == []
    end
    @assert cuts_dict[1]["single_cuts"] == []
    @assert cuts_dict[2]["single_cuts"] == []

    expected_single_cuts = [
        Dict("coefficients" => Dict("STORAGE[1]" => 1.0), "intercept" => 10.0),
        Dict("coefficients" => Dict("STORAGE[1]" => 2.0), "intercept" => 20.0)
    ]
    @assert cuts_dict[3]["single_cuts"] == expected_single_cuts
end

function build_cuts_dict_for_single_stage()
    cuts_dict = build_cuts_dict(make_problem(stages = 1))
    @assert length(cuts_dict) == 1
    @assert length(cuts_dict[1]["single_cuts"]) == 2
end

# ---------------------------------------------------------------------------
# build_inflow_scenarios_dict
# ---------------------------------------------------------------------------

function build_inflow_scenarios_dict_for_three_stages()
    problem = make_problem(stages = 3)
    distribution = problem.inflow_variables[1][2].distribution
    result = build_inflow_scenarios_dict(problem)

    @assert length(result["marginal_models"]) == 1
    @assert result["marginal_models"][1]["id"] == 1

    distributions = result["marginal_models"][1]["distributions"]
    @assert length(distributions) == 3
    # stage 1 has no inflow variable, so it is filled with an all-zero normal
    @assert distributions[1] == Dict("season" => 1, "kind" => "Normal", "parameters" => [0., 0.])
    for stage in 2:3
        @assert distributions[stage] == Dict(
            "season" => stage,
            "kind" => "Normal",
            "parameters" => [distribution.mean, distribution.standard_deviation]
        )
    end

    # one gaussian copula per stage, identity with 1 hydro
    @assert length(result["copulas"]) == 3
    for stage in 1:3
        @assert result["copulas"][stage] == Dict(
            "season" => stage,
            "kind" => "GaussianCopula",
            "parameters" => [[1.0]]
        )
    end
end

# ---------------------------------------------------------------------------
# build_*_dataframe
# ---------------------------------------------------------------------------

function build_load_dataframe_for_three_stages()
    problem = make_problem(stages = 3)
    df = build_load_dataframe(problem)

    @assert names(df) == ["bus_id", "stage_index", "value"]
    @assert nrow(df) == 3
    @assert df.bus_id == [1, 1, 1]
    @assert df.stage_index == [1, 2, 3]
    @assert df.value == [problem.loads[1], problem.loads[2], problem.loads[3]]
end

function build_buses_dataframe_is_single_bus()
    df = build_buses_dataframe()
    @assert names(df) == ["id", "name", "deficit_cost"]
    @assert nrow(df) == 1
    @assert df.id == [1]
    @assert df.name == ["hydrotoy1"]
    @assert df.deficit_cost == [8000.0]
end

function build_lines_dataframe_is_empty_with_columns()
    df = build_lines_dataframe()
    @assert nrow(df) == 0
    @assert names(df) == [
        "id", "name", "source_bus_id", "target_bus_id", "capacity", "exchange_penalty"
    ]
end

function build_hydros_dataframe_for_one_hydro()
    problem = make_problem()
    hydro = problem.hydros[1]
    df = build_hydros_dataframe(problem)

    @assert nrow(df) == 1
    @assert names(df) == [
        "id", "name", "downstream_id", "bus_id", "productivity", "initial_storage",
        "min_storage", "max_storage", "min_generation", "max_generation", "spillage_penalty"
    ]
    @assert df.id == [hydro.id]
    @assert df.name == ["UHE$(hydro.id)"]
    @assert ismissing(df.downstream_id[1])
    @assert df.bus_id == [1]
    @assert df.initial_storage == [hydro.initial_storage]
    @assert df.min_storage == [hydro.min_storage]
    @assert df.max_storage == [hydro.max_storage]
    @assert df.min_generation == [0.0]
    @assert df.max_generation == [hydro.max_generation]
    @assert df.spillage_penalty == [0.0]
end

function build_hydros_dataframe_for_two_hydros()
    hydros = [Hydro(1, 100, 0, 300, 100), Hydro(2, 50, 0, 200, 80)]
    df = build_hydros_dataframe(make_problem(hydros = hydros))
    @assert nrow(df) == 2
    @assert df.id == [1, 2]
    @assert df.name == ["UHE1", "UHE2"]
end

function build_thermals_dataframe_for_one_thermal()
    problem = make_problem()
    thermal = problem.thermals[1]
    df = build_thermals_dataframe(problem)

    @assert names(df) == ["id", "name", "bus_id", "min_generation", "max_generation", "cost"]
    @assert nrow(df) == 1
    @assert df.id == [thermal.id]
    @assert df.name == ["UTE$(thermal.id)"]
    @assert df.bus_id == [1]
    @assert df.min_generation == [0.0]
    @assert df.max_generation == [thermal.max_generation]
    @assert df.cost == [thermal.cost]
end

# ---------------------------------------------------------------------------
# build_scenarios_dict / build_system_dict / build_constraints_dict
# ---------------------------------------------------------------------------

function build_scenarios_dict_defaults_and_overrides()
    problem = make_problem()
    ldr_model = LDRModel(problem, 0, Vector{CombinatorialBreakpoints}())

    result = build_scenarios_dict(ldr_model)
    expected_result = Dict(
        "seed" => 42,
        "initial_season" => 1,
        "branchings" => 100,
        "graph" => Dict("params" => Dict("file" => "graph.jsonc")),
        "inflow" => Dict(
            "stochastic_process" => Dict(
                "kind" => "Naive",
                "params" => Dict("file" => "inflow_scenarios.jsonc")
            )
        ),
        "load" => Dict(
            "kind" => "DeterministicLoad",
            "params" => Dict("file" => "load.csv")
        )
    )
    @assert result == expected_result

    sddp_model = SDDPModel(problem, 25, 0, InSampleSimulationScheme(), Vector{StoppingRule}(), Expectation())
    custom = build_scenarios_dict(sddp_model; seed = 7, initial_season = 3)
    @assert custom["seed"] == 7
    @assert custom["initial_season"] == 3
    @assert custom["branchings"] == 25
end

function build_system_dict_defaults_and_deficit_cost()
    result = build_system_dict()
    @assert Set(keys(result)) == Set(["buses", "lines", "hydros", "thermals"])
    @assert result["buses"]["file"] == "buses.csv"
    @assert result["lines"]["file"] == "lines.csv"
    @assert result["hydros"]["file"] == "hydros.csv"
    @assert result["thermals"]["file"] == "thermals.csv"
    @assert result["buses"]["default_values"] == Dict("deficit_cost" => 8000.0)
    @assert result["lines"]["default_values"] == Dict("exchange_penalty" => 0.01)
    @assert result["hydros"]["default_values"] == Dict(
        "downstream_id" => 0, "productivity" => 1.0, "spillage_penalty" => 0.0
    )
    @assert isempty(result["thermals"]["default_values"])

    custom = build_system_dict(deficit_cost = 123.5)
    @assert custom["buses"]["default_values"]["deficit_cost"] == 123.5
end

function build_constraints_dict_is_empty()
    @assert build_constraints_dict() == Dict()
end

# ---------------------------------------------------------------------------
# build_main_dict: non-default arguments
# ---------------------------------------------------------------------------

function build_main_dict_with_custom_path_and_sddp_model()
    problem = make_problem(stages = 3)
    cvar = CVaR(0.3, 0.7)
    model = SDDPModel(problem, 5, 321, InSampleSimulationScheme(), [IterationLimit(99)], cvar)

    result = build_main_dict(model; path = "other_dir", min_iterations = 3, max_iterations = 4, solver = "Clp")

    @assert result["inputs"]["path"] == "other_dir"
    policy = result["engine"]["params"]["policy"]
    @assert policy["convergence"]["min_iterations"] == 3
    @assert policy["convergence"]["max_iterations"] == 4
    @assert policy["convergence"]["stopping_criteria"] == Dict(
        "kind" => "IterationLimit", "params" => Dict("num_iterations" => 12800)
    )
    @assert policy["risk_measure"] == get_risk_measure(cvar)
    @assert result["engine"]["params"]["simulation"]["num_simulated_series"] == 321
    @assert result["engine"]["params"]["solver"]["name"] == "Clp"

    # cuts and truncation come from the problem
    @assert result["cuts"]["intercept"] == [10.0, 20.0]
    @assert result["cuts"]["coefficients"] == [[1.0, 2.0]]
    @assert result["truncation"][1]["bounds"] == [
        Dict("stage" => 2, "value" => [0.0, 120.0]),
        Dict("stage" => 3, "value" => [0.0, 120.0])
    ]
end

# ---------------------------------------------------------------------------
# File IO helpers (all run inside a temporary directory)
# ---------------------------------------------------------------------------

function get_jsonc_strips_comments()
    mktempdir() do dir
        path = joinpath(dir, "file.jsonc")
        write(path, """
        // a full-line comment
        {
            "a": 1, // trailing comment
            "b": [1, 2, 3]
        }
        """)
        @assert get_jsonc(path) == Dict("a" => 1, "b" => [1, 2, 3])
    end
end

function write_config_dict_to_json_roundtrip()
    mktempdir() do dir
        dict = Dict("a" => 1, "b" => [1.5, 2.5], "c" => Dict("d" => "e"))
        write_config_dict_to_json(dir, "out.jsonc", dict)
        @assert isfile(joinpath(dir, "out.jsonc"))
        @assert get_jsonc(joinpath(dir, "out.jsonc")) == dict
    end
end

function write_config_dataframe_to_csv_roundtrip()
    mktempdir() do dir
        df = DataFrame(id = [1, 2], name = ["x", "y"], value = [1.5, 2.5])
        write_config_dataframe_to_csv(dir, "out.csv", df)
        @assert isfile(joinpath(dir, "out.csv"))
        read_back = get_csv(joinpath(dir, "out.csv"))
        @assert names(read_back) == names(df)
        @assert read_back.id == df.id
        @assert read_back.name == df.name
        @assert read_back.value == df.value
    end
end

function create_lab_config_dir_creates_directory_in_pwd()
    mktempdir() do dir
        cd(dir) do
            lab_dir = create_lab_config_dir()
            @assert isdir(lab_dir)
            @assert basename(lab_dir) == "lab_config"
            # calling it twice must not fail
            @assert create_lab_config_dir() == lab_dir
        end
    end
end

# ---------------------------------------------------------------------------
# create_lab_config
# ---------------------------------------------------------------------------

function create_lab_config_writes_all_files_and_updates_config()
    mktempdir() do dir
        cd(dir) do
            CONFIG.parameters[:lab_built] = false
            CONFIG.parameters[:lab_path] = nothing
            CONFIG.parameters[:lab_problem] = nothing
            CONFIG.parameters[:lab_includes_sddp_config] = false

            problem = make_problem(stages = 3)
            model = LDRModel(problem, 0, Vector{CombinatorialBreakpoints}())
            create_lab_config(model)

            lab_dir = joinpath(dir, "lab_config")
            data_dir = joinpath(lab_dir, "data")
            for file in ["main.jsonc", "artificial_cuts.jsonc"]
                @assert isfile(joinpath(lab_dir, file)) "missing $file"
            end
            for file in [
                "scenarios.jsonc", "system.jsonc", "constraints.jsonc", "graph.jsonc",
                "inflow_scenarios.jsonc", "load.csv", "buses.csv", "lines.csv",
                "hydros.csv", "thermals.csv"
            ]
                @assert isfile(joinpath(data_dir, file)) "missing data/$file"
            end

            # content written to disk is what the builders return
            @assert get_jsonc(joinpath(lab_dir, "main.jsonc")) == JSON.parse(JSON.json(build_main_dict(model)))
            @assert get_jsonc(joinpath(data_dir, "graph.jsonc")) == JSON.parse(JSON.json(build_graph_dict(3)))
            @assert nrow(get_csv(joinpath(data_dir, "load.csv"))) == 3

            # global config is updated
            @assert CONFIG.parameters[:lab_built] == true
            @assert isdir(CONFIG.parameters[:lab_path])
            @assert CONFIG.parameters[:lab_problem] === problem
            @assert CONFIG.parameters[:lab_includes_sddp_config] == false
        end
    end
end

function create_lab_config_flags_sddp_models()
    mktempdir() do dir
        cd(dir) do
            problem = make_problem(stages = 3)
            model = SDDPModel(problem, 5, 10, InSampleSimulationScheme(), [IterationLimit(10)], Expectation())
            create_lab_config(model)
            @assert CONFIG.parameters[:lab_includes_sddp_config] == true
        end
    end
end

function create_lab_config_rejects_multiple_hydros()
    mktempdir() do dir
        cd(dir) do
            hydros = [Hydro(1, 100, 0, 300, 100), Hydro(2, 50, 0, 200, 80)]
            model = LDRModel(make_problem(hydros = hydros), 0, Vector{CombinatorialBreakpoints}())
            @assert throws(() -> create_lab_config(model))
            # nothing must be written when validation fails
            @assert !isdir(joinpath(dir, "lab_config"))
        end
    end
end

# ---------------------------------------------------------------------------
# Run everything
# ---------------------------------------------------------------------------

# original tests
get_simulation_count_for_all_models()
build_stopping_criteria_dict_for_all_models()
build_stopping_criteria_dict_for_iteration_limit()
get_bounds_for_three_stages_two_normals()
build_main_dict_for_three_stages()
get_cuts_one_hydro_ten_cuts()

# new tests
get_cuts_two_hydros_three_cuts()
get_bounds_all_nothing()
get_bounds_skips_nothing_in_the_middle()
get_risk_measure_for_all_models()
get_branchings_count_for_all_models()
get_monthly_date_default_and_custom_start()
get_identity_matrix_sizes()
build_distribution_dict_for_truncated_normal()
build_graph_dict_for_three_stages()
build_graph_dict_for_single_stage_has_no_edges()
build_cuts_dict_puts_cuts_only_in_last_stage()
build_cuts_dict_for_single_stage()
build_inflow_scenarios_dict_for_three_stages()
build_load_dataframe_for_three_stages()
build_buses_dataframe_is_single_bus()
build_lines_dataframe_is_empty_with_columns()
build_hydros_dataframe_for_one_hydro()
build_hydros_dataframe_for_two_hydros()
build_thermals_dataframe_for_one_thermal()
build_scenarios_dict_defaults_and_overrides()
build_system_dict_defaults_and_deficit_cost()
build_constraints_dict_is_empty()
build_main_dict_with_custom_path_and_sddp_model()
get_jsonc_strips_comments()
write_config_dict_to_json_roundtrip()
write_config_dataframe_to_csv_roundtrip()
create_lab_config_dir_creates_directory_in_pwd()
create_lab_config_writes_all_files_and_updates_config()
create_lab_config_flags_sddp_models()
create_lab_config_rejects_multiple_hydros()

println("builder_utils: all tests passed")
