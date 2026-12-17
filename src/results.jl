module Results

abstract type Results <: Any end

abstract type TimeResults <: Results end
abstract type ObjectiveResults <: Results end
abstract type TerminationResults <: Results end

struct LDRTimesResults <: TimeResults
    primal_time::Float64
    dual_time::Float64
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
end

struct LDRTerminationResults <: TerminationResults
    termination_status::Symbol
end

struct SDDPTerminationResults <: TerminationResults
    termination_statuses::Vector{Symbol}
end

export
    LDRTimesResults,
    SDDPTimesResults,
    LDRObjectiveResults,
    SDDPObjectiveResults,
    LDRTerminationResults,
    SDDPTerminationResults
end
