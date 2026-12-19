#!/usr/bin/env bash
# bolt_variants.sh BINARY FDATA OUTDIR [EXTRA_BOLT_OPTIONS...]
#
# Optimize BINARY three ways with the same profile and options and write
# OUTDIR/{base,off,hint}/<name of BINARY>:
#   base  mainline llvm-bolt
#   off   patched llvm-bolt without --branch-hint
#   hint  patched llvm-bolt with --branch-hint (plus $HINT_OPTS, if set)
#
# Then check that "off" is byte-identical to "base": the patch must not change
# BOLT's output unless the option is given.
set -euo pipefail
. "$(dirname "$0")/env.sh"

bin=$(readlink -f "$1"); fdata=$(readlink -f "$2"); out=$3; shift 3
name=$(basename "$bin")

run_bolt() { # run_bolt VARIANT TOOL [OPTIONS...]
  local variant=$1 tool=$2; shift 2
  mkdir -p "$out/$variant"
  # Same working directory layout and output name for every variant: BOLT
  # records its command line in the output file.
  (cd "$out/$variant" &&
    "$tool" "$bin" -o "$name" -data="$fdata" $BOLT_OPTS "$@" > bolt.log 2>&1) || {
    echo "FAILED: llvm-bolt ($variant), see $out/$variant/bolt.log" >&2
    tail -5 "$out/$variant/bolt.log" >&2
    exit 1
  }
}

run_bolt base "$BOLT_BASE/llvm-bolt" "$@"
run_bolt off "$BOLT_NEW/llvm-bolt" "$@"
# shellcheck disable=SC2086
run_bolt hint "$BOLT_NEW/llvm-bolt" "$@" --branch-hint ${HINT_OPTS:-}

grep -h "branch-hint:" "$out/hint/bolt.log" | sed "s/^BOLT-INFO: /$name: /"
if cmp -s "$out/base/$name" "$out/off/$name"; then
  echo "$name: OK, without --branch-hint the patched BOLT output is identical to mainline"
else
  echo "$name: FAILED, patched BOLT without --branch-hint differs from mainline" >&2
  exit 1
fi
