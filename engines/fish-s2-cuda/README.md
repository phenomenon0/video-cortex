# fish-s2-cuda

Standalone, headless, zero-PyTorch, zero-cuBLAS pure-CUDA inference engine for **Fish Audio S2 Pro** (`sm_86+` / RTX 3090).

- **Zero Python / PyTorch / cuBLAS / desktop monolith dependencies at runtime.**
- **Minimal host RAM (`105–170 MiB VmHWM`, `42×` lower than PyTorch's `4,848 MiB`)**: streams safetensors directly from `mmap` into contiguous GPU arenas with immediate `MADV_DONTNEED` page eviction.
- **Single-load batch mode (`fish_s2_ar --batch <manifest.tsv>`)**: loads the 8.7 GiB BF16 Dual-AR weights once and synthesizes arbitrarily many prompts back-to-back at **`41–45 frames/sec`** (`1.94–2.10×` realtime, **`703 GB/s`** effective RTX 3090 DRAM bandwidth).
- **Standalone & repo-ready**: all build outputs and folded weights live in `${FISH_S2_BUILD_DIR:-/var/tmp/fish-s2-cuda-build}` (NVMe scratch, never `/tmp` tmpfs).

## Verified RTX 3090 Receipts (vs. PyTorch Baseline)

| Stage | PyTorch Baseline | `fish-s2-cuda` Standalone | Improvement |
|---|---|---|---|
| Peak Host RAM (`VmHWM`) | `4,848 MiB` (OOM risk on 30 GiB hosts) | **`105.2–115.2 MiB`** (AR) / **`170.3 MiB`** (DAC) | **`42×–46×` lower RAM** |
| Slow+Fast Dual-AR Decode | `21.21 tok/s` (`96.8 GB/s`) | **`41.30–45.21 frames/sec`** (`1.94–2.10×` RT, **`703.1 GB/s`**) | **`2.1×` faster / `7.3×` DRAM BW** |
| Slow AR Prefill (`mma.m16n8k16`) | — | **`1,642.5 tok/s`** (`358/358` tensors matched) | Native Tensor Core PTX |
| DAC Vocoder Encode / Decode | — | **`71.1×` RT encode** / **`38.9×` RT decode** (`nan=0, inf=0`) | `28.8s` for 38 clips (10+ min audio) |
| Full Chapter 1 Batch (38 clips) | — | **`38/38 ok`, `38/38 eos=1`**, `13,109` frames (`608.8s` speech) | Zero Python at runtime |

## Components

| File | Output Binary / Artifact | Role |
|---|---|---|
| `st_loader.{h,c}` + `fish_s2_ar.{cuh,cu}` | `fish_s2_ar` | Dual-AR Qwen3-4B slow (36L) + fast audio decoder (4L) -> `[10, T]` uint32 codes |
| `export_dac_safetensors.py` | `codec_folded.safetensors` + `codec_manifest.json` | One-time offline streaming weight-norm folder (`codec.pth` -> 455 folded tensors, drops 6 runtime masks/RoPE buffers) |
| `fish_s2_dac.cu` | `fish_s2_dac` | Pure-CUDA `modded_dac_vq` decoder (`[10, T]` -> 44.1 kHz WAV) & encoder (`WAV` -> `[10, T]` for zero-shot voice cloning) |
| `fish_s2_cli.c` | `fish-s2-cli` | Headless C11 CLI orchestrator with built-in Qwen3 ByteLevel BPE tokenizer -> `FS2P` prompt -> `fish_s2_ar` -> `fish_s2_dac` |

## Build & One-Time Codec Export

```bash
export FISH_S2_BUILD_DIR=/var/tmp/fish-s2-cuda-build

# 1. One-time offline weight-norm folding of codec.pth (streaming, <400 MiB host RAM)
/path/to/python export_dac_safetensors.py \
  --input /path/to/fish-s2-pro/codec.pth \
  --output "${FISH_S2_BUILD_DIR}/codec_folded.safetensors" \
  --manifest "${FISH_S2_BUILD_DIR}/codec_manifest.json"

# 2. Build AR backbone, DAC vocoder, and headless CLI
bash build_ar.sh
bash build_dac.sh
```

## Standalone CLI Contract

### 1. End-to-End Headless TTS (`fish-s2-cli`)

```bash
# Direct text-to-speech (built-in C BPE tokenizer -> FS2P -> fish_s2_ar -> fish_s2_dac)
/var/tmp/fish-s2-cuda-build/fish-s2-cli \
  --model-dir /path/to/fish-s2-pro \
  --codec /var/tmp/fish-s2-cuda-build/codec_folded.safetensors \
  --text "Hello from standalone CUDA Fish Audio S2 Pro." \
  --out output.wav

# Zero-shot voice cloning from reference WAV + transcript
/var/tmp/fish-s2-cuda-build/fish-s2-cli \
  --model-dir /path/to/fish-s2-pro \
  --codec /var/tmp/fish-s2-cuda-build/codec_folded.safetensors \
  --ref-audio reference.wav \
  --ref-text "Transcript of the reference voice clip." \
  --text "Target speech rendered in the cloned voice." \
  --out cloned.wav

# Pre-tokenized prompt binary (FS2P [11, T] or raw int32[T] + optional --ref-codes)
/var/tmp/fish-s2-cuda-build/fish-s2-cli \
  --model-dir /path/to/fish-s2-pro \
  --codec /var/tmp/fish-s2-cuda-build/codec_folded.safetensors \
  --prompt-tokens prompt.fs2p \
  --out output.wav

# Single-load batch Dual-AR inference (TSV lines: prompt.fs2p\tout_codes.bin\tseed\tmax_steps)
/var/tmp/fish-s2-cuda-build/fish_s2_ar \
  --model-dir /path/to/fish-s2-pro \
  --batch /var/tmp/fish-s2-cuda-build/batch.tsv \
  --max-seq-len 2560 --temp 0.82 --top-p 0.84 --top-k 50 --rep-penalty 1.12
```

> **Expressive Prosody Tip:** Fish Audio S2 Pro supports 15,000+ free-form inline `[tag]` directives directly inside `--text` (e.g., `[warm conversational tone]`, `[excited]`, `[surprised]`, `[emphasis]`, `[short pause]`, `[low voice]`, `[chuckle]`, `[pitch up]`) — passed verbatim by `fish-s2-cli`'s C11 BPE tokenizer!

Key sampling & mode flags:
- `--max-steps <N>` (default `1024`; 21.53 frames/sec = 2048 samples @ 44.1 kHz per frame)
- `--temp <f>` (`0.7`), `--top-p <f>` (`0.7`), `--top-k <N>` (`30`), `--rep-penalty <f>` (`1.2`), `--seed <u64>` (`42`)
- `--greedy` (deterministic argmax), `--exact` (PyTorch-matching BF16/FP32 rounding oracle)
- `--tokenize-only <out.fs2p>` (pure-CPU C BPE prompt generation without launching GPU binaries)
- `--work-dir <dir>` (intermediate scratch directory; defaults to binary directory, refuses `/tmp`)

### 2. Standalone DAC Audio Vocoder (`fish_s2_dac`)

```bash
# Decode [10, T] codes (raw uint32[10, T], FS2C headered binary, or NumPy .npy) -> 44.1 kHz 16-bit PCM WAV
/var/tmp/fish-s2-cuda-build/fish_s2_dac \
  --codec /var/tmp/fish-s2-cuda-build/codec_folded.safetensors \
  --codes gen_codes.bin \
  --out output.wav \
  [--out-f32 output.f32] [--exact|--rope-fp32]

# Encode 44.1 kHz WAV -> raw uint32[10, T] codes (directly accepted by fish_s2_ar --ref-codes)
/var/tmp/fish-s2-cuda-build/fish_s2_dac \
  --codec /var/tmp/fish-s2-cuda-build/codec_folded.safetensors \
  --encode reference.wav \
  --out-codes ref_codes.bin

# Self-test timing, VmHWM, VRAM, and waveform sanity
/var/tmp/fish-s2-cuda-build/fish_s2_dac \
  --codec /var/tmp/fish-s2-cuda-build/codec_folded.safetensors \
  --self-test [--self-test-frames 16] [--out selftest.wav] [--self-test-roundtrip]
```

## Binary Interop Formats

- **`FS2P` prompt file**: 16-byte header `{ uint32 magic=0x50325346 ("FS2P"), uint32 version=1, uint32 n_rows=11, uint32 seq_len=T }` followed by `[11, T]` row-major `int32` (row 0 = slow token IDs, rows 1..10 = codebook indices 0..9, zero for text positions).
- **Codes file**: raw `[10, T]` row-major `uint32` (40 bytes/frame), `FS2C` headered binary (`{ 0x43325346, 10, T, 0 }` + `[10, T]` uint32), or standard NumPy `.npy` (`[10, T]` or `[1, 10, T]`).

## Architecture Verification (`modded_dac_vq`)

- **Decoder (214 tensors, ~717 MiB fp32 VRAM)**:
  - RVQ: 1 semantic codebook (`4096 x 8` -> `out_proj 8->1024`) + 9 residual codebooks (`1024 x 8` -> `out_proj 8->1024`)
  - `quantizer.post_module`: 8-layer causal `WindowLimitedTransformer` (`dim=1024, n_head=16, head_dim=64, inter=3072, window=128, rope_base=10000` interleaved, `RMSNorm eps=1e-5`, `LayerScale`)
  - `quantizer.upsample`: 2x (`CausalTransConv1d(1024->1024, k=2, s=2)` + `ConvNeXtBlock(dw k=7 causal, LayerNorm eps=1e-6, pw 1024->4096->1024 exact erf GELU, LayerScale gamma)`)
  - `decoder.model`: `CausalConv1d(1024->1536, k=7)` -> 4x `DecoderBlock` (`rates=[8,8,4,2]`, `Snake1d(x + sin^2(a*x)/(a+1e-9))`, `CausalTransConv1d(k=2s, s=s)` with causal right-unpad `K-S`, 3x `ResidualUnit` with dilations `[1,3,9]`) -> `Snake1d(96)` -> `CausalConv1d(96->1, k=7)` -> `Tanh`
- **Encoder (241 additional tensors, loaded only on `--encode` / `--self-test-roundtrip`)**:
  - `encoder.block`: `CausalConv1d(1->64, k=7)` -> 4x `EncoderBlock` (`rates=[2,4,8,8]`, 3x `ResidualUnit`, `Snake1d`, `CausalConv1d(k=2s, s=s)`, plus 4-layer `WindowLimitedTransformer(win=512)` on block 4) -> `Snake1d(1024)` -> `CausalConv1d(1024->1024, k=3)` -> 2x `quantizer.downsample` -> 8-layer `quantizer.pre_module(win=128)` -> L2-normalized RVQ nearest-neighbor quantization.
