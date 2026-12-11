#!/usr/bin/env python3
"""
voice_cast.py — Multi-character zero-shot voice casting orchestrator for Video Cortex.

Reads a cast script JSON (Narrator + Character speakers with Fish S2 Pro inline [tags]),
invokes `fish-s2-cli` per line (or runs in `--dry-run` / `--placeholder` mode for
early timing & storyboard prototyping without GPU weights), and emits:
  1. `voice_tracks.json` (drop-in for `FilmIr.audio_map.voice_tracks`)
  2. `timeline.json` (scene & word-level timing cues compatible with `wordFrame()`)
"""
from __future__ import annotations

import argparse
import json
import math
import pathlib
import re
import subprocess
import sys
import wave
from typing import Any


def wav_duration_sec(path: pathlib.Path) -> float:
    try:
        with wave.open(str(path), "rb") as wf:
            return wf.getnframes() / float(max(1, wf.getframerate()))
    except wave.Error:
        res = subprocess.run(
            ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "default=nk=1:nw=1", str(path)],
            capture_output=True,
            text=True,
            check=True,
        )
        return float(res.stdout.strip())


def strip_prosody_tags(text: str) -> str:
    return " ".join(re.sub(r"\[[^\]]+\]", " ", text).split())


def estimate_word_cues(spoken: str, duration_sec: float, fps: int) -> list[dict[str, Any]]:
    words = [w for w in spoken.split() if w.strip()]
    if not words:
        return []
    weights = [max(2, len(re.sub(r"[^A-Za-z0-9]", "", w))) for w in words]
    total_w = float(sum(weights))
    cur = 0.0
    cues = []
    for w, wt in zip(words, weights):
        t = (cur / total_w) * duration_sec
        cues.append({"w": w, "t": round(t, 3), "f": int(round(t * fps))})
        cur += wt
    return cues


def write_placeholder_wav(path: pathlib.Path, duration_sec: float, speaker_idx: int) -> None:
    """Write a soft, distinct-pitch vocal cadence tone when `--placeholder` is used for timing dry-runs."""
    sr = 48000
    n = max(1, int(round(duration_sec * sr)))
    base_hz = 135.0 + (speaker_idx % 5) * 42.0
    import array

    buf = array.array("h")
    for i in range(n):
        t = i / sr
        env = min(1.0, t / 0.04) * min(1.0, (duration_sec - t) / 0.06)
        syllable = 0.55 + 0.45 * math.sin(2.0 * math.pi * 3.8 * t)
        val = math.sin(2.0 * math.pi * base_hz * t) * 0.22 * env * syllable
        buf.append(int(max(-32767, min(32767, val * 32767))))
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(buf.tobytes())


def main() -> int:
    ap = argparse.ArgumentParser(description="Multi-character Fish S2 Pro voice casting for Video Cortex")
    ap.add_argument("--script", required=True, help="Input cast script JSON")
    ap.add_argument("--out-dir", required=True, help="Output directory for WAV clips, voice_tracks.json, timeline.json")
    ap.add_argument("--model-dir", default="", help="Path to Fish Audio S2 Pro model weights")
    ap.add_argument("--codec", default="/var/tmp/fish-s2-cuda-build/codec_folded.safetensors")
    ap.add_argument("--cli-bin", default="/var/tmp/fish-s2-cuda-build/fish-s2-cli")
    ap.add_argument("--placeholder", action="store_true", help="Synthesize timed placeholder stems (no GPU weights required)")
    ap.add_argument("--dry-run", action="store_true", help="Print planned commands and estimated timeline without synthesizing")
    args = ap.parse_args()

    script_path = pathlib.Path(args.script)
    data = json.loads(script_path.read_text())
    fps = int(data.get("fps", 30))
    width = int(data.get("width", 1080))
    height = int(data.get("height", 1920))
    cast: dict[str, dict[str, Any]] = data.get("cast", {})
    lines: list[dict[str, Any]] = data.get("lines", [])

    out_dir = pathlib.Path(args.out_dir)
    clips_dir = out_dir / "clips"
    clips_dir.mkdir(parents=True, exist_ok=True)

    speaker_order = list(cast.keys())
    voice_tracks: list[dict[str, Any]] = []
    timeline_scenes: list[dict[str, Any]] = []
    cursor_sec = 0.0

    for idx, line in enumerate(lines):
        raw_lid = str(line.get("id") or f"line_{idx + 1:02d}")
        lid = re.sub(r"[^A-Za-z0-9._-]", "_", raw_lid).lstrip(".") or f"line_{idx + 1:02d}"
        scene_id = line.get("scene_id") or lid
        speaker = line.get("speaker") or "narrator"
        sp_cfg = cast.get(speaker, {})
        raw_text = str(line.get("text", "")).strip()
        spoken = strip_prosody_tags(raw_text)
        pause_after = float(line.get("pause_after_sec", 0.30))
        wav_path = clips_dir / f"{lid}.wav"

        est_dur = max(1.2, len(spoken.split()) / 2.55)
        if args.dry_run:
            dur = est_dur
            print(f"[dry-run] {lid} ({speaker}): ~{dur:.2f}s -> {wav_path}")
        elif args.placeholder:
            dur = float(line.get("duration_sec", est_dur))
            sp_idx = speaker_order.index(speaker) if speaker in speaker_order else idx
            write_placeholder_wav(wav_path, dur, sp_idx)
        else:
            if not args.model_dir:
                print("ERROR: --model-dir is required unless --placeholder or --dry-run is set", file=sys.stderr)
                return 2
            cmd = [
                args.cli_bin,
                "--model-dir", args.model_dir,
                "--codec", args.codec,
                "--text", raw_text,
                "--out", str(wav_path),
            ]
            if sp_cfg.get("ref_audio"):
                cmd.extend(["--ref-audio", str(sp_cfg["ref_audio"])])
            if sp_cfg.get("ref_text"):
                cmd.extend(["--ref-text", str(sp_cfg["ref_text"])])
            print(f"[fish-s2-cli] {lid} ({speaker}) -> {wav_path.name}")
            subprocess.run(cmd, check=True)
            dur = wav_duration_sec(wav_path)

        voice_tracks.append(
            {
                "wav": str(wav_path.resolve()),
                "start_sec": round(cursor_sec, 4),
                "gain": float(sp_cfg.get("gain", 0.95)),
                "pan": float(sp_cfg.get("pan", 0.0)),
                "speaker": speaker,
                "profile": sp_cfg.get("profile", "narrator_warm"),
            }
        )

        scene_dur = dur + pause_after
        start_f = int(round(cursor_sec * fps))
        dur_f = max(1, int(round(scene_dur * fps)))
        timeline_scenes.append(
            {
                "index": idx,
                "id": scene_id,
                "title": line.get("title") or scene_id,
                "startSec": round(cursor_sec, 4),
                "speechStartSec": round(cursor_sec, 4),
                "speechEndSec": round(cursor_sec + dur, 4),
                "endSec": round(cursor_sec + scene_dur, 4),
                "durationSec": round(scene_dur, 4),
                "startFrame": start_f,
                "speechStartFrame": start_f,
                "speechEndFrame": int(round((cursor_sec + dur) * fps)),
                "endFrame": start_f + dur_f,
                "durationInFrames": dur_f,
                "spokenText": spoken,
                "words": estimate_word_cues(spoken, dur, fps),
            }
        )
        cursor_sec += scene_dur

    tracks_out = out_dir / "voice_tracks.json"
    timeline_out = out_dir / "timeline.json"
    tracks_out.write_text(json.dumps(voice_tracks, indent=2) + "\n")
    timeline_out.write_text(
        json.dumps(
            {
                "fps": fps,
                "width": width,
                "height": height,
                "voice": "Video Cortex Fish S2 Pro Multi-Cast",
                "totalSec": round(cursor_sec, 4),
                "totalFrames": int(round(cursor_sec * fps)),
                "scenes": timeline_scenes,
            },
            indent=2,
        )
        + "\n"
    )
    print(f"voice_cast complete: {len(voice_tracks)} clips ({cursor_sec:.2f}s total)")
    print(f"  voice_tracks: {tracks_out}")
    print(f"  timeline:     {timeline_out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
