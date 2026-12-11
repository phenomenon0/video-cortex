# Video Cortex Director Plugin

Multi-skill agentic documentary & technical film director plugin built around **Video Cortex** (`vello-motion` + `fish-s2-cuda`).

## Why 5 Skills + Visual Storyboard (Not One `SKILL.md`)

A single prompt cannot simultaneously ground historical archives, cast multi-character cloned voices, direct 3D camera optics & physical Foley, and let a human steer framing before burning a final render. This plugin splits production into 5 coordinated skills + 4 executable CLI tools:

| Skill | Responsibility | Backing Tool |
|---|---|---|
| [`skills/director`](skills/director/SKILL.md) | Staged production orchestrator + mandatory Visual Storyboard approval gate | `video-cortex storyboard` & `render` |
| [`skills/archive-researcher`](skills/archive-researcher/SKILL.md) | Real Wikimedia Commons / Library of Congress / Internet Archive search, attribution & alpha cutout matting | [`tools/archive_fetch.py`](tools/archive_fetch.py) |
| [`skills/script-and-voice`](skills/script-and-voice/SKILL.md) | Multi-speaker script + local pure-CUDA Fish S2 Pro zero-shot voice cloning + timeline alignment | [`tools/voice_cast.py`](tools/voice_cast.py) |
| [`skills/scene-choreographer`](skills/scene-choreographer/SKILL.md) | 2.5D/3D PBR cinema staging, rack-focus DoF, `.glb` props, Vello callouts & modal Foley | `video-cortex` + `bridge/tsx_to_ir.mjs` |
| [`skills/visual-qa`](skills/visual-qa/SKILL.md) | Decode check, loudness/peak audit, blank-frame check & visual contact sheet | [`tools/qa_frames.py`](tools/qa_frames.py) |

Plus the live **Visual Storyboard & Direction Studio** server: [`tools/storyboard_server.py`](tools/storyboard_server.py).

## Quick Start

```bash
# 0. Native zero-dependency MCP Server (wired into .claude-plugin/plugin.json)
video-cortex mcp                             # stdio JSON-RPC 2.0 MCP (9 typed studio tools)
video-cortex catalog --json                  # machine-readable capability catalog

# 1. Stage 1: Visual Pre-Production Moodboard (Style, Character, Set, Reference Videos/Movies + GPU Look Specimens)
python3 plugin/tools/moodboard_curate.py curate \
  --title "The 1963 Clutch" \
  --out-dir /var/tmp/vc-moodboard \
  --style-query "1960s italian automotive workshop tungsten" \
  --character-query "1960s italian engineer portrait" \
  --set-query "vintage mechanical workshop drafting table" \
  --video-url "https://www.youtube.com/watch?v=..."

# 2. Stage 2: Visual Storyboard & Direction Studio (HTML page + contact sheet + live re-preview)
video-cortex storyboard \
  --ir crates/vello-motion/examples/cinema_doc_showcase.json \
  --out-dir /var/tmp/vc-storyboard \
  --title "The 1963 Clutch — Cinema Showcase"

# 2. (Optional) Launch live Direction Studio to edit camera/focus/pacing/notes & re-preview live
python3 plugin/tools/storyboard_server.py \
  --ir crates/vello-motion/examples/cinema_doc_showcase.json \
  --out-dir /var/tmp/vc-storyboard \
  --bin /var/tmp/video-cortex-target/release/video-cortex \
  --port 8765

# 3. Apply exported direction.json offline & render full 1080p NVENC film
video-cortex storyboard \
  --ir crates/vello-motion/examples/cinema_doc_showcase.json \
  --apply-direction /var/tmp/vc-storyboard/direction.json \
  --out-ir /var/tmp/vc-storyboard/directed.json \
  --out-dir /var/tmp/vc-storyboard

video-cortex render \
  --ir /var/tmp/vc-storyboard/directed.json \
  --out /var/tmp/vc-storyboard/final.mp4 \
  --cache-dir /var/tmp/vc-cache

# 4. Run broadcast QA gate
python3 plugin/tools/qa_frames.py /var/tmp/vc-storyboard/final.mp4
```

## Installing as a Claude Code / Antigravity Plugin

- **Claude Code:** point `/plugin` at `/home/omen/video-cortex/plugin` (contains `.claude-plugin/plugin.json`).
- **Antigravity / Codex:** symlink any or all directories in `plugin/skills/*` into `~/.agents/skills/`.
