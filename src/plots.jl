module Plots

abstract type Plot end

struct LinePlot <: Plot
    series::Matrix{Float64} #mxn, m=series diferentes, n=observacoes
    observations::Vector{Float64}
    title::String
    legend::Vector{String}
    x_axis_title::String
    y_axis_title::String
end

struct LinePlotWithMarkers <: Plot
    plot::LinePlot
    marker_values::Matrix{Union{Float64, String}}
end

struct BarPlot <: Plot
    values::Matrix{Float64} #mxn, m=series diferentes, n=observacoes
    categories::Vector{Union{Float64, String}}
    title::String
    legend::Vector{String}
    x_axis_title::String
    y_axis_title::String
end

abstract type PlotConfiguration end # manter ou descartar?
#cores: :light_blue, :cobalt, :red, :wine, :dark_purple, :black, :grey, :orange
#line_styles: :solid, :dot, :dashdot, :dashdotdot
struct LinePlotWithMarkersAdditionalConfiguration <: PlotConfiguration
    line_config::LinePlotAdditionalConfiguration
    marker_types::Vector{Symbol}
    marker_sizes::Vector{Float64}
end
struct LinePlotAdditionalConfiguration <: PlotConfiguration
    #nothing usa o padrão
    y_ticks_count::Union{Nothing, Int}
    y_ticks_count::Union{Nothing, Int}
    line_styles::Union{Nothing, Vector{Symbol}} #nothing usa o padrão
    line_colors::Union{Nothing, Vector{Symbol}} #nothing usa o padrão
end
struct BarPlotAdditionalConfiguration <: PlotConfiguration
    bar_width::Float64 #1: padrão. 2: dobro
    bar_colors::Vector{:Symbol}
    y_ticks_count::Union{Nothing, Int} #nothing: usa o padrão
end
struct SimpleConfiguration <: PlotConfiguration
    axis_thickness::Float64
    y_scale::Symbol # log10, identity
    legend_on::Bool
    title_size::Float64
    axes_title_size::Float64
    additional_configuration_by_type::PlotConfiguration
end

end
