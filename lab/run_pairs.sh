#!/bin/bash
# Experiment 3: captures with TWO problems at once.
# Every pair of problems is recorded twice: once with the first at high and the
# second at low severity, and once the other way round.  The high-severity
# problem is written first in the answer file: it is the main cause.
# Runs with loss use the large (5 MB) download, so packets are actually lost.
#
# Usage:  sudo ./run_pairs.sh <set> <repeats>
#   sudo ./run_pairs.sh exp3 10    -> 6 pairs x 2 x 10 = 120 captures, shuffled

SET=$1; N=$2
LAB="$(cd "$(dirname "$0")" && pwd)"
PAIRS=("dns delay" "dns server" "dns loss" "delay server" "delay loss" "server loss")

JOBS=()
for i in $(seq 1 "$N"); do
  for pair in "${PAIRS[@]}"; do
    read -r A B <<< "$pair"
    JOBS+=("$A+$B high+low")      # A is the main cause
    JOBS+=("$B+$A high+low")      # B is the main cause
  done
done

i=0
printf '%s\n' "${JOBS[@]}" | shuf | while read -r PROB SEV; do
  i=$((i+1))
  NAME=$(printf "pair%04d" "$i")
  SIZE=small
  [[ $PROB == *loss* ]] && SIZE=large
  "$LAB/run_one.sh" "$SET" "$NAME" "$PROB" "$SEV" "$SIZE"
done
echo "Pair batch '$SET' done."
