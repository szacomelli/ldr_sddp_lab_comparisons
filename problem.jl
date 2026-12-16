using Distributions

abstract type StochasticProblem <: Any end

abstract type FutureCostFunction <: Any end

struct FCFCutsApproximation <: FutureCostFunction
    coefficients::Matrix{Int64}
    intercepts::Vector{Int64}
end

struct Hydro
    id::Int
    initial_storage::Float64
    min_storage::Float64
    max_storage::Float64
    max_generation::Float64
end

struct Thermal
    id::Int
    cost::Float64
    max_generation::Float64
end

struct HydroDispatchProblem <: StochasticProblem
    stages::Int
    hydros::Vector{Hydro}
    thermals::Vector{Thermal}
    loads::Dict{Int, Float64} #leva um stage em um load deterministico
    inflow_distributions::Dict{Int, Vector{Distribution}} # id da hydro -> stage -> inflow_dist
    future_cost_function::FutureCostFunction
end
