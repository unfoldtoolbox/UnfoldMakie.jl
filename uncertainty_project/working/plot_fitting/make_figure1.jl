# Figure 1 of the paper (teaser): the six uncertainty visualizations, panels
# (a)-(f), for one example ERP (P3, subject 8, 129 ms, condition 1).
# Subject 8 (not 11, as an example comment in stimuli_plotting.jl suggests)
# reproduces the colour bars of the earlier version of the figure: voltage
# +-7.6 uV, SE 2.04-4.36, CI panels +-9.7, HOP +-10.9 (f1_data prints them).
#
# Run from the repository root:
#   julia --project=uncertainty_project uncertainty_project/working/plot_fitting/make_figure1.jl [out.pdf]
#
# Includes only what combined_plots.jl needs. Do NOT include
# stimuli_plotting.jl here: it re-renders all experiment stimuli.
#
# Output: a vector PDF 504 pt wide (the journal's full text width) with Lato
# embedded; tick labels 7 pt, axis labels 8 pt (7 pt under E, where two share
# a row), panel labels 9 pt regular.
# Default path: figures/paper/example_topoplots.pdf (copy it into the
# manuscript's figures/ folder).

using CairoMakie
using TopoPlots  # the plot helpers extend TopoPlots.TopoPlot
using UnfoldMakie
using Printf
include("combined_plots.jl")
include("../plot_helpers/lato_fonts.jl")

const F1_TASK, F1_SUBJECT, F1_TIMEPOINT, F1_CONDITION = "P3", 8, 129, 1
const F1_OUT = get(ARGS, 1, joinpath(dirname(dirname(@__DIR__)), "figures", "paper", "example_topoplots.pdf"))

# Layout canvas of the :wide combined layout; the PDF is scaled to 504 pt.
# 720 high (was 850, 1 Dec 2026): (d) and (f) now have the map size of (b) and (c).
const F1_SIZE = (1800, 720)
const F1_PRINT_WIDTH = 504.0
const F1_PT = F1_PRINT_WIDTH / F1_SIZE[1]  # pt per layout unit
f1_units(pt) = round(pt / F1_PT; digits = 1)  # layout units that print at `pt`

const F1_TICK, F1_LABEL, F1_PANEL = f1_units(7), f1_units(8), f1_units(9)
const F1_STYLE = (
    adjacent_colorbar_labelsize = F1_LABEL,
    adjacent_colorbar_ticklabelsize = F1_TICK,
    adjacent_colorbar_width = 220,  # room for five 7 pt tick labels per bar
    adjacent_axis_labelsize = F1_LABEL,
    bivariate_axis_labelsize = F1_TICK,
    bivariate_axis_ticklabelsize = F1_TICK,
    bivariate_topo_size = 250,  # smaller than :wide (300) so the larger text fits the width
    bivariate_colorbox_size = 130,
    markers_axis_labelsize = F1_LABEL,
    markers_colorbar_labelsize = F1_LABEL,
    markers_colorbar_ticklabelsize = F1_TICK,  # also the CI and HOP colour bars
    markers_legend_labelsize = F1_TICK,
    markers_legend_titlesize = F1_LABEL,
    markers_legend_margin = (0, 0, 0, 16),  # space between the legend and the topoplot
    markers_legend_colgap = 16,  # each value clear of the next marker
    markers_legend_digits = 1,
    adjacent_uncert_tick_digits = 1,  # SE colour bar: 2.0 ... 4.4
    triple_colorbar_labelsize = F1_LABEL,
    triple_axis_labelsize = F1_TICK,  # two labels share one row under E
    hop_axis_labelsize = F1_LABEL,
    hop_colorbar_labelsize = F1_LABEL,
    # Panel labels on one baseline per row (top of each panel's slot). They take
    # no layout space (the maps keep their size); the bottom padding lifts them
    # into the free band above each row: row 1 into the top figure padding, row 2
    # into the space below row 1's colour bars, clear of D's nose and markers.
    panel_label_row_aligned = true,
    # IEEE part labels like the paper's other multi-part figures: lowercase letters in
    # parentheses, plain weight, names in sentence case (1 Dec 2026; was "A. Adjacent" bold).
    panel_labels = ["(a) Adjacent", "(b) Bivariate corners", "(c) Bivariate range",
        "(d) Marker size change", "(e) Confidence intervals", "(f) Hypothetical outcome plots"],
    panel_label_font = :regular,
    # Equal map sizes (Figure 1 review, 1 Dec 2026, approved as prototype 4): (d) and (f)
    # get the fixed size of the bivariate maps instead of filling row 2; (d) puts its SE
    # size legend between the map and the colour bar (no empty gap); the three interval
    # maps in (e) overlap less, so they no longer collide in the shorter row.
    markers_fixed_topo_size = 250,
    hop_fixed_topo_size = 250,
    markers_legend_position = :between,
    triple_topo_rowgap = 0,
    triple_topo_colgap = -20,
    # (b) labels SE like (c), from the 0.5-99.5% quantile range that sets both maps'
    # colours (2.1 instead of the minimum 2.0; approved as prototype 5, 1 Dec 2026). The
    # stimuli keep the default (:extrema).
    corner_uncert_tick_range = :quantile,
    panel_label_padding = vcat(fill((0, 0, 58, 0), 3), fill((0, 0, 96, 0), 3)),
)

function f1_data()
    d = load_erp_subject_avgref(F1_TASK; subject = F1_SUBJECT, timepoint = F1_TIMEPOINT,
        condition = F1_CONDITION)
    signal, se = avgref_signal(d), Float64.(d.se)
    # Colour-bar ranges, to check against the previous version of the figure
    # (voltage +-7.6, SE 2.04-4.36, CI +-9.7, HOP +-10.9).
    r(x...) = _shared_scalar_topoplot_range(x...)
    rng = Random.MersenneTwister(1)  # plot_HOP!'s default
    boot = hcat([signal .+ se .* randn(rng, length(signal)) for _ in 1:20]...)
    @printf("voltage %.2f..%.2f, SE %.2f..%.2f, CI %.2f..%.2f, HOP %.2f..%.2f\n",
        r(signal)..., extrema(se)..., r(signal, signal .- se, signal .+ se)..., r(vec(boot))...)
    signal, se, d.labels
end

function f1_figure(signal, se, labels)
    fig = plot_combined_uncerts(signal, se; labels, uncert_label = "Std Error",
        figure_size = F1_SIZE, layout_mode = :wide,
        figure_padding = (20, 20, 20, 50),
        panel_label_fontsize = F1_PANEL, include_hop = true, style_overrides = F1_STYLE)
    # Column 1 (A, D) holds two colour bars side by side and the marker-size
    # legend; at print text size it needs more than its automatic share.
    colsize!(fig.layout, 1, Fixed(560))
    fig
end

function f1_main()
    signal, se, labels = f1_data()
    fig = with_theme(() -> f1_figure(signal, se, labels), Theme(fonts = lato_fonts()))
    mkpath(dirname(F1_OUT))
    save(F1_OUT, fig; pt_per_unit = F1_PT)
    w, h = F1_SIZE .* F1_PT
    @printf("%s: %.0f x %.0f pt\n", F1_OUT, w, h)
end

if abspath(PROGRAM_FILE) == @__FILE__
    f1_main()
end
