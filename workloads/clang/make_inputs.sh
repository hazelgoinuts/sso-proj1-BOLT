#!/usr/bin/env bash
# make_inputs.sh LLVM_SOURCE_DIR CLANG_BUILD_DIR
#
# Produce the preprocessed inputs of the clang workload in inputs/. Needs the
# LLVM source tree at the base commit and the build tree of the workload clang
# (for the generated headers). The Docker image ships the result, so this only
# has to be run to regenerate the inputs.
set -euo pipefail
src=$(readlink -f "$1")/llvm; bld=$(readlink -f "$2")
here=$(cd "$(dirname "$0")" && pwd)
clang=$bld/bin/clang
res=$bld/lib/clang/$(ls "$bld/lib/clang" | head -1)

pp_cxx() { # pp_cxx SET FILE (path relative to llvm/)
  mkdir -p "$here/inputs/$1"
  "$clang" --driver-mode=g++ -resource-dir "$res" -std=c++17 -fno-exceptions -fno-rtti -DNDEBUG \
    -D__STDC_CONSTANT_MACROS -D__STDC_FORMAT_MACROS -D__STDC_LIMIT_MACROS \
    -I"$src/include" -I"$bld/include" -I"$bld/$(dirname "$2")" -w -E \
    -o "$here/inputs/$1/$(basename "$2" .cpp).ii" "$src/$2"
}
pp_c() { # pp_c SET FILE
  mkdir -p "$here/inputs/$1"
  "$clang" -resource-dir "$res" -w -E -o "$here/inputs/$1/$(basename "$2" .c).i" "$2"
}

for f in lib/Support/APInt.cpp lib/IR/Verifier.cpp lib/Analysis/ValueTracking.cpp \
         lib/Transforms/Scalar/GVN.cpp lib/Transforms/Scalar/SROA.cpp \
         lib/Analysis/ScalarEvolution.cpp; do
  pp_cxx train $f
done
pp_c train "$here/src/small.c"
pp_cxx long lib/Analysis/InstructionSimplify.cpp
pp_cxx long lib/Transforms/InstCombine/InstCombineCompares.cpp
pp_c short "$here/src/small2.c"
du -sh "$here/inputs"
