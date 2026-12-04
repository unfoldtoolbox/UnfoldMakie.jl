# SE of the MMN difference wave (see the comment in stimuli_data.jl).
# The MMN survey stimuli were generated with se1 - se2; the code now uses the
# correct SE for independent trials, sqrt(se1^2 + se2^2) (fixed 2026-11-30).
# This script prints both for the 10 MMN survey subjects and plots them side
# by side for subject 1.
#
# Run from the repo root:
#   julia --project=uncertainty_project uncertainty_project/working/debug/illustrations/illustrate_mmn_se_formula.jl
# Writes uncertainty_project/figures/known_issues/MMN_1_se_formula.png

using CairoMakie, UnfoldMakie, TopoPlots, Statistics, Printf

const W = joinpath(@__DIR__, "..", "..")
include(joinpath(W, "region_detection", "rereferencing.jl"))
redirect_stdout(devnull) do
    include(joinpath(W, "plot_fitting", "individual_uncert.jl"))   # load_erp, plot_bivariate_corner!
end

const MMN_TIMEPOINT = 96
const MMN_SURVEY_SUBJECTS = [1, 2, 11, 15, 16, 19, 20, 26, 29, 30]

# Both SE versions of the deviant - standard difference wave for one subject.
function mmn_se_versions(subject; timepoint = MMN_TIMEPOINT)
    erp = load_erp(subject, "MMN")
    se1 = erp["binerror"][1:end-7, timepoint, 1]
    se2 = erp["binerror"][1:end-7, timepoint, 2]
    (; se1, se2, old = se1 .- se2, new = sqrt.(se1 .^ 2 .+ se2 .^ 2))
end

println("subj | SE cond1   | SE cond2   | OLD se1-se2      | NEW sqrt   | new/|old| median")
for subject in MMN_SURVEY_SUBJECTS
    v = mmn_se_versions(subject)
    @printf("%4d | %.2f–%.2f | %.2f–%.2f | %5.2f–%5.2f (%2d<0) | %.2f–%.2f | %.1fx\n", subject,
        extrema(v.se1)..., extrema(v.se2)..., extrema(v.old)..., count(<(0), v.old),
        extrema(v.new)..., median(v.new ./ abs.(v.old)))
end

subject = 1
v = mmn_se_versions(subject)
d = load_erp_subject_avgref("MMN"; subject, timepoint = MMN_TIMEPOINT, condition = 3)
est = avgref_signal(d)
labels = d.labels
# The cached avgref table must already hold the corrected SE.
@assert isapprox(Float64.(d.se), v.new; atol = 1e-6) "Cached MMN SE is not sqrt(se1^2 + se2^2); regenerate data/erp_estimates_avgref."

f = Figure(size = (1400, 900), backgroundcolor = :white)
Label(f[0, 1:2], "MMN subject $subject (survey stimulus): SE of the difference wave"; fontsize = 22, font = :bold)
for (col, se, title) in ((1, v.old, "OLD (used in survey): se1 - se2"), (2, v.new, "NEW: sqrt(se1² + se2²)"))
    plot_topoplot!(f[1, col], se; labels,
        visual = (; colormap = :viridis, colorrange_mode = :sequential),
        axis = (; title, titlesize = 18, xlabel = ""),
        colorbar = (; label = "SE [µV]"))
    plot_bivariate_corner!(f[2, col], est, se; labels, uncert_label = "SE")
end

path = joinpath("uncertainty_project", "figures", "known_issues", "MMN_$(subject)_se_formula.png")
mkpath(dirname(path))
save(path, f)
println("saved ", path)
