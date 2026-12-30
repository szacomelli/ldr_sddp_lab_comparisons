module Comparisons

abstract type Comparison end
abstract type Subject end
abstract type Transformation end
function transform(::Any, ::Transformation) end

struct Identity <: Transformation end

struct ToString <: Transformation end
function transform(v::Any, ::ToString) return string(v) end

struct Truncate <: Transformation
    decimal_places::Int
end
function transform(v::Union{Float64, Int}, t::Truncate)
    trunc(v; digits=t.decimal_places)
end
function transform(v::Union{Vector{Union{Float64, Int}}, Tuple{Union{Float64, Int}}}, t::Truncate)
    return transform.(v, Ref(t))
end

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
    transform::Transformation
end

struct SeriesComparison <: Comparison
    name::Symbol
    # agrupa os subjects por id, como "número de estágios do problema" nos plots atuais
    subjects::Dict{Symbol, Vector{<:Subject}}
    transform::Transformation #será que deveria ser um dict também? permitiria comparações mais gerais do que Series
    identifiers::Vector{Symbol} # tem que ser do tamanho do dict, são os ids que levam nos subjects
    identifiers_category::Symbol
end

end
