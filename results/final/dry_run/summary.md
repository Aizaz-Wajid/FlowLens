# Dry run on the pilot set (NOT a test result)

Checks that scripts/final_eval.sh works, using `data/pilot/measurements.csv`.
The pilot set was used to tune FlowLens, and it was recorded with the old lab (netem on the server), so these numbers are not final results. The pilot stands in for exp1_test here, so its false-alarm rate is shown.

FlowLens learned "healthy" only from `results/exp1_ref_measurements.csv`; z cut-off 3.5. B1 uses its fixed limits.
Made by `scripts/final_eval.sh` from `python -m flowlens.evaluate` and `python -m flowlens.plots`; per-experiment files are in the subfolders.

| Experiment | Method | Captures | Top-1 accuracy (95% CI) | False alarms on healthy, pilot only (95% CI) | Macro-F1 | McNemar p (B1 vs FlowLens) |
|---|---|---:|---|---|---:|---|
| pilot | B1 | 79 | 64/79 = 81.0% [71.0%, 88.1%] | 0/20 = 0.0% [0.0%, 16.1%] | 0.825 | < 0.0001 (exact; only B1 right 0, only FlowLens right 15) |
|  | FlowLens | 79 | 79/79 = 100.0% [95.4%, 100.0%] | 0/20 = 0.0% [0.0%, 16.1%] | 1.000 |  |

Macro-F1 is the mean F1 over the causes that appear in the truth or in that method's answers. McNemar is exact when fewer than 25 captures differ, otherwise chi-square with continuity correction.
Captures left out of the scores (no answer file, no loss seen, clock jump) are listed in each subfolder's `evaluate.log`.
