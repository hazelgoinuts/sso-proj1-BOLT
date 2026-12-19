#!/usr/bin/env bash
# make_prebuilt.sh
#
# After a full run on a machine with LBR sampling, save the workload binaries
# and their profiles to workloads/*/prebuilt. reproduce.sh uses them where LBR
# sampling is not available (for example in a virtual machine without a
# virtual PMU, or under emulation).
set -euo pipefail
. "$(dirname "$0")/env.sh"
pre=$ROOT/workloads/synth/prebuilt
mkdir -p "$pre"
for fdata in "$WORK"/synth/synth_*.fdata; do
  bin=${fdata%.fdata}
  cp "$bin" "$fdata" "$pre/"
done
cp "$WORK/clang/clang.fdata" "$ROOT/workloads/clang/prebuilt/clang.fdata"
du -sh "$pre" "$ROOT/workloads/clang/prebuilt/clang.fdata"
