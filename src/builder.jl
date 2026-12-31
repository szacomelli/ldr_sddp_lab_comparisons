module Builder

using ..Results
using ..Problem
using ..Models

using MathOptInterface: AbstractOptimizer
using LinearDecisionRules
using SDDP
using SDDPlab
using lab2ldr
using JuMP

import ..Models: Model, LDRModel, SDDPModel

include("builder_utils.jl")

abstract type Optimizer end
struct MOIOptimizer <: Optimizer
    concrete_optimizer::Any
end

abstract type Runnable <: Any end
function run(::Runnable) end

struct LDRRunnable <: Runnable
    concrete_model::JuMP.Model
end
Base.broadcastable(c::LDRRunnable) = Ref(c)

struct SDDPRunnable <: Runnable
    concrete_model::SDDP.PolicyGraph
    lab_study::SDDPlab.Study
    lab_model::SDDPlab.Engines.SDDPModel
    stopping_rules::Vector{<:SDDP.AbstractStoppingRule}
    simulation_scheme::SimulationSampleScheme
end
Base.broadcastable(c::SDDPRunnable) = Ref(c)

# --------------- builder

function builder(::Model, ::Optimizer) end

mutable struct LabConfig
    parameters::Dict{Symbol, Any}
end

const CONFIG = LabConfig(Dict{Symbol, Any}())
CONFIG.parameters[:lab_path] = nothing
CONFIG.parameters[:lab_built] = false
CONFIG.parameters[:lab_problem] = nothing
CONFIG.parameters[:lab_model] = nothing
CONFIG.parameters[:lab_includes_sddp_config] = false

function translate_inflow_variable_to_var_ref(runnable::LDRRunnable, var::InflowVariable)
    m = runnable.concrete_model
    stage = var.stage
    hydro_id = var.hydro_id
    inflow = m[Symbol("INFLOW_" * string(stage))]
    if inflow isa JuMP.VariableRef
        return inflow
    else
        return inflow[hydro_id]
    end
end

function add_breakpoints_to_variable(m::JuMP.Model, affine_expr, breakpoints_count)
    LinearDecisionRules.Experimental.set_breakpoints(m, affine_expr, breakpoints_count)
end

function is_uncertain(variable::InflowVariable)
    return variable.distribution.standard_deviation != 0
end

function add_combinatorial_breakpoints!(runnable::LDRRunnable, sum_bp::SumBreakpoints)
    inflow_variables = sum_bp.variables
    breakpoints_count = sum_bp.breakpoints_count
    var_refs = Vector{JuMP.VariableRef}()
    for i in 1:length(inflow_variables)
        if is_uncertain(inflow_variables[i])
            var_ref = translate_inflow_variable_to_var_ref(runnable, inflow_variables[i])
            push!(var_refs, var_ref)
        end
    end
    isempty(var_refs) && return nothing
    add_breakpoints_to_variable(runnable.concrete_model, sum(var_refs), breakpoints_count)
end

function add_combinatorial_breakpoints!(runnable::LDRRunnable, combinatorial_breakpoints::Vector{<:CombinatorialBreakpoints})
    add_combinatorial_breakpoints!.(Ref(runnable), combinatorial_breakpoints)
end

function add_combinatorial_breakpoints!(runnable::LDRRunnable, model::LDRModel)
    add_combinatorial_breakpoints!(runnable, model.combinatorial_breakpoints)
end

function builder(model::LDRModel, optimizer::MOIOptimizer)
    if !(CONFIG.parameters[:lab_built] && CONFIG.parameters[:lab_problem] == model.problem)
        @info("Creating SDDPlab config files")
        create_lab_config(model)
        if !(CONFIG.parameters[:lab_built] && CONFIG.parameters[:lab_problem] == model.problem)
            error("it was not possible to create the configuration of SDDPlab")
        end
    end

    @info("Building LDRInstance")
    concrete_model = build_model(CONFIG.parameters[:lab_path], optimizer.concrete_optimizer; n_breakpoints = model.simple_breakpoints_count)
    runnable = LDRRunnable(concrete_model)
    add_combinatorial_breakpoints!(runnable, model)
    instance = LDRSolveInstance(runnable, optimizer, model, false, nothing)
    @info("Built LDRInstance succesfully")
    return instance
end

function translate_stopping_rules(stopping_rule::IterationLimit)
    return SDDP.IterationLimit(stopping_rule.max_iterations)
end

function translate_stopping_rules(stopping_rule::TimeLimit)
    return SDDP.TimeLimit(stopping_rule.max_time)
end

function translate_stopping_rules(stopping_rule::LDRStoppingRule)
    upp, low = stopping_rule.upper_bound, stopping_rule.lower_bound
    tol = stopping_rule.tol
    time, mul = stopping_rule.optimization_time, stopping_rule.time_multiplication_factor
    return ConcreteLDRStoppingRule(upp, low, tol, time, mul)
end

function translate_stopping_rules(stopping_rule::BoundStalling)
    return SDDP.BoundStalling(
        stopping_rule.iteration_number;
        atol=stopping_rule.atol,
        rtol=stopping_rule.rtol
    )
end

function translate_stopping_rules(stopping_rules::Vector{<:StoppingRule})
    if length(stopping_rules) == 0
        return Vector{SDDP.AbstractStoppingRule}()
    end
    return [translate_stopping_rules(stopping_rules[i]) for i in 1:length(stopping_rules)]
end

function translate_risk_measure(risk_measure::CVaR)
    return SDDPlab.Engines.CVaR(risk_measure.alpha, risk_measure.lambda)
end

function translate_risk_measure(::Expectation)
    return SDDPlab.Engines.Expectation()
end

function builder(model::SDDPModel, optimizer::MOIOptimizer)
    if !(CONFIG.parameters[:lab_built]
         && CONFIG.parameters[:lab_problem] == model.problem
         && CONFIG.parameters[:lab_includes_sddp_config]
         && CONFIG.parameters[:lab_model] === model)
        @info("Creating SDDPlab config files")
        create_lab_config(model)
        if !(CONFIG.parameters[:lab_built] && CONFIG.parameters[:lab_problem] == model.problem)
            error("it was not possible to create the configuration of SDDPlab")
        end
    end

    @info("Building SDDPInstance")
    lab_study = SDDPlab.read_study(CONFIG.parameters[:lab_path])
    lab_model = SDDPlab.build(lab_study, optimizer.concrete_optimizer)
    concrete_model = lab_model.policy_graph
    stopping_rules = translate_stopping_rules(model.stopping_rules)
    runnable = SDDPRunnable(concrete_model, lab_study, lab_model, stopping_rules, model.simulation_scheme)
    instance = SDDPSolveInstance(runnable, optimizer, model, false, nothing)
    @info("Built SDDPInstance succesfully")
    return instance
end

# ---------- LDRRunnable

function run(runnable::LDRRunnable)
    @info("Running concrete LDR model")
    m = runnable.concrete_model
    set_attribute(m, LinearDecisionRules.Formulations(),
    [PrimalLDR(), DualLDR(; attributes = ["solver" => "ipx", "run_crossover" => "on"])])
    dt = @elapsed optimize!(m)
    @info("Ran concrete LDR model succesfully")

    primal = objective_value(m)  # limite superior (regra primal)
    dual   = objective_bound(m)  # limite inferior (regra dual)

    termination_status = JuMP.termination_status(m)

    time_results = LDRTimeResults(dt)
    objective_results = LDRObjectiveResults(primal, dual)
    termination_results = LDRTerminationResults(Symbol(termination_status))

    return LDRAggregateResults(time_results, objective_results, termination_results)
end

# ------------ SDDPRunnable

const E = SDDPlab.Engines   # internals live here; the generate_* helpers are not exported

# Config-derived definition + extra SDDP.jl stopping rules
struct ExtraRulesPolicyDefinition <: SDDPlab.Lab.PolicyTaskDefinition
    base::E.SDDPPolicyTaskDefinition
    extra_rules::Vector{SDDP.AbstractStoppingRule}
end

function SDDPlab.Lab.train(
    model::E.SDDPModel, def::ExtraRulesPolicyDefinition
)::E.SDDPPolicyTaskArtifact
    @info "Evaluating policy (with extra stopping rules)"
    base = def.base

    config_rule = E.generate_stopping_rule(E.get_stopping_criteria(base.convergence))
    rules = SDDP.AbstractStoppingRule[config_rule; def.extra_rules]

    risk_measure = E.generate_risk_measure(base.risk_measure)
    SDDP.train(
        model.policy_graph;
        iteration_limit = base.convergence.max_iterations,
        stopping_rules = rules,
        risk_measure = risk_measure,
        parallel_scheme = E.generate_parallel_scheme(base.parallel_scheme),
        root_node_risk_measure = risk_measure,
    )
    return E.SDDPPolicyTaskArtifact(model.policy_graph)
end

struct ConcreteLDRStoppingRule <: SDDP.AbstractStoppingRule
    upper_bound::Float64
    lower_bound::Float64
    tol::Float64
    optimization_time::Float64
    time_multiplication_factor::Float64
end

function SDDP.stopping_rule_status(::ConcreteLDRStoppingRule)::Symbol
    return :ldr_bound
end

function SDDP.convergence_test(
    model::SDDP.PolicyGraph,
    log::Vector{SDDP.Log},
    stopping_rule::ConcreteLDRStoppingRule,
)::Bool
    upp, low = stopping_rule.upper_bound, stopping_rule.lower_bound
    time, mult = stopping_rule.optimization_time, stopping_rule.time_multiplication_factor
    gap = upp - low
    tol = stopping_rule.tol

    return log[end].time > time*mult || gap - (log[end].simulation_value - log[end].bound) > tol
end

function create_final_cuts!(runnable::SDDPRunnable)
    pg = runnable.lab_model.policy_graph
    stage = length(pg.nodes)
    node = pg[stage]
    theta_last = node.bellman_function.global_theta.theta
    JuMP.delete_upper_bound(theta_last)
    path = CONFIG.parameters[:lab_path]
    SDDP.read_cuts_from_file(runnable.concrete_model, path * "/artificial_cuts.jsonc")
end

function get_simulation_sampler(runnable::Runnable, stage_count, policy, ::InSampleSimulationScheme)
    return SDDP.InSampleMonteCarlo()
end

function get_simulation_sampler(runnable::SDDPRunnable, stage_count, policy, simulation_scheme::OutOfSampleSimulationScheme)
    study = runnable.lab_study
    scen  = SDDPlab.Scenarios.get_scenarios(study.inputs.files)
    dists = scen.inflow.stochastic_process.models[1].distributions

    return SDDP.OutOfSampleMonteCarlo(policy.policy) do node
        if node == 0
            return [SDDP.Noise(1, 1.0)]
        end
        # stage 1 is deterministic in the model: use its fixed value, not a random draw
        samples = rand(dists[node], simulation_scheme.sample_size)
        noise_terms = [SDDP.Noise(s, 1.0 / length(samples)) for s in samples]
        children = node < stage_count ? [SDDP.Noise(node + 1, 1.0)] : SDDP.Noise{Int}[]
        return children, noise_terms
    end
end

function get_simulation_sampler(runnable::SDDPRunnable, stage_count, policy)
    return get_simulation_sampler(runnable, stage_count, policy, runnable.simulation_scheme)
end

function save_simulations(policy_graph, simulations)
    policy_graph.ext[:simulations] = simulations
end

function get_simulations(policy_graph)
    return policy_graph.ext[:simulations]
end

function run_simulation(runnable::SDDPRunnable, policy)
    study = runnable.lab_study
    stage_count = length(policy.policy.nodes)
    sampler = get_simulation_sampler(runnable, stage_count, policy)
    SDDP.add_all_cuts(policy.policy)
    sdt = @elapsed simulations = SDDP.simulate(
        # The trained model to simulate.
        policy.policy,
        # The number of replications.
        study.engine.simulation.num_simulated_series;#1000;
        sampling_scheme = sampler
    )
    save_simulations(policy.policy, simulations)
    return sdt
end

function get_sddp_bounds(stage_count, runnable::SDDPRunnable, policy, measure::SDDPlab.Engines.Expectation)
    lower = SDDP.calculate_bound(policy.policy)

    simulations = get_simulations(policy.policy)
    objectives = map(simulations) do simulation
        return sum(stage[:stage_objective] for stage in simulation)
    end

    bellmans = map(simulations) do simulation
        return simulation[end][:bellman_term]
    end

    upper, ci = SDDP.confidence_interval(objectives+bellmans)
    return upper, lower, ci
end

function get_sddp_thermal_info(study)
    hydro = study.inputs.files[2].hydros.entities[1]
    return hydro.min_storage, hydro.max_storage, hydro.initial_storage
end
function get_terminal_cost(x)
    fcf = CONFIG.parameters[:lab_problem].future_cost_function
    cuts = (fcf.intercepts[k] + fcf.coefficients[k, 1] * x for k in 1:length(fcf.intercepts))
    return max(0.0, maximum(cuts))
end

# λ * E[costs] + (1 - λ) * AVaR_α(costs) for equiprobable outcomes. The outcome at the
# boundary of the α-tail gets a fractional weight (same as SDDP.EAVaR)
function nested_risk(costs, α, λ)
    n = length(costs)
    tail_mass = α * n
    acc, left = 0.0, tail_mass
    for c in sort(costs, rev = true)
        take = min(1.0, left)
        acc += take * c
        left -= take
        left <= 1e-12 && break
    end
    return λ * sum(costs) / n + (1 - λ) * acc / tail_mass
end

#uma alternativa a fazer a interpolacao linear que eu deveria testar eventualmente:
#a cada iteracao (comecando do ultimo no), avalie o custo do subproblema atual em
#cada ponto do grid, adicionando a estimativa do custo do proximo no (0 se o no  em
#questao for o ultimo). depois disso constroi a estimativa do no atual para a proxima
#iteracao como um modelo jump que minimiza sum(lambda[i]*f(x[i])), s.a. sum(lambda[i])=1
#e sum(lambda[i]*x[i])=x, onde x e o ponto em que a funcao e avaliada
#o efeito e o mesmo que interpolacao quando a dimensao for 1, mas pode ser usado para
#dimensoes maiores
function get_sddp_bounds(stage_count, runnable::SDDPRunnable, policy, measure::SDDPlab.Engines.CVaR)
    study = runnable.lab_study
    min_storage, max_storage, initial_volume = get_sddp_thermal_info(study)
    α, λ = measure.alpha, measure.lambda
    lower = SDDP.calculate_bound(policy.policy, risk_measure = SDDP.EAVaR(beta = α, lambda = λ))

    nodes = sort(collect(keys(policy.policy.nodes)))
    rules = Dict(t => SDDP.DecisionRule(policy.policy; node = t) for t in nodes)
    grid = range(min_storage, max_storage, length = 61)          # storage grid

    function interp(grid, values, x)
        x = clamp(x, first(grid), last(grid))
        i = min(searchsortedlast(grid, x), length(grid) - 1)
        w = (x - grid[i]) / (grid[i+1] - grid[i])
        return (1 - w) * values[i] + w * values[i+1]
    end

    risk(costs) = nested_risk(costs, α, λ)

    V = Dict(t => zeros(length(grid)) for t in nodes)
    Vnext(t, x) = t == stage_count ? get_terminal_cost(x) : interp(grid, V[t+1], x)   # linear interpolation

    for t in reverse(nodes)
        noises = [n.term for n in policy.policy[t].noise_terms]
        for (i, x) in enumerate(grid)
            costs = map(noises) do ω
                r = SDDP.evaluate(rules[t];
                                  incoming_state = Dict(Symbol("STORAGE[1]") => x),
                                  noise = ω,
                                  controls_to_record = [Symbol("STORAGE")])
                xout = r.outgoing_state[Symbol("STORAGE[1]")]
                return r.stage_objective + Vnext(t, xout)
            end
            V[t][i] = risk(costs)
        end
    end

    upper = interp(grid, V[first(nodes)], initial_volume)
    return upper, lower, 0
end

function get_sddp_bounds(runnable::SDDPRunnable, policy)
    study = runnable.lab_study
    measure = study.engine.policy.risk_measure
    stage_count = length(policy.policy.nodes)
    return get_sddp_bounds(stage_count, runnable, policy, measure)
end


function run(runnable::SDDPRunnable)
    @info("Running concrete SDDP model")
    model = runnable.lab_model
    create_final_cuts!(runnable)

    study = runnable.lab_study
    stopping_rules = runnable.stopping_rules
    def = ExtraRulesPolicyDefinition(study.engine.policy, stopping_rules)
    pdt = @elapsed policy = SDDPlab.Lab.train(model, def)
    termination_status = SDDP.termination_status(model.policy_graph)

    #sdt = @elapsed simulation = SDDPlab.simulate(study, model)    # simula a politica treinada
    sdt = run_simulation(runnable::SDDPRunnable, policy)
    @info("Ran concrete SDDP model succesfully")
    upper, lower, ci = get_sddp_bounds(runnable, policy)

    time_results = SDDPTimeResults(pdt, sdt)
    objective_results = SDDPObjectiveResults(upper, lower, ci)
    termination_results = SDDPTerminationResults(termination_status)

    return SDDPAggregateResults(time_results, objective_results, termination_results)
end

# ---------- SolveInstance

abstract type SolveInstance <: Any end
function run_instance(s::SolveInstance)
    results = run(s.runnable)
    s.results = results
    s.has_ran = true
    @info("SolveInstance of $(s.model) succesfully ran")
end
function get_runnable(s::SolveInstance) return s.runnable end
function get_optimizer(s::SolveInstance) return s.optimizer end
function get_model(s::SolveInstance) return s.model end
function get_aggregate_results(s::SolveInstance) return s.results end
function get_time_results(s::SolveInstance) if s.results != nothing return s.results.time_results else return nothing end end
function get_objective_results(s::SolveInstance) if s.results != nothing return s.results.objective_results else return nothing end end
function get_termination_results(s::SolveInstance) if s.results != nothing return s.results.termination_results else return nothing end end

mutable struct LDRSolveInstance <: SolveInstance
    runnable::LDRRunnable # vai armazenar a versão concreta final do modelo dado pelo pacote LDR
    optimizer::Optimizer
    model::LDRModel
    has_ran::Bool #preciso pensar em um nome melhor para essa variável
    results::Union{LDRAggregateResults, Nothing} #é preenchido só depois da instance ter rodado
end

mutable struct SDDPSolveInstance <: SolveInstance
    runnable::SDDPRunnable # vai armazenar a versão concreta final do modelo dado pelo pacote SDDP
    optimizer::Optimizer
    model::SDDPModel
    has_ran::Bool #preciso pensar em um nome melhor para essa variável
    results::Union{SDDPAggregateResults, Nothing} #é preenchido só depois da instance ter rodado
end

export builder,
    run,
    MOIOptimizer,
    SolveInstance,
    LDRSolveInstance,
    SDDPSolveInstance

end
