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


    expected_result = Dict{String, Any}("cuts" => Dict{String, Vector}("intercept" => [1, 2, 3], "coefficients" => [[1, 1, 1]]), "truncation" => Dict{String, Any}[Dict("bounds" => Dict{String, Any}[Dict("stage" => 2, "value" => [0.0, 120.0]), Dict("stage" => 3, "value" => [0.0, 120.0])], "id" => 1)], "engine" => Dict{String, Any}("kind" => "SDDPEngine", "params" => Dict{String, Dict{String}}("simulation" => Dict{String, Any}("num_simulated_series" => 1000, "parallel_scheme" => Dict{String, Any}("kind" => "Serial", "params" => Dict{Any, Any}())), "policy" => Dict{String, Dict{String, Any}}("convergence" => Dict("max_iterations" => args["max_iterations"], "min_iterations" => args["min_iterations"], "stopping_criteria" => Dict{String, Any}("kind" => "IterationLimit", "params" => Dict("num_iterations" => 128))), "risk_measure" => Dict("kind" => "Expectation", "params" => Dict{Any, Any}()), "parallel_scheme" => Dict("kind" => "Serial", "params" => Dict{Any, Any}())), "solver" => Dict{String, Any}("name" => args["solver"], "attributes" => Dict{Any, Any}()))), "inputs" => Dict{String, Any}("path" => "data", "files" => Dict("constraints" => "constraints.jsonc", "scenarios" => "scenarios.jsonc", "system" => "system.jsonc")))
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
            "num_iterations" => 128
        )
    )

    @assert actual_result_ldr == expected_result_ldr

    sddp_model = SDDPModel(problem, 0, 0, InSampleSimulationScheme(), [IterationLimit(1234567)], Expectation())
    actual_result_sddp = build_stopping_criteria_dict(sddp_model)
    expected_result_sddp = Dict(
        "kind" => "IterationLimit",
        "params" => Dict(
            "num_iterations" => 1234567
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
    @assert expected_intercept_result == actual_intercept_result
end

get_simulation_count_for_all_models()
build_stopping_criteria_dict_for_all_models()
build_stopping_criteria_dict_for_iteration_limit()
get_bounds_for_three_stages_two_normals()
build_main_dict_for_three_stages()
