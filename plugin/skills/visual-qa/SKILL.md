---
name: video-cortex-visual-qa
description: Broadcast visual & audio QA verification for Video Cortex storyboards and final MP4 renders — decode integrity, loudness/peak checks, blank/clipped-frame detection, safe-zone check, and contact-sheet inspection.
---

# Visual & Broadcast QA Skill

Never declare a render done without running automated telemetry + visual contact-sheet inspection.

## Run QA Gate (`plugin/tools/qa_frames.py`)

```bash
python3 plugin/tools/qa_frames.py /var/tmp/final.mp4 \
  --sheet /var/tmp/final_qa_sheet.png \
  --json
```

## Mandatory Pass Criteria
1. **Decode Integrity:** `ffmpeg -v error -xerror -i <mp4> -f null -` exits `0` (`DECODE_OK`).
2. **Dimensions & Cadence:** Exact target width×height (`1080x1920` or `1920x1080`), exact `fps`, `yuv420p`, `+faststart`.
3. **Audio Loudness:** Present stereo 48 kHz AAC stream, `max_volume <= -0.3 dB` (zero hard clipping), `mean_volume` between `-26 dB` and `-12 dB` for documentary mix.
4. **Frame Health:** Zero unintentional all-black/blank hero frames, healthy luminance & contrast spread, no clipped captions outside safe margins (check `storyboard` Safe Zones overlay & `final_qa_sheet.png`).
