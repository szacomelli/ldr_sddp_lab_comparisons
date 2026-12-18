include("problem.jl")

module Models

using ..Problem

abstract type Model <: Any end

abstract type CombinatorialBreakpoints <: Any end

struct SumBreakpoints <: CombinatorialBreakpoints
    variables::Vector{InflowVariable}
end

struct LDRModel <: Model
    problem::HydroDispatchProblem
    simple_breakpoints_count::Int
    combinatiorial_breakpoints::Vector{CombinatorialBreakpoints}
end

abstract type StoppingRule <: Any end

struct IterationLimit <: StoppingRule
    max_iterations::Int
end

abstract type RiskMeasure <: Any end
struct Expectation <: RiskMeasure end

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
    stopping_rules::Vector{StoppingRule}
    # nao sei se é totalmente necessário, talvez só utilzaremos esperança
    risk_measure::RiskMeasure
end

export
    Model,
    LDRModel,
    SDDPModel,
    SumBreakpoints,
    Expectation,
    IterationLimit,
    InSampleSimulationScheme,
    OutOfSampleSimulationScheme
end
