#!/usr/bin/env bash
# clang.sh RUNS
#
# The real-program workload: clang built from the base commit and linked with
# --emit-relocs (workloads/clang/prebuilt/bin/clang). Profile it on the training
# inputs, optimize it with mainline BOLT and with --branch-hint, and measure
# the unoptimized binary and both optimized ones on the "short" and "long"
# workloads ($CLANG_WORKLOADS selects a subset). Results go to
# $RESULTS/clang.csv.
#
# CONTROL=1 adds the variant "ctl": the hinted clang with every hint prefix
# replaced by a prefix without meaning (see neutral_prefix.py).
#
# When LBR sampling is not available the script uses the shipped profile
# workloads/clang/prebuilt/clang.fdata.
set -euo pipefail
. "$(dirname "$0")/env.sh"

runs=$1
wl=$ROOT/workloads/clang; orig=$wl/prebuilt/bin/clang; dir=$WORK/clang
mkdir -p "$dir" "$RESULTS"
# Mainline BOLT built with assertions aborts on two ClangIR functions of this
# clang whose jump tables point past the function end. Leave them untouched.
skip='-skip-funcs=.*emitOpenACCClauses.*'

status=0
PERF_PERIOD=${CLANG_PERF_PERIOD:-1000003} "$ROOT/scripts/profile.sh" "$orig" "$dir/clang.fdata" \
  -strict=0 "$skip" -- "$wl/run.sh" "$orig" train || status=$?
if [ "$status" = 3 ]; then
  cp "$wl/prebuilt/clang.fdata" "$dir/clang.fdata"
elif [ "$status" != 0 ]; then
  exit "$status"
fi
"$ROOT/scripts/bolt_variants.sh" "$orig" "$dir/clang.fdata" "$dir/out" "$skip"
optimized=(base hint)
if [ -n "${CONTROL:-}" ]; then
  mkdir -p "$dir/out/ctl"
  hints=$(grep -o "inserted [0-9]*" "$dir/out/hint/bolt.log" | cut -d" " -f2)
  "$ROOT/scripts/neutral_prefix.py" "$dir/out/hint/clang" "$dir/out/ctl/clang" \
    --expect "$hints" --list "$dir/out/ctl/hinted.txt"
  optimized+=(ctl)
fi

# The optimized compilers must generate the same code as the original one.
for input in "$wl/inputs/short/small2.i" "$wl/inputs/long/InstructionSimplify.ii"; do
  lang=cpp-output; [ "${input##*.}" = ii ] && lang="c++-cpp-output -std=c++17 -fno-exceptions -fno-rtti"
  # shellcheck disable=SC2086
  "$orig" -x $lang -O2 -w -c -o "$dir/check.orig.o" "$input"
  for v in "${optimized[@]}"; do
    # shellcheck disable=SC2086
    "$dir/out/$v/clang" -x $lang -O2 -w -c -o "$dir/check.$v.o" "$input"
    cmp "$dir/check.orig.o" "$dir/check.$v.o" ||
      { echo "FAILED: optimized clang ($v) compiles $(basename "$input") differently" >&2; exit 1; }
  done
done
echo "clang: OK, the optimized compilers produce the same object files as the original"

csv=$RESULTS/clang.csv
: > "$csv"
for workload in ${CLANG_WORKLOADS:-short long}; do
  commands=("orig=$wl/run.sh $orig $workload")
  for v in "${optimized[@]}"; do
    commands+=("$v=$wl/run.sh $dir/out/$v/clang $workload")
  done
  "$ROOT/scripts/measure.py" "$csv" "clang-$workload" "$runs" "${commands[@]}"
done
"$ROOT/scripts/summarize.py" "$csv"
