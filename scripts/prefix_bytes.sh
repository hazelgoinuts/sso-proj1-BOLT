#!/usr/bin/env bash
# prefix_bytes.sh RUNS N [BYTE...]
#
# Does the control variant depend on which byte replaces the hint prefix?
# Build the loop workload with N handlers (synth.sh), then make one control
# binary per BYTE (hex, default: 2e 26 36 90) and measure them against "base"
# and "hint". 2e, 26 and 36 are segment prefixes without meaning in 64-bit
# code; 90 is a NOP, which leaves the jump without any prefix but at the
# address it has in the hinted binary.
#
# On Granite Rapids, EXTRA_EVENTS='cpu/event=0xc2,umask=0x2,name=uops/u' also
# counts retired micro-operations, which shows whether the compare and the
# jump still fuse.
#
# Results go to $RESULTS/prefix_bytes.csv.
set -euo pipefail
. "$(dirname "$0")/env.sh"

runs=$1; n=$2; shift 2
[ $# -gt 0 ] || set -- 2e 26 36 90
name=synth_loop_$n; out=$WORK/synth/$name.out
TAG=bytes_build "$ROOT/scripts/synth.sh" loop 1 "$n" > /dev/null
rm -f "$RESULTS/synth_loop_bytes_build.csv"

expected=$("$out/base/$name" 40000000 8)
commands=("base=$out/base/$name 40000000 8" "hint=$out/hint/$name 40000000 8")
for byte in "$@"; do
  mkdir -p "$out/c$byte"
  "$ROOT/scripts/neutral_prefix.py" "$out/hint/$name" "$out/c$byte/$name" --byte "$byte"
  [ "$("$out/c$byte/$name" 40000000 8)" = "$expected" ] ||
    { echo "FAILED: $name (c$byte) prints a different result" >&2; exit 1; }
  commands+=("c$byte=$out/c$byte/$name 40000000 8")
done
csv=$RESULTS/prefix_bytes.csv
: > "$csv"
"$ROOT/scripts/measure.py" "$csv" "loop-$n" "$runs" "${commands[@]}"
"$ROOT/scripts/summarize.py" "$csv"
