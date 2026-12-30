using Plots
using StatsPlots

abstract type PlotBackend end

struct MatplotlibBackend <: PlotBackend end
struct JuliaBackend <: PlotBackend end

function build_plot(::Plot, ::PlotConfiguration, ::PlotBackend) end
function display_plot(::Plot, ::PlotConfiguration, ::PlotBackend) end
function save_plot(::String, ::Plot, ::PlotConfiguration, ::PlotBackend) end

function display_plot(plot::Plot, config::PlotConfiguration, ::JuliaBackend)
    p = build_plot(plot, config, ::JuliaBackend)
    display_figure(p)
end

function save_plot(image_name::String, plot::Plot, config::PlotConfiguration, ::JuliaBackend)
    p = build_plot(plot, config, ::JuliaBackend)
    path = joinpath(pwd(), "plots")
    if config.path_to_save != nothing
        path = config.path_to_save
    end
    mkpath(path)
    save_figure(p, joinpath(path, image_name))
end
function save_figure(p, img_name) img_name === nothing || savefig(p, img_name) end
function display_figure(p) display(p) end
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

    pal = colors isa AbstractVector ? colors : Plots.palette(colors, max(n, 2))

    p = plot(; title = title, xlabel = xlabel, ylabel = ylabel,
             legend = show_legend ? legend_position : false,
             framestyle = :box, grid = :y, gridalpha = 0.25, size = (800, 500),
             yscale = yscale,
             titlefontsize = title_size, guidefontsize = label_size,
             xticks = nxticks === nothing ? :auto : nxticks,
             yticks = nyticks === nothing ? :auto : nyticks)

    lstyles = linestyles isa AbstractVector ? linestyles : fill(linestyles, n)
    for i in 1:n
        c = pal[mod1(i, length(pal))]   # cycles if you pass fewer colors than series
        rib = sds[i] === nothing ? nothing : sds[i]

        # line + CI band
        plot!(p, x, ys[i]; color = c, lw = lw, label = names[i],
              linestyle = lstyles[mod1(i, length(lstyles))],
              ribbon = rib, fillalpha = band_alpha)

        # markers, grouped by label
        if labs[i] !== nothing
            for l in unique(labs[i])
                idx = findall(==(l), labs[i])
                scatter!(p, x[idx], ys[i][idx];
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
        xl, yl = Plots.xlims(p), Plots.ylims(p)
        plot!(p, [xl[1], xl[2], xl[2], xl[1], xl[1]],
                 [yl[1], yl[1], yl[2], yl[2], yl[1]];
              color = :black, lw = axis_lw, linestyle = :solid,
              label = "", primary = false)
        plot!(p; xlims = xl, ylims = yl)   # keep limits unchanged
    end

    return p
end
