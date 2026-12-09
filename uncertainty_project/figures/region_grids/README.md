# Region grid figures

Preview figures of the 64-region grid used in the survey (Task 2). Participants
click these regions on the topoplot. The region files themselves (`regions.jl`,
`.tsv`, `.php`, `diagnostics.txt`) are in
`uncertainty_project/data/regions/task2_topo_regions_64_eeg_aligned_pipeline28/`.

The grid is an equal-area power diagram, aligned to the 28-electrode montage of
the pipeline example case (N170, subject 26). It is mirror-symmetric, has a row
of cells along the midline, and keeps electrodes away from cell borders.

| File | Shows |
|---|---|
| `candidate_comparison.png` | The six tested layouts (8 or 10 midline cells × three row patterns) with their quality metrics. The selected one is marked ★. |
| `preview_empty.png` | The selected grid. |
| `preview_electrodes.png` | The selected grid with electrodes. |
| `preview_labels.png` | The selected grid with region labels R01–R64. |
| `preview_suite.png` | The three previews side by side. |

## Regenerating

Generator: `uncertainty_project/working/grid/eeg_aligned_power_grid.jl`. From the
repo root (about 1.5 minutes):

```
julia --project=uncertainty_project uncertainty_project/working/grid/eeg_aligned_power_grid.jl
```

This run overwrites the figures here and the region files in `data/regions/`. It
reproduces them byte for byte. The README in `working/grid/` explains the grid code.
