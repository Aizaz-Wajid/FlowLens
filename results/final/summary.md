# Final results: B1 vs FlowLens

FlowLens learned "healthy" only from `results/exp1_ref_measurements.csv`; z cut-off 3.5. B1 uses its fixed limits.
Made by `scripts/final_eval.sh` from `python -m flowlens.evaluate` and `python -m flowlens.plots`; per-experiment files are in the subfolders.

| Experiment | Method | Captures | Top-1 accuracy (95% CI) | False alarms on healthy, exp1_test only (95% CI) | Macro-F1 | McNemar p (B1 vs FlowLens) |
|---|---|---:|---|---|---:|---|
| exp1_test | B1 | 788 | 788/788 = 100.0% [99.5%, 100.0%] | 0/788 = 0.0% [0.0%, 0.5%] | 1.000 | 1.0000 (exact; only B1 right 0, only FlowLens right 0) |
|  | FlowLens | 788 | 788/788 = 100.0% [99.5%, 100.0%] | 0/788 = 0.0% [0.0%, 0.5%] | 1.000 |  |
| exp2 | B1 | 260 | 200/260 = 76.9% [71.4%, 81.6%] | – | 0.760 | < 0.0001 (chi2; only B1 right 0, only FlowLens right 60) |
|  | FlowLens | 260 | 260/260 = 100.0% [98.5%, 100.0%] | – | 1.000 |  |
| exp3 | B1 | 97 | 96/97 = 99.0% [94.4%, 99.8%] | – | 0.790 | 1.0000 (exact; only B1 right 0, only FlowLens right 1) |
|  | FlowLens | 97 | 97/97 = 100.0% [96.2%, 100.0%] | – | 1.000 |  |
| exp4 | B1 | 65 | 46/65 = 70.8% [58.8%, 80.4%] | – | 0.595 | < 0.0001 (exact; only B1 right 0, only FlowLens right 17) |
|  | FlowLens | 65 | 63/65 = 96.9% [89.5%, 99.2%] | – | 0.960 |  |

Macro-F1 is the mean F1 over the causes that appear in the truth or in that method's answers. McNemar is exact when fewer than 25 captures differ, otherwise chi-square with continuity correction.
Captures left out of the scores (no answer file, no loss seen, clock jump) are listed in each subfolder's `evaluate.log`.
