module Comparisons

include("models.jl")
include("results.jl")

using Models:
    LDRModel,
    SDDPModel

using Results:
    TimeResults,
    ObjectiveResults,
    TerminationResults

abstract type Comparison end
abstract type Subject end
abstract type Transformation end

struct Identity <: Transformation end

struct RecordSubject <: Subject #representa a ideia de um objeto com campos e valores
    name::Symbol
    field_values::Dict{Symbol, Any}
end
struct ValueSubject <: Subject #representa um único valor de interesse, como tempo de treino
    name::Symbol
    value::Any
end
# talvez eu nao use, poderia substituir por um vetor do anterior
struct CollectionSubject <: Subject #um grupo pequeno do anterior, como upper e lower bound
    name::Symbol
    values::Dict{Symbol, Any}
end

struct SingleComparison <: Comparison
    name::Symbol
    subjects::Vector{<:Subject}
    target::TargetData
end

struct SeriesComparison <: Comparison
    name::Symbol
    # agrupa os subjects por id, como "número de estágios do problema" nos plots atuais
    subjects::Dict{Symbol, Vector{<:Subject}}
    target::TargetDataType #será que deveria ser um dict também? permitiria comparações mais gerais do que Series
    identifiers::Vector{Symbol} # tem que ser do tamanho do dict, são os ids que levam nos subjects
end

end
