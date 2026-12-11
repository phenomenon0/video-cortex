#!/usr/bin/env python3
"""
qa_frames.py — Automated broadcast QA gate for Video Cortex renders.

Checks:
  1. `ffprobe` stream integrity (resolution, fps, pixel format, duration, audio stream)
  2. Strict decode verification (`ffmpeg -v error -xerror -i <mp4> -f null -`)
  3. Audio loudness & peak check (`volumedetect`: detects silence or clipping > -0.2 dB)
  4. Sampled frame visual telemetry (mean luminance, contrast std, blank-frame check)
  5. Optional stitched QA contact-sheet PNG for instant visual inspection
"""
from __future__ import annotations

import argparse
import json
import pathlib
import re
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image


def probe_media(mp4: pathlib.Path) -> dict:
    res = subprocess.run(
        [
            "ffprobe",
            "-v", "error",
            "-print_format", "json",
            "-show_format",
            "-show_streams",
            str(mp4),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    return json.loads(res.stdout)


def check_decode(mp4: pathlib.Path) -> tuple[bool, str]:
    res = subprocess.run(
        ["ffmpeg", "-v", "error", "-xerror", "-i", str(mp4), "-f", "null", "-"],
        capture_output=True,
        text=True,
    )
    return res.returncode == 0, res.stderr.strip()


def check_audio_levels(mp4: pathlib.Path) -> dict:
    res = subprocess.run(
        [
            "ffmpeg",
            "-hide_banner",
            "-i", str(mp4),
            "-af", "volumedetect",
            "-vn",
            "-f", "null",
            "-",
        ],
        capture_output=True,
        text=True,
    )
    text = res.stderr
    mean_m = re.search(r"mean_volume:\s*([-\d.]+)\s*dB", text)
    max_m = re.search(r"max_volume:\s*([-\d.]+)\s*dB", text)
    return {
        "mean_volume_db": float(mean_m.group(1)) if mean_m else None,
        "max_volume_db": float(max_m.group(1)) if max_m else None,
    }


def sample_frames_and_sheet(
    mp4: pathlib.Path, duration: float, count: int, sheet_out: pathlib.Path | None
) -> dict:
    stats = []
    tiles = []
    base_tmp = "/var/tmp" if pathlib.Path("/var/tmp").is_dir() else None
    with tempfile.TemporaryDirectory(prefix="vc_qa_", dir=base_tmp) as td:
        for i in range(count):
            frac = (i + 0.5) / count
            ts = max(0.0, min(duration - 0.04, duration * frac))
            frame_p = pathlib.Path(td) / f"f_{i:02d}.png"
            subprocess.run(
                [
                    "ffmpeg",
                    "-y",
                    "-hide_banner",
                    "-loglevel", "error",
                    "-ss", f"{ts:.3f}",
                    "-i", str(mp4),
                    "-frames:v", "1",
                    str(frame_p),
                ],
                check=True,
            )
            if not frame_p.exists():
                continue
            im = Image.open(frame_p).convert("RGB")
            arr = np.array(im, dtype=np.float32)
            luma = 0.2126 * arr[:, :, 0] + 0.7152 * arr[:, :, 1] + 0.0722 * arr[:, :, 2]
            mean_l = float(luma.mean())
            std_l = float(luma.std())
            stats.append(
                {
                    "time_sec": round(ts, 2),
                    "mean_luma": round(mean_l, 1),
                    "contrast_std": round(std_l, 1),
                    "is_blank": mean_l < 3.0 and std_l < 2.0,
                }
            )
            if sheet_out is not None:
                thumb_w = 320 if im.width >= im.height else 240
                thumb_h = int(round(thumb_w * im.height / im.width))
                tiles.append(im.resize((thumb_w, thumb_h), Image.Resampling.LANCZOS))

    if sheet_out is not None and tiles:
        tw, th = tiles[0].size
        cols = min(len(tiles), 4 if tw >= th else 5)
        rows = (len(tiles) + cols - 1) // cols
        pad = 12
        canvas = Image.new("RGB", (cols * tw + (cols + 1) * pad, rows * th + (rows + 1) * pad), (20, 20, 22))
        for idx, tile in enumerate(tiles):
            c = idx % cols
            r = idx // cols
            canvas.paste(tile, (pad + c * (tw + pad), pad + r * (th + pad)))
        sheet_out.parent.mkdir(parents=True, exist_ok=True)
        canvas.save(sheet_out)

    return {
        "sampled": len(stats),
        "blank_frames": sum(1 for s in stats if s["is_blank"]),
        "frames": stats,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Video Cortex broadcast QA verifier")
    ap.add_argument("mp4", help="Input MP4 file to inspect")
    ap.add_argument("--samples", type=int, default=8)
    ap.add_argument("--sheet", help="Optional path to save stitched QA contact sheet PNG")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    mp4 = pathlib.Path(args.mp4)
    if not mp4.is_file():
        print(f"ERROR: file not found: {mp4}", file=sys.stderr)
        return 2

    info = probe_media(mp4)
    vstream = next((s for s in info.get("streams", []) if s.get("codec_type") == "video"), None)
    astream = next((s for s in info.get("streams", []) if s.get("codec_type") == "audio"), None)
    dur = float((info.get("format") or {}).get("duration") or 0.0)
    decode_ok, decode_err = check_decode(mp4)
    audio_levels = check_audio_levels(mp4) if astream else {}
    visual = sample_frames_and_sheet(
        mp4, dur, max(2, args.samples), pathlib.Path(args.sheet) if args.sheet else None
    )

    issues = []
    if not decode_ok:
        issues.append(f"DECODE_FAILED: {decode_err}")
    if not vstream:
        issues.append("NO_VIDEO_STREAM")
    elif vstream.get("pix_fmt") != "yuv420p":
        issues.append(f"UNEXPECTED_PIX_FMT: {vstream.get('pix_fmt')}")
    if astream:
        max_db = audio_levels.get("max_volume_db")
        mean_db = audio_levels.get("mean_volume_db")
        if max_db is not None and max_db > -0.3:
            issues.append(f"AUDIO_CLIPPING_RISK: max_volume={max_db} dB")
        if mean_db is not None and mean_db < -60.0:
            issues.append(f"AUDIO_NEAR_SILENT: mean_volume={mean_db} dB")
    if visual["sampled"] == 0:
        issues.append("NO_FRAMES_SAMPLED")
    if visual["blank_frames"] > 0:
        issues.append(f"BLANK_FRAMES_DETECTED: {visual['blank_frames']}/{visual['sampled']}")

    report = {
        "file": str(mp4),
        "pass": len(issues) == 0,
        "decode_ok": decode_ok,
        "duration_sec": round(dur, 3),
        "video": {
            "codec": vstream.get("codec_name") if vstream else None,
            "width": vstream.get("width") if vstream else None,
            "height": vstream.get("height") if vstream else None,
            "pix_fmt": vstream.get("pix_fmt") if vstream else None,
            "fps": vstream.get("r_frame_rate") if vstream else None,
        },
        "audio": {
            "present": astream is not None,
            "codec": astream.get("codec_name") if astream else None,
            "sample_rate": astream.get("sample_rate") if astream else None,
            **audio_levels,
        },
        "visual": visual,
        "issues": issues,
    }

    if args.json:
        print(json.dumps(report, indent=2))
    else:
        status = "PASS" if report["pass"] else "FAIL"
        print(f"Video Cortex QA [{status}]: {mp4.name}")
        print(f"  video:  {report['video']['width']}x{report['video']['height']} {report['video']['codec']} ({report['video']['pix_fmt']}) @ {report['video']['fps']} · {dur:.2f}s · decode={'OK' if decode_ok else 'FAIL'}")
        if astream:
            print(f"  audio:  {report['audio']['codec']} {report['audio']['sample_rate']}Hz · mean={audio_levels.get('mean_volume_db')} dB · max={audio_levels.get('max_volume_db')} dB")
        print(f"  frames: {visual['sampled']} sampled, {visual['blank_frames']} blank")
        if args.sheet:
            print(f"  sheet:  {args.sheet}")
        for iss in issues:
            print(f"  [!] {iss}")
    return 0 if report["pass"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
