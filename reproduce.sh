#!/usr/bin/env bash
# reproduce.sh [quick|full]
#
# One command that tests the patch and reruns the experiments.
#
#   quick (default, about 5 minutes)
#     1. regression test of --branch-hint (bolt/test/X86/branch-hint.s)
#     2. synthetic workload at three sizes, 3 runs each
#     3. clang workload "short", 3 runs
#   full (about 40 minutes): every experiment of docs/design.md, 7 runs each:
#     all sizes of the three synthetic shapes, both clang workloads, the
#     threshold comparison and the mismatched-profile case.
#
# Every step also checks that the patched llvm-bolt without --branch-hint
# writes the same output file as mainline llvm-bolt, and that optimized
# binaries print the same result as the original.
#
# Measurements go to results/*.csv and a summary to results/SUMMARY.md.
# Hardware counters need `docker run --privileged`; without them the scripts
# record wall-clock time only. A fresh profile needs LBR sampling; without it
# the scripts use the binaries and profiles shipped in workloads/*/prebuilt.
set -euo pipefail
cd "$(dirname "$0")"
. scripts/env.sh
mode=${1:-quick}
logs=$WORK/logs
mkdir -p "$logs" "$RESULTS"

echo "== CPU: $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2-)"
echo "== llvm-bolt (patched): $("$BOLT_NEW/llvm-bolt" --version | grep -m1 "BOLT revision")"

echo "== 1. regression test"
TEST_CC=$ROOT/workloads/clang/prebuilt/bin/clang scripts/run_lit_test.py patch/branch-hint.s

case $mode in
  quick)
    echo "== 2. synthetic workload (quick)"
    scripts/synth.sh loop 3 1000 4000 16000 > "$logs/synth_loop.log" 2>&1 || { cat "$logs/synth_loop.log"; exit 1; }
    grep -E "branch-hint:|OK," "$logs/synth_loop.log"
    echo "== 3. clang workload (quick)"
    CLANG_WORKLOADS=short scripts/clang.sh 3 > "$logs/clang.log" 2>&1 || { cat "$logs/clang.log"; exit 1; }
    grep -E "branch-hint:|OK," "$logs/clang.log" ;;
  full)
    echo "== 2. synthetic workload (full)"
    for shape in loop tail mix; do
      scripts/synth.sh "$shape" 7 250 500 1000 2000 4000 8000 16000 32000 64000 \
        > "$logs/synth_$shape.log" 2>&1 || { cat "$logs/synth_$shape.log"; exit 1; }
      grep -E "branch-hint:|OK," "$logs/synth_$shape.log"
    done
    echo "== 3. clang workload (full)"
    scripts/clang.sh 7 > "$logs/clang.log" 2>&1 || { cat "$logs/clang.log"; exit 1; }
    grep -E "branch-hint:|OK," "$logs/clang.log"
    echo "== 4. hint thresholds on clang"
    scripts/threshold.sh 7 50 80 95 > "$logs/threshold.log" 2>&1 || { cat "$logs/threshold.log"; exit 1; }
    grep "branch-hint:" "$logs/threshold.log"
    echo "== 5. profile that does not match the run"
    MEASURE_LEN=1 TAG=mismatch scripts/synth.sh loop 7 1000 16000 \
      > "$logs/mismatch.log" 2>&1 || { cat "$logs/mismatch.log"; exit 1; }
    grep -E "branch-hint:|OK," "$logs/mismatch.log" ;;
  *)
    echo "usage: reproduce.sh [quick|full]" >&2; exit 2 ;;
esac

events=seconds,cycles,instructions,branch-misses,misp_cond_taken,misp_cond_ntaken
scripts/summarize.py --events "$events" "$RESULTS"/*.csv > "$RESULTS/SUMMARY.md"
cat "$RESULTS/SUMMARY.md"
echo
echo "== done: tables in $RESULTS/SUMMARY.md, raw data in $RESULTS/*.csv"
