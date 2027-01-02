

module PlotBackends

import Plots as Plt
using StatsPlots

using ..Plots: Plot,
    LinePlot,
    LinePlotWithMarkers,
    BarPlot,
    PlotConfiguration,
    SimpleConfiguration,
    LinePlotAdditionalConfiguration,
    LinePlotWithMarkersAdditionalConfiguration,
    BarPlotAdditionalConfiguration


abstract type PlotBackend end

struct MatplotlibBackend <: PlotBackend end
struct JuliaBackend <: PlotBackend end

function build_plot(::Plot, ::PlotConfiguration, ::PlotBackend) end
function display_plot(::Plot, ::PlotConfiguration, ::PlotBackend) end
function save_plot(::String, ::Plot, ::PlotConfiguration, ::PlotBackend) end

function display_plot(plot::Plot, config::PlotConfiguration, ::JuliaBackend)
    p = build_plot(plot, config, JuliaBackend())
    display_figure(p)
end

function save_plot(image_name::String, plot::Plot, config::PlotConfiguration, ::JuliaBackend)
    p = build_plot(plot, config, JuliaBackend())
    path = joinpath(pwd(), "plots")
    if config.path_to_save != nothing
        path = config.path_to_save
    end
    mkpath(path)
    save_figure(p, joinpath(path, image_name))
end

const color_map = Dict(
            :light_blue  => :lightskyblue,
            :cobalt      => :royalblue,
            :red         => :red,
            :wine        => :maroon,
            :dark_purple => :indigo,
            :black       => :black,
            :grey        => :gray,
            :orange      => :darkorange
        )

function translate_config(line_config::LinePlotAdditionalConfiguration, ::JuliaBackend)
    line_colors = line_config.line_colors
    line_styles = line_config.line_styles
    colors = :tab10
    if line_colors != nothing
        colors = [color_map[line_colors[i]] for i in 1:length(line_colors)]
    end

    linestyles = :solid
    if line_styles != nothing
        linestyles = line_styles
    end

    linewidth = 2
    if line_config.line_width != nothing
        linewidth = line_config.line_width
    end

    nxticks = line_config.x_ticks_count
    nyticks = line_config.y_ticks_count
    return colors, linestyles, linewidth, nxticks, nyticks
end

function translate_config(config::SimpleConfiguration, ::JuliaBackend)
    axis_lw = config.axes_thickness
    yscale = config.y_scale
    show_legend = config.legend_on
    title_size = 15
    if config.title_size != nothing
        title_size = config.title_size
    end
    label_size = 10
    if config.axes_title_size != nothing
        label_size = config.axes_title_size
    end
    return axis_lw, yscale, show_legend, title_size, label_size
end

function build_plot(plot::LinePlot, config::SimpleConfiguration, ::JuliaBackend)
    line_config = config.additional_configuration_by_type
    series_count = size(plot.series, 1)
    x = plot.periods
    ys = [plot.series[i, :] for i in 1:series_count]

    axis_lw, yscale, show_legend, title_size, label_size = translate_config(config, JuliaBackend())
    colors, linestyles, linewidth, nxticks, nyticks = translate_config(line_config, JuliaBackend())

    title = plot.title
    x_title = plot.x_axis_title
    y_title = plot.y_axis_title

    p = plot_lines(x, ys...;
                    series_names = plot.legend,   # legend names for the lines
                    labels       = nothing,   # per-point labels (numbers or strings)
                    stds         = nothing,   # per-point std -> CI band
                    label_names  = Dict(),    # optional label => legend text
                    markers      = DEFAULT_MARKERS,
                    colors       = colors,
                    linestyles = linestyles,
                    title = title, xlabel = x_title, ylabel = y_title,
                    ms = 6, lw = linewidth, band_alpha = 0.2,
                    axis_lw         = axis_lw,          # frame thickness; nothing = backend default
                    yscale          = yscale,        # :identity, :log10, :log2, :ln
                    show_legend     = show_legend,
                    legend_position = :outertopright,
                    title_size      = title_size,               # main title font size
                    label_size      = label_size,               # axis title font size
                    nxticks         = nxticks,          # approximate tick count; nothing = auto
                    nyticks         = nyticks,
                   )
    return p
end

function translate_config(config::LinePlotWithMarkersAdditionalConfiguration, ::JuliaBackend)
    markers = DEFAULT_MARKERS
    if config.marker_types != nothing
        markers = config.marker_types
    end
    ms = 5
    if config.marker_size != nothing
        ms = config.marker_size
    end
    return markers, ms
end

function build_plot(plot::LinePlotWithMarkers, config::SimpleConfiguration, ::JuliaBackend)
    marker_config = config.additional_configuration_by_type
    line_config = marker_config.line_config
    series_count = size(plot.plot.series, 1)

    x = plot.plot.periods
    ys = [plot.plot.series[i, :] for i in 1:series_count]
    labels = [plot.marker_values[i, :] for i in 1:series_count]

    axis_lw, yscale, show_legend, title_size, label_size = translate_config(config, JuliaBackend())
    colors, linestyles, linewidth, nxticks, nyticks = translate_config(line_config, JuliaBackend())
    markers, ms = translate_config(marker_config, JuliaBackend())

    title = plot.plot.title
    x_title = plot.plot.x_axis_title
    y_title = plot.plot.y_axis_title

    p = plot_lines(x, ys...;
                    series_names = plot.plot.legend,   # legend names for the lines
                    labels       = labels,   # per-point labels (numbers or strings)
                    stds         = nothing,   # per-point std -> CI band
                    label_names  = Dict(),    # optional label => legend text
                    markers      = markers,
                    colors       = colors,
                    linestyles = linestyles,
                    title = title, xlabel = x_title, ylabel = y_title,
                    ms = ms, lw = linewidth, band_alpha = 0.2,
                    axis_lw         = axis_lw,          # frame thickness; nothing = backend default
                    yscale          = yscale,        # :identity, :log10, :log2, :ln
                    show_legend     = show_legend,
                    legend_position = :outertopright,
                    title_size      = title_size,               # main title font size
                    label_size      = label_size,               # axis title font size
                    nxticks         = nxticks,          # approximate tick count; nothing = auto
                    nyticks         = nyticks,
                   )
    return p
end

function translate_config(config::BarPlotAdditionalConfiguration, ::JuliaBackend)
    bw = 1
    if config.bar_width != nothing
        bw = config.bar_width
    end

    colors = :tab10
    if config.bar_colors != nothing
        colors = [color_map[config.bar_colors[i]] for i in 1:length(config.bar_colors)]
    end

    nyticks = config.y_ticks_count
    return bw, colors, nyticks
end

function build_plot(plot::BarPlot, config::SimpleConfiguration, ::JuliaBackend)
    bar_config = config.additional_configuration_by_type

    plot_data = plot.values
    series_labels = plot.categories
    row_labels = plot.bar_names

    axis_lw, yscale, show_legend, title_size, label_size = translate_config(config, JuliaBackend())
    bw, colors, nyticks = translate_config(bar_config, JuliaBackend())

    title = plot.title
    x_title = plot.x_axis_title
    y_title = plot.y_axis_title

    return plot_nested_bar(plot_data, row_labels, series_labels,
                         title, x_title, y_title;
                         bw = bw,                    # bar group width
                         colors = colors,             # bar colors: palette name or vector
                         legend_title = "",
                         annotate_bars = false,       # put row labels under each bar
                         value_labels = true,         # print values above bars
                         other_labels = false,
                         other_values = nothing,
                         yscale = yscale,
                         show_legend = show_legend,
                         legend_position = :outertopright,
                         title_size = title_size,             # main title font size
                         label_size = label_size,             # axis title font size
                         axis_lw = axis_lw,           # frame thickness; nothing = default
                         nyticks = nyticks,           # approximate count; nothing = auto
                         plot_size = (800, 500))
end

function save_figure(p, img_name) img_name === nothing || savefig(p, img_name) end
function display_figure(p) display(p) end

function plot_nested_bar(plot_data, row_labels, series_labels,
                         title, xlabel, ylabel;
                         bw = 0.8,                    # bar group width
                         colors = :tab10,             # bar colors: palette name or vector
                         legend_title = "",
                         annotate_bars = false,       # put row labels under each bar
                         value_labels = true,         # print values above bars
                         other_labels = false,
                         other_values = nothing,
                         yscale = :identity,
                         show_legend = !annotate_bars,
                         legend_position = :outertopright,
                         title_size = 13,             # main title font size
                         label_size = 11,             # axis title font size
                         axis_lw = nothing,           # frame thickness; nothing = default
                         nyticks = nothing,           # approximate count; nothing = auto
                         plot_size = (800, 500))
    plot_data = transpose(plot_data)
    series, rows = length(series_labels), length(row_labels)

    size(plot_data) == (series, rows) ||
        throw(DimensionMismatch("plot_data must be $(series)×$(rows), got $(size(plot_data))"))

    bar_colors = colors isa AbstractVector ?
        [colors[mod1(b, length(colors))] for b in 1:rows] :
        collect(Plt.palette(colors, rows))

    if yscale == :identity
        ymin = min(0, minimum(plot_data))
        ymax = maximum(plot_data) * 1.12
    else
        all(>(0), plot_data) ||
            throw(ArgumentError("log scales require all values to be positive"))
        ymin = 10.0^floor(log10(0.9 * minimum(plot_data)))
        ymax = maximum(plot_data) * 2      # headroom for value labels
    end

    # on log scales, bars must start from a positive baseline
    base = yscale == :identity ? NamedTuple() : (; fillrange = ymin)

    p = groupedbar(
        1:series, plot_data;
        bar_position = :dodge,
        bar_width    = bw,
        label        = permutedims(string.(row_labels)),
        color        = permutedims(bar_colors),
        linecolor    = :white,
        linewidth    = 0.8,
        title        = title,
        xlabel       = xlabel,
        ylabel       = ylabel,
        xticks       = (1:series, string.(series_labels)),
        yticks       = nyticks === nothing ? :auto : nyticks,
        ylims        = (ymin, ymax),
        yscale       = yscale,
        legend       = show_legend ? legend_position : false,
        legend_title = legend_title,
        framestyle   = :box,
        grid         = :y,
        gridalpha    = 0.25,
        foreground_color_legend = nothing,
        titlefontsize = title_size,
        guidefontsize = label_size,
        size          = plot_size,
        bottom_margin = annotate_bars ? 18Plt.mm : 5Plt.mm,
        base...
    )

    # center of bar b within group g
    bar_x(g, b) = g - bw/2 + (b - 0.5) * bw / rows

    if annotate_bars
        lbl_font = Plt.font(8, :top, rotation = 90.0)
        for g in 1:series, b in 1:rows
            annotate!(p, bar_x(g, b), ymin, Plt.text(string(row_labels[b]), lbl_font))
        end
    end

    if value_labels || other_labels
        for g in 1:series, b in 1:rows
            lines = String[]
            other_labels && push!(lines, other_values[g, b] isa AbstractString ?
                other_values[g, b] :
                string(round(other_values[g, b]; digits = 2)))
            value_labels && push!(lines, string(round(plot_data[g, b]; digits = 2)))
            annotate!(p, bar_x(g, b), plot_data[g, b],
                      Plt.text(join(lines, "\n"), 7, :bottom))
        end
    end

    # Thicker frame: draw a rectangle along the final axis limits
    if axis_lw !== nothing
        xl, yl = Plt.xlims(p), Plt.ylims(p)
        plot!(p, [xl[1], xl[2], xl[2], xl[1], xl[1]],
                 [yl[1], yl[1], yl[2], yl[2], yl[1]];
              seriestype = :path, color = :black, lw = axis_lw,
              label = "", primary = false)
        plot!(p; xlims = xl, ylims = yl)
    end

    return p
end

const DEFAULT_MARKERS = [:circle, :square, :diamond, :utriangle, :dtriangle,
                         :star5, :hexagon, :pentagon, :cross, :xcross]

# Accept either one vector (shared by all series) or a vector of vectors (one per series)
function _per_series(v, n)
    v === nothing && return fill(nothing, n)
    if !isempty(v) && first(v) isa AbstractVector
        length(v) == n || throw(DimensionMismatch("expected $n per-series vectors, got $(length(v))"))
        return collect(v)
    end
    return fill(v, n)
end

# x doesnt need to be a vector of numbers; it can be any symbol vector
function plot_lines(x::AbstractVector, ys::AbstractVector...;
                    series_names = nothing,   # legend names for the lines
                    labels       = nothing,   # per-point labels (numbers or strings)
                    stds         = nothing,   # per-point std -> CI band
                    label_names  = Dict(),    # optional label => legend text
                    markers      = DEFAULT_MARKERS,
                    colors       = :tab10,
                    linestyles = :solid,
                    title = "", xlabel = "", ylabel = "",
                    ms = 6, lw = 2, band_alpha = 0.2,
                    axis_lw         = nothing,          # frame thickness; nothing = backend default
                    yscale          = :identity,        # :identity, :log10, :log2, :ln
                    show_legend     = true,
                    legend_position = :outertopright,
                    title_size      = 14,               # main title font size
                    label_size      = 11,               # axis title font size
                    nxticks         = nothing,          # approximate tick count; nothing = auto
                    nyticks         = nothing,
                    )
    n = length(ys)
    n > 0 || throw(ArgumentError("pass at least one y vector"))
    for y in ys
        length(y) == length(x) ||
            throw(DimensionMismatch("each y must have length(x) = $(length(x)) entries"))
    end

    names = series_names === nothing ? ["y$i" for i in 1:n] : string.(series_names)
    length(names) == n || throw(DimensionMismatch("series_names must have $n entries"))

    labs = _per_series(labels, n)
    sds  = _per_series(stds, n)
    for i in 1:n
        labs[i] === nothing || length(labs[i]) == length(x) ||
            throw(DimensionMismatch("labels for series $i must have length(x) entries"))
        sds[i] === nothing || length(sds[i]) == length(x) ||
            throw(DimensionMismatch("stds for series $i must have length(x) entries"))
    end

    # Global label -> marker shape map, so the same label has the same shape in every series
    all_labels = Any[]
    for l in labs
        l === nothing || append!(all_labels, l)
    end
    all_labels = unique(all_labels)
    try
        sort!(all_labels)
    catch
        sort!(all_labels; by = string)   # mixed types
    end
    shape_of = Dict(l => markers[mod1(i, length(markers))] for (i, l) in enumerate(all_labels))

    pal = colors isa AbstractVector ? colors : Plt.palette(colors, max(n, 2))

    nxticks_arg = :auto
    if nxticks === nothing
        #nxticks_arg = :auto
        x_positions = range(1, length(x))
        nxticks_arg = (x_positions, x)
    else
        x_positions = round.(Int, range(1, length(x); length=nxticks))
        nxticks_arg = (x_positions, x[x_positions])
    end

    p = plot(; title = title, xlabel = xlabel, ylabel = ylabel,
             legend = show_legend ? legend_position : false,
             framestyle = :box, grid = :y, gridalpha = 0.25, size = (800, 500),
             yscale = yscale,
             titlefontsize = title_size, guidefontsize = label_size,
             xticks = nxticks_arg,
             yticks = nyticks === nothing ? :auto : nyticks)

    lstyles = linestyles isa AbstractVector ? linestyles : fill(linestyles, n)
    for i in 1:n
        c = pal[mod1(i, length(pal))]   # cycles if you pass fewer colors than series
        rib = sds[i] === nothing ? nothing : sds[i]

        # line + CI band
        plot!(p, range(1,length(x)), ys[i]; color = c, lw = lw, label = names[i],
              linestyle = lstyles[mod1(i, length(lstyles))],
              ribbon = rib, fillalpha = band_alpha)

        ss = [j for j in range(1,length(x))]
        # markers, grouped by label
        if labs[i] !== nothing
            for l in unique(labs[i])
                idx = findall(==(l), labs[i])
                scatter!(p, ss[idx], ys[i][idx];
                         color = c, markershape = shape_of[l], ms = ms,
                         markerstrokecolor = :white, label = "")
            end
        end
    end

    # Legend entries for the marker shapes (gray dummy points, no data drawn)
    for l in all_labels
        scatter!(p, [NaN], [NaN]; color = :gray, markershape = shape_of[l], ms = ms,
                 markerstrokecolor = :white, label = get(label_names, l, string(l)))
    end

        # Thicker frame: draw a rectangle along the final axis limits
    if axis_lw !== nothing
        xl, yl = Plt.xlims(p), Plt.ylims(p)
        plot!(p, [xl[1], xl[2], xl[2], xl[1], xl[1]],
                 [yl[1], yl[1], yl[2], yl[2], yl[1]];
              color = :black, lw = axis_lw, linestyle = :solid,
              label = "", primary = false)
        plot!(p; xlims = xl, ylims = yl)   # keep limits unchanged
    end

    return p
end

export JuliaBackend,
    build_plot,
    save_plot,
    display_plot

end
