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
# Output (2 Dec 2026: Figure 1 is assembled outside Julia):
#   figures/paper/figure1_panels.pdf  all six panels, Lato embedded, NO panel labels;
#                                     tick labels 7 pt, axis labels 8 pt
#   figures/paper/figure1_panels.json each panel's box in that PDF (pt, origin top
#                                     left) and its label, e.g. "(a) Adjacent plots"
# The analysis repo's figures/compose/figure1.typ cuts the panels out of the PDF and
# places them, with the labels, on the 504 pt page (scripts/compose-figure1.ps1); the
# result is figures/print/example_topoplots.pdf. An optional argument replaces the PDF
# path (the JSON goes next to it).

using CairoMakie
using TopoPlots  # the plot helpers extend TopoPlots.TopoPlot
using UnfoldMakie
using Printf
include("combined_plots.jl")
include("../plot_helpers/lato_fonts.jl")

# Real minus signs (U+2212) in tick labels and "Mean − Std Error" (3 Dec 2026); the
# stimuli keep the hyphen.
UNCERT_MINUS[] = "−"

const F1_TASK, F1_SUBJECT, F1_TIMEPOINT, F1_CONDITION = "P3", 8, 129, 1
const F1_OUT = get(ARGS, 1, joinpath(dirname(dirname(@__DIR__)), "figures", "paper", "figure1_panels.pdf"))

# Scale: 1800 layout units print at 504 pt (the journal's text width), so text sizes
# below are set in pt. The panels are drawn on a larger canvas with wide gaps, so that
# no panel's crop box takes in a piece of its neighbour; the Typst composition sets
# the real gaps.
const F1_PRINT_WIDTH = 504.0
const F1_PT = F1_PRINT_WIDTH / 1800  # pt per layout unit
const F1_SIZE = (2300, 1000)          # canvas, layout units
const F1_GAP = (200, 200)             # column and row gap on the canvas, layout units
f1_units(pt) = round(pt / F1_PT; digits = 1)  # layout units that print at `pt`

const F1_TICK, F1_LABEL, F1_PANEL = f1_units(7), f1_units(8), f1_units(9)
const F1_TRIPLE_TOPO_SIZE = 160  # (e) map axes, layout units (heads 37.2 pt wide)
const F1_STYLE = (
    adjacent_colorbar_labelsize = F1_LABEL,
    adjacent_colorbar_ticklabelsize = F1_TICK,
    adjacent_colorbar_width = 220,  # room for five 7 pt tick labels per bar
    adjacent_axis_labelsize = F1_LABEL,
    bivariate_axis_labelsize = F1_LABEL,  # "Std Error", "Voltage [µV]" 8 pt like the others
    bivariate_axis_ticklabelsize = F1_TICK,
    bivariate_topo_size = 250,  # smaller than :wide (300) so the larger text fits the width
    bivariate_colorbox_size = 130,
    # Key for the hatched legend cells (combinations that do not occur in the map), above
    # the (b) and (c) legends (you, 3 Dec 2026).
    bivariate_hatch_key = "not in map",
    markers_axis_labelsize = F1_LABEL,
    markers_colorbar_labelsize = F1_LABEL,
    markers_colorbar_ticklabelsize = F1_TICK,  # also the CI and HOP colour bars
    markers_legend_labelsize = F1_TICK,
    markers_legend_titlesize = F1_LABEL,
    markers_legend_margin = (0, 0, 0, 16),  # space between the legend and the topoplot
    # Each row as wide as the largest ring with its stroke (40 + 8 units), so every value
    # sits next to its own ring, clear of it (was 0.8: "4.4" touched its ring; 3 Dec 2026).
    markers_legend_patch_scale = 1.2,
    markers_legend_colgap = 8,
    markers_legend_digits = 1,
    adjacent_uncert_tick_digits = 1,  # SE colour bar: 2.0 ... 4.4
    # (a) voltage map with the whole head, like the SE map beside it (Figure 1 review
    # item 5, 2 Dec 2026). The stimuli keep their margins, which clip the nose and the
    # frontal rim electrodes.
    adjacent_estimate_autolimitmargin = :default,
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
    # Names as in the paper (2 Dec 2026: one name per design in every figure and table).
    panel_labels = ["(a) Adjacent plots", "(b) Bivariate corners", "(c) Bivariate range",
        "(d) Uncertainty markers", "(e) Confidence interval map", "(f) Hypothetical outcome plot"],
    panel_label_font = :regular,
    # Equal map sizes (Figure 1 review, 1 Dec 2026, approved as prototype 4): (d) and (f)
    # get the fixed size of the bivariate maps instead of filling row 2; (d) puts its SE
    # size legend between the map and the colour bar (no empty gap); the three interval
    # maps in (e) overlap less, so they no longer collide in the shorter row.
    markers_fixed_topo_size = 250,
    hop_fixed_topo_size = 250,
    markers_legend_position = :between,
    # (e) maps 14% larger (you, 4 Dec 2026): fixed map size F1_TRIPLE_TOPO_SIZE (before:
    # the maps filled the cell, heads 32.6 pt wide; now 37.2 pt). With HOP the combined
    # layout subtracts 30 (rows) and 28 (columns), so the gaps used are -45 and -21. The
    # heads do not touch: 10 pt between the top head and each lower head (was 13.8 pt),
    # 39.5 pt between the two lower heads, room for their labels.
    triple_topo_rowgap = -15,
    triple_topo_colgap = 7,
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
    # White background like the stimuli (BG = :white in stimuli_plotting.jl) and the
    # paper's other figures; the combined layout's default is light grey (RGB 250).
    res = plot_combined_uncerts(signal, se; labels, uncert_label = "Std Error",
        BG = :white,
        figure_size = F1_SIZE, layout_mode = :wide,
        figure_padding = (20, 20, 5, 50),
        panel_label_fontsize = F1_PANEL, include_hop = true, return_hop = true,
        triple_topo_size = F1_TRIPLE_TOPO_SIZE,
        # Panel labels are set by the Typst composition, not here.
        style_overrides = merge(F1_STYLE, (; panel_labels = fill("", 6))))
    fig = res.figure
    # Column 1 (A, D) holds two colour bars side by side and the marker-size
    # legend; at print text size it needs more than its automatic share.
    colsize!(fig.layout, 1, Fixed(560))
    colgap!(fig.layout, F1_GAP[1])
    rowgap!(fig.layout, F1_GAP[2])
    stack_boxes = f1_hop_stack!(fig, res.hop_boot_means)
    f1_ci_mean_label!(fig)
    f1_thin_lines!(fig)
    fig, stack_boxes
end

# "Mean" under the top map of (e) (you, 8 Dec 2026, from the Wilke check: only the two
# lower maps had labels). A free Label outside the layout, like (f)'s "Selected frames",
# so nothing moves; font, size and distance from the head copied from the lower labels.
# It sits between the two lower heads. Figure 1 only; the stimuli have no such label.
const F1_CI_MEAN_LABEL = "Mean"

function f1_ci_mean_label!(fig)
    Makie.update_state_before_display!(fig)
    g = only(filter(x -> x isa GridLayout, contents(fig.layout[2, 2])))
    axes = Axis[]
    walk(g) = for c in contents(g)
        c isa GridLayout ? walk(c) :
            (c isa Axis && any(p -> p isa TopoPlots.EEG_TopoPlot, c.scene.plots) && push!(axes, c))
    end
    walk(g)
    length(axes) == 3 || error("expected 3 maps in (e), found $(length(axes))")
    top = argmax(ax -> ax.scene.viewport[].origin[2], axes)
    ref = only(filter(ax -> ax !== top && !isempty(ax.xlabel[]), axes)[1:1])
    vp = top.scene.viewport[]
    (x0, y0), (w, _) = vp.origin, vp.widths
    h = ref.xlabelsize[] * 2  # room for one line
    Label(fig; bbox = BBox(x0, x0 + w, y0 - h, y0), text = F1_CI_MEAN_LABEL,
        fontsize = ref.xlabelsize[], font = ref.xlabelfont[], color = ref.xlabelcolor[],
        padding = (0, 0, 0, ref.xlabelpadding[]), valign = :top)
    fig
end

# Thinner lines for print than in the stimuli (you, 4 Dec 2026: "lines are too thick"):
# the head outline, ears and nose (TopoPlots' head linewidth 3 = 0.84 pt here) and the
# contour lines (Makie's default 1 = 0.28 pt). Marker rings, hatching and legend grids
# keep their widths. Figure 1 only: the stimuli (stimuli_plotting.jl) are unchanged.
const F1_HEAD_LINEWIDTH = 1.8     # layout units, about 0.5 pt
const F1_CONTOUR_LINEWIDTH = 0.7  # about 0.2 pt

function f1_thin_lines!(fig)
    n = Dict(:head => 0, :contour => 0)
    function walk(p)
        if p isa Makie.Contour
            p.linewidth = F1_CONTOUR_LINEWIDTH
            n[:contour] += 1
            return
        elseif p isa Makie.Lines && to_value(p.linewidth) == 3
            p.linewidth = F1_HEAD_LINEWIDTH
            n[:head] += 1
        end
        foreach(walk, p.plots)
    end
    for c in fig.content
        c isa Makie.Axis && foreach(walk, c.scene.plots)
    end
    @printf("thinner lines: %d head outlines, %d contour plots\n", n[:head], n[:contour])
    fig
end

# Each panel's box in layout units: its grid cell's content plus what sticks out of it
# (tick labels, axis labels), plus a small margin; for (f) also the card stack and its
# label, which are drawn on free axes outside the layout.
const F1_PANEL_MARGIN = 4.0  # layout units (about 1 pt)

function f1_panel_boxes(fig, stack_boxes)
    Makie.update_state_before_display!(fig)
    cells = [(1, 1), (1, 2), (1, 3), (2, 1), (2, 2), (2, 3)]
    map(enumerate(cells)) do (i, (r, c))
        g = only(filter(x -> x isa GridLayout, contents(fig.layout[r, c])))
        bb = g.layoutobservables.computedbbox[]
        pr = g.layoutobservables.protrusions[]
        x0, y0 = bb.origin[1] - pr.left, bb.origin[2] - pr.bottom
        x1 = bb.origin[1] + bb.widths[1] + pr.right
        y1 = bb.origin[2] + bb.widths[2] + pr.top
        if i == 6
            for b in stack_boxes
                x0, y0 = min(x0, b.origin[1]), min(y0, b.origin[2])
                x1 = max(x1, b.origin[1] + b.widths[1])
                y1 = max(y1, b.origin[2] + b.widths[2])
            end
        end
        m = F1_PANEL_MARGIN
        (x0 - m, y0 - m, x1 + m, y1 + m)
    end
end

# The layout boxes are not tight: some are too big (a legend's axis label sits higher than
# the box says) and some too small (end tick labels of vertical colour bars stick out).
# So measure where each panel's ink is on a raster of the canvas: search a region around
# its layout box (half the canvas gap on each side; the gaps keep neighbours out) for
# non-white pixels.
const F1_INK_PPU = 3          # raster pixels per layout unit
const F1_INK_PAD = 1.5        # layout units added around the ink

function f1_ink_boxes(fig, layout_boxes)
    img = Makie.colorbuffer(fig; px_per_unit = F1_INK_PPU)  # rows top to bottom
    H, W = size(img)
    s = F1_INK_PPU
    e = 0.45 * minimum(F1_GAP)
    map(layout_boxes) do (x0, y0, x1, y1)
        c0 = clamp(floor(Int, (x0 - e) * s) + 1, 1, W)
        c1 = clamp(ceil(Int, (x1 + e) * s), 1, W)
        r0 = clamp(floor(Int, (F1_SIZE[2] - y1 - e) * s) + 1, 1, H)
        r1 = clamp(ceil(Int, (F1_SIZE[2] - y0 + e) * s), 1, H)
        ink = [min(red(px), green(px), blue(px)) < 0.995 for px in img[r0:r1, c0:c1]]
        rows = findall(vec(any(ink; dims = 2)))
        cols = findall(vec(any(ink; dims = 1)))
        isempty(rows) && error("no ink found for panel box $((x0, y0, x1, y1))")
        p = F1_INK_PAD
        (( c0 + first(cols) - 2) / s - p,                 # x0
         F1_SIZE[2] - (r0 + last(rows) - 1) / s - p,      # y0 (bottom)
         (c0 + last(cols) - 1) / s + p,                   # x1
         F1_SIZE[2] - (r0 + first(rows) - 2) / s + p)     # y1 (top)
    end
end

function f1_write_panel_json(path, boxes)
    H = F1_SIZE[2]
    names = F1_STYLE.panel_labels
    rows = map(enumerate(boxes)) do (i, (x0, y0, x1, y1))
        @sprintf("    {\"label\": \"%s\", \"x\": %.2f, \"y\": %.2f, \"w\": %.2f, \"h\": %.2f}",
            names[i], x0 * F1_PT, (H - y1) * F1_PT, (x1 - x0) * F1_PT, (y1 - y0) * F1_PT)
    end
    json = @sprintf("{\n  \"width\": %.2f,\n  \"height\": %.2f,\n  \"panels\": [\n",
        F1_SIZE[1] * F1_PT, H * F1_PT) * join(rows, ",\n") * "\n  ]\n}\n"
    write(path, json)
    path
end

# (f) as a stack of frames, like Hullman et al. 2015 (Fig. 2, "selected frames"): three
# of the animation's 20 random draws, each on a white card with a thin grey border
# fitted around the head; the initial frame in front, two more behind it, each shifted left
# (and a little up), into the free space after (e)'s colour bar. The front card is moved
# right, into the space before its own colour bar. All maps share one colour scale.
const F1_HOP_CARDS = 2             # maps behind the front map
const F1_HOP_OFFSET = (60.0, 8.0)  # shift per map (left, up), layout units
const F1_HOP_FRONT_SHIFT = 52.0    # front map moved right, into the space before the bar
const F1_HOP_LABEL = "Selected frames"   # Hullman et al.'s wording (you, 2 Dec 2026)
const F1_HOP_MARGIN = 0.12                # map units around each card (room for shadow)
# Soft shadow to the left and below each card, so it falls on the card behind (as in
# Hullman et al.'s figure): layers of (offset, alpha), widest first.
const F1_HOP_SHADOW = [(0.10, 0.04), (0.07, 0.06), (0.04, 0.08)]
const F1_HOP_BUTTON_COLOR = RGBf(0.4, 0.4, 0.4)
# Frame numbers in each card's top-left corner, as in Hullman et al.'s figure, counting
# 1, 2, 3 from the deepest card to the front card (you, 2 Dec 2026). The front card shows
# the animation's initial frame (draw 1, the map Figure 1 always showed); the cards behind
# show draws 2 and 3. ("Frame 3" would touch the front head's rim.)
f1_frame(k) = F1_HOP_CARDS + 1 - k   # number on card k (k = 0 is the front card)
f1_draw(k) = k + 1                   # draw shown on card k
const F1_HOP_CARD_PAD = 0.0  # card = the map's drawing area (head, ears, nose), + pad
const F1_HOP_CARD_STROKE = (RGBf(0.55, 0.55, 0.55), 1.5)

function f1_hop_stack!(fig, boot_means)
    # The (f) map is the last topoplot axis that plot_combined_uncerts made. It keeps
    # its place in the layout (so nothing else moves) but is drawn empty; the three
    # maps are drawn on free axes on top of it.
    axes = [b for b in fig.content if b isa Axis &&
            any(p -> p isa TopoPlots.EEG_TopoPlot, b.scene.plots)]
    front = axes[end]
    front_plot = only(filter(p -> p isa TopoPlots.EEG_TopoPlot, front.scene.plots))
    front.xlabel = F1_HOP_LABEL  # keeps the layout's space for the label
    Makie.update_state_before_display!(fig)
    vp = front.scene.viewport[]
    (x0, y0), (w, h) = vp.origin, vp.widths
    lims = front.finallimits[]
    label_space = front.layoutobservables.protrusions[].bottom

    # Topoplot attributes to copy (everything that sets the look, not the data).
    keep = (:colormap, :colorrange, :contours, :interpolation, :enlarge, :label_scatter,
        :label_text, :bounding_geometry, :head, :extrapolation, :interp_resolution)
    attrs = Dict{Symbol, Any}()
    for k in keep
        v = try front_plot[k][] catch; nothing end
        isnothing(v) || (attrs[k] = v)
    end
    positions = front_plot.positions[]
    for p in front.scene.plots
        p.visible = false
    end
    front.xlabelcolor = RGBAf(0, 0, 0, 0)

    shift = F1_HOP_FRONT_SHIFT
    # Deepest map first, so the front map (draw 1) is drawn last, on top.
    m = F1_HOP_MARGIN
    ppu = w / lims.widths[1]  # pixels (layout units) per map unit
    xl, yb = lims.origin .- F1_HOP_CARD_PAD
    xr, yt = (lims.origin .+ lims.widths) .+ F1_HOP_CARD_PAD
    boxes = Rect2f[]
    for k in F1_HOP_CARDS:-1:0
        dx, dy = shift - k * F1_HOP_OFFSET[1], k * F1_HOP_OFFSET[2]
        card_box = BBox(x0 + dx - m * ppu, x0 + dx + w + m * ppu,
            y0 + dy - m * ppu, y0 + dy + h + m * ppu)
        push!(boxes, card_box)
        ax = Axis(fig; bbox = card_box,
            backgroundcolor = :transparent,
            limits = (lims.origin[1] - m, lims.origin[1] + lims.widths[1] + m,
                lims.origin[2] - m, lims.origin[2] + lims.widths[2] + m))
        hidedecorations!(ax)
        hidespines!(ax)
        for (o, a) in F1_HOP_SHADOW
            poly!(ax, Rect2f(xl - o, yb - o, xr - xl, yt - yb);
                color = RGBAf(0, 0, 0, a), strokewidth = 0)
        end
        poly!(ax, Rect2f(xl, yb, xr - xl, yt - yb); color = :white,
            strokecolor = F1_HOP_CARD_STROKE[1], strokewidth = F1_HOP_CARD_STROKE[2])
        TopoPlots.eeg_topoplot!(ax, boot_means[:, f1_draw(k)]; positions, attrs...)
        text!(ax, xl + 0.07, yt - 0.05; text = string(f1_frame(k)), align = (:left, :top),
            fontsize = F1_TICK, color = RGBf(0.25, 0.25, 0.25))
        # Icons 0.17 map units high, about 4.4 pt in print (you, 2 Dec 2026: 4-5 pt).
        k == 0 && f1_player_buttons!(ax, xr - 0.08, yt - 0.08, 0.17)
    end
    # The label, centred under the whole stack.
    label_box = BBox(x0 + shift - F1_HOP_CARDS * F1_HOP_OFFSET[1], x0 + shift + w,
        y0 - label_space, y0)
    push!(boxes, label_box)
    Label(fig; bbox = label_box,
        text = F1_HOP_LABEL, fontsize = front.xlabelsize[], font = front.xlabelfont[],
        padding = (0, 0, 0, front.xlabelpadding[]), valign = :top)
    boxes  # drawn outside the layout; part of (f)'s crop box
end

# Player controls in the top-right corner of the front card, as in Hullman et al.'s
# figure (previous, pause, next): `(xr, yt)` is the top-right corner of the group, `s`
# the icon height, in map units.
function f1_player_buttons!(ax, xr, yt, s)
    c = F1_HOP_BUTTON_COLOR
    bar = 0.22s   # bar width
    gap = 0.45s   # gap between icons
    yb = yt - s
    tri(x0, dir) = dir > 0 ?
        Point2f[(x0, yb), (x0, yt), (x0 + 0.8s, yb + s / 2)] :
        Point2f[(x0 + 0.8s, yb), (x0 + 0.8s, yt), (x0, yb + s / 2)]
    rect(x0) = Rect2f(x0, yb, bar, s)
    # next: triangle then bar (right end at xr)
    x = xr - bar
    poly!(ax, rect(x); color = c)
    poly!(ax, tri(x - 0.8s, 1); color = c)
    # pause: two bars
    x = x - 0.8s - gap - bar
    poly!(ax, rect(x); color = c)
    poly!(ax, rect(x - 1.8bar); color = c)
    # previous: bar then triangle
    x = x - 1.8bar - gap - 0.8s
    poly!(ax, tri(x, -1); color = c)
    poly!(ax, rect(x - bar); color = c)
    ax
end

function f1_main()
    signal, se, labels = f1_data()
    fig, boxes = with_theme(Theme(fonts = lato_fonts())) do
        fig, stack_boxes = f1_figure(signal, se, labels)
        fig, f1_ink_boxes(fig, f1_panel_boxes(fig, stack_boxes))
    end
    mkpath(dirname(F1_OUT))
    save(F1_OUT, fig; pt_per_unit = F1_PT)
    json = f1_write_panel_json(splitext(F1_OUT)[1] * ".json", boxes)
    w, h = F1_SIZE .* F1_PT
    @printf("%s: %.0f x %.0f pt\n%s\n", F1_OUT, w, h, json)
end

if abspath(PROGRAM_FILE) == @__FILE__
    f1_main()
end
