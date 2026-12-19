#!/usr/bin/env bash
# repeat.sh SHAPE ROUNDS RUNS N [N...]
#
# Run the synth.sh experiment ROUNDS times and print the change in cycles of
# every round. Each round records a new profile and builds new BOLT outputs,
# so the code of the two variants lands at slightly different addresses each
# time. A change that keeps its sign over the rounds comes from the hints; a
# change that flips sign comes from code placement.
#
# With CONTROL=1 every round also measures the control variant "ctl" (see
# synth.sh), and the script prints three tables: hint against base, ctl
# against base (the effect of the added bytes) and hint against ctl (the
# effect of the hints at an identical code layout).
#
# The measurements of all rounds go to $RESULTS/synth_SHAPE_repeat.csv, with
# the workload named "SHAPE-N/roundR".
#
# Needs LBR sampling: with the prebuilt profile every round builds the same
# binaries.
set -euo pipefail
. "$(dirname "$0")/env.sh"

shape=$1; rounds=$2; runs=$3; shift 3
out=$RESULTS/synth_${shape}_repeat.csv
mkdir -p "$RESULTS"
: > "$out"
for r in $(seq "$rounds"); do
  TAG=round$r "$ROOT/scripts/synth.sh" "$shape" "$runs" "$@" > /dev/null
  sed "s|^\([^,]*\),|\1/round$r,|" "$RESULTS/synth_${shape}_round$r.csv" >> "$out"
  rm "$RESULTS/synth_${shape}_round$r.csv"
done

python3 - "$out" "$rounds" <<'EOF'
import csv, statistics as st, sys
from collections import defaultdict

cycles = defaultdict(list)  # (size, round, variant) -> values
sizes, variants = [], []
for workload, variant, _run, event, value in csv.reader(open(sys.argv[1])):
    if event != "cycles":
        continue
    name, rnd = workload.split("/round")
    size = name.rsplit("-", 1)[1]
    cycles[(size, int(rnd), variant)].append(float(value))
    if size not in sizes:
        sizes.append(size)
    if variant not in variants:
        variants.append(variant)
rounds = int(sys.argv[2])
pairs = [("hint", "base")] + ([("ctl", "base"), ("hint", "ctl")] if "ctl" in variants else [])
for new, old in pairs:
    print(f"\nchange in cycles, {new} against {old}\n")
    print("| N | " + " | ".join(f"round {r}" for r in range(1, rounds + 1)) + " | mean | noise within a round |")
    print("| ---: |" + " ---: |" * (rounds + 2))
    for size in sizes:
        changes, noise = [], 0.0
        for r in range(1, rounds + 1):
            a, b = cycles[(size, r, old)], cycles[(size, r, new)]
            changes.append(100 * (st.mean(b) / st.mean(a) - 1))
            noise = max([noise] + [100 * st.stdev(v) / st.mean(v) for v in (a, b) if len(v) > 1])
        print(f"| {size} | " + " | ".join(f"{c:+.2f}%" for c in changes) +
              f" | {st.mean(changes):+.2f}% | ±{noise:.2f}% |")
EOF
