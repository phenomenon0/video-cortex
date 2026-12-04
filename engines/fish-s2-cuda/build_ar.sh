#!/usr/bin/env bash
set -euo pipefail
export TMPDIR="${TMPDIR:-/var/tmp}"
mkdir -p "$TMPDIR"

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${FISH_S2_BUILD_DIR:-/var/tmp/fish-s2-cuda-build}"
mkdir -p "${BUILD_DIR}"

echo "[build_ar] Compiling st_loader.c -> ${BUILD_DIR}/st_loader.o"
gcc -O3 -std=c11 -Wall -Wextra -c "${SRC_DIR}/st_loader.c" -o "${BUILD_DIR}/st_loader.o"

echo "[build_ar] Compiling fish_s2_ar.cu -> ${BUILD_DIR}/fish_s2_ar (sm_86, zero cuBLAS/PyTorch)"
nvcc -O3 -arch=sm_86 -std=c++17 \
  -Xcompiler "-Wall -Wextra -Wno-unused-function" \
  -I"${SRC_DIR}" \
  "${SRC_DIR}/fish_s2_ar.cu" "${BUILD_DIR}/st_loader.o" \
  -lm \
  -o "${BUILD_DIR}/fish_s2_ar"

ls -lh "${BUILD_DIR}/fish_s2_ar"
echo "[build_ar] OK: ${BUILD_DIR}/fish_s2_ar"
