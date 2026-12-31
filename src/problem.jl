module Problem

abstract type StochasticProblem <: Any end

abstract type FutureCostFunction <: Any end

struct FCFCutsApproximation <: FutureCostFunction
    coefficients::Matrix{Float64}
    intercepts::Vector{Float64}
end

abstract type InflowDistribution <: Any end

struct TruncatedNormal <: InflowDistribution
    mean::Float64
    standard_deviation::Float64
    bounds::Tuple{Float64, Float64}
end

struct TruncatedMultivariateNormal <: InflowDistribution
    means::Vector{Float64}
    covariance_matrix::Matrix{Float64}
    bounds::Vector{Tuple{Float64, Float64}}
end

abstract type Variable <: Any end

struct InflowVariable
    name::Symbol
    distribution::InflowDistribution
    hydro_id::Int
    stage::Int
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
    inflow_variables::Dict{Int, Vector{Union{Nothing, InflowVariable}}} # id da hydro -> stage -> inflow_dist
    future_cost_function::FutureCostFunction
end

export HydroDispatchProblem,
    Hydro,
    Thermal,
    FutureCostFunction,
    FCFCutsApproximation,
    InflowDistribution,
    TruncatedNormal,
    TruncatedMultivariateNormal,
    Variable,
    InflowVariable

end
