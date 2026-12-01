#!/usr/bin/env bash
# Final evaluation: B1 vs FlowLens on every experiment, with the frozen
# healthy reference results/exp1_ref_measurements.csv.
#
# Usage (from anywhere; paths are relative to the repo root):
#   scripts/final_eval.sh                  # results/<exp>_measurements.csv -> results/final/<exp>/
#   scripts/final_eval.sh --dry-run [CSV]  # pilot check -> results/final/dry_run/pilot/
#                                          # (CSV defaults to data/pilot/measurements.csv)
#
# Experiments: exp1_test exp2 exp3 exp4; any whose CSV is missing is skipped.
# Each output folder gets evaluate's eval_*.csv, plots' PNGs and *_scores.csv,
# and the console output of both (evaluate.log, plots.log).
# Then summary.md is written to the top folder (scripts/final_summary.py).
# Set PYTHON to use a different interpreter (default: python).
set -euo pipefail
cd "$(dirname "$0")/.."

PY=${PYTHON:-python}
REF=results/exp1_ref_measurements.csv
EXPERIMENTS=(exp1_test exp2 exp3 exp4)

[[ -f $REF ]] || { echo "error: healthy reference $REF not found" >&2; exit 1; }

run_one() {   # run_one <name> <measurements.csv> <out dir>
    local name=$1 csv=$2 out=$3
    echo "== $name: $csv -> $out/"
    mkdir -p "$out"
    "$PY" -m flowlens.evaluate "$csv" --reference "$REF" --out "$out" | tee "$out/evaluate.log"
    "$PY" -m flowlens.plots "$csv" --reference "$REF" --out "$out" > "$out/plots.log"
    echo
}

if [[ ${1:-} == --dry-run ]]; then
    csv=${2:-data/pilot/measurements.csv}
    [[ -f $csv ]] || { echo "error: $csv not found (run: python -m flowlens.run data/pilot)" >&2; exit 1; }
    top=results/final/dry_run
    run_one pilot "$csv" "$top/pilot"
    "$PY" scripts/final_summary.py "$top" pilot --fa-exp pilot --reference "$REF" \
        --title "Dry run on the pilot set (NOT a test result)" \
        --note "Checks that scripts/final_eval.sh works, using \`$csv\`." \
        --note "The pilot set was used to tune FlowLens, and it was recorded with the old lab (netem on the server), so these numbers are not final results. The pilot stands in for exp1_test here, so its false-alarm rate is shown."
    exit 0
fi

found=()
for exp in "${EXPERIMENTS[@]}"; do
    csv=results/${exp}_measurements.csv
    if [[ -f $csv ]]; then
        run_one "$exp" "$csv" "results/final/$exp"
        found+=("$exp")
    else
        echo "-- $exp: $csv not found, skipped"
    fi
done

if (( ${#found[@]} == 0 )); then
    echo "error: no results/<exp>_measurements.csv found for: ${EXPERIMENTS[*]}" >&2
    exit 1
fi
"$PY" scripts/final_summary.py results/final "${found[@]}" --reference "$REF"
