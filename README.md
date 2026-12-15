# Video Cortex

**Standalone, 100% headless GPU video & neural voice synthesis backend** — zero Chromium, zero Node at render time, zero Python/PyTorch/cuBLAS at voice inference time, zero desktop monolith coupling.

Video Cortex packages two decoupled, composable native engines:

1. **Motion-Graphics, 2.5D/3D PBR Cinema, Native Vulkan GLSL Shader Engine, Photochemical Film Grading & Visual Storyboard Engine ([`crates/vello-motion`](crates/vello-motion/README.md))** — Pure Rust Vulkan GPU renderer (`vello` + `wgpu 30` + `naga 30` + `taffy` Flex/Grid + `skrifa` + `cowrie-core` canonical bundles & SHA-256 CID caching + `svg-os` diagrams + `fframes` multi-scene overlaps + **native headless Rust Vulkan GLSL ES 3.00 / Shadertoy / WGSL procedural shader compiler (`naga 30` → `wgpu 30`, 1,001/1,001 MIT study library passing validation, automatic custom uniform reflection, zero Chromium)** + **raster `Image`/Cutout & animated MP4/MOV B-roll video nodes** + **4× MSAA headless `wgpu` 2.5D/3D PBR & animated glTF 2.0 `.glb` mesh sub-pass with 2048×2048 9-tap PCF soft shadows, depth-based Contact SSAO, native float32 Radiance `.hdr` & procedural HDRI IBL, ballistic additive molten sparks, and procedural normal/ORM maps** + **Vizvim photochemical film emulation (11 Kodak/Eastman/Ektachrome/Noir/Bleach/Two-Strip/Agfa stocks, quarter-res red-layer halation, 24fps Kodak RMS dye grain, Black Pro-Mist diffusion, anamorphic streak flare, gate weave, VHS/Hi8/MiniDV/Tube70s, Chiaroscuro/Sfumato/Codex/Banknote editorial shaders) + AgX/OpenDRT/ACES + ASC CDL + tetrahedral 3D `.cube` LUTs** + **21-mode GPU dual-frame video transitions** (`whip_pan`, `film_burn`, `luma_fade`, `optical_cross_zoom`, `anamorphic_streak_wipe`, `aperture_iris`, `tape_drop`, `glitch_split`, etc.) + **cinema audio transition DSP** (equal-power crossfades, J/L-cuts, SVF filter sweeps, reverse-reverb pre-swells, tape stop, auto-coupled Foley SFX) + **16 physics-synthesized modal Foley SFX** + **word-synced documentary captions (`video-cortex captions`)** + **1-command project bootstrapper (`video-cortex new`)** + **16-tool native Rust MCP server (`video-cortex mcp`)** + **unified live Production Studio (`video-cortex studio` with Stage 1 Moodboard, Stage 2 Voiced Storyboard Animatic / Retakes / 3D Orbit / Direct Headline Editing, and Stage 3 Shader Lab 1,001-Study Reference Library & Live Vulkan GLSL Editor)** + direct `ffmpeg h264_nvenc` streaming + zero-dep JSX→IR bridge).
2. **Pure-CUDA Neural Voice Engine ([`engines/fish-s2-cuda`](engines/fish-s2-cuda/README.md))** — Standalone headless CUDA/C11 inference engine for **Fish Audio S2 Pro** (`sm_86+`): 36L Qwen3-4B Slow AR + 4L 10-codebook Fast AR with native PTX `mma.m16n8k16` prefill & 2-row/warp BF16 GEMV + single-load `--batch` mode + pure-CUDA `modded_dac_vq` encoder/decoder + pure-C11 Qwen3 ByteLevel BPE CLI with zero-shot voice cloning and 15,000+ inline `[tag]` prosody cues.
3. **Multi-Skill Agentic Director Plugin ([`plugin/`](plugin/README.md)) & 1,001-Study Shader Reference Library ([`shaders/gallery/`](shaders/gallery/))** — Claude Code / Antigravity multi-skill director suite (`director`, `archive-researcher`, `script-and-voice`, `scene-choreographer`, `shader-art-coding`, `visual-qa`) with MIT-licensed `gokayfem/glsl-studies` (1,001 standalone shaders across 45 collections + `shader_gallery.py`) and `gokayfem/shader-skills` (`shader-art-coding` modular GLSL library & `glsl_tools.py` bundler), **`Lolaplex/agents-browser` headless Chrome CDP sourcing (`browser_source.py`)** + Wikimedia/Openverse/Museum/Poly Haven curation (`moodboard_curate.py`, `archive_fetch.py`), single-load batch Fish S2 Pro casting (`voice_cast.py`), unified live Production Studio (`studio_server.py`), and broadcast QA (`qa_frames.py`).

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
├── engines/
│   └── fish-s2-cuda/          # Pure-CUDA Fish Audio S2 Pro Dual-AR + DAC + C11 CLI
├── shaders/
│   └── gallery/               # 1,001 MIT GLSL ES 3.00 / Shadertoy study references + catalog.json
└── plugin/                    # Multi-skill AI Director plugin (.claude-plugin, 6 skills incl. shader-art-coding, Python CLIs & Studio)
```

## Quick Start

```bash
# Clone & build everything cleanly into scratch (/var/tmp, zero files written in worktree)
git clone https://github.com/phenomenon0/video-cortex.git
cd video-cortex
bash scripts/build-all.sh

# 0. Discover all 16 looks, 11 Vizvim film stocks, 21 GPU transitions, audio DSP & Foley SFX
/var/tmp/video-cortex-target/release/video-cortex catalog --json
/var/tmp/video-cortex-target/release/video-cortex preview-looks \
  --ir crates/vello-motion/examples/cinema_doc_showcase.json \
  --out /var/tmp/video-cortex-target/looks_sheet.png

# 1. Compile JSX -> Film IR JSON -> canonical .cowrie bundle
node crates/vello-motion/bridge/tsx_to_ir.mjs \
  --in crates/vello-motion/examples/ch1_v1_multiscene.jsx \
  --out /var/tmp/video-cortex-target/ch1_v1_multiscene.json

/var/tmp/video-cortex-target/release/video-cortex compile \
  --in /var/tmp/video-cortex-target/ch1_v1_multiscene.json \
  --out /var/tmp/video-cortex-target/ch1_v1_multiscene.cowrie

# 2. Preview key scenes & launch the unified live Production Studio (Moodboard + Storyboard + Live Render)
/var/tmp/video-cortex-target/release/video-cortex storyboard \
  --ir crates/vello-motion/examples/cinema_doc_showcase.json \
  --out-dir /var/tmp/video-cortex-target/storyboard \
  --title "Cinema Documentary Showcase"

/var/tmp/video-cortex-target/release/video-cortex studio \
  --project-dir /var/tmp/video-cortex-target \
  --ir crates/vello-motion/examples/cinema_doc_showcase.json \
  --port 8798

# 3. Headless Vulkan 1080p NVENC render with 2.5D/3D PBR, Post-FX, Modal Audio & Cowrie CID cache
/var/tmp/video-cortex-target/release/video-cortex render \
  --ir /var/tmp/video-cortex-target/ch1_v1_multiscene.cowrie \
  --out /var/tmp/video-cortex-target/out.mp4 \
  --cache-dir /var/tmp/video-cortex-target/cache

# 4. Zero-shot voice cloning via pure-CUDA Fish Audio S2 Pro (zero Python/PyTorch)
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
| `video-cortex` Tests | Unit + Integration | **`41 / 41 PASS`** (`0.61s`, 0 failures) |
| `video-cortex compile` | Canonical Cowrie Bundle | `22,941 B` JSON → **`12,501 B` `.cowrie` (`54.5%`)**, `VERIFIED_TOOL` |
| `video-cortex storyboard` | 5-Scene 1080×1920 Cinema Keyframes (15 frames + sheet + HTML) | **`~2.0–2.4s`** total GPU preview |
| `video-cortex render` (2D cold) | 1080p @ 30fps (3 scenes, 180f, crossfades + Rust audio + NVENC) | **`95.3–100.4 fps`** (`9.96–10.49 ms/frame`), `197/200` backdrop cache hits, `VmHWM=471 MiB` |
| `video-cortex render` (3D Cinema) | 1080×1920 @ 30fps (5 scenes, 436f, PBR + DoF + Motion Blur + Bloom + Modal Foley + NVENC) | **`54–140 fps`** cold (`3.1–8.1s`), **`DECODE_OK`**, `mean=-19.7 dB, max=-1.5 dB` |
| `video-cortex render` (warm) | Cowrie SHA-256 CID Cache Hit | **`9–11 ms`** (2D) / **`271 ms`** (14.5s 3D cinema), `0 misses` |
| `fish_s2_ar` (`--batch`) | Pure-CUDA Dual-AR Decode | **`41.3–45.2 fr/s`** (`1.94–2.10×` RT), **`703 GB/s`** DRAM BW, **`105–115 MiB` `VmHWM`** (`42×` less RAM than PyTorch) |
| `fish_s2_dac` | Pure-CUDA `modded_dac_vq` | **`71.1×` RT encode** / **`38.9×` RT decode** (`170 MiB` `VmHWM`, `nan=0, inf=0`) |

## License

Dual-licensed under **MIT** or **Apache-2.0** (Fish Audio S2 Pro model weights carry their own separate Fish Audio Research License).
