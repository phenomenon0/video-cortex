# Video Cortex

**Standalone, 100% headless GPU video & neural voice synthesis backend** — zero Chromium, zero Node at render time, zero Python/PyTorch/cuBLAS at voice inference time, zero desktop monolith coupling.

Video Cortex packages two decoupled, composable native engines:

1. **Motion-Graphics & Film Renderer ([`crates/vello-motion`](crates/vello-motion/README.md))** — Pure Rust Vulkan GPU renderer (`vello` + `wgpu` + `taffy` Flex/Grid + `skrifa` + real zero-dep `cowrie-core` canonical bundles & SHA-256 CID caching + `svg-os` Sugiyama DAG/port connectors/expressions + `fframes` multi-scene overlaps/static backdrop cache/pure-Rust 48 kHz Foley & sidechain-ducking mixer + direct `ffmpeg h264_nvenc` streaming + zero-dep JSX→IR bridge).
2. **Pure-CUDA Neural Voice Engine ([`engines/fish-s2-cuda`](engines/fish-s2-cuda/README.md))** — Standalone headless CUDA/C11 inference engine for **Fish Audio S2 Pro** (`sm_86+`): 36L Qwen3-4B Slow AR + 4L 10-codebook Fast AR with native PTX `mma.m16n8k16` prefill & 2-row/warp BF16 GEMV + single-load `--batch` mode + pure-CUDA `modded_dac_vq` encoder/decoder + pure-C11 Qwen3 ByteLevel BPE CLI with zero-shot voice cloning and 15,000+ inline `[tag]` prosody cues.

## Architecture

```text
                 ┌───────────────────────────────────────────┐
                 │  Declarative Scene / Film Authoring (JSX) │
                 │  bridge/tsx_to_ir.mjs (+ Whisper timeline)│
                 └─────────────────────┬─────────────────────┘
                                       │ FilmIr / SceneIr JSON
                                       ▼
                 ┌───────────────────────────────────────────┐
                 │  video-cortex compile (cowrie-core COWR)  │
                 │  54.5% canonical pack + VERIFIED_TOOL gate│
                 └─────────────────────┬─────────────────────┘
                                       │ .cowrie + SHA-256 CID
               ┌───────────────────────┴───────────────────────┐
               ▼                                               ▼
┌──────────────────────────────────────────┐   ┌───────────────────────────────────────┐
│  video-cortex render (Headless Vulkan)   │   │  engines/fish-s2-cuda (Pure CUDA/C11) │
│  • Taffy Flex/Grid + Skrifa + RichText   │   │  • fish-s2-cli (C11 BPE -> FS2P)      │
│  • Sugiyama DAG + Connectors + BitMatrix │   │  • fish_s2_ar (--batch, 112 MiB RAM)  │
│  • 2D LogPlot + StaticBackdropCache      │   │  • fish_s2_dac (71x enc / 39x dec RT) │
│  • Rust 48kHz Foley/Ducking + NVENC pipe │   │  • Zero-shot voice cloning + [tags]   │
│  • Cowrie SceneCache (9-11ms warm hits!) │   └───────────────────┬───────────────────┘
└─────────────────────┬────────────────────┘                       │ 48kHz mastered WAV
                      └──────────────────────┬─────────────────────┘
                                             ▼
                                1-Pass Broadcast H.264/AAC MP4
```

## Repository Structure

```text
video-cortex/
├── Cargo.toml                 # Cargo workspace root
├── Cargo.lock                 # Reproducible dependency lockfile
├── scripts/
│   └── build-all.sh           # Scratch-safe builder (CARGO_TARGET_DIR=/var/tmp/video-cortex-target)
├── crates/
│   └── vello-motion/          # Rust GPU renderer (`video-cortex` & `vello-motion` binaries)
│       ├── src/               # 16 core modules (gpu, render, cowrie_bundle, diagram, expr, timeline, audio, viz, ...)
│       ├── bridge/            # Zero-dep JSX -> Film/Scene IR compiler (dsl.mjs, tsx_to_ir.mjs)
│       ├── examples/          # Single-scene v0 & 3-scene v1.0 multi-world showcase
│       └── tests/             # Integration tests
└── engines/
    └── fish-s2-cuda/          # Pure-CUDA Fish Audio S2 Pro Dual-AR + DAC + C11 CLI
```

## Quick Start

```bash
# Clone & build everything cleanly into scratch (/var/tmp, zero files written in worktree)
git clone https://github.com/phenomenon0/video-cortex.git
cd video-cortex
bash scripts/build-all.sh

# 1. Compile JSX -> Film IR JSON -> canonical .cowrie bundle
node crates/vello-motion/bridge/tsx_to_ir.mjs \
  --in crates/vello-motion/examples/ch1_v1_multiscene.jsx \
  --out /var/tmp/video-cortex-target/ch1_v1_multiscene.json

/var/tmp/video-cortex-target/release/video-cortex compile \
  --in /var/tmp/video-cortex-target/ch1_v1_multiscene.json \
  --out /var/tmp/video-cortex-target/ch1_v1_multiscene.cowrie

# 2. Headless Vulkan 1080p NVENC render with Rust 48kHz audio + Cowrie CID cache
/var/tmp/video-cortex-target/release/video-cortex render \
  --ir /var/tmp/video-cortex-target/ch1_v1_multiscene.cowrie \
  --out /var/tmp/video-cortex-target/out.mp4 \
  --cache-dir /var/tmp/video-cortex-target/cache

# 3. Zero-shot voice cloning via pure-CUDA Fish Audio S2 Pro (zero Python/PyTorch)
/var/tmp/fish-s2-cuda-build/fish-s2-cli \
  --model-dir /path/to/fish-s2-pro \
  --codec /var/tmp/fish-s2-cuda-build/codec_folded.safetensors \
  --ref-audio reference.wav \
  --ref-text "Exact reference transcript." \
  --text "[warm conversational tone] Hello from Video Cortex! [short pause] Zero Python, zero Chromium." \
  --out voice.wav
```

## Verified RTX 3090 Benchmarks

| Subsystem | Metric | Measured Receipt |
|---|---|---|
| `video-cortex` Tests | Unit + Integration | **`37 / 37 PASS`** (`0.26s`) |
| `video-cortex compile` | Canonical Cowrie Bundle | `22,941 B` JSON → **`12,501 B` `.cowrie` (`54.5%`)**, `VERIFIED_TOOL` |
| `video-cortex render` (cold) | 1080p @ 30fps (3 scenes, 180f, crossfades + Rust audio + NVENC) | **`95.3–100.4 fps`** (`9.96–10.49 ms/frame`), `197/200` backdrop cache hits, `VmHWM=471 MiB` |
| `video-cortex render` (warm) | Cowrie SHA-256 CID Cache Hit | **`9–11 ms`** (`15,971–18,990 fps` effective, `3 hits / 0 misses`) |
| `fish_s2_ar` (`--batch`) | Pure-CUDA Dual-AR Decode | **`41.3–45.2 fr/s`** (`1.94–2.10×` RT), **`703 GB/s`** DRAM BW, **`105–115 MiB` `VmHWM`** (`42×` less RAM than PyTorch) |
| `fish_s2_dac` | Pure-CUDA `modded_dac_vq` | **`71.1×` RT encode** / **`38.9×` RT decode** (`170 MiB` `VmHWM`, `nan=0, inf=0`) |

## License

Dual-licensed under **MIT** or **Apache-2.0** (Fish Audio S2 Pro model weights carry their own separate Fish Audio Research License).
