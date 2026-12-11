# `vello-motion` v1.1 (Video Cortex Cinema & Motion Engine)

A standalone, **100% headless Rust GPU 2D/2.5D/3D cinema, motion-graphics & visual storyboard engine** (zero Chromium, zero Node at render time, zero X11/Wayland, zero monolith coupling), powered by:

- **`vello` 0.12 + `wgpu` 30 (Vulkan-only)** — GPU compute vector rasterization + **headless 3D PBR & 2.5D archival cutout sub-pass** (`Plane3d`, `Box3d`, `Cylinder3d`, slotted fly-through `Disc3d`, `Gear3d`, animated steel `DoorPair3d`, HDR `SparkEmitter3d`, binary `.glb` glTF 2.0 loader) + **optical Post-FX shader** (Vogel-disk rack-focus DoF bokeh, per-pixel 3D motion blur, dual-ring HDR bloom/halation, ACES filmic tone mapping, vignette, chromatic aberration, 35mm film grain).
- **Raster `Image` / Cutout Nodes (`src/assets.rs`)** — Decodes PNG/JPEG/WebP from Cowrie `asset://` embedded blobs (fail-closed on untrusted bundles), local paths, or built-in `procedural://` cinema plates with Ken Burns pan/zoom, sepia grading, and Polaroid framing.
- **Visual Storyboard & Direction Studio (`video-cortex storyboard`)** — Fast GPU keyframe preview renderer (Entry / Hero / Exit), stitched contact sheet PNG, `storyboard.json`, self-contained Notion-calm interactive HTML Director Studio (Light/Dark, Safe Zones, Side-Peek Direction Drawer), and deterministic `--apply-direction direction.json` overrides before final render.
- **Multi-Stem Cast & Physics-Synthesized Modal Foley (`src/audio.rs`)** — Pure-Rust 48 kHz mastering with timed multi-speaker `voice_tracks` (with acoustic `VoiceProfile` EQ/room presets), `music_stems`, optional `procedural_score` documentary underscore, Schroeder stereo room reverb, smoothed RMS sidechain ducking, and 16 procedural/modal Foley SFX (`DoorSlam`, `MetallicImpact`, `CoinDrop`, `MechanicalRatchet`, `WhipWhoosh`, `EngineRev`, `TensionRiser`, `SubDrop`, `PaperSnap`, `SparkCrackle`, plus 6 UI/explainer SFX).
- **`taffy` 0.16 (Flexbox + CSS Grid)** — real layout engine with intrinsic text, byte-strip, rich-text, diagram, and vector-path measurement.
- **`skrifa` 0.49** — TrueType/OpenType glyph shaping, multi-span inline `RichText` (color/bold/italic/underline/strikethrough/Vox highlighter), and vector outline rendering.
- **Canonical Cowrie Bundles & Content-Addressed Caching (`cowrie-core`, zero external deps)** — `vello-motion compile` packs JSON IR + embedded binary assets into canonical `COWR` `.cowrie` bundles (`~54.5%` size), enforces a fail-closed header+body trust gate (`VERIFIED_TOOL`), and powers `--cache-dir` SHA-256 CID instant scene caching (**`9–11 ms`** warm hits!).
- **`svg-os`-inspired Diagrams & Expressions** — port-attached rounded-elbow / curved-Bezier / parabolic `Connector`s with traveling orbs, Sugiyama layered DAG auto-layout (`Diagram`), zero-dep `{{ expr }}` evaluation, and 46-token world themes (`@math.blue`, `@vox.yellow`, `@blueprint.cyan`, ...).
- **`fframes`-inspired Multi-Scene `FilmIr`, Static Backdrop Cache & Pure-Rust Audio Mixer** — overlapping scenes with `Cut` / `Crossfade` / `FadeToBlack` / `WipeLeft` transitions, GPU `StaticBackdropCache` (`vello::Scene` fragment reuse pushing 1080p renders to **`95–100+ fps`**), Whisper `timeline.json` `word_frame` / `word_frame_after` cue resolution (with 48 numeral/homophone aliases), and a native Rust 48 kHz stereo WAV/Foley/sidechain-ducking mixer muxed in one pass into `h264_nvenc` + `aac`.
- **High-Craft Technical Storytelling Primitives** — `RichText`, `StampSlam`, 16×16 SHA-256 `BitMatrix`, publication-grade 2D `LogPlot`, `ByteStrip`, `HighlighterSpan`, `ProgressBar`, `Connector`, and `Diagram`.
- **Zero-Dependency JSX → Film/Scene IR Bridge (`bridge/tsx_to_ir.mjs`)** — compiles declarative Remotion-style JSX scenes with optional `--timeline` Whisper cues into deterministic JSON / `.cowrie` ahead of time.

## Repository Layout

```text
vello-motion/
├── Cargo.toml
├── README.md
├── src/
│   ├── main.rs           # CLI: compile | render | validate | info
│   ├── lib.rs            # Public library API, multi-scene pipelined renderer, static backdrop cache
│   ├── ir.rs             # Declarative SceneIr & FilmIr schema (serde, backward compatible with v0)
│   ├── cowrie_bundle.rs  # Real cowrie-core canonical COWR bundles, asset embedding, trust gate, CID SceneCache
│   ├── anim.rs           # Keyframes, clamped interpolate, analytical damped springs, color tracks
│   ├── expr.rs           # Zero-dep {{ expr }} template evaluator + 46-token world theme palette
│   ├── diagram.rs        # Port-attached Connectors (elbow/bezier/parabolic + orbs) & Sugiyama DAG layout
│   ├── timeline.rs       # Multi-scene FilmIr transitions, StaticBackdropCache, Whisper timeline wordFrame()
│   ├── audio.rs          # Pure-Rust 48 kHz stereo WAV/Foley/sidechain-ducking audio mixer
│   ├── viz.rs            # RichText, StampSlam, 16x16 SHA-256 BitMatrix, 2D LogPlot
│   ├── fonts.rs          # Cross-distro font resolver + Skrifa word-wrap & optical cap-height centering
│   ├── layout.rs         # Taffy 0.16 CSS Flexbox & Grid layout pass with intrinsic measurement
│   ├── backdrop.rs       # Solid, Linear/Radial gradients, DotGrid, BlueprintGrid, MathGrid, SplitStage
│   ├── svg_path.rs       # SVG path parser (M/L/H/V/C/S/Q/T/Z), arc-length trim-path, arrowheads
│   ├── render.rs         # Vello Scene builder for all primitives & analytic Gaussian shadows
│   ├── gpu.rs            # Headless Vulkan wgpu Device + double-buffered 256B-aligned readback
│   └── output.rs         # Direct rawvideo RGBA + 1-pass audio -> ffmpeg h264_nvenc/libx264 pipe & PNGs
├── bridge/
│   ├── dsl.mjs           # Remotion-like Film/SceneSlide/RichText/Diagram/BitMatrix/LogPlot/wordFrame DSL
│   └── tsx_to_ir.mjs     # Zero-dependency JSX/TSX -> Film/Scene IR compiler (with --timeline)
├── examples/
│   ├── ch1_protobuf_showcase.jsx   # v0 single-scene compatibility showcase
│   └── ch1_v1_multiscene.jsx       # v1.0 3-scene 180f multi-world showcase (Vox -> 3B1B -> Blueprint)
└── tests/
    └── example_ir.rs               # Integration test validating IR layout, Cowrie bundle, and scene encoding
```

## Build & Test

Always build into NVMe scratch (`/var/tmp`, never inside source worktrees or RAM-backed `/tmp`):

```bash
export TMPDIR=/var/tmp
export CARGO_TARGET_DIR=/var/tmp/vello-motion-target
export CARGO_BUILD_JOBS=2
cargo test
cargo build --release
```

Binary output: `/var/tmp/vello-motion-target/release/vello-motion` (`~11 MB`).

## CLI Contract

```bash
# 1. Compile JSX scene (with optional Whisper timeline.json) -> Film IR JSON
node bridge/tsx_to_ir.mjs \
  --in examples/ch1_v1_multiscene.jsx \
  --timeline "/path/to/timeline.json" \
  --out examples/ch1_v1_multiscene.json

# 2. Pack JSON IR (+ optional embedded assets) -> canonical .cowrie bundle (54.5% size + SHA-256 CID)
vello-motion compile \
  --in examples/ch1_v1_multiscene.json \
  --out /var/tmp/vello-motion-target/v1_proof/ch1_v1_multiscene.cowrie

# 3. Validate JSON or canonical .cowrie IR + trust gate + fonts + Taffy layout (CPU-only)
vello-motion validate --ir /var/tmp/vello-motion-target/v1_proof/ch1_v1_multiscene.cowrie

# 4. Headless Vulkan RTX 3090 render -> 1-pass NVENC MP4 + Rust stereo audio + CID cache + PNG stills
vello-motion render \
  --ir /var/tmp/vello-motion-target/v1_proof/ch1_v1_multiscene.cowrie \
  --out /var/tmp/vello-motion-target/v1_proof/v1_multiscene.mp4 \
  --cache-dir /var/tmp/vello-motion-target/v1_proof/cache \
  --png-dir /var/tmp/vello-motion-target/v1_proof/stills \
  --frames 45,55,85,160

# Optional flags on render:
#   --audio <wav|mp3>         Mux an external audio track in 1 pass (or auto-mix FilmIr.audio_map)
#   --encoder nvenc|libx264   Hardware NVENC (default) or software x264
#   --preset p5 --cq 18       Encoder preset and quality target
#   --aa area|msaa8|msaa16    Vello GPU anti-aliasing mode

# 5. Probe headless Vulkan GPU adapter
vello-motion info
```

## Verified RTX 3090 Receipts (`v1.0`)

Measured under `/tmp/bend-bench.lock` on `examples/ch1_v1_multiscene.jsx` (`1920×1080 @ 30fps`, `180` frames across 3 worlds with `10f` crossfades, Sugiyama DAG, 16×16 SHA-256 `BitMatrix`, 2D `LogPlot`, and Rust 48 kHz Foley mix):

| Metric | Measured Receipt |
|---|---|
| Test Suite (`cargo test`) | **`37 / 37 PASS`** (`0.26s`, 0 failures) |
| Canonical Cowrie Bundle (`compile`) | `22,941 B` JSON → **`12,501 B` `.cowrie` (`54.5%`)**, `trust: VERIFIED_TOOL` |
| Cold Headless Vulkan Render + NVENC + Audio | **`95.33–100.40 fps`** (`1.79–1.89s` for 180 frames, `9.96–10.49 ms/frame`), **`197 / 200`** static backdrop cache hits, **`VmHWM=471 MiB`** |
| Warm Cowrie SHA-256 CID Cache Hit | **`0.009–0.011s` (`9–11 ms`, `15,971–18,990 fps` effective)** (`3 hits / 0 misses`) |
| MP4 Integrity (`ffmpeg -v error -xerror`) | **`V1_POLISHED_DECODE_OK`** & **`V1_CACHED_DECODE_OK`** |
