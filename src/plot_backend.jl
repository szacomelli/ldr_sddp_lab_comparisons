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
