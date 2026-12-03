#!/bin/bash
# Experiment 4 (repeat visits): the client makes NO DNS lookup (cached DNS),
# so FlowLens must answer "not enough evidence" for DNS instead of "fast",
# and still find the other problem.  Large (5 MB) downloads.
#
# Usage:  sudo ./run_cached.sh <set> <repeats>
#   sudo ./run_cached.sh exp4 5    -> 5 x (healthy, delay, server, loss at med) = 20 captures

SET=$1; N=$2
LAB="$(cd "$(dirname "$0")" && pwd)"
i=0
for r in $(seq 1 "$N"); do
  for job in "healthy none" "delay med" "server med" "loss med"; do
    read -r PROB SEV <<< "$job"
    i=$((i+1))
    "$LAB/run_one.sh" "$SET" "$(printf "cached%04d" "$i")" "$PROB" "$SEV" large cached
  done
done
echo "Cached-DNS batch '$SET' done."
