#!/usr/bin/env python3
"""Sensitivity check for the clock-jump rule.

After a restart of the test PC on 3 Dec, the packet timestamps of every long
capture ran about 4% longer than curl's own timer (ratio 1.040, see
timing_ratio below), while captures made before the restart agree to 0.1%.
The clock-jump rule (packets more than 50 ms longer than curl) therefore
left out most captures longer than about 1.25 s.  A uniform 4% stretch does
not change either method's decision, so this script scores the same captures
again, leaving out only captures with an impossible negative time (the clock
was stepped back during the capture).

Usage (from the repository folder):
    python scripts/clock_sensitivity.py exp3 exp4
Output: results/final/sensitivity/<exp>/ (same files as flowlens.evaluate)
        and the packet/curl timing ratio of every experiment.
"""
import csv
import os
import statistics
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import flowlens.evaluate as ev                                  # noqa: E402

TIMES = ["dns_s", "rtt_s", "setup_s", "ttfb_s", "retx_time_s", "transfer_s", "total_s"]
REF = "results/exp1_ref_measurements.csv"


def negative_time(row):
    """True if any measured interval is negative: the clock went backwards."""
    for c in TIMES:
        try:
            if float(row.get(c)) < 0:
                return True
        except (TypeError, ValueError):
            pass
    return False


def timing_ratio(path):
    """Median packet total / curl total over captures longer than 0.2 s."""
    best = {}
    with open(path, newline="") as f:
        for r in csv.DictReader(f):
            b = float(r["bytes"] or 0)
            if r["capture_id"] not in best or b > best[r["capture_id"]][0]:
                best[r["capture_id"]] = (b, r)
    ratios = []
    for _, r in best.values():
        try:
            pkt, curl = float(r["total_s"]), float(r["curl_total_s"])
        except (TypeError, ValueError, KeyError):
            continue
        if 0.2 < curl < 59 and pkt > 0:
            ratios.append(pkt / curl)
    return (statistics.median(ratios), len(ratios)) if ratios else (None, 0)


def main(exps):
    for e in exps:
        path = f"results/{e}_measurements.csv"
        ratio, n = timing_ratio(path)
        print(f"\n######## {e}: packet/curl timing ratio "
              + (f"{ratio:.3f} (median of {n} captures > 0.2 s)" if ratio else "n/a"))
        ev.clock_jump = negative_time            # only corrupt captures are left out
        ev.main([path, "--out", f"results/final/sensitivity/{e}", "--reference", REF])


if __name__ == "__main__":
    main(sys.argv[1:] or ["exp1_test", "exp2", "exp3", "exp4"])
