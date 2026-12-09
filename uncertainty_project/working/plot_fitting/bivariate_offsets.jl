# Offset between legend labels and map colours on the voltage axis of the bivariate
# stimuli as participants saw them (before the 9 Dec 2026 fix, cedfa9e), for the 30
# stimuli of task_configs_30_balanced. Gives the numbers of the paper's Limitations
# paragraph "Bivariate color range" (median 0.3 columns, maximum 0.6, 0 uV outside the
# column labelled 0.0 in 7 stimuli).
#
# Legend: UnfoldMakie._topo_range_from_values (diverging: +-max(|q01|,|q99|)), 5 columns.
# Colours (old): 0.5-99.5% quantiles of the electrode voltages, 5 columns.
#
# Run from the repository root:
#   julia --project=uncertainty_project uncertainty_project/working/plot_fitting/bivariate_offsets.jl
using Statistics, Printf
include(joinpath(@__DIR__, "..", "region_detection", "rereferencing.jl"))

legend_range(v) = any(<(0), v) ? (m = max(abs(quantile(v, .01)), abs(quantile(v, .99))); (-m, m)) :
                                 (minimum(v), maximum(v))
rows = []
for cfg in task_configs_30_balanced, subj in cfg.subjects
    d = load_erp_subject_avgref_or_nothing(cfg.task; subject = subj, timepoint = cfg.timepoint,
                                          condition = cfg.condition)
    isnothing(d) && (println("missing ", cfg.task, " ", subj); continue)
    v = avgref_signal(d); se = Float64.(d.se)
    llo, lhi = legend_range(v)
    clo, chi = quantile(v, [0.005, 0.995])
    lw, cw = (lhi - llo) / 5, (chi - clo) / 5          # column widths (legend, colours)
    shift = (clo + chi) / 2 - (llo + lhi) / 2           # centre of colours minus centre of legend
    mid = (clo + 2cw, clo + 3cw)                        # voltages in the column labelled with the middle tick
    # SE axis of the corners design: labels min..max, colours 0.5-99.5%
    se_lo_l, se_hi_l = extrema(se); se_lo_c, se_hi_c = quantile(se, [0.005, 0.995])
    push!(rows, (; task = cfg.task, subj, n = length(v), vmin = minimum(v), vmax = maximum(v),
                 llo, lhi, clo, chi, shift, shift_cols = shift / lw, span_ratio = (chi - clo) / (lhi - llo),
                 mid_lo = mid[1], mid_hi = mid[2],
                 se_shift_rows = ((se_lo_c + se_hi_c) / 2 - (se_lo_l + se_hi_l) / 2) / ((se_hi_l - se_lo_l) / 5)))
end

@printf("%-5s %3s %3s | %6s %6s | legend %6s %6s | colours %6s %6s | shift µV  cols | span | middle column | SE shift rows\n",
        "task", "sub", "n", "vmin", "vmax", "lo", "hi", "lo", "hi")
for r in rows
    @printf("%-5s %3d %3d | %6.2f %6.2f | %13.2f %6.2f | %14.2f %6.2f | %+6.2f %+5.2f | %.2f | %+5.2f..%+5.2f | %+5.2f\n",
            r.task, r.subj, r.n, r.vmin, r.vmax, r.llo, r.lhi, r.clo, r.chi, r.shift, r.shift_cols,
            r.span_ratio, r.mid_lo, r.mid_hi, r.se_shift_rows)
end
a = abs.([r.shift_cols for r in rows]); s = [r.span_ratio for r in rows]
@printf("\n|shift| in columns: median %.2f, max %.2f, mean %.2f; >0.25: %d of %d; >0.5: %d\n",
        median(a), maximum(a), mean(a), count(>(0.25), a), length(a), count(>(0.5), a))
@printf("span ratio (colour span / legend span): median %.2f, min %.2f, max %.2f\n", median(s), minimum(s), maximum(s))
for t in ("MMN", "N170", "P3")
    at = [abs(r.shift_cols) for r in rows if r.task == t]
    @printf("%-5s |shift| cols: median %.2f, max %.2f\n", t, median(at), maximum(at))
end
@printf("0 µV outside the column labelled 0.0: %d of %d\n",
        count(r -> !(r.mid_lo <= 0 <= r.mid_hi), rows), length(rows))
