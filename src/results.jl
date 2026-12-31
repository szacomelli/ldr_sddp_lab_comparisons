module Results

abstract type Results <: Any end

abstract type TimeResults <: Results end
abstract type ObjectiveResults <: Results end
abstract type TerminationResults <: Results end
abstract type AggregateResults <: Results end

struct LDRTimeResults <: TimeResults
    optimization_time::Float64
end

struct LDRObjectiveResults <: ObjectiveResults
    primal_objective::Float64
    dual_objective::Float64
end

struct SDDPTimeResults <: TimeResults
    train_time::Float64
    simulation_time::Float64
end

struct SDDPObjectiveResults <: ObjectiveResults
    upper_bound::Float64
    lower_bound::Float64
    upper_bound_deviation::Float64
end

struct LDRTerminationResults <: TerminationResults
    termination_status::Symbol
end

struct SDDPTerminationResults <: TerminationResults
    termination_status::Symbol
end

struct LDRAggregateResults <: AggregateResults
    time_results::LDRTimeResults
    objective_results::LDRObjectiveResults
    termination_results::LDRTerminationResults
end

struct SDDPAggregateResults <: AggregateResults
    time_results::SDDPTimeResults
    objective_results::SDDPObjectiveResults
    termination_results::SDDPTerminationResults
end

export
    Results,
    TimeResults,
    ObjectiveResults,
    TerminationResults,
    AggregateResults,
    LDRTimeResults,
    SDDPTimeResults,
    LDRObjectiveResults,
    SDDPObjectiveResults,
    LDRTerminationResults,
    SDDPTerminationResults,
    LDRAggregateResults,
    SDDPAggregateResults
end
