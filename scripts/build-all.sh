#!/usr/bin/env bash
# Build Video Cortex (Rust GPU renderer + pure-CUDA Fish Audio S2 Pro engine)
# strictly into NVMe scratch (/var/tmp), keeping the git worktree 100% clean.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export TMPDIR="${TMPDIR:-/var/tmp}"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-/var/tmp/video-cortex-target}"
export CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}"
export CARGO_NET_GIT_FETCH_WITH_CLI="${CARGO_NET_GIT_FETCH_WITH_CLI:-true}"
export FISH_S2_BUILD_DIR="${FISH_S2_BUILD_DIR:-/var/tmp/fish-s2-cuda-build}"

echo "==> [1/3] Testing & building Video Cortex Rust GPU engine (CARGO_TARGET_DIR=${CARGO_TARGET_DIR}) ..."
(
  cd "${ROOT_DIR}"
  cargo test
  cargo build --release
)

if command -v nvcc >/dev/null 2>&1; then
  echo "==> [2/3] Building pure-CUDA Fish Audio S2 Pro Dual-AR engine (FISH_S2_BUILD_DIR=${FISH_S2_BUILD_DIR}) ..."
  (
    cd "${ROOT_DIR}/engines/fish-s2-cuda"
    bash build_ar.sh
    echo "==> [3/3] Building pure-CUDA Fish Audio S2 Pro DAC vocoder & C11 CLI ..."
    bash build_dac.sh
  )
else
  echo "==> [2/3] Skipping CUDA build (nvcc not found in PATH)."
fi

echo ""
if [ -x "${CARGO_TARGET_DIR}/release/video-cortex" ]; then
  mkdir -p "${HOME}/.local/bin"
  ln -sf "${CARGO_TARGET_DIR}/release/video-cortex" "${HOME}/.local/bin/video-cortex"
  ln -sf "${CARGO_TARGET_DIR}/release/vello-motion" "${HOME}/.local/bin/vello-motion"
fi
echo "Video Cortex binaries ready:"
echo "  Renderer: ${CARGO_TARGET_DIR}/release/video-cortex (symlinked at ~/.local/bin/video-cortex)"
if [ -x "${FISH_S2_BUILD_DIR}/fish-s2-cli" ]; then
  echo "  Voice:    ${FISH_S2_BUILD_DIR}/{fish-s2-cli,fish_s2_ar,fish_s2_dac}"
fi
