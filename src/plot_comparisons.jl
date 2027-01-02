module PlotComparisons

using ..Comparisons
using ..Plots

function translate_symbol_to_text(s::Symbol)
    lowered = join(split(string(s), "_"), " ")
    return uppercasefirst(lowered)
end

function extract_series(subject::CollectionSubject, comparison, legends, series_vector)
    periods = comparison.identifiers
    subject_name = subject.name
    values_dict = transform(subject, comparison.transform)
    for key in keys(values_dict)
        legend_title = string(subject.name)*"_"*string(key)
        push!(legends, legend_title)
        ts_serie = Vector{Float64}()
        for j in 1:length(periods)
            ts_subject = get_subject(comparison, subject_name, periods[j])
            ts_value = transform(ts_subject.values[key], comparison.transform)
            push!(ts_serie, ts_value)
        end
        push!(series_vector, ts_serie)
    end
end

function extract_series(subject::ValueSubject, comparison, legends, series_vector)
    periods = comparison.identifiers
    subject_name = subject.name
    legend_title = string(subject_name)
    push!(legends, legend_title)
    ts_serie = Vector{Float64}()
    for j in 1:length(periods)
        ts_subject = get_subject(comparison, subject_name, periods[j])
        ts_value = transform(ts_subject.value, comparison.transform)
        push!(ts_serie, ts_value)
    end
    push!(series_vector, ts_serie)
end

# assume que os vetores de subjects são consistentes entre si, isto é,
# que dois vetores serão iguais em conteúdo, mudando apenas os valores
# concretos DENTRO de cada subject, mas não o tipo do subject ou o que
# ele representa
function series_comparison_to_line_plot(comparison::SeriesComparison)
    periods = comparison.identifiers
    title = translate_symbol_to_text(comparison.name)
    x_axis_title = translate_symbol_to_text(comparison.identifiers_category)
    y_axis_title = translate_symbol_to_text(comparison.subjects_category) * " values"

    legend = Vector{String}()
    series_vector = Vector{Vector{Float64}}()
    for i in 1:length(comparison.subjects[periods[1]])
        subject = comparison.subjects[periods[1]][i]
        extract_series(subject, comparison, legend, series_vector)
    end
    series = reduce(vcat, permutedims.(series_vector))
    return LinePlot(series, periods, title, legend, x_axis_title, y_axis_title)
end

export series_comparison_to_line_plot
end
