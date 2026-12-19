#!/usr/bin/env bash
# synth.sh SHAPE RUNS N [N...]
#
# For each N: generate the synthetic workload with N handlers of the given
# shape (loop, tail or mix), profile it, optimize it with mainline BOLT and
# with --branch-hint, and measure both. Results go to
# $RESULTS/synth_SHAPE.csv, one workload "SHAPE-N" per size.
#
# The profile comes from a training run with record length 12 and 16 million
# handler calls. The measured run makes 40 million calls with record length
# $MEASURE_LEN (default 8). MEASURE_LEN=1 makes every loop exit at once, so the
# hinted back edges are never taken: the case of a profile that does not match
# the run. Set TAG to keep such a run in its own file, synth_SHAPE_TAG.csv.
# MEASURE_LEN may list several lengths, e.g. "1 2 4 8"; the binaries are then
# built once and measured with each length as workload "SHAPE-N/lenL".
#
# CONTROL=1 adds the variant "ctl": the hinted binary with every hint prefix
# replaced by a prefix without meaning (see neutral_prefix.py). It has the code
# layout of "hint" and the prediction behavior of a binary without hints.
#
# When LBR sampling is not available the script uses the binary and profile
# shipped in workloads/synth/prebuilt.
set -euo pipefail
. "$(dirname "$0")/env.sh"
# Sample densely: with many handlers each of them is seen only rarely, and a
# branch with few samples gets no hint.
export PERF_PERIOD=${SYNTH_PERF_PERIOD:-10007}

shape=$1; runs=$2; shift 2
dir=$WORK/synth; pre=$ROOT/workloads/synth/prebuilt
# The compiler is the clang of the clang workload, built from the base commit.
cc=${CC:-$ROOT/workloads/clang/prebuilt/bin/clang}
mkdir -p "$dir" "$RESULTS"
len=${MEASURE_LEN:-8}
csv=$RESULTS/synth_$shape${TAG:+_$TAG}.csv
: > "$csv"

for n in "$@"; do
  name=synth_${shape}_$n
  bin=$dir/$name
  python3 "$ROOT/workloads/synth/gen.py" "$n" --shape "$shape" > "$bin.c"
  "$cc" -O2 -o "$bin" "$bin.c" -Wl,--emit-relocs
  status=0
  "$ROOT/scripts/profile.sh" "$bin" "$bin.fdata" -- "$bin" 16000000 12 || status=$?
  if [ "$status" = 3 ]; then
    cp "$pre/$name" "$bin"; cp "$pre/$name.fdata" "$bin.fdata"
  elif [ "$status" != 0 ]; then
    exit "$status"
  fi
  "$ROOT/scripts/bolt_variants.sh" "$bin" "$bin.fdata" "$dir/$name.out"
  variants=(base hint)
  if [ -n "${CONTROL:-}" ]; then
    mkdir -p "$dir/$name.out/ctl"
    hints=$(grep -o "inserted [0-9]*" "$dir/$name.out/hint/bolt.log" | cut -d" " -f2)
    "$ROOT/scripts/neutral_prefix.py" "$dir/$name.out/hint/$name" "$dir/$name.out/ctl/$name" \
      --expect "$hints"
    variants+=(ctl)
  fi
  for l in $len; do
    expected=$("$bin" 40000000 "$l")
    commands=()
    for v in "${variants[@]}"; do
      [ "$("$dir/$name.out/$v/$name" 40000000 "$l")" = "$expected" ] ||
        { echo "FAILED: $name ($v) prints a different result" >&2; exit 1; }
      commands+=("$v=$dir/$name.out/$v/$name 40000000 $l")
    done
    workload=$shape-$n
    [ "$l" = "$len" ] || workload=$shape-$n/len$l
    "$ROOT/scripts/measure.py" "$csv" "$workload" "$runs" "${commands[@]}"
  done
done
"$ROOT/scripts/summarize.py" "$csv"
