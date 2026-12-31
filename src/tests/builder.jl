using Pkg
Pkg.activate("..")

# builder.jl includes results.jl / models.jl (and therefore problem.jl) and, inside
# `module Builder`, builder_utils.jl
include("../modules.jl")

using .Modules
using .Builder
using .Models:
    Model, LDRModel, SDDPModel, Expectation, CVaR,
    IterationLimit, TimeLimit, BoundStalling, LDRStoppingRule, StoppingRule,
    InSampleSimulationScheme, OutOfSampleSimulationScheme, CombinatorialBreakpoints, SumBreakpoints
using .Problem:
    HydroDispatchProblem, Hydro, Thermal, InflowVariable, TruncatedNormal, FCFCutsApproximation

import JSON
import JuMP
import HiGHS
import MathOptInterface as MOI
using Logging

const SDDP = Builder.SDDP
const SDDPlab = Builder.SDDPlab

# ---------------------------------------------------------------------------------------------
# Three layers of tests
#   1. contract : the files written by the builder are read correctly by SDDPlab / lab2ldr
#   2. low-level: each piece of the SDDP/LDR plumbing, on a real (tiny) model
#   3. end-to-end: builder -> run -> results, against values known in advance
#
# Reference values (hydrotoy2 / hydrotoy3, from lab2ldr's own golden tests)
#   2 stages, Normal(60, 20) truncated at [0, 120] : LDR primal 119250, LDR dual 90500
#   no inflow uncertainty (sigma = 0)              : expected-value cost 90500 (2 stages)
#                                                                        90750 (3 stages)
# ---------------------------------------------------------------------------------------------

# ---------------------------------------------------------------------------------------------
# Tiny harness: keeps the @assert style but runs every test and reports all failures at once
# ---------------------------------------------------------------------------------------------

const RESULTS = Tuple{String,Bool,String}[]

# TEST_FILTER=regex julia builder_test.jl   runs only the tests whose name matches
const TEST_FILTER = Regex(get(ENV, "TEST_FILTER", "."))

function run_test(f::Function)
    name = String(nameof(f))
    occursin(TEST_FILTER, name) || return
    t = @elapsed try
        f()
        push!(RESULTS, (name, true, ""))
    catch e
        msg = e isa AssertionError ? "assertion failed: " * string(e.msg) : sprint(showerror, e)
        push!(RESULTS, (name, false, first(msg, 400)))
    end
    ok = RESULTS[end][2]
    println(rpad(ok ? "  PASS  " : "  FAIL  ", 8), name, "  (", round(t, digits = 1), " s)")
    ok || println("        ", RESULTS[end][3])
end

function print_summary()
    failed = filter(r -> !r[2], RESULTS)
    println("\n", length(RESULTS) - length(failed), " passed, ", length(failed), " failed")
    for r in failed
        println("  - ", r[1])
    end
    return isempty(failed)
end

# ---------------------------------------------------------------------------------------------
# Fixtures and helpers
# ---------------------------------------------------------------------------------------------

approx(a, b; rtol = 1e-6) = abs(a - b) <= rtol * max(1.0, abs(b))

# true if f() throws
function throws(f)
    try
        f()
    catch
        return true
    end
    return false
end

# runs f silently (SDDP/HiGHS print a lot to stdout, SDDPlab logs through @info)
function quiet(f)
    return open(tempname(), "w") do io
        redirect_stdout(io) do
            with_logger(NullLogger()) do
                f()
            end
        end
    end
end

function reset_config!()
    Builder.CONFIG.parameters[:lab_path] = nothing
    Builder.CONFIG.parameters[:lab_built] = false
    Builder.CONFIG.parameters[:lab_problem] = nothing
    Builder.CONFIG.parameters[:lab_includes_sddp_config] = false
    Builder.CONFIG.parameters[:lab_model] = nothing
end

# every test that writes a lab_config folder does so in a scratch directory
function in_tempdir(f)
    return mktempdir() do dir
        cd(dir) do
            reset_config!()
            f(dir)
        end
    end
end

new_optimizer() = Builder.MOIOptimizer(
    JuMP.optimizer_with_attributes(HiGHS.Optimizer, "output_flag" => false)
)

# hydrotoy: 1 hydro, 3 thermals, load 70, FCF with 5 cuts. Stage 1 inflow is deterministic (60);
# stages 2.. are Normal(60, sigma) truncated at [0, 120]
function hydrotoy(; stages = 2, sigma = 20.0, stage1_inflow = true)
    inflows = Union{Nothing,InflowVariable}[
        stage1_inflow ? InflowVariable(:inflow1, TruncatedNormal(60, 0, (60, 60)), 1, 1) : nothing;
        [
            InflowVariable(Symbol("inflow$s"), TruncatedNormal(60, sigma, (0, 120)), 1, s) for
            s in 2:stages
        ]
    ]
    return HydroDispatchProblem(
        stages,
        [Hydro(1, 100, 0, 300, 100)],
        [Thermal(1, 250, 10), Thermal(2, 750, 5), Thermal(3, 1750, 5)],
        Dict(s => 70.0 for s in 1:stages),
        Dict(1 => inflows),
        FCFCutsApproximation(
            reshape([-300, -600, -1200, -2500, -7800], 5, 1),
            [75000, 135000, 210000, 310000, 390000]
        )
    )
end

const FCF_COEFFICIENTS = [-300.0, -600.0, -1200.0, -2500.0, -7800.0]
const FCF_INTERCEPTS = [75000.0, 135000.0, 210000.0, 310000.0, 390000.0]

ldr_model(problem) = LDRModel(problem, 0, CombinatorialBreakpoints[])

function sddp_model(
    problem;
    rules = StoppingRule[IterationLimit(10)],
    risk = Expectation(),
    scheme = InSampleSimulationScheme(),
    branchings = 5,
    simulations = 20
)
    return SDDPModel(problem, branchings, simulations, scheme, rules, risk)
end

build_instance(model) = quiet(() -> Builder.builder(model, new_optimizer()))

function run_instance(model)
    instance = build_instance(model)
    quiet(() -> Builder.run_instance(instance))
    return instance
end

# trains without simulating: what `run(::SDDPRunnable)` does before simulation
function train_only(runnable)
    Builder.create_final_cuts!(runnable)
    definition = Builder.ExtraRulesPolicyDefinition(
        runnable.lab_study.engine.policy, runnable.stopping_rules
    )
    return quiet(() -> SDDPlab.Lab.train(runnable.lab_model, definition))
end

training_log(runnable) = runnable.lab_model.policy_graph.most_recent_training_results

# =============================================================================================
# 0. PURE TRANSLATIONS AND MOCKS
# =============================================================================================

function translate_stopping_rules_iteration_and_time_limit()
    iteration = Builder.translate_stopping_rules(IterationLimit(250))
    @assert iteration isa SDDP.IterationLimit && iteration.limit == 250
    time_limit = Builder.translate_stopping_rules(TimeLimit(12.5))
    @assert time_limit isa SDDP.TimeLimit && time_limit.limit == 12.5
end

function translate_stopping_rules_bound_stalling()
    result = Builder.translate_stopping_rules(BoundStalling(4; atol = 0.5, rtol = 0.1))
    @assert result isa SDDP.BoundStalling
    @assert result.num_previous_iterations == 4
    @assert result.atol == 0.5 && result.rtol == 0.1
end

function translate_stopping_rules_ldr_rule()
    result = Builder.translate_stopping_rules(LDRStoppingRule(10.0, 5.0, 0.1, 2.0, 3.0))
    @assert result isa Builder.ConcreteLDRStoppingRule
    @assert (result.upper_bound, result.lower_bound, result.tol) == (10.0, 5.0, 0.1)
    @assert (result.optimization_time, result.time_multiplication_factor) == (2.0, 3.0)
end

function translate_stopping_rules_vector_keeps_order()
    rules = StoppingRule[IterationLimit(10), TimeLimit(3.0), IterationLimit(20)]
    result = Builder.translate_stopping_rules(rules)
    @assert length(result) == 3
    @assert result[1] isa SDDP.IterationLimit && result[1].limit == 10
    @assert result[2] isa SDDP.TimeLimit && result[2].limit == 3.0
    @assert result[3] isa SDDP.IterationLimit && result[3].limit == 20
    @assert isempty(Builder.translate_stopping_rules(StoppingRule[]))
end

function translate_risk_measure_for_expectation_and_cvar()
    @assert Builder.translate_risk_measure(Expectation()) isa SDDPlab.Engines.Expectation
    result = Builder.translate_risk_measure(CVaR(0.3, 0.7))
    @assert result isa SDDPlab.Engines.CVaR
    @assert result.alpha == 0.3 && result.lambda == 0.7
end

function moi_optimizer_holds_a_factory()
    # JuMP/SDDP/LDR all take an optimizer *factory* (a type or optimizer_with_attributes)
    @assert Builder.MOIOptimizer(HiGHS.Optimizer).concrete_optimizer === HiGHS.Optimizer
    factory = JuMP.optimizer_with_attributes(HiGHS.Optimizer, "output_flag" => false)
    @assert Builder.MOIOptimizer(factory).concrete_optimizer === factory
end

function solve_instances_are_mutable()
    # run_instance assigns `has_ran` and `results`
    @assert ismutabletype(Builder.LDRSolveInstance)
    @assert ismutabletype(Builder.SDDPSolveInstance)
end

struct MockRunnable <: Builder.Runnable
    result::Any
end
Builder.run(r::MockRunnable) = r.result

mutable struct MockSolveInstance <: Builder.SolveInstance
    runnable::MockRunnable
    optimizer::Any
    model::Any
    has_ran::Bool
    results::Any
end

struct MockResults
    time_results::Any
    objective_results::Any
    termination_results::Any
end

function solve_instance_getters_before_and_after_running()
    results = MockResults(:time, :objective, :termination)
    runnable = MockRunnable(results)
    instance = MockSolveInstance(runnable, :optimizer, :model, false, nothing)

    @assert Builder.get_runnable(instance) === runnable
    @assert Builder.get_optimizer(instance) == :optimizer
    @assert Builder.get_model(instance) == :model
    @assert Builder.get_aggregate_results(instance) === nothing
    @assert Builder.get_time_results(instance) === nothing
    @assert Builder.get_objective_results(instance) === nothing
    @assert Builder.get_termination_results(instance) === nothing

    quiet(() -> Builder.run_instance(instance))

    @assert instance.has_ran == true
    @assert Builder.get_aggregate_results(instance) === results
    @assert Builder.get_time_results(instance) == :time
    @assert Builder.get_objective_results(instance) == :objective
    @assert Builder.get_termination_results(instance) == :termination
end

function get_simulation_sampler_in_sample()
    sampler = Builder.get_simulation_sampler(MockRunnable(nothing), 3, nothing, InSampleSimulationScheme())
    @assert sampler isa SDDP.InSampleMonteCarlo
end

function save_and_get_simulations_roundtrip()
    pg = (; ext = Dict{Symbol,Any}())
    simulations = [[Dict{Symbol,Any}(:stage_objective => 1.0)]]
    Builder.save_simulations(pg, simulations)
    @assert Builder.get_simulations(pg) === simulations
    # simulations are stored in the graph itself, not in a global
    @assert Builder.get_simulations((; ext = Dict{Symbol,Any}(:simulations => 7))) == 7
end

# =============================================================================================
# 1. CONTRACT: the generated lab_config is understood by SDDPlab and lab2ldr
# =============================================================================================

function contract_sddplab_reads_generated_study()
    in_tempdir() do dir
        problem = hydrotoy(stages = 2, sigma = 20.0)
        Builder.create_lab_config(ldr_model(problem))
        study = SDDPlab.read_study(Builder.CONFIG.parameters[:lab_path])
        files = study.inputs.files

        system = SDDPlab.System.get_system(files)
        hydros = SDDPlab.System.get_hydros_entities(system)
        thermals = SDDPlab.System.get_thermals_entities(system)
        buses = SDDPlab.System.get_buses_entities(system)

        @assert length(hydros) == 1
        h = hydros[1]
        @assert h.initial_storage == 100.0 && h.min_storage == 0.0 && h.max_storage == 300.0
        @assert h.max_generation == 100.0 && h.min_generation == 0.0
        @assert h.productivity == 1.0 && h.spillage_penalty == 0.0

        @assert [t.cost for t in thermals] == [250.0, 750.0, 1750.0]
        @assert [t.max_generation for t in thermals] == [10.0, 5.0, 5.0]
        @assert all(t.min_generation == 0.0 for t in thermals)

        @assert length(buses) == 1 && buses[1].deficit_cost == 8000.0

        scenarios = SDDPlab.Scenarios.get_scenarios(files)
        graph = SDDPlab.Scenarios.get_graph(scenarios)
        @assert SDDPlab.Scenarios.get_number_of_stages(graph) == 2
        @assert SDDPlab.Scenarios.get_load(1, 1, scenarios) == 70.0
        @assert SDDPlab.Scenarios.get_load(1, 2, scenarios) == 70.0
    end
end

function contract_sddplab_reads_inflow_marginals()
    in_tempdir() do dir
        Builder.create_lab_config(ldr_model(hydrotoy(stages = 3, sigma = 20.0)))
        study = SDDPlab.read_study(Builder.CONFIG.parameters[:lab_path])
        scenarios = SDDPlab.Scenarios.get_scenarios(study.inputs.files)
        dists = scenarios.inflow.stochastic_process.models[1].distributions
        @assert length(dists) == 3
        @assert (dists[1].μ, dists[1].σ) == (60.0, 0.0)
        @assert (dists[2].μ, dists[2].σ) == (60.0, 20.0)
        @assert (dists[3].μ, dists[3].σ) == (60.0, 20.0)
    end
end

function contract_cuts_are_written_as_floats()
    # lab2ldr (EndCuts) and SDDP.read_cuts_from_file only accept Float64 numbers
    in_tempdir() do dir
        Builder.create_lab_config(ldr_model(hydrotoy()))
        lab = Builder.CONFIG.parameters[:lab_path]

        main = JSON.parsefile(joinpath(lab, "main.jsonc"))
        @assert all(x -> x isa Float64, main["cuts"]["intercept"])
        @assert all(x -> x isa Float64, vcat(main["cuts"]["coefficients"]...))

        artificial = JSON.parsefile(joinpath(lab, "artificial_cuts.jsonc"))
        for cut in artificial[end]["single_cuts"]
            @assert cut["intercept"] isa Float64
            @assert all(x -> x isa Float64, values(cut["coefficients"]))
        end
    end
end

function contract_lab2ldr_reads_end_cuts()
    in_tempdir() do dir
        Builder.create_lab_config(ldr_model(hydrotoy()))
        cuts = Builder.lab2ldr.EndCuts(Builder.CONFIG.parameters[:lab_path])
        @assert cuts.n_cuts == 5
        @assert cuts.intercept == FCF_INTERCEPTS
        @assert cuts.coefficients == reshape(FCF_COEFFICIENTS, 5, 1)
    end
end

function contract_stage1_without_inflow_variable_means_zero_inflow()
    # `nothing` at stage 1 is written as Normal(0, 0), i.e. no inflow. The hydrotoy studies
    # instead give stage 1 an explicit Normal(mean, 0), which is what `hydrotoy()` does above
    in_tempdir() do dir
        Builder.create_lab_config(ldr_model(hydrotoy(stage1_inflow = false)))
        path = joinpath(Builder.CONFIG.parameters[:lab_path], "data", "inflow_scenarios.jsonc")
        stage1 = Builder.get_jsonc(path)["marginal_models"][1]["distributions"][1]
        @assert stage1["parameters"] == [0.0, 0.0]

        Builder.create_lab_config(ldr_model(hydrotoy(stage1_inflow = true)))
        stage1 = Builder.get_jsonc(path)["marginal_models"][1]["distributions"][1]
        @assert stage1["parameters"] == [60.0, 0.0]
    end
end

# =============================================================================================
# 2. LOW-LEVEL
# =============================================================================================

function builder_config_cache_is_keyed_on_the_model()
    in_tempdir() do dir
        problem = hydrotoy(stages = 2, sigma = 0.0)

        # LDR: same model twice -> config files are not rewritten
        ldr = ldr_model(problem)
        build_instance(ldr)
        main = joinpath(Builder.CONFIG.parameters[:lab_path], "main.jsonc")
        stamp = mtime(main)
        sleep(0.3)
        build_instance(ldr)
        @assert mtime(main) == stamp "config rewritten for an unchanged model"

        # a different problem -> config is rebuilt for it
        other = hydrotoy(stages = 3, sigma = 0.0)
        build_instance(ldr_model(other))
        @assert Builder.CONFIG.parameters[:lab_problem] === other
        @assert mtime(main) > stamp

        # SDDP: two models on the same problem but with different risk measures
        # must not share the config of the first one
        first_model = sddp_model(other; risk = Expectation())
        build_instance(first_model)
        second = build_instance(sddp_model(other; risk = CVaR(0.3, 0.5)))
        measure = second.runnable.lab_study.engine.policy.risk_measure
        @assert measure isa SDDPlab.Engines.CVaR "second model silently used $(typeof(measure))"
        @assert measure.alpha == 0.3 && measure.lambda == 0.5
    end
end

function sddp_builder_forwards_model_settings_to_the_study()
    in_tempdir() do dir
        model = sddp_model(
            hydrotoy(stages = 2, sigma = 0.0);
            rules = StoppingRule[IterationLimit(33), TimeLimit(100.0)],
            simulations = 17
        )
        instance = build_instance(model)
        runnable = instance.runnable
        engine = runnable.lab_study.engine

        @assert engine.simulation.num_simulated_series == 17
        @assert engine.policy.convergence.max_iterations == 12800
        # the first rule goes to the study, every rule is also translated as an extra rule
        @assert length(runnable.stopping_rules) == 2
        @assert runnable.stopping_rules[1] isa SDDP.IterationLimit && runnable.stopping_rules[1].limit == 33
        @assert runnable.stopping_rules[2] isa SDDP.TimeLimit && runnable.stopping_rules[2].limit == 100.0
        @assert runnable.simulation_scheme isa InSampleSimulationScheme
        @assert length(runnable.concrete_model.nodes) == 2
    end
end

function study_stopping_criterion_does_not_depend_on_the_model_rules()
    in_tempdir() do dir
        problem = hydrotoy(stages = 2, sigma = 0.0)
        for rules in (
            StoppingRule[TimeLimit(100.0)],
            StoppingRule[BoundStalling(3)],
            StoppingRule[IterationLimit(33), TimeLimit(100.0)],
            StoppingRule[]
        )
            model = sddp_model(problem; rules = rules)
            @assert Builder.build_stopping_criteria_dict(model) == Dict(
                "kind" => "IterationLimit",
                "params" => Dict("num_iterations" => 12800)
            )
            instance = build_instance(model)
            @assert instance.runnable.lab_study.engine.policy.convergence.max_iterations == 12800
            @assert length(instance.runnable.stopping_rules) == length(rules)
        end
    end
end

function time_limit_as_only_rule_stops_training()
    in_tempdir() do dir
        instance = build_instance(
            sddp_model(hydrotoy(stages = 2, sigma = 20.0); rules = StoppingRule[TimeLimit(0.0)])
        )
        train_only(instance.runnable)
        results = training_log(instance.runnable)
        @assert results.status == :time_limit "stopped with $(results.status)"
        @assert length(results.log) < 12800
    end
end

function create_final_cuts_adds_end_cuts_to_the_last_node_only()
    in_tempdir() do dir
        instance = build_instance(sddp_model(hydrotoy(stages = 2, sigma = 0.0)))
        pg = instance.runnable.lab_model.policy_graph
        last_node, first_node = pg[2], pg[1]
        ge(node) = JuMP.num_constraints(node.subproblem, JuMP.AffExpr, MOI.GreaterThan{Float64})

        theta = last_node.bellman_function.global_theta.theta
        before_last, before_first = ge(last_node), ge(first_node)
        @assert JuMP.has_upper_bound(theta)

        Builder.create_final_cuts!(instance.runnable)

        @assert ge(last_node) == before_last + 5
        @assert ge(first_node) == before_first
        @assert !JuMP.has_upper_bound(theta)

        # every cut reads   theta - coefficient * STORAGE_out >= intercept
        storage_out = last_node.states[Symbol("STORAGE[1]")].out
        found = Set{Tuple{Float64,Float64}}()
        for c in JuMP.all_constraints(last_node.subproblem, JuMP.AffExpr, MOI.GreaterThan{Float64})
            object = JuMP.constraint_object(c)
            haskey(object.func.terms, theta) || continue
            @assert object.func.terms[theta] == 1.0
            push!(found, (object.set.lower, -object.func.terms[storage_out]))
        end
        @assert found == Set(zip(FCF_INTERCEPTS, FCF_COEFFICIENTS))
    end
end

function extra_iteration_limit_stops_training()
    in_tempdir() do dir
        instance = build_instance(sddp_model(hydrotoy(stages = 2, sigma = 0.0); rules = StoppingRule[IterationLimit(7)]))
        train_only(instance.runnable)
        results = training_log(instance.runnable)
        @assert length(results.log) == 7
        @assert results.status == :iteration_limit
    end
end

function extra_bound_stalling_rule_stops_training()
    in_tempdir() do dir
        # SDDP only declares stalling if the bound moved since iteration 1, so use a stochastic
        # problem, where the bound climbs for a while and then flattens
        rules = StoppingRule[IterationLimit(300), BoundStalling(5; atol = 100.0)]
        instance = build_instance(sddp_model(hydrotoy(stages = 2, sigma = 20.0); rules = rules))
        train_only(instance.runnable)
        results = training_log(instance.runnable)
        @assert results.status == :bound_stalling "stopped with $(results.status)"
        @assert 6 <= length(results.log) < 300
    end
end

function extra_ldr_rule_stops_training_when_sddp_gap_is_below_ldr_gap()
    in_tempdir() do dir
        # SDDP gap is ~0 on a deterministic problem, LDR gap is 28750: stops at once
        rules = StoppingRule[IterationLimit(200), LDRStoppingRule(119250.0, 90500.0, 100.0, 1.0e6, 1.0)]
        instance = build_instance(sddp_model(hydrotoy(stages = 2, sigma = 0.0); rules = rules))
        train_only(instance.runnable)
        results = training_log(instance.runnable)
        @assert results.status == :ldr_bound
        @assert length(results.log) == 1
    end
end

function ldr_convergence_test_logic()
    pg = SDDP.LinearPolicyGraph(;
        stages = 1, lower_bound = 0.0, optimizer = HiGHS.Optimizer
    ) do sp, t
        JuMP.@variable(sp, x >= 0, SDDP.State, initial_value = 0.0)
        SDDP.@stageobjective(sp, x.out)
    end
    # gap of the LDR bounds = 28750; stop when the SDDP gap shrank by more than tol
    rule = Builder.ConcreteLDRStoppingRule(119250.0, 90500.0, 100.0, 60.0, 2.0)
    log_with(; bound, simulation, time) = [SDDP.Log(1, bound, simulation, time, 1, 1, "", false)]
    stops(args...; kw...) = SDDP.convergence_test(pg, log_with(; kw...), rule)

    # SDDP gap 50  -> 28750 - 50 = 28700 > 100  -> stop
    @assert stops(; bound = 1000.0, simulation = 1050.0, time = 1.0)
    # SDDP gap 28700 -> 50 > 100 is false -> keep going
    @assert !stops(; bound = 1000.0, simulation = 29700.0, time = 1.0)
    # exactly tol is not enough (strict inequality): SDDP gap = 28650 -> 100 > 100 false
    @assert !stops(; bound = 0.0, simulation = 28650.0, time = 1.0)
    # SDDP gap larger than the LDR gap -> negative difference -> keep going
    @assert !stops(; bound = 0.0, simulation = 40000.0, time = 1.0)
    # time limit: optimization_time * multiplication_factor = 120 s
    @assert stops(; bound = 0.0, simulation = 40000.0, time = 121.0)
    @assert !stops(; bound = 0.0, simulation = 40000.0, time = 119.0)
    # the rule only looks at the last log entry
    log = vcat(log_with(; bound = 0.0, simulation = 1.0, time = 1.0), log_with(; bound = 0.0, simulation = 40000.0, time = 2.0))
    @assert !SDDP.convergence_test(pg, log, rule)
end

function out_of_sample_sampler_draws_from_the_inflow_distribution()
    in_tempdir() do dir
        # sigma = 0: every sample is the mean
        instance = build_instance(
            sddp_model(hydrotoy(stages = 2, sigma = 0.0); scheme = OutOfSampleSimulationScheme(5))
        )
        pg = instance.runnable.lab_model.policy_graph
        policy = (; policy = pg)
        sampler = Builder.get_simulation_sampler(instance.runnable, 2, policy)
        @assert sampler isa SDDP.OutOfSampleMonteCarlo
        for _ in 1:5
            path, cycle = SDDP.sample_scenario(pg, sampler)
            @assert !cycle
            @assert [node for (node, _) in path] == [1, 2]
            @assert all(noise == 60.0 for (_, noise) in path)
        end
    end
end

function in_sample_scheme_is_used_when_requested()
    in_tempdir() do dir
        instance = build_instance(sddp_model(hydrotoy(stages = 2, sigma = 0.0)))
        sampler = Builder.get_simulation_sampler(instance.runnable, 2, (; policy = nothing))
        @assert sampler isa SDDP.InSampleMonteCarlo
    end
end

function run_simulation_saves_the_requested_number_of_series()
    in_tempdir() do dir
        instance = build_instance(sddp_model(hydrotoy(stages = 2, sigma = 0.0); simulations = 13))
        policy = train_only(instance.runnable)
        elapsed = quiet(() -> Builder.run_simulation(instance.runnable, policy))
        @assert elapsed >= 0.0

        simulations = Builder.get_simulations(policy.policy)
        @assert length(simulations) == 13
        @assert all(length(s) == 2 for s in simulations)
        @assert all(haskey(stage, :stage_objective) && haskey(stage, :bellman_term) for s in simulations for stage in s)
        # deterministic problem: every simulation has the same cost
        totals = [sum(stage[:stage_objective] for stage in s) for s in simulations]
        @assert all(approx(t, totals[1]) for t in totals)
    end
end

function get_sddp_bounds_expectation_arithmetic()
    in_tempdir() do dir
        instance = build_instance(sddp_model(hydrotoy(stages = 2, sigma = 0.0)))
        policy = train_only(instance.runnable)

        # two synthetic simulations with totals 3 + 3 = 6 and 6 + 4 = 10
        synthetic = [
            [Dict{Symbol,Any}(:stage_objective => 1.0, :bellman_term => 0.0),
             Dict{Symbol,Any}(:stage_objective => 2.0, :bellman_term => 3.0)],
            [Dict{Symbol,Any}(:stage_objective => 3.0, :bellman_term => 0.0),
             Dict{Symbol,Any}(:stage_objective => 3.0, :bellman_term => 4.0)]
        ]
        Builder.save_simulations(policy.policy, synthetic)
        upper, lower, ci = Builder.get_sddp_bounds(instance.runnable, policy)

        expected_upper, expected_ci = SDDP.confidence_interval([6.0, 10.0])
        @assert upper == 8.0 && expected_upper == 8.0
        @assert approx(ci, expected_ci) && ci > 0
        @assert approx(lower, SDDP.calculate_bound(policy.policy))
        @assert approx(lower, 90500.0)
    end
end

function get_sddp_thermal_info_returns_limits_and_initial_storage()
    in_tempdir() do dir
        instance = build_instance(sddp_model(hydrotoy(stages = 2, sigma = 0.0)))
        min_storage, max_storage, initial_storage = Builder.get_sddp_thermal_info(instance.runnable.lab_study)
        @assert (min_storage, max_storage, initial_storage) == (0.0, 300.0, 100.0)
    end
end

# ---------------------------------------------------------------------------------------------
# Breakpoints (simple, per variable, and combinatorial, on the sum of variables).
# Targets LinearDecisionRules >= 0.4 (rewrite): breakpoints are stored on the model as
# `CombinationBreakPoints`, a list of  affine combination => number of breakpoints (or points)
# ---------------------------------------------------------------------------------------------

struct OtherBreakpoints <: CombinatorialBreakpoints end

certain_inflow(stage) = InflowVariable(Symbol("inflow$stage"), TruncatedNormal(60, 0, (60, 60)), 1, stage)
uncertain_inflow(stage) = InflowVariable(Symbol("inflow$stage"), TruncatedNormal(60, 20, (0, 120)), 1, stage)

# an LDR model with plain (non-uncertain) INFLOW_2 / INFLOW_3 variables, as lab2ldr names them
function ldr_runnable_with_plain_inflows(; hydros = 1)
    m = Builder.LinearDecisionRules.LDRModel(HiGHS.Optimizer)
    for stage in (2, 3)
        name = "INFLOW_$stage"
        m[Symbol(name)] = hydros == 1 ? JuMP.@variable(m, base_name = name) :
                          JuMP.@variable(m, [1:hydros], base_name = name)
    end
    return Builder.LDRRunnable(m), m
end

# breakpoints stored on an LDR model, as a Set of (indices of the variables in the combination,
# breakpoints). Checks on the way that every combination is a plain sum (coefficients 1, no constant)
function breakpoint_entries(m)
    source = JuMP.backend(m)
    attribute = Builder.LinearDecisionRules.CombinationBreakPoints()
    attribute in MOI.get(source, MOI.ListOfModelAttributesSet()) || return Set{Any}()
    entries = something(MOI.get(source, attribute), [])
    result = Set{Any}()
    for (f, points) in entries
        @assert f.constant == 0.0
        @assert all(t.coefficient == 1.0 for t in f.terms)
        push!(result, (Tuple(sort([t.variable.value for t in f.terms])), points))
    end
    @assert length(result) == length(entries) "the same combination is stored twice"
    return result
end

inflow_index(m, stage) = JuMP.index(m[Symbol("INFLOW_$stage")]).value
inflow_combination(m, stages...) = Tuple(sort([inflow_index(m, s) for s in stages]))

# an LDR instance (built through the builder) for a 3-stage problem with the given model settings
function ldr_instance(; stages = 3, simple = 0, specs = nothing)
    problem = hydrotoy(stages = stages, sigma = 20.0)
    variables = problem.inflow_variables[1]
    spec_list = specs === nothing ? SumBreakpoints[] : specs(variables)
    return build_instance(LDRModel(problem, simple, spec_list))
end

function ldr_model_stores_combinatorial_breakpoints()
    problem = hydrotoy(stages = 3, sigma = 20.0)
    variables = problem.inflow_variables[1]
    sums = [SumBreakpoints([variables[2], variables[3]], 4)]
    model = LDRModel(problem, 2, sums)

    @assert model.simple_breakpoints_count == 2
    @assert length(model.combinatorial_breakpoints) == 1
    @assert model.combinatorial_breakpoints[1] === sums[1]
    @assert sums[1].breakpoints_count == 4
    @assert sums[1].variables[1] === variables[2] && sums[1].variables[2] === variables[3]

    # both a typed and an abstractly typed empty list are accepted
    @assert isempty(LDRModel(problem, 0, SumBreakpoints[]).combinatorial_breakpoints)
    @assert isempty(LDRModel(problem, 0, CombinatorialBreakpoints[]).combinatorial_breakpoints)
end

function is_uncertain_depends_only_on_the_standard_deviation()
    @assert !Builder.is_uncertain(certain_inflow(2))
    @assert Builder.is_uncertain(uncertain_inflow(2))
    @assert !Builder.is_uncertain(InflowVariable(:a, TruncatedNormal(0, 0, (0, 120)), 1, 2))
    @assert Builder.is_uncertain(InflowVariable(:b, TruncatedNormal(0, 0.001, (0, 120)), 1, 2))
end

function translate_inflow_variable_to_var_ref_scalar_and_vector()
    # one hydro: INFLOW_s is a scalar variable
    runnable, m = ldr_runnable_with_plain_inflows(hydros = 1)
    scalar = Builder.translate_inflow_variable_to_var_ref(runnable, uncertain_inflow(2))
    @assert scalar isa JuMP.VariableRef
    @assert scalar == m[:INFLOW_2]
    @assert JuMP.name(scalar) == "INFLOW_2"
    @assert Builder.translate_inflow_variable_to_var_ref(runnable, uncertain_inflow(3)) == m[:INFLOW_3]
    # a stage that was never declared
    @assert throws(() -> Builder.translate_inflow_variable_to_var_ref(runnable, uncertain_inflow(9)))

    # several hydros: INFLOW_s is a vector indexed by hydro id
    runnable, m = ldr_runnable_with_plain_inflows(hydros = 2)
    for hydro_id in 1:2
        variable = InflowVariable(:inflow3, TruncatedNormal(60, 20, (0, 120)), hydro_id, 3)
        reference = Builder.translate_inflow_variable_to_var_ref(runnable, variable)
        @assert reference isa JuMP.VariableRef
        @assert reference == m[:INFLOW_3][hydro_id]
    end
end

function add_combinatorial_breakpoints_skips_deterministic_variables()
    # `sum` of no variables is an empty combination, which LDR rejects at optimize!: nothing may be stored
    runnable, m = ldr_runnable_with_plain_inflows()
    certain = [certain_inflow(2), certain_inflow(3)]
    problem = hydrotoy(stages = 3, sigma = 0.0)

    Builder.add_combinatorial_breakpoints!(runnable, SumBreakpoints(certain, 3))
    Builder.add_combinatorial_breakpoints!(runnable, SumBreakpoints(InflowVariable[], 3))
    Builder.add_combinatorial_breakpoints!(runnable, [SumBreakpoints(certain, 2), SumBreakpoints(certain, 5)])
    Builder.add_combinatorial_breakpoints!(runnable, LDRModel(problem, 0, [SumBreakpoints(certain, 3)]))
    println(breakpoint_entries(m))
    @assert isempty(breakpoint_entries(m))
end

function add_combinatorial_breakpoints_accepts_empty_specifications()
    runnable, _ = ldr_runnable_with_plain_inflows()
    problem = hydrotoy(stages = 3, sigma = 20.0)
    Builder.add_combinatorial_breakpoints!(runnable, SumBreakpoints[])
    Builder.add_combinatorial_breakpoints!(runnable, CombinatorialBreakpoints[])
    Builder.add_combinatorial_breakpoints!(runnable, LDRModel(problem, 0, SumBreakpoints[]))
end

function add_combinatorial_breakpoints_rejects_unknown_kinds()
    runnable, _ = ldr_runnable_with_plain_inflows()
    @assert throws(() -> Builder.add_combinatorial_breakpoints!(runnable, OtherBreakpoints()))
    @assert throws(() -> Builder.add_combinatorial_breakpoints!(runnable, [OtherBreakpoints()]))
end

function ldr_with_only_deterministic_breakpoint_variables_is_the_plain_ldr()
    in_tempdir() do dir
        problem = hydrotoy(stages = 2, sigma = 20.0)
        # stage 1 has a deterministic inflow: nothing to refine, so the bounds must not change
        spec = [SumBreakpoints([problem.inflow_variables[1][1]], 3)]
        instance = run_instance(LDRModel(problem, 0, spec))
        objective = Builder.get_objective_results(instance)
        @assert approx(objective.primal_objective, 119250.0)
        @assert approx(objective.dual_objective, 90500.0)
    end
end

function simple_breakpoints_are_set_on_each_uncertain_inflow()
    in_tempdir() do dir
        m = ldr_instance(simple = 2).runnable.concrete_model
        @assert breakpoint_entries(m) == Set([
            (inflow_combination(m, 2), 2),
            (inflow_combination(m, 3), 2)
        ])
        # INFLOW_1 is fixed (deterministic): no breakpoints
        @assert !any(inflow_index(m, 1) in first(e) for e in breakpoint_entries(m))
    end
end

function sum_breakpoints_are_set_on_the_sum_of_the_variables()
    in_tempdir() do dir
        # the stage-1 variable is deterministic and must be left out of the sum
        instance = ldr_instance(specs = v -> [SumBreakpoints([v[1], v[2], v[3]], 4)])
        m = instance.runnable.concrete_model
        # ONE combination, INFLOW_2 + INFLOW_3 (not one entry per variable)
        @assert breakpoint_entries(m) == Set([(inflow_combination(m, 2, 3), 4)])
    end
end

function sum_breakpoints_replace_simple_breakpoints_on_the_same_combination()
    in_tempdir() do dir
        instance = ldr_instance(simple = 2, specs = v -> [SumBreakpoints([v[2]], 5)])
        m = instance.runnable.concrete_model
        @assert breakpoint_entries(m) == Set([
            (inflow_combination(m, 2), 5),   # replaced
            (inflow_combination(m, 3), 2)    # untouched
        ])
    end
end

function sum_breakpoints_on_other_combinations_are_kept_side_by_side()
    in_tempdir() do dir
        instance = ldr_instance(simple = 2, specs = v -> [SumBreakpoints([v[2], v[3]], 3)])
        m = instance.runnable.concrete_model
        @assert breakpoint_entries(m) == Set([
            (inflow_combination(m, 2), 2),
            (inflow_combination(m, 3), 2),
            (inflow_combination(m, 2, 3), 3)
        ])
    end
end

function repeated_sum_breakpoints_keep_the_last_count_whatever_the_variable_order()
    in_tempdir() do dir
        instance = ldr_instance(specs = v -> [SumBreakpoints([v[2], v[3]], 3), SumBreakpoints([v[3], v[2]], 6)])
        m = instance.runnable.concrete_model
        @assert breakpoint_entries(m) == Set([(inflow_combination(m, 2, 3), 6)])
    end
end

function build_instance_without_breakpoints_stores_none()
    in_tempdir() do dir
        m = ldr_instance().runnable.concrete_model
        @assert isempty(breakpoint_entries(m))
    end
end

# =============================================================================================
# 3. END-TO-END
# =============================================================================================

function ldr_hydrotoy2_matches_lab2ldr_golden_values()
    in_tempdir() do dir
        instance = run_instance(ldr_model(hydrotoy(stages = 2, sigma = 20.0)))
        objective = Builder.get_objective_results(instance)
        @assert approx(objective.primal_objective, 119250.0)
        @assert approx(objective.dual_objective, 90500.0)
        @assert Builder.get_termination_results(instance).termination_status == :OPTIMAL
        @assert Builder.get_time_results(instance).optimization_time >= 0.0
        @assert instance.has_ran
    end
end

function sddp_deterministic_two_stages_is_the_expected_value_solution()
    in_tempdir() do dir
        instance = run_instance(sddp_model(hydrotoy(stages = 2, sigma = 0.0)))
        objective = Builder.get_objective_results(instance)
        @assert approx(objective.lower_bound, 90500.0)
        @assert approx(objective.upper_bound, 90500.0)
        @assert objective.upper_bound_deviation == 0.0
        @assert Builder.get_termination_results(instance).termination_status == :iteration_limit
        time_results = Builder.get_time_results(instance)
        @assert time_results.train_time > 0.0 && time_results.simulation_time >= 0.0
    end
end

function sddp_deterministic_three_stages_is_the_expected_value_solution()
    in_tempdir() do dir
        model = sddp_model(hydrotoy(stages = 3, sigma = 0.0); rules = StoppingRule[IterationLimit(15)])
        objective = Builder.get_objective_results(run_instance(model))
        @assert approx(objective.lower_bound, 90750.0)
        @assert approx(objective.upper_bound, 90750.0)
    end
end

function sddp_out_of_sample_deterministic_matches_in_sample()
    in_tempdir() do dir
        model = sddp_model(hydrotoy(stages = 2, sigma = 0.0); scheme = OutOfSampleSimulationScheme(5))
        objective = Builder.get_objective_results(run_instance(model))
        @assert approx(objective.lower_bound, 90500.0)
        @assert approx(objective.upper_bound, 90500.0)
    end
end

function sddp_cvar_deterministic_equals_the_expected_value()
    in_tempdir() do dir
        # with no uncertainty any risk measure collapses to the expected value
        model = sddp_model(hydrotoy(stages = 2, sigma = 0.0); risk = CVaR(0.3, 0.5))
        objective = Builder.get_objective_results(run_instance(model))
        @assert approx(objective.lower_bound, 90500.0)
        @assert approx(objective.upper_bound, 90500.0)
    end
end

function sddp_cvar_bounds_close_on_a_stochastic_problem()
    in_tempdir() do dir
        # 5 equiprobable noises and alpha = 0.3: the alpha-tail ends in the middle of an outcome
        model = sddp_model(
            hydrotoy(stages = 2, sigma = 20.0);
            risk = CVaR(0.3, 0.5), rules = StoppingRule[IterationLimit(40)]
        )
        objective = Builder.get_objective_results(run_instance(model))
        # the policy is evaluated on the same scenario tree it was trained on
        @assert objective.upper_bound >= objective.lower_bound - 1e-6 * objective.lower_bound
        @assert objective.upper_bound <= objective.lower_bound * 1.001
    end
end

function sddp_and_ldr_bounds_are_ordered_on_a_stochastic_problem()
    in_tempdir() do dir
        problem = hydrotoy(stages = 2, sigma = 20.0)
        ldr = Builder.get_objective_results(run_instance(ldr_model(problem)))
        sddp = Builder.get_objective_results(
            run_instance(sddp_model(problem; rules = StoppingRule[IterationLimit(40)], simulations = 200))
        )
        # LDR dual <= SDDP lower bound <= SDDP policy cost <= LDR primal
        @assert ldr.dual_objective <= sddp.lower_bound
        @assert sddp.lower_bound <= ldr.primal_objective
        @assert sddp.upper_bound - sddp.upper_bound_deviation <= ldr.primal_objective
        @assert sddp.upper_bound + sddp.upper_bound_deviation >= ldr.dual_objective
        @assert sddp.upper_bound_deviation > 0
    end
end

# golden values: lab2LDR's own tests (hydrotoy2 / hydrotoy3, n simple breakpoints per inflow)
const LDR_GOLDEN = [
    (2, 1, 98081.919583, 91161.044007),
    (2, 2, 93847.451161, 91087.710925),
    (2, 3, 93412.932692, 91707.138413),
    (3, 2, 107853.175057, 91673.182804)
]

function ldr_simple_breakpoints_match_lab2ldr_golden_values()
    in_tempdir() do dir
        for (stages, n, primal, dual) in LDR_GOLDEN
            problem = hydrotoy(stages = stages, sigma = 20.0)
            objective = Builder.get_objective_results(run_instance(LDRModel(problem, n, SumBreakpoints[])))
            @assert approx(objective.primal_objective, primal; rtol = 1e-4) "stages=$stages n=$n primal $(objective.primal_objective)"
            @assert approx(objective.dual_objective, dual; rtol = 1e-4) "stages=$stages n=$n dual $(objective.dual_objective)"
        end
    end
end

function ldr_sum_breakpoints_on_one_variable_equal_simple_breakpoints()
    in_tempdir() do dir
        problem = hydrotoy(stages = 2, sigma = 20.0)
        variables = problem.inflow_variables[1]
        simple = Builder.get_objective_results(run_instance(LDRModel(problem, 3, SumBreakpoints[])))
        combined = Builder.get_objective_results(
            run_instance(LDRModel(problem, 0, [SumBreakpoints([variables[2]], 3)]))
        )
        @assert approx(combined.primal_objective, simple.primal_objective; rtol = 1e-9)
        @assert approx(combined.dual_objective, simple.dual_objective; rtol = 1e-9)
        @assert approx(combined.primal_objective, 93412.932692; rtol = 1e-4)
    end
end

function ldr_sum_breakpoints_across_stages_tighten_both_bounds()
    in_tempdir() do dir
        problem = hydrotoy(stages = 3, sigma = 20.0)
        variables = problem.inflow_variables[1]
        plain = Builder.get_objective_results(run_instance(LDRModel(problem, 0, SumBreakpoints[])))
        @assert approx(plain.primal_objective, 191500.0) && approx(plain.dual_objective, 90750.0)

        spec = [SumBreakpoints([variables[2], variables[3]], 3)]
        instance = run_instance(LDRModel(problem, 0, spec))
        objective = Builder.get_objective_results(instance)
        @assert Builder.get_termination_results(instance).termination_status == :OPTIMAL
        # richer decision rules: the primal bound cannot get worse, the dual bound cannot get lower
        @assert objective.primal_objective < plain.primal_objective
        @assert objective.dual_objective > plain.dual_objective
        @assert objective.dual_objective <= objective.primal_objective
        # characterization values produced by this code (not independent references): they
        # change only if LDR or the way the sum is built changes
        @assert approx(objective.primal_objective, 101154.47662208033; rtol = 1e-5)
        @assert approx(objective.dual_objective, 93263.42394857192; rtol = 1e-5)
    end
end

# =============================================================================================
# Run everything
# =============================================================================================

println("\n== 0. translations and mocks")
run_test(translate_stopping_rules_iteration_and_time_limit)
run_test(translate_stopping_rules_bound_stalling)
run_test(translate_stopping_rules_ldr_rule)
run_test(translate_stopping_rules_vector_keeps_order)
run_test(translate_risk_measure_for_expectation_and_cvar)
run_test(moi_optimizer_holds_a_factory)
run_test(solve_instances_are_mutable)
run_test(solve_instance_getters_before_and_after_running)
run_test(get_simulation_sampler_in_sample)
run_test(save_and_get_simulations_roundtrip)

println("\n== 1. contract with SDDPlab / lab2ldr")
run_test(contract_sddplab_reads_generated_study)
run_test(contract_sddplab_reads_inflow_marginals)
run_test(contract_cuts_are_written_as_floats)
run_test(contract_lab2ldr_reads_end_cuts)
run_test(contract_stage1_without_inflow_variable_means_zero_inflow)

println("\n== 2. low-level")
run_test(builder_config_cache_is_keyed_on_the_model)
run_test(sddp_builder_forwards_model_settings_to_the_study)
run_test(study_stopping_criterion_does_not_depend_on_the_model_rules)
run_test(time_limit_as_only_rule_stops_training)
run_test(create_final_cuts_adds_end_cuts_to_the_last_node_only)
run_test(extra_iteration_limit_stops_training)
run_test(extra_bound_stalling_rule_stops_training)
run_test(extra_ldr_rule_stops_training_when_sddp_gap_is_below_ldr_gap)
run_test(ldr_convergence_test_logic)
run_test(out_of_sample_sampler_draws_from_the_inflow_distribution)
run_test(in_sample_scheme_is_used_when_requested)
run_test(run_simulation_saves_the_requested_number_of_series)
run_test(get_sddp_bounds_expectation_arithmetic)
run_test(get_sddp_thermal_info_returns_limits_and_initial_storage)

run_test(ldr_model_stores_combinatorial_breakpoints)
run_test(is_uncertain_depends_only_on_the_standard_deviation)
run_test(translate_inflow_variable_to_var_ref_scalar_and_vector)
run_test(add_combinatorial_breakpoints_skips_deterministic_variables)
run_test(add_combinatorial_breakpoints_accepts_empty_specifications)
run_test(add_combinatorial_breakpoints_rejects_unknown_kinds)
run_test(build_instance_without_breakpoints_stores_none)
run_test(simple_breakpoints_are_set_on_each_uncertain_inflow)
run_test(sum_breakpoints_are_set_on_the_sum_of_the_variables)
run_test(sum_breakpoints_replace_simple_breakpoints_on_the_same_combination)
run_test(sum_breakpoints_on_other_combinations_are_kept_side_by_side)
run_test(repeated_sum_breakpoints_keep_the_last_count_whatever_the_variable_order)

println("\n== 3. end-to-end")
run_test(ldr_hydrotoy2_matches_lab2ldr_golden_values)
run_test(ldr_with_only_deterministic_breakpoint_variables_is_the_plain_ldr)
run_test(ldr_simple_breakpoints_match_lab2ldr_golden_values)
run_test(ldr_sum_breakpoints_on_one_variable_equal_simple_breakpoints)
run_test(ldr_sum_breakpoints_across_stages_tighten_both_bounds)
run_test(sddp_deterministic_two_stages_is_the_expected_value_solution)
run_test(sddp_deterministic_three_stages_is_the_expected_value_solution)
run_test(sddp_out_of_sample_deterministic_matches_in_sample)
run_test(sddp_cvar_deterministic_equals_the_expected_value)
run_test(sddp_cvar_bounds_close_on_a_stochastic_problem)
run_test(sddp_and_ldr_bounds_are_ordered_on_a_stochastic_problem)

all_passed = print_summary()
get(ENV, "TEST_NOEXIT", "") == "" && exit(all_passed ? 0 : 1)
