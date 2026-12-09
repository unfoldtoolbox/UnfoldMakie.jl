# Small maps for the paper's Design Space section: one map (or map group) per design,
# set at the start of each design's subsection, with the text wrapping around it (as in
# Fernandes et al. 2018, pp. 4-5). No legends, labels or colour bars, and fewer details
# than Figure 1 (dm_minimal!: no electrode dots or contour lines).
#
# The six uncertainty designs are drawn on Figure 1's canvas, so they are Figure 1's maps
# (same example ERP, same colours, thin print lines), minus those details. The basic topoplot is
# not in Figure 1; it is drawn here as in the stimuli (RdYlBu, 10 colours, contours) at
# the size of the (b)-(d) maps.
#
# Run from the repository root:
#   julia --project=uncertainty_project uncertainty_project/working/plot_fitting/make_design_maps.jl
#
# Output (figures/paper/, next to figure1_panels.pdf):
#   design_maps_canvas.pdf  Figure 1's canvas (identical to figure1_panels.pdf)
#   design_map_basic.pdf    the basic topoplot alone
#   design_maps.json        each map's box (pt, origin top left) and the file it is in
# The analysis repo's figures/compose/design-maps.typ cuts the maps out and scales them
# (scripts/compose-design-maps.ps1 writes figures/print/design_map_*.pdf).

include("make_figure1.jl")  # f1_data, f1_figure, f1_thin_lines!, constants; f1_main not run

const DM_DIR = joinpath(dirname(dirname(@__DIR__)), "figures", "paper")
const DM_NAMES = ["adjacent", "corners", "range", "markers", "ci", "hop"]
const DM_INK_PPU = 3     # raster pixels per layout unit, for trimming white margins
const DM_INK_PAD = 1.0   # layout units added around the ink

is_topo_axis(b) = b isa Axis &&
    any(p -> p isa TopoPlots.EEG_TopoPlot || p isa TopoPlots.TopoPlot, b.scene.plots)

# Topoplot axes inside a grid layout, recursively.
function dm_topo_axes(g)
    out = Axis[]
    for c in contents(g)
        if c isa GridLayout
            append!(out, dm_topo_axes(c))
        elseif is_topo_axis(c)
            push!(out, c)
        end
    end
    out
end

# Union of rectangles (x0, y0, x1, y1), layout units, origin bottom left.
bbunion(bs) = (minimum(b[1] for b in bs), minimum(b[2] for b in bs),
    maximum(b[3] for b in bs), maximum(b[4] for b in bs))
# As Float64 (scene viewports are integer rectangles).
function rectbox(r0)
    r = Rect2{Float64}(r0)
    (r.origin[1], r.origin[2], r.origin[1] + r.widths[1], r.origin[2] + r.widths[2])
end
vpbox(ax) = rectbox(ax.scene.viewport[])

# Trim each box to its ink (non-white pixels) on a raster of the figure.
function dm_trim(fig, size_units, boxes)
    img = Makie.colorbuffer(fig; px_per_unit = DM_INK_PPU)
    H, W = size(img)
    s = DM_INK_PPU
    map(boxes) do (x0, y0, x1, y1)
        c0, c1 = clamp(floor(Int, x0 * s) + 1, 1, W), clamp(ceil(Int, x1 * s), 1, W)
        r0 = clamp(floor(Int, (size_units[2] - y1) * s) + 1, 1, H)
        r1 = clamp(ceil(Int, (size_units[2] - y0) * s), 1, H)
        ink = [min(red(px), green(px), blue(px)) < 0.995 for px in img[r0:r1, c0:c1]]
        rows, cols = findall(vec(any(ink; dims = 2))), findall(vec(any(ink; dims = 1)))
        isempty(rows) && error("no ink in box $((x0, y0, x1, y1))")
        p = DM_INK_PAD
        ((c0 + first(cols) - 2) / s - p, size_units[2] - (r0 + last(rows) - 1) / s - p,
         (c0 + last(cols) - 1) / s + p, size_units[2] - (r0 + first(rows) - 2) / s + p)
    end
end

# Minimal maps (you, 8 Dec 2026: "minimalistic, without abundant details, but still
# recognisable"): keep the coloured fill, the head outline, nose and ears, the marker
# rings of (d) and the cards of (f); hide electrode dots, contour lines (scalar and
# bivariate), and in (f) the frame numbers, player buttons and card shadows.
function dm_minimal!(ax; keep_scatter = false)
    n = Dict{Symbol, Int}()
    hide!(p, k) = (p.visible = false; n[k] = get(n, k, 0) + 1)
    function walk(p, inside)
        inside = inside || p isa TopoPlots.TopoPlot
        if inside && p isa Makie.Contour
            return hide!(p, :contour)
        elseif inside && (p isa Makie.LineSegments || p isa Makie.Lines)
            return hide!(p, :lines)
        elseif inside && p isa Makie.Scatter && !keep_scatter
            return hide!(p, :dots)
        elseif !inside && p isa Makie.Text
            return hide!(p, :text)
        elseif !inside && p isa Makie.Poly
            c = to_value(p.color)
            if c isa Colorant && (alpha(c) < 0.2 || RGBf(c) == F1_HOP_BUTTON_COLOR)
                return hide!(p, :poly)  # card shadow or player button
            end
        end
        foreach(q -> walk(q, inside), p.plots)
    end
    foreach(p -> walk(p, false), ax.scene.plots)
    n
end

# The six design maps on Figure 1's canvas: the topoplot axes of each panel (for (f) the
# card stack without its "Selected frames" label, the last box f1_hop_stack! returns).
# Each design is a list of parts. (a) has two parts, its two maps cut separately: in
# Figure 1 they stand far apart to make room for their colour bars, and the small map
# sets them close together (you, 8 Dec 2026: "this gap shouldn't be").
function dm_canvas(signal, se, labels)
    fig, stack_boxes = f1_figure(signal, se, labels)
    Makie.update_state_before_display!(fig)
    marker_axes = dm_topo_axes(only(filter(x -> x isa GridLayout, contents(fig.layout[2, 1]))))
    for ax in filter(is_topo_axis, fig.content)
        println("minimal: ", dm_minimal!(ax; keep_scatter = ax in marker_axes))
    end
    # (f)'s "Selected frames" label sits just below the cards and would show in the crop;
    # (e)'s "Mean" label sits between the lower heads, inside the (e) crop.
    for c in fig.content
        c isa Label && c.text[] in (F1_HOP_LABEL, F1_CI_MEAN_LABEL) && (c.visible = false)
    end
    cells = [(1, 1), (1, 2), (1, 3), (2, 1), (2, 2)]
    cell_gl(r, c) = only(filter(x -> x isa GridLayout, contents(fig.layout[r, c])))
    # (b) and (c): the bivariate colour grid as a second part, set at the map's bottom
    # right (you, 8 Dec 2026), without numbers, axis titles, hatching or hatch key.
    keys = Dict(c => dm_bivariate_key!(cell_gl(1, c)) for c in (2, 3))
    Makie.update_state_before_display!(fig)
    parts = map(enumerate(cells)) do (i, (r, c))
        axes = dm_topo_axes(cell_gl(r, c))
        isempty(axes) && error("no topoplot in cell $((r, c))")
        i == 1 ? sort(vpbox.(axes); by = first) :
            haskey(keys, c) && r == 1 ? [bbunion(vpbox.(axes)), vpbox(keys[c])] :
            [bbunion(vpbox.(axes))]
    end
    push!(parts, [bbunion(rectbox.(stack_boxes[1:end-1]))])
    trimmed = dm_trim(fig, F1_SIZE, reduce(vcat, parts))
    ends = cumsum(length.(parts))
    fig, [trimmed[e - length(p) + 1:e] for (p, e) in zip(parts, ends)]
end

# All axes inside a grid layout, recursively.
function dm_all_axes(g)
    out = Axis[]
    for c in contents(g)
        c isa GridLayout ? append!(out, dm_all_axes(c)) : c isa Axis && push!(out, c)
    end
    out
end

# Strip a bivariate panel's colour box to its 25 coloured cells: hide its ticks, tick
# labels and axis titles, the diagonal hatch strokes (absent combinations), and the
# hatch key axis ("not in map"). Returns the colour box axis.
function dm_bivariate_key!(g)
    axes = filter(!is_topo_axis, dm_all_axes(g))
    key = only(filter(ax -> any(p -> p isa Makie.Heatmap, ax.scene.plots), axes))
    # Transparent rather than hidden (hidedecorations!), so that the layout, and with it
    # every other panel's position on the canvas, stays as in Figure 1.
    clear = RGBAf(0, 0, 0, 0)
    for a in (:xticklabelcolor, :yticklabelcolor, :xlabelcolor, :ylabelcolor,
              :xtickcolor, :ytickcolor)
        getproperty(key, a)[] = clear
    end
    for p in key.scene.plots
        p isa Makie.Lines || continue
        pts = to_value(p[1])
        diagonal = length(pts) == 2 && pts[1][1] != pts[2][1] && pts[1][2] != pts[2][2]
        diagonal && (p.visible = false)
    end
    for ax in axes
        ax === key && continue
        foreach(p -> p.visible = false, ax.scene.plots)  # the hatch key
    end
    key
end

# The basic topoplot as in the stimuli (save_basic_stimulus_topoplot in
# stimuli_plotting.jl), without colour bar, its map as large as the (b) map.
function dm_basic(signal, labels)
    sz = (400, 400)
    fig = Figure(; size = sz, backgroundcolor = :white, figure_padding = 0)
    plot_topoplot!(fig[1, 1], signal; labels,
        axis = (; xlabel = "", width = F1_STYLE.bivariate_topo_size,
            height = F1_STYLE.bivariate_topo_size),
        visual = (; contours = true,
            colormap = cgrad(:RdYlBu, 10; categorical = true, rev = true),
            colorrange_mode = :diverging_balanced),
        layout = (; use_colorbar = false))
    f1_thin_lines!(fig)
    Makie.update_state_before_display!(fig)
    ax = only(filter(is_topo_axis, fig.content))
    println("minimal: ", dm_minimal!(ax))
    fig, only(dm_trim(fig, sz, [vpbox(ax)]))
end

function dm_main()
    signal, se, labels = f1_data()
    mkpath(DM_DIR)
    entries = String[]
    pt(x) = x * F1_PT
    # role "key": the bivariate colour grid, set at the map's bottom right (design-maps.typ)
    part((x0, y0, x1, y1), H, role) = @sprintf("{\"role\": \"%s\", \"x\": %.2f, \"y\": %.2f, \"w\": %.2f, \"h\": %.2f}",
        role, pt(x0), pt(H - y1), pt(x1 - x0), pt(y1 - y0))
    function entry(name, file, boxes, H)
        roles = [name in ("corners", "range") && i == 2 ? "key" : "map" for i in eachindex(boxes)]
        @sprintf("    {\"name\": \"%s\", \"file\": \"%s\", \"parts\": [%s]}",
            name, file, join([part(b, H, r) for (b, r) in zip(boxes, roles)], ", "))
    end
    with_theme(Theme(fonts = lato_fonts())) do
        fig, box = dm_basic(signal, labels)
        save(joinpath(DM_DIR, "design_map_basic.pdf"), fig; pt_per_unit = F1_PT)
        push!(entries, entry("basic", "design_map_basic.pdf", [box], 400))
        fig, boxes = dm_canvas(signal, se, labels)
        save(joinpath(DM_DIR, "design_maps_canvas.pdf"), fig; pt_per_unit = F1_PT)
        for (name, b) in zip(DM_NAMES, boxes)
            push!(entries, entry(name, "design_maps_canvas.pdf", b, F1_SIZE[2]))
        end
    end
    json = "{\n  \"pages\": {\n" *
        "    \"design_map_basic.pdf\": [$(pt(400)), $(pt(400))],\n" *
        "    \"design_maps_canvas.pdf\": [$(pt(F1_SIZE[1])), $(pt(F1_SIZE[2]))]\n  },\n" *
        "  \"maps\": [\n" * join(entries, ",\n") * "\n  ]\n}\n"
    path = joinpath(DM_DIR, "design_maps.json")
    write(path, json)
    println(json)
end

if abspath(PROGRAM_FILE) == @__FILE__
    dm_main()
end
