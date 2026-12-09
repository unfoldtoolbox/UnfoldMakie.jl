# Generator for the survey region grid (Task 2): an EEG-aligned, equal-area,
# mirror-symmetric power diagram with 64 regions.
#
# Writes
#   data/regions/task2_topo_regions_64_eeg_aligned_pipeline28/  regions.jl/.tsv/.php, diagnostics.txt
#   figures/region_grids/                                       candidate_comparison.png/.pdf, preview_*.png
#
# Run from the repo root (long, overwrites the tracked files above):
#   julia --project=uncertainty_project uncertainty_project/working/grid/eeg_aligned_power_grid.jl
# or, in a REPL: include(...); generate_task2_region_grid64_eeg_aligned(save_outputs = true)

using CairoMakie
using GeometryBasics: Point2f
using LinearAlgebra: Symmetric, eigvals
using Printf
using Statistics
using TopoPlots
using UnfoldMakie
using UnfoldSim

@isdefined(make_layout) || include(joinpath(@__DIR__, "grid_partition.jl"))
@isdefined(load_erp_subject_avgref_or_nothing) ||
    include(joinpath(@__DIR__, "..", "region_detection", "rereferencing.jl"))
@isdefined(lato_fonts) || include(joinpath(@__DIR__, "..", "plot_helpers", "lato_fonts.jl"))

Base.@kwdef struct EEGAlignedPowerGridConfig
    region_count::Int = 64
    # Data exports (regions.jl/.tsv/.php, diagnostics.txt) go to `base.output_dir`;
    # PNG previews go to `figures_dir`. Both defaults are the tracked survey-grid folders.
    base::RegionGrid64Config = RegionGrid64Config(
        output_dir = joinpath(@__DIR__, "..", "..", "data", "regions", "task2_topo_regions_64_eeg_aligned_pipeline28"),
        basename = "task2_topo_regions_64_eeg_aligned_pipeline28",
        region_const_name = "TOPO_REGIONS_64_EEG_ALIGNED_PIPELINE28",
        php_function_name = "topo_polygons_64",
        digits = 3,
    )
    figures_dir::String = joinpath(@__DIR__, "..", "..", "figures", "region_grids")
    midline_options::Vector{Int} = [8, 10]
    weight_iterations::Int = 320
    seed_iterations::Int = 26
    weight_step::Float64 = 0.12
    area_tolerance::Float64 = 0.0025
    seed_move_fraction::Float64 = 0.34
    anchor_fraction::Float64 = 0.16
    electrode_pull_fraction::Float64 = 0.16
    shape_regularization_fraction::Float64 = 0.42
    shape_target_aspect::Float64 = 1.48
    aspect_ratio_cap::Float64 = 1.70
    boundary_inward_fraction::Float64 = 0.34
    clearance_threshold::Float64 = 0.04
    minimum_clearance_floor::Float64 = 0.012668
    clearance_step::Float64 = 0.024
    symmetry_tolerance::Float64 = 2.0e-2
    lateral_x_margin::Float64 = 0.02
    row_fill_fraction::Float64 = 1.0
    boundary_row_fill_fraction::Float64 = 0.88
    near_boundary_row_fill_fraction::Float64 = 0.95
    preview_size::Tuple{Int,Int} = (1440, 980)
end

Base.@kwdef struct EEGAlignedPowerCandidate
    region_count::Int
    midline_count::Int
    row_spec_name::String
    midline_labels::Vector{String}
    layout::RegionLayout64
    diagnostics::NamedTuple
    mid_indices::UnitRange{Int}
    left_indices::UnitRange{Int}
    right_indices::UnitRange{Int}
end

Base.@kwdef struct EEGAlignedPowerResult
    config::EEGAlignedPowerGridConfig
    region_count::Int
    domain::TopoplotDomain
    montage_labels::Vector{String}
    montage_positions::Vector{Point2f}
    candidates::Vector{EEGAlignedPowerCandidate}
    selected::EEGAlignedPowerCandidate
end

mirror_point(p::Point2f) = pt(-p[1], p[2])
label_key(label) = uppercase(String(label))

function selected_midline_labels(midline_count::Int)
    if midline_count == 8
        return ["Fpz", "Fz", "FCz", "Cz", "CPz", "Pz", "POz", "Oz"]
    elseif midline_count == 10
        return ["Fpz", "AFz", "Fz", "FCz", "Cz", "CPz", "Pz", "POz", "Oz", "Iz"]
    end
    error("Unsupported midline seed count: $midline_count")
end

# Load the cached pipeline case so the power-grid search uses the same label set as the pipeline plots.
function pipeline_alignment_subject(cfg::EEGAlignedPowerGridConfig)
    subject_data = load_erp_subject_avgref_or_nothing(
        cfg.base.pipeline_task;
        subject = cfg.base.pipeline_subject,
        timepoint = cfg.base.pipeline_timepoint,
        condition = cfg.base.pipeline_condition,
    )
    isnothing(subject_data) && error(
        "Missing avgref pipeline case for EEG-aligned grid search: task=$(cfg.base.pipeline_task), " *
        "subject=$(cfg.base.pipeline_subject), timepoint=$(cfg.base.pipeline_timepoint), " *
        "condition=$(cfg.base.pipeline_condition).",
    )
    subject_data
end

# Compute the mirrored lateral row count required for a given region count.
function side_pair_count(region_count::Int, midline_count::Int)
    total_lateral = region_count - midline_count
    total_lateral > 0 || error("Region count $region_count is too small for $midline_count midline seeds.")
    iseven(total_lateral) || error("Region count $region_count with $midline_count midline seeds does not preserve mirror symmetry.")
    pair_count = total_lateral ÷ 2
    pair_count >= midline_count || error("Region count $region_count leaves too few lateral cells to keep one mirrored pair per row.")
    pair_count
end

# Scale an EEG row-profile to the requested lateral pair count.
function allocate_row_counts(total_pairs::Int, reference_profile)
    ref = collect(Int, reference_profile)
    n_rows = length(ref)
    total_pairs >= n_rows || error("Need at least one mirrored lateral pair per row.")
    total_pairs == sum(ref) && return ref

    counts = ones(Int, n_rows)
    remaining = total_pairs - n_rows
    remaining == 0 && return counts

    extra_weights = Float64.(max.(ref .- 1, 0))
    sum(extra_weights) > 0 || (extra_weights .= 1.0)
    quotas = remaining .* extra_weights ./ sum(extra_weights)
    extras = floor.(Int, quotas)
    counts .+= extras
    leftover = remaining - sum(extras)
    remainders = quotas .- extras
    center = (n_rows + 1) / 2
    order = sortperm(
        eachindex(ref);
        by = idx -> (-remainders[idx], -extra_weights[idx], abs(idx - center), idx),
    )

    for idx in order[1:leftover]
        counts[idx] += 1
    end

    counts
end

function montage_alignment_data(cfg::EEGAlignedPowerGridConfig)
    labels = String.(pipeline_alignment_subject(cfg).labels)
    positions = Point2f.(TopoPlots.labels2positions(labels))
    pos_by_label = Dict(label_key(labels[idx]) => positions[idx] for idx in eachindex(labels))

    (; labels, positions, pos_by_label)
end

function point_segment_distance(p::Point2f, a::Point2f, b::Point2f)
    abx = Float64(b[1] - a[1])
    aby = Float64(b[2] - a[2])
    apx = Float64(p[1] - a[1])
    apy = Float64(p[2] - a[2])
    denom = abx^2 + aby^2
    denom <= 1.0e-12 && return hypot(apx, apy)
    t = clamp((apx * abx + apy * aby) / denom, 0.0, 1.0)
    qx = Float64(a[1]) + t * abx
    qy = Float64(a[2]) + t * aby
    hypot(Float64(p[1]) - qx, Float64(p[2]) - qy)
end

function polygon_boundary_distance(p::Point2f, poly)
    n = length(poly)
    n < 2 && return Inf
    minimum(
        point_segment_distance(p, poly[idx], poly[idx == n ? 1 : idx + 1])
        for idx in 1:n
    )
end

function internal_boundary_distance(p::Point2f, poly, domain_poly; outer_tol = 1.0e-3)
    n = length(poly)
    n < 2 && return Inf
    distances = Float64[]

    for idx in 1:n
        a = poly[idx]
        b = poly[idx == n ? 1 : idx + 1]
        midpoint = pt(0.5f0 * (a[1] + b[1]), 0.5f0 * (a[2] + b[2]))
        on_domain =
            polygon_boundary_distance(a, domain_poly) <= outer_tol &&
            polygon_boundary_distance(b, domain_poly) <= outer_tol &&
            polygon_boundary_distance(midpoint, domain_poly) <= outer_tol
        on_domain && continue
        push!(distances, point_segment_distance(p, a, b))
    end

    isempty(distances) ? polygon_boundary_distance(p, poly) : minimum(distances)
end

function power_value(x::Point2f, seed::Point2f, weight)
    dx = Float64(x[1] - seed[1])
    dy = Float64(x[2] - seed[2])
    dx^2 + dy^2 - Float64(weight)
end

function assigned_power_cell(point::Point2f, seeds, weights, cells)
    idx = argmin([power_value(point, seeds[k], weights[k]) for k in eachindex(seeds)])
    if point_in_polygon(point[1], point[2], cells[idx])
        return idx
    end

    for k in eachindex(cells)
        point_in_polygon(point[1], point[2], cells[k]) && return k
    end

    return idx
end

function symmetric_topoplot_domain(cfg::EEGAlignedPowerGridConfig, labels)
    fig = Figure(size = (10, 10))
    ax = Axis(fig[1, 1])
    h = eeg_topoplot!(ax, zeros(Float32, length(labels)); labels = labels, contours = false, clip = false)
    domain = region_head_domain_from_plot(h)
    polygon = Point2f.(domain.boundary_polygon)
    bbox = (
        minimum(p[1] for p in polygon),
        maximum(p[1] for p in polygon),
        minimum(p[2] for p in polygon),
        maximum(p[2] for p in polygon),
    )
    area = polygon_area(polygon)
    equivalent_radius = sqrt(area / π)
    TopoplotDomain(
        xg = domain.xg,
        yg = domain.yg,
        mask = domain.mask,
        center = Point2f(0.0f0, Float32(domain.center[2])),
        polygon = polygon,
        bbox = bbox,
        area = area,
        equivalent_radius = equivalent_radius,
    )
end

# Enumerate EEG-aware row-count scaffolds for each region-count and midline combination.
function row_pair_variants(region_count::Int, midline_count::Int, cfg::EEGAlignedPowerGridConfig)
    total_pairs = side_pair_count(region_count, midline_count)

    raw_variants = if midline_count == 8
        [
            (
                name = "rows8_base",
                profile = [2, 3, 4, 5, 5, 4, 3, 2],
                boundary_fill_fraction = 0.94,
                near_boundary_fill_fraction = 0.98,
            ),
            (
                name = "rows8_base_tapered",
                profile = [2, 3, 4, 5, 5, 4, 3, 2],
                boundary_fill_fraction = cfg.boundary_row_fill_fraction,
                near_boundary_fill_fraction = cfg.near_boundary_row_fill_fraction,
            ),
            (
                name = "rows8_boundary_balanced",
                profile = [3, 3, 4, 4, 4, 4, 3, 3],
                boundary_fill_fraction = cfg.boundary_row_fill_fraction,
                near_boundary_fill_fraction = cfg.near_boundary_row_fill_fraction,
            ),
        ]
    elseif midline_count == 10
        [
            (
                name = "rows10_base",
                profile = [1, 2, 3, 4, 4, 4, 3, 3, 2, 1],
                boundary_fill_fraction = cfg.boundary_row_fill_fraction,
                near_boundary_fill_fraction = cfg.near_boundary_row_fill_fraction,
            ),
            (
                name = "rows10_boundary_balanced",
                profile = [2, 2, 3, 3, 4, 4, 3, 3, 2, 1],
                boundary_fill_fraction = cfg.boundary_row_fill_fraction,
                near_boundary_fill_fraction = cfg.near_boundary_row_fill_fraction,
            ),
            (
                name = "rows10_cap_relief",
                profile = [2, 2, 3, 4, 3, 3, 4, 2, 2, 2],
                boundary_fill_fraction = cfg.boundary_row_fill_fraction,
                near_boundary_fill_fraction = cfg.near_boundary_row_fill_fraction,
            ),
        ]
    else
        error("Unsupported midline seed count: $midline_count")
    end

    variants = NamedTuple[]
    seen = Set{String}()
    for variant in raw_variants
        counts = allocate_row_counts(total_pairs, variant.profile)
        signature = string(counts, "|", variant.boundary_fill_fraction, "|", variant.near_boundary_fill_fraction)
        signature in seen && continue
        push!(seen, signature)
        push!(
            variants,
            (
                name = variant.name,
                counts = counts,
                boundary_fill_fraction = variant.boundary_fill_fraction,
                near_boundary_fill_fraction = variant.near_boundary_fill_fraction,
            ),
        )
    end

    variants
end

function horizontal_intersections(domain::TopoplotDomain, y; atol = 1.0e-6)
    xs = Float64[]
    poly = domain.polygon
    n = length(poly)
    for idx in 1:n
        a = poly[idx]
        b = poly[idx == n ? 1 : idx + 1]
        ya = Float64(a[2])
        yb = Float64(b[2])
        xa = Float64(a[1])
        xb = Float64(b[1])

        if abs(ya - y) <= atol && abs(yb - y) <= atol
            push!(xs, xa)
            push!(xs, xb)
            continue
        end

        ((ya <= y < yb) || (yb <= y < ya)) || continue
        t = (y - ya) / (yb - ya)
        push!(xs, xa + t * (xb - xa))
    end

    sort!(xs)
    out = Float64[]
    for x in xs
        if isempty(out) || abs(x - out[end]) > 1.0e-6
            push!(out, x)
        end
    end
    out
end

function vertical_intersections(domain::TopoplotDomain, x; atol = 1.0e-6)
    ys = Float64[]
    poly = domain.polygon
    n = length(poly)
    for idx in 1:n
        a = poly[idx]
        b = poly[idx == n ? 1 : idx + 1]
        xa = Float64(a[1])
        xb = Float64(b[1])
        ya = Float64(a[2])
        yb = Float64(b[2])

        if abs(xa - x) <= atol && abs(xb - x) <= atol
            push!(ys, ya)
            push!(ys, yb)
            continue
        end

        ((xa <= x < xb) || (xb <= x < xa)) || continue
        t = (x - xa) / (xb - xa)
        push!(ys, ya + t * (yb - ya))
    end

    sort!(ys)
    out = Float64[]
    for y in ys
        if isempty(out) || abs(y - out[end]) > 1.0e-6
            push!(out, y)
        end
    end
    out
end

# Resolve one required electrode position from the active pipeline label set.
function required_alignment_point(align, label)
    key = label_key(label)
    haskey(align.pos_by_label, key) ||
        error("Missing required electrode `$label` in the pipeline label set used for EEG alignment.")
    align.pos_by_label[key]
end

# Build the explicit midline seed anchors from available pipeline electrodes plus synthetic cap points.
function selected_midline_anchors(midline_count::Int, align, domain::TopoplotDomain)
    top_bottom = vertical_intersections(domain, 0.0)
    length(top_bottom) >= 2 || error("Could not determine the topoplot boundary along the midline.")

    top = pt(0.0, maximum(top_bottom))
    bottom = pt(0.0, minimum(top_bottom))
    fz = required_alignment_point(align, "Fz")
    fcz = required_alignment_point(align, "FCz")
    cz = required_alignment_point(align, "Cz")
    cpz = required_alignment_point(align, "CPz")
    pz = required_alignment_point(align, "Pz")
    oz = required_alignment_point(align, "Oz")

    if midline_count == 8
        labels = selected_midline_labels(midline_count)
        anchors = Point2f[
            project_midline_seed(blend_seed(top, fz, 0.34), fz, domain),
            fz,
            fcz,
            cz,
            cpz,
            pz,
            project_midline_seed(blend_seed(pz, oz, 0.56), oz, domain),
            oz,
        ]
        return labels, anchors
    elseif midline_count == 10
        labels = selected_midline_labels(midline_count)
        anchors = Point2f[
            project_midline_seed(blend_seed(top, fz, 0.22), fz, domain),
            project_midline_seed(blend_seed(top, fz, 0.58), fz, domain),
            fz,
            fcz,
            cz,
            cpz,
            pz,
            project_midline_seed(blend_seed(pz, oz, 0.56), oz, domain),
            oz,
            project_midline_seed(blend_seed(oz, bottom, 0.52), oz, domain),
        ]
        return labels, anchors
    end

    error("Unsupported midline seed count: $midline_count")
end

function row_half_width(domain::TopoplotDomain, y)
    xs = horizontal_intersections(domain, Float64(y))
    isempty(xs) && return 0.0
    maximum(abs, xs)
end

# Taper boundary rows inward so clipped cap cells stay compact.
function row_fill_scale(row_idx::Int, n_rows::Int, boundary_fill_fraction, near_boundary_fill_fraction)
    edge_distance = min(row_idx - 1, n_rows - row_idx)
    edge_distance == 0 && return boundary_fill_fraction
    edge_distance == 1 && return near_boundary_fill_fraction
    1.0
end

# Estimate polygon anisotropy from area-based second moments.
function polygon_aspect_ratio(poly)
    length(poly) < 3 && return 1.0
    area = polygon_area(poly)
    if area <= 1.0e-10
        xs = Float64[p[1] for p in poly]
        ys = Float64[p[2] for p in poly]
        dx = max(maximum(xs) - minimum(xs), 1.0e-8)
        dy = max(maximum(ys) - minimum(ys), 1.0e-8)
        return max(dx, dy) / min(dx, dy)
    end

    centroid = polygon_centroid(poly)
    weighted_x = 0.0
    weighted_y = 0.0
    total_weight = 0.0
    samples = NTuple{3,Float64}[]

    @inbounds for idx in eachindex(poly)
        jdx = idx == length(poly) ? 1 : idx + 1
        a = poly[idx]
        b = poly[jdx]
        tri_area = 0.5 * abs(
            (Float64(a[1]) - centroid[1]) * (Float64(b[2]) - centroid[2]) -
            (Float64(a[2]) - centroid[2]) * (Float64(b[1]) - centroid[1]),
        )
        tri_area <= 1.0e-12 && continue

        tri_points = (
            (1 / 3, 1 / 3, 1 / 3),
            (2 / 3, 1 / 6, 1 / 6),
            (1 / 6, 2 / 3, 1 / 6),
            (1 / 6, 1 / 6, 2 / 3),
        )
        sample_weight = tri_area / length(tri_points)

        for (wc, wa, wb) in tri_points
            x = wc * Float64(centroid[1]) + wa * Float64(a[1]) + wb * Float64(b[1])
            y = wc * Float64(centroid[2]) + wa * Float64(a[2]) + wb * Float64(b[2])
            push!(samples, (x, y, sample_weight))
            weighted_x += sample_weight * x
            weighted_y += sample_weight * y
            total_weight += sample_weight
        end
    end

    total_weight <= 1.0e-12 && return 1.0
    μx = weighted_x / total_weight
    μy = weighted_y / total_weight
    cxx = 0.0
    cyy = 0.0
    cxy = 0.0

    for (x, y, weight) in samples
        dx = x - μx
        dy = y - μy
        cxx += weight * dx^2
        cyy += weight * dy^2
        cxy += weight * dx * dy
    end

    cov = Symmetric([
        max(cxx / total_weight, 0.0) cxy / total_weight
        cxy / total_weight max(cyy / total_weight, 0.0)
    ])
    λ = sort(collect(eigvals(cov)))
    λmin = max(real(λ[1]), 1.0e-10)
    λmax = max(real(λ[end]), λmin)
    sqrt(λmax / λmin)
end

# Flag cells that share an edge with the scalp boundary.
function cell_touches_domain_boundary(poly, domain_poly; atol = 1.0e-3)
    n = length(poly)
    n < 2 && return false

    for idx in 1:n
        a = poly[idx]
        b = poly[idx == n ? 1 : idx + 1]
        midpoint = pt(0.5f0 * (a[1] + b[1]), 0.5f0 * (a[2] + b[2]))
        on_domain =
            polygon_boundary_distance(a, domain_poly) <= atol &&
            polygon_boundary_distance(b, domain_poly) <= atol &&
            polygon_boundary_distance(midpoint, domain_poly) <= atol
        on_domain && return true
    end

    false
end

# Summarize per-cell shape regularity against the rendered head domain.
function cell_shape_metrics(cells, domain::TopoplotDomain)
    aspect_ratios = Float64[polygon_aspect_ratio(cell) for cell in cells]
    boundary_clipped = Bool[cell_touches_domain_boundary(cell, domain.polygon) for cell in cells]
    sorted_aspects = sort(aspect_ratios; rev = true)
    worst_five_mean = isempty(sorted_aspects) ? 0.0 : mean(sorted_aspects[1:min(5, length(sorted_aspects))])
    (
        aspect_ratios = aspect_ratios,
        boundary_clipped = boundary_clipped,
        mean_aspect_ratio = isempty(aspect_ratios) ? 0.0 : mean(aspect_ratios),
        max_aspect_ratio = isempty(aspect_ratios) ? 0.0 : maximum(aspect_ratios),
        aspect_ratio_std = length(aspect_ratios) <= 1 ? 0.0 : std(aspect_ratios; corrected = false),
        worst_five_mean_aspect_ratio = worst_five_mean,
    )
end

# Convert shape defects into an adaptive pull toward the EEG row scaffold.
function shape_regularization_strength(aspect_ratio, compactness, boundary_clipped, cfg::EEGAlignedPowerGridConfig)
    aspect_gap = max(aspect_ratio - cfg.shape_target_aspect, 0.0) / max(cfg.shape_target_aspect, eps(Float64))
    cap_gap = max(aspect_ratio - cfg.aspect_ratio_cap, 0.0) / max(cfg.aspect_ratio_cap, eps(Float64))
    compactness_gap = max(0.78 - compactness, 0.0) / 0.78
    severity = clamp(0.22 + 1.35 * aspect_gap + 2.25 * cap_gap + 0.80 * compactness_gap, 0.0, 2.6)
    boundary_factor = boundary_clipped ? 0.92 : 1.0
    clamp(cfg.shape_regularization_fraction * boundary_factor * severity, 0.0, 0.72)
end

# Pull extreme boundary cells inward so clipped caps do not become long flat strips.
function boundary_inward_strength(aspect_ratio, boundary_clipped, cfg::EEGAlignedPowerGridConfig)
    boundary_clipped || return 0.0
    target_gap = max(aspect_ratio - cfg.shape_target_aspect, 0.0) / max(cfg.shape_target_aspect, eps(Float64))
    cap_gap = max(aspect_ratio - cfg.aspect_ratio_cap, 0.0) / max(cfg.aspect_ratio_cap, eps(Float64))
    clamp(cfg.boundary_inward_fraction * (0.18 + 0.95 * target_gap + 2.10 * cap_gap), 0.0, 0.34)
end

# Build a label-aware summary of the most elongated regions.
function worst_aspect_regions(layout::RegionLayout64; n = 5)
    aspect_ratios = Float64[polygon_aspect_ratio(region.polygon) for region in layout.regions]
    order = sortperm(
        eachindex(layout.regions);
        by = idx -> (-aspect_ratios[idx], layout.regions[idx].label),
    )
    [
        @sprintf("%s (%.3f)", layout.regions[idx].label, aspect_ratios[idx]) for
        idx in order[1:min(n, length(order))]
    ]
end

function project_midline_seed(candidate::Point2f, anchor::Point2f, domain::TopoplotDomain)
    probe = pt(0.0, candidate[2])
    point_in_polygon(probe[1], probe[2], domain.polygon) && return probe

    for _ in 1:20
        probe = pt(0.0, 0.5f0 * (probe[2] + anchor[2]))
        point_in_polygon(probe[1], probe[2], domain.polygon) && return probe
    end

    return pt(0.0, anchor[2])
end

function project_left_seed(candidate::Point2f, anchor::Point2f, domain::TopoplotDomain, cfg::EEGAlignedPowerGridConfig)
    probe = pt(min(candidate[1], -cfg.lateral_x_margin), candidate[2])
    point_in_polygon(probe[1], probe[2], domain.polygon) && return probe

    for _ in 1:20
        probe = pt(
            min(0.5f0 * (probe[1] + anchor[1]), -cfg.lateral_x_margin),
            0.5f0 * (probe[2] + anchor[2]),
        )
        point_in_polygon(probe[1], probe[2], domain.polygon) && return probe
    end

    return anchor
end

function build_seed_setup(midline_count::Int, pair_spec, domain::TopoplotDomain, align, cfg::EEGAlignedPowerGridConfig)
    midline_labels, mid_anchors = selected_midline_anchors(midline_count, align, domain)
    pair_counts = collect(pair_spec.counts)
    length(pair_counts) == length(mid_anchors) || error("Row scaffold does not match the chosen midline count.")

    perm_mid = sortperm(eachindex(mid_anchors); by = idx -> -Float64(mid_anchors[idx][2]))
    midline_labels = midline_labels[perm_mid]
    mid_anchors = mid_anchors[perm_mid]
    pair_counts = pair_counts[perm_mid]

    left_labels = String[]
    left_anchors = Point2f[]
    for (row_idx, (anchor, pairs)) in enumerate(zip(mid_anchors, pair_counts))
        fill_scale = row_fill_scale(
            row_idx,
            length(mid_anchors),
            pair_spec.boundary_fill_fraction,
            pair_spec.near_boundary_fill_fraction,
        )
        half_width = row_half_width(domain, anchor[2]) * cfg.row_fill_fraction * fill_scale
        if pairs == 0
            continue
        end
        lane = half_width / (pairs + 0.5)
        for col_idx in 1:pairs
            x = -(col_idx - 0.5) * lane
            x = min(x, -cfg.lateral_x_margin)
            candidate = pt(x, anchor[2])
            point_in_polygon(candidate[1], candidate[2], domain.polygon) || (candidate = project_left_seed(candidate, candidate, domain, cfg))
            push!(left_anchors, candidate)
            push!(left_labels, @sprintf("row%02d_col%02d", row_idx, col_idx))
        end
    end

    right_labels = String["mirror_" * label for label in left_labels]
    right_anchors = Point2f[mirror_point(anchor) for anchor in left_anchors]

    (
        midline_count = midline_count,
        row_spec_name = pair_spec.name,
        boundary_fill_fraction = pair_spec.boundary_fill_fraction,
        near_boundary_fill_fraction = pair_spec.near_boundary_fill_fraction,
        midline_labels = midline_labels,
        mid_anchors = mid_anchors,
        left_anchor_labels = left_labels,
        left_anchors = left_anchors,
        right_anchor_labels = right_labels,
        right_anchors = right_anchors,
    )
end

function expanded_seed_state(mid_seeds, left_seeds, mid_weights, pair_weights)
    right_seeds = Point2f[mirror_point(seed) for seed in left_seeds]
    n_mid = length(mid_seeds)
    n_left = length(left_seeds)
    (
        seeds = vcat(mid_seeds, left_seeds, right_seeds),
        weights = vcat(mid_weights, pair_weights, pair_weights),
        mid_indices = 1:n_mid,
        left_indices = (n_mid + 1):(n_mid + n_left),
        right_indices = (n_mid + n_left + 1):(n_mid + 2n_left),
    )
end

function recenter_weight_parameters!(mid_weights, pair_weights)
    total = length(mid_weights) + 2length(pair_weights)
    μ = (sum(mid_weights) + 2sum(pair_weights)) / total
    mid_weights .-= μ
    pair_weights .-= μ
    nothing
end

function optimize_paired_weights(domain::TopoplotDomain, setup, align, mid_seeds, left_seeds, mid_weights, pair_weights, cfg::EEGAlignedPowerGridConfig)
    target_area = domain.area / cfg.region_count
    best = nothing

    for iter in 1:cfg.weight_iterations
        state = expanded_seed_state(mid_seeds, left_seeds, mid_weights, pair_weights)
        cells = power_cells(domain.polygon, state.seeds, state.weights)
        metrics = build_metrics(cells)
        errors = target_area .- metrics.areas

        if isnothing(best) || metrics.area_cv < best.metrics.area_cv
            best = (
                mid_weights = copy(mid_weights),
                pair_weights = copy(pair_weights),
                state = state,
                cells = deepcopy(cells),
                metrics = metrics,
            )
        end

        max_rel_err = maximum(abs.(errors)) / target_area
        max_rel_err <= cfg.area_tolerance && return best

        step = cfg.weight_step * domain.equivalent_radius^2 / sqrt(iter)
        mid_weights .+= step .* (errors[state.mid_indices] ./ target_area)
        pair_weights .+= step .* ((errors[state.left_indices] .+ errors[state.right_indices]) ./ (2target_area))

        clear_step = cfg.clearance_step * domain.equivalent_radius^2 / sqrt(iter)
        for local_idx in eachindex(setup.mid_anchors)
            cell_idx = state.mid_indices[local_idx]
            anchor = setup.mid_anchors[local_idx]
            dist = point_in_polygon(anchor[1], anchor[2], cells[cell_idx]) ?
                internal_boundary_distance(anchor, cells[cell_idx], domain.polygon) : 0.0
            gap = max(cfg.clearance_threshold - dist, 0.0)
            mid_weights[local_idx] += clear_step * gap
        end

        for local_idx in eachindex(setup.left_anchors)
            left_cell_idx = state.left_indices[local_idx]
            right_cell_idx = state.right_indices[local_idx]
            left_dist = point_in_polygon(setup.left_anchors[local_idx][1], setup.left_anchors[local_idx][2], cells[left_cell_idx]) ?
                internal_boundary_distance(setup.left_anchors[local_idx], cells[left_cell_idx], domain.polygon) : 0.0
            right_dist = point_in_polygon(setup.right_anchors[local_idx][1], setup.right_anchors[local_idx][2], cells[right_cell_idx]) ?
                internal_boundary_distance(setup.right_anchors[local_idx], cells[right_cell_idx], domain.polygon) : 0.0
            gap = max(cfg.clearance_threshold - 0.5 * (left_dist + right_dist), 0.0)
            pair_weights[local_idx] += clear_step * gap
        end

        electrode_step = 0.45 * clear_step
        for point in align.positions
            cell_idx = assigned_power_cell(point, state.seeds, state.weights, cells)
            dist = internal_boundary_distance(point, cells[cell_idx], domain.polygon)
            gap = max(cfg.clearance_threshold - dist, 0.0)
            gap <= 0 && continue

            if cell_idx in state.mid_indices
                mid_weights[cell_idx] += electrode_step * gap
            elseif cell_idx in state.left_indices
                local_idx = cell_idx - first(state.left_indices) + 1
                pair_weights[local_idx] += electrode_step * gap
            elseif cell_idx in state.right_indices
                local_idx = cell_idx - first(state.right_indices) + 1
                pair_weights[local_idx] += electrode_step * gap
            end
        end

        recenter_weight_parameters!(mid_weights, pair_weights)
    end

    best
end

function cell_electrode_targets(align, state, cells, domain::TopoplotDomain, cfg::EEGAlignedPowerGridConfig)
    sumx = zeros(Float64, length(cells))
    sumy = zeros(Float64, length(cells))
    sumw = zeros(Float64, length(cells))
    min_distance = fill(Inf, length(cells))

    for point in align.positions
        idx = assigned_power_cell(point, state.seeds, state.weights, cells)
        dist = internal_boundary_distance(point, cells[idx], domain.polygon)
        pressure = clamp((cfg.clearance_threshold - dist) / cfg.clearance_threshold, 0.0, 1.0)
        weight = 1.0 + 5.0 * pressure
        sumx[idx] += weight * Float64(point[1])
        sumy[idx] += weight * Float64(point[2])
        sumw[idx] += weight
        min_distance[idx] = min(min_distance[idx], dist)
    end

    targets = Union{Nothing,Point2f}[nothing for _ in eachindex(cells)]
    for idx in eachindex(cells)
        sumw[idx] > 0 || continue
        targets[idx] = pt(sumx[idx] / sumw[idx], sumy[idx] / sumw[idx])
    end

    pressures = Float64[
        isfinite(min_distance[idx]) ?
        clamp((cfg.clearance_threshold - min_distance[idx]) / cfg.clearance_threshold, 0.0, 1.0) :
        0.0 for idx in eachindex(cells)
    ]

    (; targets, pressures)
end

function relax_seed_positions(domain::TopoplotDomain, setup, align, state, cells, cfg::EEGAlignedPowerGridConfig)
    metrics = build_metrics(cells)
    shape = cell_shape_metrics(cells, domain)
    electrode = cell_electrode_targets(align, state, cells, domain, cfg)
    n_mid = length(setup.mid_anchors)
    n_left = length(setup.left_anchors)
    new_mid = Point2f[]
    new_left = Point2f[]

    for idx in 1:n_mid
        current = state.seeds[idx]
        centroid = metrics.centroids[idx]
        target = pt(0.0, centroid[2])
        pressure = electrode.pressures[idx]
        if !isnothing(electrode.targets[idx])
            pull = clamp(cfg.electrode_pull_fraction * (1 + pressure), 0.0, 0.45)
            target = blend_seed(target, pt(0.0, electrode.targets[idx][2]), pull)
        end
        regularized_target = blend_seed(
            target,
            setup.mid_anchors[idx],
            shape_regularization_strength(
                shape.aspect_ratios[idx],
                metrics.compactness[idx],
                shape.boundary_clipped[idx],
                cfg,
            ) * (1 - 0.45 * pressure),
        )
        inward = boundary_inward_strength(shape.aspect_ratios[idx], shape.boundary_clipped[idx], cfg)
        if inward > 0
            inward_target = project_midline_seed(blend_seed(regularized_target, domain.center, inward), setup.mid_anchors[idx], domain)
            regularized_target = blend_seed(regularized_target, inward_target, inward)
        end
        moved = blend_seed(current, regularized_target, cfg.seed_move_fraction)
        anchor_frac = clamp(cfg.anchor_fraction * (1 - 1.2 * inward), 0.04, cfg.anchor_fraction)
        anchored = blend_seed(moved, setup.mid_anchors[idx], anchor_frac)
        push!(new_mid, project_midline_seed(anchored, setup.mid_anchors[idx], domain))
    end

    for local_idx in 1:n_left
        left_idx = n_mid + local_idx
        right_idx = n_mid + n_left + local_idx
        current = state.seeds[left_idx]
        left_centroid = metrics.centroids[left_idx]
        right_centroid = mirror_point(metrics.centroids[right_idx])
        left_pressure = electrode.pressures[left_idx]
        right_pressure = electrode.pressures[right_idx]
        if !isnothing(electrode.targets[left_idx])
            pull = clamp(cfg.electrode_pull_fraction * (1 + left_pressure), 0.0, 0.45)
            left_centroid = blend_seed(left_centroid, electrode.targets[left_idx], pull)
        end
        if !isnothing(electrode.targets[right_idx])
            pull = clamp(cfg.electrode_pull_fraction * (1 + right_pressure), 0.0, 0.45)
            right_centroid = blend_seed(right_centroid, mirror_point(electrode.targets[right_idx]), pull)
        end
        symmetric_target = pt(
            0.5f0 * (left_centroid[1] + right_centroid[1]),
            0.5f0 * (left_centroid[2] + right_centroid[2]),
        )
        regularized_target = blend_seed(
            symmetric_target,
            setup.left_anchors[local_idx],
            shape_regularization_strength(
                0.5 * (shape.aspect_ratios[left_idx] + shape.aspect_ratios[right_idx]),
                0.5 * (metrics.compactness[left_idx] + metrics.compactness[right_idx]),
                shape.boundary_clipped[left_idx] || shape.boundary_clipped[right_idx],
                cfg,
            ) * (1 - 0.45 * 0.5 * (left_pressure + right_pressure)),
        )
        pair_aspect = max(shape.aspect_ratios[left_idx], shape.aspect_ratios[right_idx])
        inward = boundary_inward_strength(
            pair_aspect,
            shape.boundary_clipped[left_idx] || shape.boundary_clipped[right_idx],
            cfg,
        )
        if inward > 0
            inward_target = project_left_seed(blend_seed(regularized_target, domain.center, inward), setup.left_anchors[local_idx], domain, cfg)
            regularized_target = blend_seed(regularized_target, inward_target, inward)
        end
        moved = blend_seed(current, regularized_target, cfg.seed_move_fraction)
        anchor_frac = clamp(cfg.anchor_fraction * (1 - 1.2 * inward), 0.04, cfg.anchor_fraction)
        anchored = blend_seed(moved, setup.left_anchors[local_idx], anchor_frac)
        push!(new_left, project_left_seed(anchored, setup.left_anchors[local_idx], domain, cfg))
    end

    new_mid, new_left
end

function symmetry_diagnostics(cells, state, cfg::EEGAlignedPowerGridConfig)
    mirror_ok = true
    weight_ok = true
    midline_ok = true
    lateral_cells_ok = true

    for mid_idx in state.mid_indices
        abs(state.seeds[mid_idx][1]) <= cfg.symmetry_tolerance || (midline_ok = false)
    end

    for (left_idx, right_idx) in zip(state.left_indices, state.right_indices)
        left_seed = state.seeds[left_idx]
        right_seed = state.seeds[right_idx]
        hypot(Float64(left_seed[1] + right_seed[1]), Float64(left_seed[2] - right_seed[2])) <= cfg.symmetry_tolerance || (mirror_ok = false)
        abs(Float64(state.weights[left_idx] - state.weights[right_idx])) <= 1.0e-8 || (weight_ok = false)

        left_cell = cells[left_idx]
        right_cell = cells[right_idx]
        maximum(p[1] for p in left_cell) <= cfg.symmetry_tolerance || (lateral_cells_ok = false)
        minimum(p[1] for p in right_cell) >= -cfg.symmetry_tolerance || (lateral_cells_ok = false)
    end

    (
        symmetry_preserved = mirror_ok && weight_ok && midline_ok && lateral_cells_ok,
        lateral_cells_respect_midline = lateral_cells_ok,
        mirrored_seed_match = mirror_ok,
        mirrored_weight_match = weight_ok,
    )
end

function electrode_diagnostics(align, domain::TopoplotDomain, cells, state, cfg::EEGAlignedPowerGridConfig)
    required_midline = Set(label_key.(
        ["Fpz", "Fz", "FCz", "Cz", "CPz", "Pz", "POz", "Oz"],
    ))
    distances = Dict{String,Float64}()
    too_close = String[]
    required_midline_ok = true

    for (label, point) in zip(align.labels, align.positions)
        idx = assigned_power_cell(point, state.seeds, state.weights, cells)
        dist = internal_boundary_distance(point, cells[idx], domain.polygon)
        distances[label] = dist
        dist >= cfg.clearance_threshold || push!(too_close, @sprintf("%s (%.4f)", label, dist))
        key = label_key(label)
        (key in required_midline && idx in state.mid_indices) ||
            (!(key in required_midline) || (required_midline_ok = false))
    end

    minimum_distance = isempty(distances) ? 0.0 : minimum(Base.values(distances))
    (
        minimum_electrode_distance = minimum_distance,
        electrodes_too_close = sort(too_close),
        required_midline_electrodes_in_midline_cells = required_midline_ok,
        electrode_distances = distances,
    )
end

function build_candidate_diagnostics(layout::RegionLayout64, setup, align, cells, state, cfg::EEGAlignedPowerGridConfig)
    symmetry = symmetry_diagnostics(cells, state, cfg)
    electrode = electrode_diagnostics(align, layout.domain, cells, state, cfg)
    shape = cell_shape_metrics(cells, layout.domain)
    all_valid = all(length(cell) >= 3 && polygon_area(cell) > 1.0e-5 for cell in cells)
    compactness_std = length(layout.metrics.compactness) <= 1 ? 0.0 : std(layout.metrics.compactness; corrected = false)

    (
        domain_area = layout.domain.area,
        target_area = layout.domain.area / cfg.region_count,
        n_regions = length(cells),
        region_count = cfg.region_count,
        midline_count = setup.midline_count,
        row_spec_name = setup.row_spec_name,
        area_cv = layout.metrics.area_cv,
        min_area = layout.metrics.min_area,
        max_area = layout.metrics.max_area,
        mean_compactness = layout.metrics.mean_compactness,
        min_compactness = layout.metrics.min_compactness,
        compactness_std = compactness_std,
        mean_aspect_ratio = shape.mean_aspect_ratio,
        max_aspect_ratio = shape.max_aspect_ratio,
        aspect_ratio_std = shape.aspect_ratio_std,
        worst_five_mean_aspect_ratio = shape.worst_five_mean_aspect_ratio,
        worst_aspect_regions = worst_aspect_regions(layout),
        minimum_electrode_distance = electrode.minimum_electrode_distance,
        electrodes_too_close = electrode.electrodes_too_close,
        symmetry_preserved = symmetry.symmetry_preserved,
        lateral_cells_respect_midline = symmetry.lateral_cells_respect_midline,
        required_midline_electrodes_in_midline_cells = electrode.required_midline_electrodes_in_midline_cells,
        all_valid_power_cells = all_valid,
    )
end

function candidate_score(diag, cfg::EEGAlignedPowerGridConfig)
    clearance_floor_deficit = max(cfg.minimum_clearance_floor - diag.minimum_electrode_distance, 0.0)
    clearance_threshold_deficit = max(cfg.clearance_threshold - diag.minimum_electrode_distance, 0.0)
    aspect_cap_deficit = max(diag.max_aspect_ratio - cfg.aspect_ratio_cap, 0.0)
    (
        diag.all_valid_power_cells ? 0 : 1,
        diag.symmetry_preserved ? 0 : 1,
        diag.lateral_cells_respect_midline ? 0 : 1,
        diag.required_midline_electrodes_in_midline_cells ? 0 : 1,
        round(Int, 1_000_000 * clearance_floor_deficit),
        round(Int, 1000 * aspect_cap_deficit),
        round(Int, 1000 * diag.worst_five_mean_aspect_ratio),
        round(Int, 1000 * diag.aspect_ratio_std),
        round(Int, 1000 * diag.max_aspect_ratio),
        round(Int, 100000 * clearance_threshold_deficit),
        length(diag.electrodes_too_close),
        round(Int, 1000 * diag.compactness_std),
        -diag.min_compactness,
        diag.area_cv,
        -diag.minimum_electrode_distance,
        -diag.mean_compactness,
        diag.mean_aspect_ratio,
    )
end

function build_candidate(domain::TopoplotDomain, align, setup, cfg::EEGAlignedPowerGridConfig)
    mid_seeds = copy(setup.mid_anchors)
    left_seeds = copy(setup.left_anchors)
    mid_weights = zeros(Float64, length(mid_seeds))
    pair_weights = zeros(Float64, length(left_seeds))
    best = nothing

    for _ in 1:cfg.seed_iterations
        tuned = optimize_paired_weights(domain, setup, align, mid_seeds, left_seeds, mid_weights, pair_weights, cfg)
        state = tuned.state
        cells = tuned.cells
        layout = make_layout(
            Symbol("N$(cfg.region_count)_M$(setup.midline_count)"),
            "EEG-aligned equal-area power diagram (N=$(cfg.region_count), M=$(setup.midline_count), $(setup.row_spec_name))",
            domain,
            state.seeds,
            state.weights,
            cells,
            cfg.base,
        )
        diagnostics = build_candidate_diagnostics(layout, setup, align, cells, state, cfg)
        candidate = EEGAlignedPowerCandidate(
            region_count = cfg.region_count,
            midline_count = setup.midline_count,
            row_spec_name = setup.row_spec_name,
            midline_labels = setup.midline_labels,
            layout = layout,
            diagnostics = diagnostics,
            mid_indices = state.mid_indices,
            left_indices = state.left_indices,
            right_indices = state.right_indices,
        )

        if isnothing(best) || candidate_score(candidate.diagnostics, cfg) < candidate_score(best.diagnostics, cfg)
            best = candidate
        end

        new_mid, new_left = relax_seed_positions(domain, setup, align, state, cells, cfg)
        movement = mean(
            vcat(
                [hypot(new_mid[idx][1] - mid_seeds[idx][1], new_mid[idx][2] - mid_seeds[idx][2]) for idx in eachindex(mid_seeds)],
                [hypot(new_left[idx][1] - left_seeds[idx][1], new_left[idx][2] - left_seeds[idx][2]) for idx in eachindex(left_seeds)],
            ),
        )

        mid_seeds = new_mid
        left_seeds = new_left
        mid_weights = copy(tuned.mid_weights)
        pair_weights = copy(tuned.pair_weights)

        movement <= cfg.base.movement_tolerance && break
    end

    best
end

function build_eeg_aligned_power_grid(; kwargs...)
    cfg = EEGAlignedPowerGridConfig(; kwargs...)
    align = montage_alignment_data(cfg)
    domain = symmetric_topoplot_domain(cfg, align.labels)

    candidates = EEGAlignedPowerCandidate[]
    for midline_count in cfg.midline_options
        for pair_spec in row_pair_variants(cfg.region_count, midline_count, cfg)
            push!(candidates, build_candidate(domain, align, build_seed_setup(midline_count, pair_spec, domain, align, cfg), cfg))
        end
    end

    scores = [candidate_score(candidate.diagnostics, cfg) for candidate in candidates]
    selected = candidates[argmin(scores)]

    EEGAlignedPowerResult(
        config = cfg,
        region_count = cfg.region_count,
        domain = domain,
        montage_labels = align.labels,
        montage_positions = align.positions,
        candidates = candidates,
        selected = selected,
    )
end

function build_task2_region_grid64_eeg_aligned(; kwargs...)
    build_eeg_aligned_power_grid(; region_count = 64, kwargs...)
end

function categorical_region_colors(n)
    cmap = cgrad(:tab20)
    [RGBAf(get(cmap, (idx - 1) / max(n - 1, 1)), 0.38) for idx in 1:n]
end

function empty_topoplot_head!(ax, labels; head = (color = :black, linewidth = 3))
    transparent_cmap = cgrad([RGBAf(0, 0, 0, 0), RGBAf(0, 0, 0, 0)])
    h = eeg_topoplot!(
        ax,
        zeros(Float32, length(labels));
        labels = labels,
        contours = false,
        clip = false,
        colormap = transparent_cmap,
        colorrange = (0f0, 1f0),
        label_scatter = false,
        label_text = false,
        head = head,
    )
    hidedecorations!(ax, label = false)
    hidespines!(ax)
    limits!(ax, topoplot_head_limits(region_head_domain_from_plot(h))...)
    h
end

function plot_candidate_panel!(ax, result::EEGAlignedPowerResult; show_electrodes = false, show_labels = false, title = "")
    empty_topoplot_head!(ax, result.montage_labels)
    colors = categorical_region_colors(length(result.selected.layout.regions))

    for (idx, region) in enumerate(result.selected.layout.regions)
        poly!(ax, region.polygon; color = colors[idx], strokecolor = :black, strokewidth = result.config.base.stroke_width)
        if show_labels
            text!(
                ax,
                region.center;
                text = region.label,
                align = (:center, :center),
                fontsize = 9,
                color = :black,
            )
        end
    end

    if show_electrodes
        scatter!(
            ax,
            [p[1] for p in result.montage_positions],
            [p[2] for p in result.montage_positions];
            color = RGBAf(0, 0, 0, 0.85),
            strokecolor = :white,
            strokewidth = 0.6,
            markersize = 8,
        )
    end

    ax.title = title
    ax.titlesize = 18
    ax.aspect = DataAspect()
    ax
end

function diagnostics_lines(result::EEGAlignedPowerResult)
    selected = result.selected
    diag = selected.diagnostics
    lines = String[
        "Selected region count: N = $(result.region_count)",
        "Selected candidate: M = $(selected.midline_count)",
        "Selected row scaffold: $(diag.row_spec_name)",
        @sprintf("Domain area: %.6f", diag.domain_area),
        @sprintf("Target area: %.6f", diag.target_area),
        "Number of regions: $(diag.n_regions)",
        "Number of midline seeds: $(diag.midline_count)",
        @sprintf("Area CV: %.6f", diag.area_cv),
        @sprintf("Min area: %.6f", diag.min_area),
        @sprintf("Max area: %.6f", diag.max_area),
        @sprintf("Mean compactness: %.6f", diag.mean_compactness),
        @sprintf("Min compactness: %.6f", diag.min_compactness),
        @sprintf("Compactness std: %.6f", diag.compactness_std),
        @sprintf("Mean aspect ratio: %.6f", diag.mean_aspect_ratio),
        @sprintf("Max aspect ratio: %.6f", diag.max_aspect_ratio),
        @sprintf("Aspect ratio std: %.6f", diag.aspect_ratio_std),
        @sprintf("Worst-five mean aspect ratio: %.6f", diag.worst_five_mean_aspect_ratio),
        "Worst five regions by aspect ratio: " * join(diag.worst_aspect_regions, ", "),
        @sprintf("Minimum electrode-to-boundary distance: %.6f", diag.minimum_electrode_distance),
        "Electrodes too close: " * (isempty(diag.electrodes_too_close) ? "none" : join(diag.electrodes_too_close, ", ")),
        "Left-right symmetry preserved: $(diag.symmetry_preserved)",
        "Lateral cells kept out of the midline: $(diag.lateral_cells_respect_midline)",
        "Required midline electrodes in midline cells: $(diag.required_midline_electrodes_in_midline_cells)",
        "All cells valid power cells: $(diag.all_valid_power_cells)",
        "",
        "Candidates tested:",
    ]

    for candidate in result.candidates
        cdiag = candidate.diagnostics
        push!(
            lines,
            @sprintf(
                "  N=%d | M=%d | %s | CV %.6f | asp %.3f/%.3f | clr %.6f | too-close %d",
                candidate.region_count,
                candidate.midline_count,
                cdiag.row_spec_name,
                cdiag.area_cv,
                cdiag.mean_aspect_ratio,
                cdiag.max_aspect_ratio,
                cdiag.minimum_electrode_distance,
                length(cdiag.electrodes_too_close),
            ),
        )
    end

    lines
end

diagnostics_text(result::EEGAlignedPowerResult) = join(diagnostics_lines(result), "\n")

function preview_figure(result::EEGAlignedPowerResult)
    fig = Figure(size = result.config.preview_size, backgroundcolor = :white)

    ax1 = Axis(fig[1, 1]; backgroundcolor = :white)
    plot_candidate_panel!(ax1, result; title = @sprintf("1. Global Equal-Area Power Diagram (N=%d)", result.region_count))

    ax2 = Axis(fig[1, 2]; backgroundcolor = :white)
    plot_candidate_panel!(ax2, result; show_electrodes = true, title = @sprintf("2. Diagram + Electrodes (N=%d)", result.region_count))

    ax3 = Axis(fig[2, 1]; backgroundcolor = :white)
    plot_candidate_panel!(ax3, result; show_labels = true, title = @sprintf("3. Diagram + R01-R%02d Labels", result.region_count))

    diag_gl = fig[2, 2] = GridLayout()
    Box(diag_gl[1, 1]; color = RGBf(0.98, 0.98, 0.98), strokecolor = :black, strokewidth = 1.0)
    Label(
        diag_gl[1, 1],
        join(diagnostics_lines(result), "\n");
        halign = :left,
        valign = :top,
        justification = :left,
        fontsize = 16,
        font = "monospace",
        tellwidth = false,
        tellheight = false,
        padding = (14, 14, 14, 14),
    )

    colgap!(fig.layout, 18)
    rowgap!(fig.layout, 18)
    fig
end

function candidate_comparison_figure(result::EEGAlignedPowerResult; ncols = 3, panel_size = (460, 470))
    n_candidates = length(result.candidates)
    nrows = cld(n_candidates, ncols)
    fig = Figure(size = (panel_size[1] * ncols, panel_size[2] * nrows + 60), backgroundcolor = :white)

    Label(
        fig[0, 1:ncols],
        @sprintf("EEG-aligned power-diagram candidates (N=%d)", result.region_count);
        fontsize = 22,
        font = :bold,
    )

    for (idx, candidate) in enumerate(result.candidates)
        row, col = fldmod1(idx, ncols)
        ax = Axis(fig[row, col]; backgroundcolor = :white, aspect = DataAspect())
        empty_topoplot_head!(ax, result.montage_labels)
        colors = categorical_region_colors(length(candidate.layout.regions))
        for (region_idx, region) in enumerate(candidate.layout.regions)
            poly!(ax, region.polygon; color = colors[region_idx], strokecolor = :black, strokewidth = result.config.base.stroke_width)
        end
        scatter!(
            ax,
            [p[1] for p in result.montage_positions],
            [p[2] for p in result.montage_positions];
            color = RGBAf(0, 0, 0, 0.8),
            strokecolor = :white,
            strokewidth = 0.6,
            markersize = 7,
        )
        diag = candidate.diagnostics
        is_selected = candidate === result.selected
        ax.title = @sprintf(
            "%s%d midline · %s",
            is_selected ? "★ selected · " : "",
            candidate.midline_count,
            candidate.row_spec_name,
        )
        ax.subtitle = @sprintf(
            "area CV %.4f · aspect %.2f / max %.2f · clearance %.4f",
            diag.area_cv,
            diag.mean_aspect_ratio,
            diag.max_aspect_ratio,
            diag.minimum_electrode_distance,
        )
        ax.titlesize = 17
        ax.subtitlesize = 13
        ax.titlecolor = is_selected ? RGBf(0.75, 0.1, 0.1) : :black
    end

    rowgap!(fig.layout, 10)
    colgap!(fig.layout, 10)
    fig
end

# Readable names of the row patterns, for the paper's figure.
const ROW_SPEC_PRINT_NAMES = Dict(
    "base" => "base rows",
    "base_tapered" => "tapered rows",
    "boundary_balanced" => "boundary-balanced rows",
    "cap_relief" => "cap-relief rows",
)
row_spec_print_name(name) = ROW_SPEC_PRINT_NAMES[replace(name, r"^rows\d+_" => "")]

# Print version of `candidate_comparison_figure` for the paper's supplement: laid out at
# the journal's full width (504 pt; 1 figure unit = 1 pt when saved with pt_per_unit = 1),
# Lato, 8 pt titles and 7 pt metrics, no figure title (the caption replaces it). Drawn
# like the supplement's labelled-grid and centre-bias figures (analysis repo,
# pages/hit_miss.qmd): grey regions, head circle and nose, no ears. The area CV is about
# the same for all six (0.3%), so the caption gives it once and the panels leave it out.
function candidate_comparison_print_figure(result::EEGAlignedPowerResult; ncols = 3,
                                           width = 504, panel_height = 168)
    n_candidates = length(result.candidates)
    nrows = cld(n_candidates, ncols)
    fig = with_theme(Theme(fonts = lato_fonts())) do
        fig = Figure(size = (width, panel_height * nrows), backgroundcolor = :white,
                     figure_padding = (0, 0, 2, 0))
        for (idx, candidate) in enumerate(result.candidates)
            row, col = fldmod1(idx, ncols)
            ax = Axis(fig[row, col]; backgroundcolor = :white, aspect = DataAspect())
            empty_topoplot_head!(ax, result.montage_labels; head = (; visible = false))
            for region in candidate.layout.regions
                poly!(ax, region.polygon; color = RGBf(0.95, 0.95, 0.95),
                      strokecolor = RGBf(0.6, 0.6, 0.6), strokewidth = 0.3)
            end
            scatter!(
                ax,
                [p[1] for p in result.montage_positions],
                [p[2] for p in result.montage_positions];
                color = RGBf(0.13, 0.13, 0.13),
                markersize = 2.6,
            )
            # Head outline (the regions fill the head circle) and nose.
            c, r = result.domain.center, Float32(result.domain.equivalent_radius)
            outline = [result.domain.polygon; result.domain.polygon[1:1]]
            lines!(ax, outline; color = RGBf(0.13, 0.13, 0.13), linewidth = 0.6)
            lines!(ax, [c + Point2f(-0.09f0r, 0.995f0r), c + Point2f(0, 1.09f0r),
                        c + Point2f(0.09f0r, 0.995f0r)];
                   color = RGBf(0.13, 0.13, 0.13), linewidth = 0.6)
            diag = candidate.diagnostics
            is_selected = candidate === result.selected
            ax.title = @sprintf(
                "%s%d midline cells, %s",
                is_selected ? "★ " : "",
                candidate.midline_count,
                row_spec_print_name(candidate.row_spec_name),
            )
            ax.subtitle = @sprintf(
                "aspect %.2f (max %.2f) · clearance %.3f",
                diag.mean_aspect_ratio,
                diag.max_aspect_ratio,
                diag.minimum_electrode_distance,
            )
            ax.titlesize = 8
            ax.subtitlesize = 7
            ax.titlefont = is_selected ? :bold : :regular
            ax.titlegap = 2
            ax.subtitlegap = 1
        end
        rowgap!(fig.layout, 6)
        colgap!(fig.layout, 6)
        fig
    end
    fig
end

function preview_empty_figure(result::EEGAlignedPowerResult)
    fig = Figure(size = (560, 560), backgroundcolor = :white)
    ax = Axis(fig[1, 1]; backgroundcolor = :white)
    plot_candidate_panel!(ax, result; title = @sprintf("EEG-aligned equal-area power diagram (N=%d)", result.region_count))
    fig
end

function preview_electrodes_figure(result::EEGAlignedPowerResult)
    fig = Figure(size = (560, 560), backgroundcolor = :white)
    ax = Axis(fig[1, 1]; backgroundcolor = :white)
    plot_candidate_panel!(ax, result; show_electrodes = true, title = @sprintf("EEG-aligned power diagram + electrodes (N=%d)", result.region_count))
    fig
end

function preview_labels_figure(result::EEGAlignedPowerResult)
    fig = Figure(size = (560, 560), backgroundcolor = :white)
    ax = Axis(fig[1, 1]; backgroundcolor = :white)
    plot_candidate_panel!(ax, result; show_labels = true, title = @sprintf("EEG-aligned power diagram + labels (N=%d)", result.region_count))
    fig
end

# Write a per-region diagnostics table for the selected candidate.
function candidate_region_table_text(result::EEGAlignedPowerResult)
    rows = ["label\tarea\tcompactness\taspect_ratio\tpoints"]
    append!(
        rows,
        [
            @sprintf(
                "%s\t%.6f\t%.6f\t%.6f\t%s",
                region.label,
                region.area,
                region.compactness,
                polygon_aspect_ratio(region.polygon),
                region.points,
            ) for region in result.selected.layout.regions
        ],
    )
    join(rows, "\n")
end

function write_outputs(result::EEGAlignedPowerResult)
    cfg = result.config
    output_dir = cfg.base.output_dir
    figures_dir = cfg.figures_dir
    mkpath(output_dir)
    mkpath(figures_dir)

    preview_empty_png = joinpath(figures_dir, "preview_empty.png")
    preview_electrodes_png = joinpath(figures_dir, "preview_electrodes.png")
    preview_labels_png = joinpath(figures_dir, "preview_labels.png")
    preview_suite_png = joinpath(figures_dir, "preview_suite.png")
    candidate_compare_png = joinpath(figures_dir, "candidate_comparison.png")
    candidate_compare_pdf = joinpath(figures_dir, "candidate_comparison.pdf")
    diagnostics_txt = joinpath(output_dir, "diagnostics.txt")
    regions_jl = joinpath(output_dir, "regions.jl")
    polygons_php = joinpath(output_dir, "regions.php")
    regions_tsv = joinpath(output_dir, "regions.tsv")

    save(preview_empty_png, preview_empty_figure(result))
    save(preview_electrodes_png, preview_electrodes_figure(result))
    save(preview_labels_png, preview_labels_figure(result))
    save(preview_suite_png, preview_figure(result))
    save(candidate_compare_png, candidate_comparison_figure(result))
    # Print PDF for the paper's supplement (Figure S1), 504 pt wide.
    save(candidate_compare_pdf, candidate_comparison_print_figure(result); pt_per_unit = 1)

    write(diagnostics_txt, diagnostics_text(result) * "\n")
    write(regions_jl, julia_regions_text(result.selected.layout, cfg.base) * "\n")
    write(polygons_php, php_svg_function_text(result.selected.layout, cfg.base) * "\n")
    write(regions_tsv, candidate_region_table_text(result) * "\n")

    (
        preview_empty_png = preview_empty_png,
        preview_electrodes_png = preview_electrodes_png,
        preview_labels_png = preview_labels_png,
        preview_suite_png = preview_suite_png,
        candidate_compare_png = candidate_compare_png,
        candidate_compare_pdf = candidate_compare_pdf,
        diagnostics_txt = diagnostics_txt,
        regions_jl = regions_jl,
        polygons_php = polygons_php,
        regions_tsv = regions_tsv,
    )
end

function generate_eeg_aligned_power_grid(; save_outputs = false, verbose = false, kwargs...)
    result = build_eeg_aligned_power_grid(; kwargs...)
    outputs = save_outputs ? write_outputs(result) : nothing

    if verbose
        println(diagnostics_text(result))
        !isnothing(outputs) && println("Saved data under $(result.config.base.output_dir) and figures under $(result.config.figures_dir)")
    end

    (; result, outputs)
end

function generate_task2_region_grid64_eeg_aligned(; save_outputs = false, verbose = false, kwargs...)
    generate_eeg_aligned_power_grid(; region_count = 64, save_outputs = save_outputs, verbose = verbose, kwargs...)
end

if abspath(PROGRAM_FILE) == @__FILE__
    generate_task2_region_grid64_eeg_aligned(save_outputs = true, verbose = true)
end
