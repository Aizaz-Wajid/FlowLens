"""Collect the final results of every experiment into one summary.md table.

Usage (from ~/flowlens; normally called by scripts/final_eval.sh):
    python scripts/final_summary.py results/final exp1_test exp2 exp3 exp4
    python scripts/final_summary.py results/final/dry_run pilot --fa-exp pilot --title "..."

Reads <dir>/<exp>/eval_summary.csv, eval_per_cause.csv and eval_mcnemar.csv
(written by `python -m flowlens.evaluate`) and writes <dir>/summary.md.

Per experiment and method:
  - top-1 accuracy with its 95% Wilson CI,
  - false-alarm rate on healthy captures with its 95% Wilson CI, only for the
    false-alarm experiment (--fa-exp, default exp1_test),
  - macro-F1: the mean F1 over the causes that appear in the truth or in that
    method's answers, recomputed from TP/FP/FN (not from the rounded F1),
  - McNemar p for B1 vs FlowLens, recomputed from the disagreement counts
    (the CSV rounds p to 3 decimals).
"""
import argparse
import csv
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from flowlens.evaluate import mcnemar  # noqa: E402

METHODS = ["B1", "FlowLens"]


def read_csv(path):
    with open(path, newline="") as f:
        return list(csv.DictReader(f))


def macro_f1(per_cause, method):
    f1s = []
    for r in per_cause:
        if r["method"] != method:
            continue
        tp, fp, fn = int(r["tp"]), int(r["fp"]), int(r["fn"])
        if tp + fp + fn == 0:          # cause neither in the truth nor in the answers
            continue
        f1s.append(2 * tp / (2 * tp + fp + fn))
    return sum(f1s) / len(f1s) if f1s else float("nan")


def pct(x):
    return f"{100 * float(x):.1f}%"


def fmt_p(p):
    return "< 0.0001" if p < 0.0001 else f"{p:.4f}"


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dir", help="folder holding one subfolder per experiment")
    ap.add_argument("experiments", nargs="+")
    ap.add_argument("--fa-exp", default="exp1_test",
                    help="experiment whose false-alarm rate is reported (default exp1_test)")
    ap.add_argument("--reference", default="results/exp1_ref_measurements.csv")
    ap.add_argument("--title", default="Final results: B1 vs FlowLens")
    ap.add_argument("--note", action="append", default=[],
                    help="extra line under the title (repeatable)")
    a = ap.parse_args(argv)

    lines = [f"# {a.title}", ""]
    lines += [n for n in a.note] + ([""] if a.note else [])
    lines += [
        f"FlowLens learned \"healthy\" only from `{a.reference}`; z cut-off 3.5. "
        "B1 uses its fixed limits.",
        "Made by `scripts/final_eval.sh` from `python -m flowlens.evaluate` and "
        "`python -m flowlens.plots`; per-experiment files are in the subfolders.",
        "",
        "| Experiment | Method | Captures | Top-1 accuracy (95% CI) "
        f"| False alarms on healthy, {a.fa_exp} only (95% CI) | Macro-F1 "
        "| McNemar p (B1 vs FlowLens) |",
        "|---|---|---:|---|---|---:|---|",
    ]
    for exp in a.experiments:
        d = os.path.join(a.dir, exp)
        summary = {r["method"]: r for r in read_csv(os.path.join(d, "eval_summary.csv"))}
        per_cause = read_csv(os.path.join(d, "eval_per_cause.csv"))
        mc = read_csv(os.path.join(d, "eval_mcnemar.csv"))[0]
        test, _, p = mcnemar(int(mc["only_b1_right"]), int(mc["only_flowlens_right"]))
        p_text = (f"{fmt_p(p)} ({test}; only B1 right {mc['only_b1_right']}, "
                  f"only FlowLens right {mc['only_flowlens_right']})")
        for i, m in enumerate(METHODS):
            s = summary[m]
            acc = (f"{s['top1_correct']}/{s['captures']} = {pct(s['top1_accuracy'])} "
                   f"[{pct(s['top1_ci_low'])}, {pct(s['top1_ci_high'])}]")
            if exp == a.fa_exp and int(s["healthy"]):
                fa = (f"{s['false_alarms']}/{s['healthy']} = {pct(s['false_alarm_rate'])} "
                      f"[{pct(s['fa_ci_low'])}, {pct(s['fa_ci_high'])}]")
            elif exp == a.fa_exp:
                fa = "no healthy captures"
            else:
                fa = "–"
            lines.append(f"| {exp if i == 0 else ''} | {m} | {s['captures']} | {acc} | {fa} "
                         f"| {macro_f1(per_cause, m):.3f} | {p_text if i == 0 else ''} |")
    lines += [
        "",
        "Macro-F1 is the mean F1 over the causes that appear in the truth or in that "
        "method's answers. McNemar is exact when fewer than 25 captures differ, "
        "otherwise chi-square with continuity correction.",
        "Captures left out of the scores (no answer file, no loss seen, clock jump) "
        "are listed in each subfolder's `evaluate.log`.",
        "",
    ]
    out = os.path.join(a.dir, "summary.md")
    with open(out, "w") as f:
        f.write("\n".join(lines))
    print(f"Saved {out}")


if __name__ == "__main__":
    main()
