#!/usr/bin/env bash
# build_bolt.sh DIR
#
# Rebuild both llvm-bolt binaries from source in DIR (about 15 minutes on 8
# cores, 12 GB of disk): fetch LLVM at the base commit, build mainline BOLT,
# apply the patch, build again. Needs git, cmake >= 3.31, ninja, clang and lld.
#   DIR/build-base/bin/llvm-bolt   mainline
#   DIR/build-new/bin/llvm-bolt    with the patch
# The workload clang is built the same way with -DLLVM_ENABLE_PROJECTS=clang
# -DLLVM_ENABLE_ASSERTIONS=OFF -DCMAKE_EXE_LINKER_FLAGS=-Wl,--emit-relocs.
set -euxo pipefail
BASE_COMMIT=26cafef4afad66edea9d65e665b8b896f85f40ec
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$1"; cd "$1"

[ -d llvm-project/.git ] || git init -q llvm-project
git -C llvm-project remote get-url origin > /dev/null 2>&1 ||
  git -C llvm-project remote add origin https://github.com/llvm/llvm-project.git
git -C llvm-project fetch --depth 1 origin "$BASE_COMMIT"
git -C llvm-project checkout -q -f -B base FETCH_HEAD

configure() { # configure BUILD_DIR
  cmake -G Ninja -S llvm-project/llvm -B "$1" \
    -DCMAKE_BUILD_TYPE=Release -DLLVM_ENABLE_ASSERTIONS=ON \
    -DLLVM_TARGETS_TO_BUILD="X86;AArch64" -DLLVM_ENABLE_PROJECTS=bolt \
    -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ -DLLVM_USE_LINKER=lld
}
configure build-base
ninja -C build-base bolt

git -C llvm-project checkout -q -B branch-hint base
git -C llvm-project apply --index "$root"/patch/0001-*.patch
configure build-new
ninja -C build-new bolt
build-new/bin/llvm-bolt --help | grep -A2 -- "--branch-hint"
