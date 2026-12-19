#!/usr/bin/env bash
# lbr_hinted.sh [WORKLOAD...]
#
# How many of clang's mispredicted taken conditional branches happen at hinted
# jumps, and how many of those do the hints remove? Run `CONTROL=1 clang.sh`
# first. For each workload (default: short long) the script samples the last
# branch records of the control clang and of the hinted clang and counts the
# taken conditional branches, with and without misprediction, in total and at
# the hinted jumps (see lbr_hinted.py). The two binaries have the same code
# addresses, so the counts can be compared jump for jump.
#
# The share of mispredictions at hinted jumps in the control binary is an upper
# bound of what hints at these jumps can remove.
#
# Results go to $RESULTS/lbr_hinted.csv, and the counts of every jump to
# $RESULTS/lbr_hinted_WORKLOAD_VARIANT.csv. Needs LBR sampling, system-wide
# perf (root or --privileged) and `setarch -R`.
set -euo pipefail
. "$(dirname "$0")/env.sh"

[ $# -gt 0 ] || set -- short long
wl=$ROOT/workloads/clang; dir=$WORK/clang
period=${LBR_PERIOD:-100003}
csv=$RESULTS/lbr_hinted.csv
mkdir -p "$RESULTS"
echo "workload,variant,taken,mispredicted,hinted_taken,hinted_mispredicted" > "$csv"
data=$(mktemp -t perf.XXXXXX.data)
trap 'rm -f "$data" "$data.old"' EXIT

for workload in "$@"; do
  for v in ctl hint; do
    # Count branches per CPU, not per process: see lbr_hinted.py.
    perf record -q -a -C "$CPU" -e branches:u -c "$period" -j any,save_type,u -o "$data" -- \
      taskset -c "$CPU" setarch -R "$wl/run.sh" "$dir/out/$v/clang" "$workload" > /dev/null
    echo "$workload,$v,$("$ROOT/scripts/lbr_hinted.py" "$dir/out/$v/clang" "$dir/out/ctl/hinted.txt" \
      "$data" "$RESULTS/lbr_hinted_${workload}_$v.csv")" >> "$csv"
  done
done

python3 - "$csv" <<'EOF'
import csv, sys
print("| workload | variant | taken records | mispredicted | at hinted jumps | of those mispredicted | share of all mispredictions |")
print("| --- | --- | ---: | ---: | ---: | ---: | ---: |")
for row in csv.DictReader(open(sys.argv[1])):
    taken, misp = int(row["taken"]), int(row["mispredicted"])
    h_taken, h_misp = int(row["hinted_taken"]), int(row["hinted_mispredicted"])
    print(f"| {row['workload']} | {row['variant']} | {taken} | {misp} ({100 * misp / taken:.2f}%) | "
          f"{h_taken} ({100 * h_taken / taken:.1f}%) | {h_misp} ({100 * h_misp / max(h_taken, 1):.2f}%) | "
          f"{100 * h_misp / max(misp, 1):.2f}% |")
EOF
