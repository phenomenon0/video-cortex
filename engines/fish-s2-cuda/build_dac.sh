#!/usr/bin/env bash
set -euo pipefail
export TMPDIR="${TMPDIR:-/var/tmp}"
mkdir -p "$TMPDIR"

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${FISH_S2_BUILD_DIR:-/var/tmp/fish-s2-cuda-build}"
mkdir -p "${BUILD_DIR}"

echo "[build_dac] Compiling fish_s2_dac.cu -> ${BUILD_DIR}/fish_s2_dac (sm_86, zero cuBLAS/PyTorch)"
nvcc -O3 -arch=sm_86 -std=c++17 \
  -Xcompiler "-Wall -Wextra -Wno-unused-function" \
  "${SRC_DIR}/fish_s2_dac.cu" \
  -lm \
  -o "${BUILD_DIR}/fish_s2_dac"

echo "[build_dac] Compiling fish_s2_cli.c -> ${BUILD_DIR}/fish-s2-cli (pure C11)"
gcc -O3 -std=c11 -Wall -Wextra \
  "${SRC_DIR}/fish_s2_cli.c" \
  -lm \
  -o "${BUILD_DIR}/fish-s2-cli"

ls -lh "${BUILD_DIR}/fish_s2_dac" "${BUILD_DIR}/fish-s2-cli"
echo "[build_dac] OK: ${BUILD_DIR}/fish_s2_dac & ${BUILD_DIR}/fish-s2-cli"
