module ComparisonCreator

using ..Problem
using ..Models
using ..Results
using ..Comparisons

function single_comparison_creator(::Vector{Results}) end

function create_termination_subject(t::LDRTerminationResults)
    termination_status = t.termination_status
    return subject = ValueSubject(:ldr_termination, termination_status)
end

function create_termination_subject(t::SDDPTerminationResults)
    termination_status = t.termination_status
    return subject = ValueSubject(:sddp_termination, termination_status)
end

function create_total_time_subject(t::LDRTimeResults)
    total_time = t.optimization_time
    return subject = ValueSubject(:ldr_total_time, total_time)
end

function create_total_time_subject(t::SDDPTimeResults)
    total_time = t.train_time + t.simulation_time
    return subject = ValueSubject(:sddp_total_time, total_time)
end

function create_upper_bound_subject(t::LDRObjectiveResults)
    upper_bound = t.primal_objective
    return subject = ValueSubject(:ldr_upper_bound, upper_bound)
end

function create_upper_bound_subject(t::SDDPObjectiveResults)
    upper_bound = t.upper_bound + t.upper_bound_deviation
    return subject = ValueSubject(:sddp_upper_bound, upper_bound)
end

function create_lower_bound_subject(t::LDRObjectiveResults)
    lower_bound = t.dual_objective
    return subject = ValueSubject(:ldr_lower_bound, lower_bound)
end

function create_lower_bound_subject(t::SDDPObjectiveResults)
    lower_bound = t.lower_bound
    return subject = ValueSubject(:sddp_lower_bound, lower_bound)
end

function create_bounds_subject(t::LDRObjectiveResults)
    bounds = Dict(:upper => t.primal_objective, :lower => t.dual_objective)
    return subject = CollectionSubject(:ldr_bounds, bounds)
end

function create_bounds_subject(t::SDDPObjectiveResults)
    bounds = Dict(:upper => t.upper_bound + t.upper_bound_deviation, :lower => t.lower_bound)
    return subject = CollectionSubject(:sddp_bounds, bounds)
end

function string_representation(p::FCFCutsApproximation)
    return string(length(p.intercepts)) * " cortes"
end

function string_representation(p::HydroDispatchProblem)
    stages = string(p.stages) * " estágios"
    hydro_count = string(length(p.hydros)) * " hidrelétricas"
    thermal_count = string(length(p.thermals)) * " termelétricas"
    fcf = string_representation(p.future_cost_function)
    return "HydroDispatchProblem com " *
        join([stages, hydro_count, thermal_count, fcf], ", ")
end

function string_representation(p::Union{Int, Float64, String, Symbol, Bool}) return string(p) end

function string_representation(p::SumBreakpoints)
    return "SumBreakpoints com " * string(p.breakpoints_count) * " breakpoints"
end

function string_representation(p::IterationLimit) return "IterationLimit: $(p.max_iterations)" end
function string_representation(p::TimeLimit) return "TimeLimit: $(p.max_time)" end
function string_representation(p::BoundStalling) return "BoundStalling: $(p.iteration_number); atol=$(p.atol), rtol=$(p.rtol)" end
function string_representation(p::LDRStoppingRule)
    return "LDRStoppingRule: bound=($(p.upper_bound), $(p.lower_bound)), tol=$(p.tol), time=$(p.time_multiplication_factor)x$(p.optimization_time)"
end

function string_representation(p::Expectation) return "Risco neutro" end
function string_representation(p::CVaR) return "CVaR: α=$(p.alpha), λ=$(p.lambda)" end

function string_representation(p::InSampleSimulationScheme) return "Simulação in-sample" end
function string_representation(p::OutOfSampleSimulationScheme) return "Simulação out-of-sample: $(p.sample_size) amostras" end

function string_representation(p::AbstractVector) return join(string_representation.(p), "; ") end

function get_field_values(t::Model)
    return Dict(
        Symbol(string(field)) => string_representation(getfield(t, field))
        for field in fieldnames(typeof(t))
    )
end

function create_model_subject(t::LDRModel)
    field_values = get_field_values(t)
    name = :ldr_model
    return RecordSubject(name, field_values)
end

function create_model_subject(t::SDDPModel)
    field_values = get_field_values(t)
    name = :sddp_model
    return RecordSubject(name, field_values)
end

function create_models_profile_single_comparison(ts::Vector{<:Model})
    subjects = create_model_subject.(ts)
    transform = Identity()
    name = :models_profile_comparison
    subjects_category = :model_profile
    return SingleComparison(name, subjects, subjects_category, transform)
end

function create_termination_single_comparison(ts::Vector{<:TerminationResults})
    subjects = create_termination_subject.(ts)
    transform = ToString()
    name = :termination_results_comparison
    subjects_category = :termination
    return SingleComparison(name, subjects, subjects_category, transform)
end

function create_total_time_single_comparison(ts::Vector{<:TimeResults})
    subjects = create_total_time_subject.(ts)
    transform = ToString()
    name = :total_time_comparison
    subjects_category = :total_time
    return SingleComparison(name, subjects, subjects_category, transform)
end

function create_upper_bound_single_comparison(ts::Vector{<:ObjectiveResults})
    subjects = create_upper_bound_subject.(ts)
    transform = Truncate(2)
    name = :upper_bound_comparison
    subjects_category = :upper_bound
    return SingleComparison(name, subjects, subjects_category, transform)
end

function create_lower_bound_single_comparison(ts::Vector{<:ObjectiveResults})
    subjects = create_lower_bound_subject.(ts)
    transform = Truncate(2)
    name = :lower_bound_comparison
    subjects_category = :lower_bound
    return SingleComparison(name, subjects, subjects_category, transform)
end

function create_bounds_single_comparison(ts::Vector{<:ObjectiveResults})
    subjects = create_bounds_subject.(ts)
    transform = Truncate(2)
    name = :bounds_comparison
    subjects_category = :bound
    return SingleComparison(name, subjects, subjects_category, transform)
end

function create_termination_series_comparison(
    ts::AbstractDict{Symbol, <:AbstractVector},
    identifiers::Vector{Symbol},
    category::Symbol
    )
    subjects = Dict{Symbol, Vector{ValueSubject}}()
    for i in 1:length(identifiers)
        ts_id = identifiers[i]
        subjects[ts_id] = create_termination_subject.(ts[ts_id])
    end
    transform = ToString()
    name = Symbol("termination_results_by_"* string(category) *"_comparison")
    subjects_category = :termination
    return SeriesComparison(name, subjects, subjects_category, transform, identifiers, category)
end

function create_total_time_series_comparison(
    ts::AbstractDict{Symbol, <:AbstractVector},
    identifiers::Vector{Symbol},
    category::Symbol
    )
    subjects = Dict{Symbol, Vector{ValueSubject}}()
    for i in 1:length(identifiers)
        ts_id = identifiers[i]
        subjects[ts_id] = create_total_time_subject.(ts[ts_id])
    end
    transform = ToString()
    name = Symbol("total_time_by_"* string(category) *"_comparison")
    subjects_category = :total_time
    return SeriesComparison(name, subjects, subjects_category, transform, identifiers, category)
end

function create_upper_bound_series_comparison(
    ts::AbstractDict{Symbol, <:AbstractVector},
    identifiers::Vector{Symbol},
    category::Symbol
    )
    subjects = Dict{Symbol, Vector{ValueSubject}}()
    for i in 1:length(identifiers)
        ts_id = identifiers[i]
        subjects[ts_id] = create_upper_bound_subject.(ts[ts_id])
    end
    transform = Truncate(2)
    name = Symbol("upper_bound_by_"* string(category) *"_comparison")
    subjects_category = :upper_bound
    return SeriesComparison(name, subjects, subjects_category, transform, identifiers, category)
end

function create_lower_bound_series_comparison(
    ts::AbstractDict{Symbol, <:AbstractVector},
    identifiers::Vector{Symbol},
    category::Symbol
    )
    subjects = Dict{Symbol, Vector{ValueSubject}}()
    for i in 1:length(identifiers)
        ts_id = identifiers[i]
        subjects[ts_id] = create_lower_bound_subject.(ts[ts_id])
    end
    transform = Truncate(2)
    name = Symbol("lower_bound_by_"* string(category) *"_comparison")
    subjects_category = :lower_bound
    return SeriesComparison(name, subjects, subjects_category, transform, identifiers, category)
end

function create_bounds_series_comparison(
    ts::AbstractDict{Symbol, <:AbstractVector},
    identifiers::Vector{Symbol},
    category::Symbol
    )
    subjects = Dict{Symbol, Vector{CollectionSubject}}()
    for i in 1:length(identifiers)
        ts_id = identifiers[i]
        subjects[ts_id] = create_bounds_subject.(ts[ts_id])
    end
    transform = Truncate(2)
    name = Symbol("bounds_by_"* string(category) *"_comparison")
    subjects_category = :bound
    return SeriesComparison(name, subjects, subjects_category, transform, identifiers, category)
end

export
    create_termination_single_comparison,
    create_total_time_single_comparison,
    create_upper_bound_single_comparison,
    create_lower_bound_single_comparison,
    create_bounds_single_comparison,
    create_termination_series_comparison,
    create_total_time_series_comparison,
    create_upper_bound_series_comparison,
    create_lower_bound_series_comparison,
    create_bounds_series_comparison

end
