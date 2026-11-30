#!/bin/bash
# Record many healthy captures (no fault): the healthy reference set and
# Experiment 1.
#
# Usage:  sudo ./run_healthy.sh <set> <count> [size] [prefix]
#   sudo ./run_healthy.sh exp1_ref 200            -> data/exp1_ref/h0001 ... h0200
#   sudo ./run_healthy.sh exp1 200 small d2_      -> data/exp1/d2_0001 ... (day 2)

SET=$1; N=$2; SIZE=${3:-small}; PREFIX=${4:-h}
LAB="$(cd "$(dirname "$0")" && pwd)"
for i in $(seq 1 "$N"); do
  "$LAB/run_one.sh" "$SET" "$(printf "%s%04d" "$PREFIX" "$i")" healthy none "$SIZE"
done
echo "Healthy batch '$SET' done."
