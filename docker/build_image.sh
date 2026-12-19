#!/usr/bin/env bash
# build_image.sh BUILD_NEW BUILD_BASE_BIN [TAG]
#
# Assemble the Docker build context from the two BOLT builds and this
# repository, build the image and export it to bolt-branch-hint.tar.gz.
#   BUILD_NEW       build tree of the patched LLVM (has bin/ and lib/)
#   BUILD_BASE_BIN  directory with llvm-bolt built from the base commit
# Environment: BASE (base image, default ubuntu:24.04), APT_MIRROR (optional
# apt mirror URL), OUT (directory for the context and the tarball).
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
new=$(readlink -f "$1"); base=$(readlink -f "$2"); tag=${3:-bolt-branch-hint:1.0}
out=${OUT:-$root/../docker-out}
ctx=$out/ctx
rm -rf "$ctx"; mkdir -p "$ctx/bolt/new/bin" "$ctx/bolt/new/lib" "$ctx/bolt/base/bin" "$ctx/bolt/tools"

cp -L "$new/bin/llvm-bolt" "$new/bin/merge-fdata" "$ctx/bolt/new/bin/"
ln -s llvm-bolt "$ctx/bolt/new/bin/perf2bolt"
cp -L "$new"/lib/libbolt_rt_*.a "$ctx/bolt/new/lib/"
cp -L "$base/llvm-bolt" "$ctx/bolt/base/bin/"
cp -L "$new/bin/FileCheck" "$new/bin/llvm-mc" "$new/bin/llvm-strip" "$new/bin/llvm-objdump" \
  "$new/bin/llvm-bat-dump" "$ctx/bolt/tools/"
strip "$ctx"/bolt/new/bin/llvm-bolt "$ctx"/bolt/new/bin/merge-fdata "$ctx"/bolt/base/bin/llvm-bolt "$ctx"/bolt/tools/*
cp "$root/patch/link_fdata.py" "$ctx/bolt/tools/"

# The repository, without scratch output, local results and the image itself.
mkdir -p "$ctx/bolt-hint"
tar -C "$root" --exclude=./work --exclude=./results --exclude=./.git --exclude='*.tar.gz' -cf - . | tar -C "$ctx/bolt-hint" -xf -

docker build -t "$tag" --build-arg BASE="${BASE:-ubuntu:24.04}" \
  --build-arg APT_MIRROR="${APT_MIRROR:-}" -f "$root/docker/Dockerfile" "$ctx"
docker save "$tag" | gzip > "$out/bolt-branch-hint.tar.gz"
ls -lh "$out/bolt-branch-hint.tar.gz"
