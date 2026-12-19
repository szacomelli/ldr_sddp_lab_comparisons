using Pkg
Pkg.activate("..")

# builder.jl includes results.jl and models.jl itself and defines `module Builder`.
# NOTE: it only loads once the issues listed in the README comment at the bottom
# of this file are fixed.
include("../builder.jl")

using .Builder
using .Builder.SDDP
using .Builder.Models:
    Model,
    LDRModel,
    SDDPModel,
    Expectation,
    CVaR,
    IterationLimit,
    TimeLimit,
    StoppingRule,
    InSampleSimulationScheme

# ---------------------------------------------------------------------------
# translate_stopping_rules
# ---------------------------------------------------------------------------

function translate_stopping_rules_iteration_limit()
    result = Builder.translate_stopping_rules(IterationLimit(250))
    @assert result isa SDDP.IterationLimit
    @assert result.limit == 250
end

function translate_stopping_rules_time_limit()
    result = Builder.translate_stopping_rules(TimeLimit(12.5))
    @assert result isa SDDP.TimeLimit
    @assert result.limit == 12.5
end

function translate_stopping_rules_vector_keeps_order()
    rules = StoppingRule[IterationLimit(10), TimeLimit(3.0), IterationLimit(20)]
    result = Builder.translate_stopping_rules(rules)
    @assert length(result) == 3
    @assert result[1] isa SDDP.IterationLimit && result[1].limit == 10
    @assert result[2] isa SDDP.TimeLimit && result[2].limit == 3.0
    @assert result[3] isa SDDP.IterationLimit && result[3].limit == 20
end

function translate_stopping_rules_empty_vector()
    @assert isempty(Builder.translate_stopping_rules(StoppingRule[]))
end

# ---------------------------------------------------------------------------
# translate_risk_measure
# ---------------------------------------------------------------------------

function translate_risk_measure_for_expectation_and_cvar()
    @assert Builder.translate_risk_measure(Expectation()) isa Builder.SDDPlab.Engines.Expectation

    cvar = CVaR(0.3, 0.7)
    result = Builder.translate_risk_measure(cvar)
    @assert result isa Builder.SDDPlab.Engines.CVaR
    @assert result.alpha == cvar.alpha
    @assert result.lambda == cvar.lambda
end

# ---------------------------------------------------------------------------
# ConcreteLDRStoppingRule
# ---------------------------------------------------------------------------

function concrete_ldr_stopping_rule_status()
    rule = Builder.ConcreteLDRStoppingRule(10.0, 5.0, 0.1, 2.0, 3.0)
    @assert SDDP.stopping_rule_status(rule) == :ldr_bound
end

# ---------------------------------------------------------------------------
# get_simulation_sampler
# ---------------------------------------------------------------------------

struct MockRunnable <: Builder.Runnable
    result::Any
end

# run(::Runnable) is a no-op by default, so give the mock a real behaviour
Builder.run(r::MockRunnable) = r.result

function get_simulation_sampler_in_sample()
    sampler = Builder.get_simulation_sampler(MockRunnable(nothing), 3, nothing, InSampleSimulationScheme())
    @assert sampler isa SDDP.InSampleMonteCarlo
end

# ---------------------------------------------------------------------------
# SolveInstance accessors and run_instance, using lightweight mocks
# ---------------------------------------------------------------------------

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

function solve_instance_getters_before_running()
    runnable = MockRunnable(nothing)
    instance = MockSolveInstance(runnable, :optimizer, :model, false, nothing)

    @assert Builder.get_runnable(instance) === runnable
    @assert Builder.get_optimizer(instance) == :optimizer
    @assert Builder.get_model(instance) == :model
    @assert Builder.get_aggregate_results(instance) === nothing
    # no results yet: every sub-result must be nothing instead of throwing
    @assert Builder.get_time_results(instance) === nothing
    @assert Builder.get_objective_results(instance) === nothing
    @assert Builder.get_termination_results(instance) === nothing
end

function solve_instance_getters_after_running()
    results = MockResults(:time, :objective, :termination)
    instance = MockSolveInstance(MockRunnable(results), :optimizer, :model, false, nothing)

    Builder.run_instance(instance)

    @assert instance.has_ran == true
    @assert Builder.get_aggregate_results(instance) === results
    @assert Builder.get_time_results(instance) == :time
    @assert Builder.get_objective_results(instance) == :objective
    @assert Builder.get_termination_results(instance) == :termination
end

# ---------------------------------------------------------------------------
# Run everything
# ---------------------------------------------------------------------------

translate_stopping_rules_iteration_limit()
translate_stopping_rules_time_limit()
translate_stopping_rules_vector_keeps_order()
translate_stopping_rules_empty_vector()
translate_risk_measure_for_expectation_and_cvar()
concrete_ldr_stopping_rule_status()
get_simulation_sampler_in_sample()
solve_instance_getters_before_running()
solve_instance_getters_after_running()

println("builder: all tests passed")
