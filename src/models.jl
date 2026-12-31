include("problem.jl")

module Models

using ..Problem

abstract type Model <: Any end

abstract type CombinatorialBreakpoints <: Any end

struct SumBreakpoints <: CombinatorialBreakpoints
    variables::Vector{InflowVariable}
    breakpoints_count::Int
end

struct LDRModel <: Model
    problem::HydroDispatchProblem
    simple_breakpoints_count::Int
    combinatorial_breakpoints::Vector{<:CombinatorialBreakpoints}
end

abstract type StoppingRule <: Any end

struct IterationLimit <: StoppingRule
    max_iterations::Int
end

struct TimeLimit <: StoppingRule
    max_time::Float64
end

struct BoundStalling <: StoppingRule
    iteration_number::Int
    atol::Float64
    rtol::Float64

    BoundStalling(iteration_number; atol=0.0, rtol=0.0) = new(iteration_number, atol, rtol)
end

struct LDRStoppingRule <: StoppingRule
    upper_bound::Float64
    lower_bound::Float64
    tol::Float64
    optimization_time::Float64
    time_multiplication_factor::Float64
end

abstract type RiskMeasure <: Any end
struct Expectation <: RiskMeasure end
struct CVaR <: RiskMeasure
    alpha::Float64
    lambda::Float64
end

abstract type SimulationSampleScheme <: Any end
struct InSampleSimulationScheme <: SimulationSampleScheme end
struct OutOfSampleSimulationScheme <: SimulationSampleScheme
    sample_size::Int
end

struct SDDPModel <: Model
    problem::HydroDispatchProblem
    forward_branchings_count::Int
    simulation_count::Int
    simulation_scheme::SimulationSampleScheme
    stopping_rules::Vector{<:StoppingRule}
    # nao sei se é totalmente necessário, talvez só utilzaremos esperança
    risk_measure::RiskMeasure
end

export
    Model,
    LDRModel,
    SDDPModel,
    CombinatorialBreakpoints,
    SumBreakpoints,
    RiskMeasure,
    Expectation,
    CVaR,
    StoppingRule,
    IterationLimit,
    TimeLimit,
    BoundStalling,
    LDRStoppingRule,
    SimulationSampleScheme,
    InSampleSimulationScheme,
    OutOfSampleSimulationScheme
end
