using DataFrames
using CSV
using JSON
using Dates

function create_lab_config(model::Model)
    if length(model.problem.hydros) != 1
        error("multiple hydros not yet supported")
    end
    if typeof(model.problem.future_cost_function) != FCFCutsApproximation
        error("only approximating cuts for future cost function is supported")
    end

    main_dict = build_main_dict(model)
    buses_dataframe = build_buses_dataframe()
    constraints_dict = build_constraints_dict()
    graph_dict = build_graph_dict(model.problem.stages)
    hydros_dataframe = build_hydros_dataframe(model.problem)
    inflow_scenarios_dict = build_inflow_scenarios_dict(model.problem)
    lines_dataframe = build_lines_dataframe()
    load_dataframe = build_load_dataframe(model.problem)
    scenarios_dict = build_scenarios_dict(model)
    system_dict = build_system_dict()
    thermals_dataframe = build_thermals_dataframe(model.problem)
    cuts_dict = build_cuts_dict(model.problem)

    lab_config_dir = create_lab_config_dir()
    data_dir = joinpath(lab_config_dir, main_dict["inputs"]["path"])
    mkpath(data_dir)
    write_config_dict_to_json(lab_config_dir, "main.jsonc", main_dict)
    write_config_dict_to_json(lab_config_dir, "artificial_cuts.jsonc", cuts_dict)

    write_config_dict_to_json(data_dir, main_dict["inputs"]["files"]["scenarios"], scenarios_dict)
    write_config_dict_to_json(data_dir, main_dict["inputs"]["files"]["system"], system_dict)
    write_config_dict_to_json(data_dir, main_dict["inputs"]["files"]["constraints"], constraints_dict)
    write_config_dict_to_json(data_dir, scenarios_dict["graph"]["params"]["file"], graph_dict)
    write_config_dict_to_json(data_dir, scenarios_dict["inflow"]["stochastic_process"]["params"]["file"], inflow_scenarios_dict)
    write_config_dataframe_to_csv(data_dir, scenarios_dict["load"]["params"]["file"], load_dataframe)
    write_config_dataframe_to_csv(data_dir, system_dict["buses"]["file"], buses_dataframe)
    write_config_dataframe_to_csv(data_dir, system_dict["lines"]["file"], lines_dataframe)
    write_config_dataframe_to_csv(data_dir, system_dict["hydros"]["file"], hydros_dataframe)
    write_config_dataframe_to_csv(data_dir, system_dict["thermals"]["file"], thermals_dataframe)

    CONFIG.parameters[:lab_path] = lab_config_dir
    CONFIG.parameters[:lab_built] = true
    CONFIG.parameters[:lab_problem] = model.problem
    CONFIG.parameters[:lab_model] = model
    CONFIG.parameters[:lab_includes_sddp_config] = typeof(model) == SDDPModel
end

function write_config_dict_to_json(data_directory, destination_file_name, dict)
    write(joinpath(data_directory, destination_file_name), JSON.json(dict))
end

function write_config_dataframe_to_csv(data_directory, destination_file_name, dataframe)
    CSV.write(joinpath(data_directory, destination_file_name), dataframe)
end

function create_lab_config_dir()
    dir = joinpath(pwd(), "lab_config")
    mkpath(dir)
    return dir
end


function build_constraints_dict() return Dict() end

function get_jsonc(path)
    text = read(path, String)
    text = replace(text, r"(?m)//.*$" => "")
    data = JSON.parse(text)
    return data
end

get_csv = x -> CSV.read(x, DataFrame)
get_monthly_date(x; start = Date(2026, 1, 1)) = string(start + Month(x - 1))

function build_stopping_criteria_dict(model::Model)
    return build_stopping_criteria_dict(IterationLimit(12800))
end

# preciso atualizar para as outras stopping rules
function build_stopping_criteria_dict(stopping_rule::IterationLimit)
    return Dict(
        "kind" => "IterationLimit",
        "params" => Dict(
            "num_iterations" => stopping_rule.max_iterations
        )
    )
end

# function build_stopping_criteria_dict(model::SDDPModel)
#     return build_stopping_criteria_dict(model.stopping_rules[1])
# end

function get_simulation_count(model::LDRModel) return 1000 end
function get_simulation_count(model::SDDPModel) return model.simulation_count end

function get_cuts(future_cost_function::FCFCutsApproximation)
    return [collect(col) for col in eachcol(future_cost_function.coefficients)], future_cost_function.intercepts
end

function get_bounds(stages::Int, inflow_variables::Vector{Union{Nothing, InflowVariable}})
    bounds = Vector{Union{Vector{Float64}, Nothing}}()
    stages = Vector{Int}()
    for i in 1:length(inflow_variables)
        if inflow_variables[i] != nothing
            this_bound = inflow_variables[i].distribution.bounds
            push!(bounds, [this_bound[1], this_bound[2]])
            push!(stages, i)
        end
    end

    return bounds, stages
end

function get_risk_measure(risk_measure::Expectation)
    return Dict(
        "kind" => "Expectation",
        "params" => Dict()
    )
end

function get_risk_measure(risk_measure::CVaR)
    return Dict(
        "kind" => "CVaR",
        "params" => Dict(
            "alpha" => risk_measure.alpha,
            "lambda" => risk_measure.lambda
        )
    )
end

function get_risk_measure(model::LDRModel)
    return get_risk_measure(Expectation())
end

function get_risk_measure(model::SDDPModel)
    return get_risk_measure(model.risk_measure)
end

function build_main_dict(
    model::Model;
    path="data",
    min_iterations = 10,
    max_iterations = 12800,
    solver = "HiGHS"
)
    #path = CONFIG.parameters[:lab_path]
    files = Dict(
        "scenarios" => "scenarios.jsonc",
        "system" => "system.jsonc",
        "constraints" => "constraints.jsonc"
    )

    num_simulated_series = get_simulation_count(model)
    stopping_criteria = build_stopping_criteria_dict(model)
    coefficients, intercept = get_cuts(model.problem.future_cost_function)
    truncation_bounds, truncation_stages = get_bounds(model.problem.stages, model.problem.inflow_variables[1])
    #falta implementar esse método ainda para CVaR
    risk_measure = get_risk_measure(model)

    return Dict{String, Any}(
        "inputs" => Dict(
            "path" => path,
            "files" => Dict(
                "scenarios" => files["scenarios"],
                "system" => files["system"],
                "constraints" => files["constraints"]
            )
        ),

        "engine" => Dict(
            "kind" => "SDDPEngine",
            "params" => Dict(
                "policy" => Dict(
                    "convergence" => Dict(
                        "min_iterations" => min_iterations,
                        "max_iterations" => max_iterations,
                        "stopping_criteria" => stopping_criteria
                    ),
                    "risk_measure" => risk_measure,
                    "parallel_scheme" => Dict(
                        "kind" => "Serial",
                        "params" => Dict()
                    )
                ),

                "simulation" => Dict(
                    "num_simulated_series" => num_simulated_series,
                    "parallel_scheme" => Dict(
                        "kind" => "Serial",
                        "params" => Dict()
                    )
                ),

                "solver" => Dict(
                    "name" => solver,
                    "attributes" => Dict()
                )
            )
        ),

        "cuts" => Dict(
            "coefficients" => coefficients,
            "intercept" => intercept
        ),

        "truncation" => [
            Dict(
                "bounds" => [
                    Dict(
                        "stage" => stage,
                        "value" => truncation_bounds[i]
                    )
                    for (i, stage) in enumerate(truncation_stages)
                ],
                "id" => 1
            )
        ]
    )
end


function build_cuts_dict(problem::HydroDispatchProblem)
    stages = problem.stages
    cuts = problem.future_cost_function
    coefficients = cuts.coefficients
    intercepts = cuts.intercepts
    hydro_count = length(problem.hydros)

    cuts_dict = []
    function get_cut_element(stage)
        cut = Dict(
            "multi_cuts" => [],
            "node" => string(stage),
            "risk_set_cuts" => [],
            "single_cuts" => []
        )
        return cut
    end

    for i in 1:stages
        push!(cuts_dict, get_cut_element(i))
    end
    cuts_dict[end]["single_cuts"] = [
        Dict(
            "coefficients" => Dict(
                "STORAGE[$j]" => coefficients[i, j] for j in 1:hydro_count
            ),
            "intercept" => intercepts[i]
        )
        for i in 1:length(intercepts)
    ]
    return cuts_dict
end

function build_graph_dict(stages::Int)
    grap_dict = Dict(
        "nodes" => [],
        "edges" => [],
    )
    for i in 1:stages
        push!(
            grap_dict["nodes"],
            Dict(
                "id" => i,
                "stage" => i,
                "start_datetime" => get_monthly_date(i),
                "end_datetime" => get_monthly_date(i+1)
            )
        )

        if i != stages
            push!(
                grap_dict["edges"],
                Dict(
                    "source" => i,
                    "target" => i+1,
                    "probability" => 1.0,
                    "discount_rate" => 0.0
                )
            )
        end
    end
    return grap_dict
end

function build_distribution_dict(stage::Int, dist::TruncatedNormal)
    return Dict(
        "season" => stage,
        "kind" => "Normal",
        "parameters" => [dist.mean, dist.standard_deviation],
    )
end

function get_identity_matrix(n::Int)
    identity = zeros(n,n)
    for i in 1:n
        identity[i,i] = 1.0
    end
    return [collect(col) for col in eachcol(identity)]
end

function build_inflow_scenarios_dict(problem::HydroDispatchProblem)
    stages = problem.stages
    hydro_count = length(problem.hydros)
    infl_dict = Dict(
        "marginal_models" => [
            Dict(
                "id" => i,
                "distributions" => []
            )
            for i in 1:hydro_count
        ],
        "copulas" => []
    )
    for i in 1:stages
        for j in 1:hydro_count
            hydro_id = problem.hydros[j].id
            #gambiarra doida
            if problem.inflow_variables[hydro_id][i] == nothing
                current_distribution = TruncatedNormal(0., 0., (0.,0.))
            else
                current_distribution = problem.inflow_variables[hydro_id][i].distribution
            end

            push!(
                infl_dict["marginal_models"][j]["distributions"],
                build_distribution_dict(i, current_distribution)
            )
        end
        push!(
            infl_dict["copulas"],
            Dict(
                "season" => i,
                "kind" => "GaussianCopula",
                "parameters" => get_identity_matrix(hydro_count)
            )
        )

    end
    return infl_dict
end

function build_load_dataframe(problem::HydroDispatchProblem)
    stages = problem.stages
    loads = problem.loads
    load_csv = DataFrame(
        bus_id = Int[],
        stage_index = Int[],
        value = Float64[]
    )
    for i in 1:stages
        push!(load_csv, (1, i, loads[i]))
    end
    return load_csv
end

function get_branchings_count(model::LDRModel) return 100 end
function get_branchings_count(model::SDDPModel) return model.forward_branchings_count end

function build_scenarios_dict(model::Model; seed=42, initial_season=1)
    branchings = get_branchings_count(model)
    return Dict(
        "seed" => seed,
        "initial_season" => initial_season,
        "branchings" => branchings,
        "graph" => Dict(
            "params" => Dict(
                "file" => "graph.jsonc"
            )
        ),
        "inflow" => Dict(
            "stochastic_process" => Dict(
                "kind" => "Naive",
                "params" => Dict(
                    "file" => "inflow_scenarios.jsonc"
                )
            )
        ),
        "load" => Dict(
            "kind" => "DeterministicLoad",
            "params" => Dict(
                "file" => "load.csv"
            )
        )
    )
end


function build_buses_dataframe()
    return DataFrame(
        id = [1],
        name = ["hydrotoy1"],
        deficit_cost = [8000.0]
    )
end

function build_hydros_dataframe(problem::HydroDispatchProblem)
    hydro_count = length(problem.hydros)
    hydros_dataframe = DataFrame(
        id = Int[],
        name = String[],
        downstream_id = Missing[],
        bus_id = Int[],
        productivity = Int[],
        initial_storage = Float64[],
        min_storage = Float64[],
        max_storage = Float64[],
        min_generation = Float64[],
        max_generation = Float64[],
        spillage_penalty = Float64[]
    )
    for i in 1:hydro_count
        this_hydro = problem.hydros[i]
        push!(hydros_dataframe,
              (
                  this_hydro.id,
                  "UHE$(this_hydro.id)",
                  missing,
                  1,
                  1.0,
                  this_hydro.initial_storage,
                  this_hydro.min_storage,
                  this_hydro.max_storage,
                  0.0,
                  this_hydro.max_generation,
                  0.0
              )
        )
    end
    return hydros_dataframe
end

function build_thermals_dataframe(problem::HydroDispatchProblem)
    thermal_count = length(problem.thermals)
    thermals_dataframe = DataFrame(
        id = Int[],
        name = String[],
        bus_id = Int[],
        min_generation = Float64[],
        max_generation = Float64[],
        cost = Float64[]
    )
    for i in 1:thermal_count
        this_thermal = problem.thermals[i]
        push!(thermals_dataframe,
              (
                  this_thermal.id,
                  "UTE$(this_thermal.id)",
                  1,
                  0.0,
                  this_thermal.max_generation,
                  this_thermal.cost
              )
        )
    end
    return thermals_dataframe
end

function build_lines_dataframe()
    return DataFrame(
        id = Int[],
        name = String[],
        source_bus_id = Int[],
        target_bus_id = Int[],
        capacity = Float64[],
        exchange_penalty = Float64[]
    )
end

function build_system_dict(; deficit_cost=8000.0)
    return Dict(
        "buses" => Dict(
            "file" => "buses.csv",
            "default_values" => Dict(
                "deficit_cost" => deficit_cost
            )
        ),
        "lines" => Dict(
            "file" => "lines.csv",
            "default_values" => Dict(
                "exchange_penalty" => 0.01
            )
        ),
        "hydros" => Dict(
            "file" => "hydros.csv",
            "default_values" => Dict(
                "downstream_id" => 0,
                "productivity" => 1.0,
                "spillage_penalty" => 0.0
            )
        ),
        "thermals" => Dict(
            "file" => "thermals.csv",
            "default_values" => Dict{String, Any}()
        )
    )
end
