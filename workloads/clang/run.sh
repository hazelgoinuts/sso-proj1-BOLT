#!/usr/bin/env bash
# run.sh CLANG WORKLOAD
#
# Run one workload with the given clang binary. The inputs are preprocessed
# sources, so the binary needs no headers.
#   train  compile six LLVM sources once and a small C file 20 times; used only
#          to collect the profile
#   long   compile two large LLVM sources (two long-lived processes)
#   short  compile a small C file 300 times (many short-lived processes)
# No input of "long" or "short" is part of "train".
set -euo pipefail
clang=$1; workload=$2
inputs=$(cd "$(dirname "$0")" && pwd)/inputs

cxx() { "$clang" -x c++-cpp-output -std=c++17 -O2 -fno-exceptions -fno-rtti -w -c -o /dev/null "$1"; }
cc() { "$clang" -x cpp-output -O2 -w -c -o /dev/null "$1"; }

case $workload in
  train)
    for f in "$inputs"/train/*.ii; do cxx "$f"; done
    for _ in $(seq 20); do cc "$inputs/train/small.i"; done ;;
  long)
    for f in "$inputs"/long/*.ii; do cxx "$f"; done ;;
  short)
    for _ in $(seq 300); do cc "$inputs/short/small2.i"; done ;;
  *)
    echo "unknown workload $workload" >&2; exit 2 ;;
esac
