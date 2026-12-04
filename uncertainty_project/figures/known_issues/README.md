# Known issues

## MMN difference-wave SE (`MMN_1_se_formula.png`)

The MMN stimuli show a difference wave (deviant − standard). Its standard error
was computed as `se1 - se2`. The correct SE for independent trials is
`sqrt(se1² + se2²)`. The correct SE is about 2.4–3.5× larger and has a
somewhat different spatial pattern. The figure compares both for MMN subject 1.

**Fixed in the code on 2026-11-30** (`working/stimuli_data.jl`). The cached data in
`data/erp_estimates_avgref/` and the figures and reports in this repo now use the
correct SE.

**Do not use these corrected MMN results to analyse the current survey.**
Participants saw MMN stimuli made with `se1 - se2`, and the survey's region
scores were computed from them. For that study, use the stimuli, scores and
results stored in the survey. Mention the issue in the paper's methods.

Generator: `working/debug/illustrations/illustrate_mmn_se_formula.jl`. It also
prints both SE ranges for the 10 MMN survey subjects.
