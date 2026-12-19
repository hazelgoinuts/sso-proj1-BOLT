#!/usr/bin/env bash
# profile.sh BINARY OUT.fdata [PERF2BOLT_OPTIONS...] -- COMMAND...
#
# Run COMMAND under `perf record` with last-branch-record sampling and convert
# the samples that belong to BINARY into a BOLT profile. Needs a CPU and a
# kernel with LBR support; exits with status 3 when LBR sampling is unavailable.
# $PERF_PERIOD is the sampling period in cycles (default 100003).
set -euo pipefail
. "$(dirname "$0")/env.sh"
period=${PERF_PERIOD:-100003}

bin=$(readlink -f "$1"); out=$2; shift 2
p2b_opts=()
while [ "$1" != "--" ]; do p2b_opts+=("$1"); shift; done
shift

# The kernel throttles sampling above perf_event_max_sample_rate, and lowers
# that limit by itself when sampling interrupts take long, which silently
# makes a dense fixed period sparser. Lift the limit for the recording when
# permitted, and put the old settings back afterwards: with throttling off, a
# very high sampling frequency can stall the machine.
rate=/proc/sys/kernel/perf_event_max_sample_rate
percent=/proc/sys/kernel/perf_cpu_time_max_percent
old_rate=; old_percent=
restore_throttle() {
  [ -n "$old_rate" ] || return 0
  { echo 25 > $percent; echo "$old_rate" > $rate; echo "$old_percent" > $percent; } 2> /dev/null || true
}
lift_throttle() {
  [ -w $rate ] && [ -w $percent ] || return 0
  old_rate=$(cat $rate); old_percent=$(cat $percent)
  # The rate can only be written while the percentage is neither 0 nor 100.
  { echo 25 > $percent; echo 100000 > $rate; echo 0 > $percent; } 2> /dev/null || true
}

data=$(mktemp -t perf.XXXXXX.data)
trap 'restore_throttle; rm -f "$data" "$data.old"' EXIT
if ! perf record -q -e cycles:u -j any,u -o "$data" -- true > /dev/null 2>&1; then
  echo "profile.sh: LBR sampling (perf record -j any,u) is not available here" >&2
  exit 3
fi
lift_throttle
taskset -c "$CPU" perf record -q -e cycles:u -c "$period" -j any,u -o "$data" -- "$@" > /dev/null
restore_throttle
"$BOLT_NEW/perf2bolt" -p "$data" -o "$out" "$bin" "${p2b_opts[@]}" > "$out.log" 2>&1 || {
  echo "FAILED: perf2bolt, see $out.log" >&2
  exit 1
}
grep -h "PERF2BOLT: read" "$out.log" | sed "s|^PERF2BOLT: read|$(basename "$bin"): profile has|"
