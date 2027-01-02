module Comparisons

abstract type Comparison end
abstract type Subject end
abstract type Transformation end
function transform(::Any, ::Transformation) end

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

function transform(s::ValueSubject, t::Transformation)
    return transform(s.value, t)
end
function transform(s::CollectionSubject, t::Transformation)
    d = Dict{Symbol, Any}()
    for (key, value) in s.values
        d[key] = transform(value, t)
    end
    return d
end

struct Identity <: Transformation end
function transform(v::Any, ::Identity) return v end
function transform(v::ValueSubject, ::Identity) return v.value end
function transform(v::CollectionSubject, ::Identity) return v.values end

struct ToString <: Transformation end
function transform(v::Any, ::ToString) return string(v) end
function transform(v::ValueSubject, t::ToString) return transform(v.value, t) end
function transform(v::CollectionSubject, t::ToString)
    d = Dict{Symbol, Any}()
    for (key, value) in v.values
        d[key] = transform(value, t)
    end
    return d
end

struct Truncate <: Transformation
    decimal_places::Int
end
function transform(v::Union{Float64, Int}, t::Truncate)
    trunc(v; digits=t.decimal_places)
end
function transform(v::Union{AbstractVector{<:Union{Float64,Int}}, Tuple{Vararg{Union{Float64, Int}}}}, t::Truncate)
    return transform.(v, Ref(t))
end

struct SingleComparison <: Comparison
    name::Symbol
    subjects::Vector{<:Subject}
    subjects_category::Symbol
    transform::Transformation
end

struct SeriesComparison <: Comparison
    name::Symbol
    # agrupa os subjects por id, como "número de estágios do problema" nos plots atuais
    subjects::AbstractDict{Symbol, <:AbstractVector}#<:Vector{<:Subject}}
    subjects_category::Symbol
    transform::Transformation #será que deveria ser um dict também? permitiria comparações mais gerais do que Series
    identifiers::Vector{Symbol} # tem que ser do tamanho do dict, são os ids que levam nos subjects
    identifiers_category::Symbol
end

function get_subject(comparison::SingleComparison, name::Symbol)
    subjects = comparison.subjects
    for i in 1:length(subjects)
        if subjects[i].name == name
            return subjects[i]
        end
    end
    error("invalid name")
end

function get_subject(comparison::SeriesComparison, name::Symbol, identifier::Symbol)
    subjects = comparison.subjects[identifier]
    for i in 1:length(subjects)
        if subjects[i].name == name
            return subjects[i]
        end
    end
    error("invalid name")
end

export Comparison,
    Transformation,
    Subject,
    transform,
    ValueSubject,
    CollectionSubject,
    RecordSubject,
    Identity,
    Truncate,
    ToString,
    SingleComparison,
    SeriesComparison,
    get_subject

end
