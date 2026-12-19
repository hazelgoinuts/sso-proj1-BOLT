#!/usr/bin/env bash
# threshold.sh RUNS [THRESHOLD...]
#
# Compare hint thresholds on the clang "short" workload: optimize clang with
# --branch-hint-threshold=T for each T (default 50 80 95) and measure against
# plain BOLT. Run clang.sh first; this script reuses its profile and its
# "base" binary. Results go to $RESULTS/threshold.csv.
set -euo pipefail
. "$(dirname "$0")/env.sh"

runs=$1; shift
[ $# -gt 0 ] || set -- 50 80 95
wl=$ROOT/workloads/clang; orig=$wl/prebuilt/bin/clang; dir=$WORK/clang
skip='-skip-funcs=.*emitOpenACCClauses.*'

variants=("base=$wl/run.sh $dir/out/base/clang short")
for t in "$@"; do
  mkdir -p "$dir/out/t$t"
  # shellcheck disable=SC2086
  (cd "$dir/out/t$t" && "$BOLT_NEW/llvm-bolt" "$orig" -o clang -data="$dir/clang.fdata" $BOLT_OPTS \
    "$skip" --branch-hint --branch-hint-threshold="$t" > bolt.log 2>&1)
  grep -h "branch-hint:" "$dir/out/t$t/bolt.log" | sed "s/^BOLT-INFO: /threshold $t: /"
  variants+=("t$t=$wl/run.sh $dir/out/t$t/clang short")
done

csv=$RESULTS/threshold.csv
: > "$csv"
"$ROOT/scripts/measure.py" "$csv" clang-short-threshold "$runs" "${variants[@]}"
"$ROOT/scripts/summarize.py" "$csv"
