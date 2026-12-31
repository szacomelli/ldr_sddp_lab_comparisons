module Plots

abstract type Plot end

struct LinePlot <: Plot
    series::Matrix{Float64} #mxn, m=series diferentes, n=observacoes
    periods::Vector{Any}
    title::String
    legend::Vector{String}
    x_axis_title::String
    y_axis_title::String
end

struct LinePlotWithMarkers <: Plot
    plot::LinePlot
    marker_values::Matrix{Union{Float64, String}}
end

#cuidado: as matrizes em LinePlot e BarPlot têm significados diferentes
struct BarPlot <: Plot
    values::Matrix{Float64} #mxn, m=barras, n=categorias
    categories::Vector{Union{Float64, String, Int}}
    bar_names::Vector{String}
    title::String
    x_axis_title::String
    y_axis_title::String
end

abstract type PlotConfiguration end # manter ou descartar?
#
struct LinePlotAdditionalConfiguration <: PlotConfiguration
    #nothing usa o padrão
    x_ticks_count::Union{Nothing, Int}
    y_ticks_count::Union{Nothing, Int}
    line_styles::Union{Nothing, Vector{Symbol}} #nothing usa o padrão
    line_colors::Union{Nothing, Vector{Symbol}} #nothing usa o padrão
    line_width::Union{Nothing, Int} #2 é o padrão
end
#cores: :light_blue, :cobalt, :red, :wine, :dark_purple, :black, :grey, :orange
#line_styles: :solid, :dot, :dashdot, :dashdotdot
struct LinePlotWithMarkersAdditionalConfiguration <: PlotConfiguration
    line_config::LinePlotAdditionalConfiguration
    marker_types::Union{Nothing,Vector{Symbol}}
    marker_size::Union{Nothing,Float64} #default to 5
end

struct BarPlotAdditionalConfiguration <: PlotConfiguration
    bar_width::Union{Nothing,Float64} #1: padrão. 2: dobro
    bar_colors::Union{Nothing,Vector{Symbol}}
    y_ticks_count::Union{Nothing, Int} #nothing: usa o padrão
end
struct SimpleConfiguration <: PlotConfiguration
    axes_thickness::Union{Nothing,Float64} #nothing usa padrão
    y_scale::Symbol # log10, identity
    legend_on::Bool
    title_size::Union{Nothing,Int} #padrao 15
    axes_title_size::Union{Nothing,Int} #padrao 10
    additional_configuration_by_type::PlotConfiguration
    path_to_save::Union{Nothing,String} # default to pwd()/plots
end

export Plot,
    PlotConfiguration,
    LinePlot,
    LinePlotWithMarkers,
    BarPlot,
    LinePlotAdditionalConfiguration,
    LinePlotWithMarkersAdditionalConfiguration,
    BarPlotAdditionalConfiguration,
    SimpleConfiguration

end
