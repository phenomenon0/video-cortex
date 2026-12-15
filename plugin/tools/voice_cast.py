#!/usr/bin/env python3
"""
voice_cast.py — Multi-character zero-shot voice casting orchestrator for Video Cortex.

Reads a cast script JSON (Narrator + Character speakers with Fish S2 Pro inline [tags]),
runs single-load pure-CUDA Fish S2 Pro batch synthesis (`fish-s2-cli --tokenize-only` ->
`fish_s2_ar --batch` -> `fish_s2_dac`, loading the 8.7 GiB weights ONCE for the whole film)
or falls back to per-line `fish-s2-cli` / `--placeholder` / `--dry-run`, detects real vocal
RMS onset/offset bounds, and emits:
  1. `voice_tracks.json` (drop-in for `FilmIr.audio_map.voice_tracks`)
  2. `timeline.json` (scene & word-level timing cues compatible with `wordFrame()`)
"""
from __future__ import annotations

import argparse
import array
import json
import math
import os
import pathlib
import re
import subprocess
import sys
import wave
from typing import Any


DEFAULT_MODEL_CANDIDATES = [
    os.environ.get("FISH_S2_MODEL_DIR", ""),
    "/home/omen/models/fish-s2-pro",
]


def resolve_model_dir(explicit: str) -> str:
    if explicit and pathlib.Path(explicit).is_dir():
        return explicit
    for cand in DEFAULT_MODEL_CANDIDATES:
        if cand and pathlib.Path(cand).is_dir():
            return cand
    return explicit


def wav_duration_sec(path: pathlib.Path) -> float:
    try:
        with wave.open(str(path), "rb") as wf:
            return wf.getnframes() / float(max(1, wf.getframerate()))
    except wave.Error:
        res = subprocess.run(
            [
                "ffprobe",
                "-v",
                "error",
                "-show_entries",
                "format=duration",
                "-of",
                "default=nk=1:nw=1",
                str(path),
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        return float(res.stdout.strip())


def detect_speech_bounds_sec(path: pathlib.Path, total_dur: float) -> tuple[float, float]:
    """Scan 20ms RMS windows on a 16-bit PCM WAV to find true speech onset & offset."""
    try:
        with wave.open(str(path), "rb") as wf:
            sr = wf.getframerate()
            ch = wf.getnchannels()
            sw = wf.getsampwidth()
            if sw != 2 or sr <= 0:
                return (0.0, total_dur)
            raw = wf.readframes(wf.getnframes())
    except Exception:
        return (0.0, total_dur)

    samples = array.array("h")
    samples.frombytes(raw)
    if sys.byteorder == "big":
        samples.byteswap()
    if not samples:
        return (0.0, total_dur)

    if ch > 1:
        mono = samples[0::ch]
    else:
        mono = samples

    win = max(1, int(sr * 0.02))
    rms_vals: list[float] = []
    for i in range(0, len(mono), win):
        chunk = mono[i : i + win]
        if not chunk:
            break
        acc = sum(float(s) * float(s) for s in chunk)
        rms_vals.append(math.sqrt(acc / len(chunk)) / 32768.0)

    if not rms_vals:
        return (0.0, total_dur)

    peak = max(rms_vals)
    if peak < 1e-4:
        return (0.0, total_dur)

    thresh = max(0.012, peak * 0.08)
    first_idx = 0
    for idx, val in enumerate(rms_vals):
        if val >= thresh:
            first_idx = max(0, idx - 1)
            break
    last_idx = len(rms_vals) - 1
    for idx in range(len(rms_vals) - 1, -1, -1):
        if rms_vals[idx] >= thresh:
            last_idx = min(len(rms_vals) - 1, idx + 2)
            break

    start_s = min(total_dur, first_idx * 0.02)
    end_s = min(total_dur, (last_idx + 1) * 0.02)
    if end_s - start_s < 0.15:
        return (0.0, total_dur)
    return (start_s, end_s)


def strip_prosody_tags(text: str) -> str:
    return " ".join(re.sub(r"\[[^\]]+\]", " ", text).split())


def estimate_word_cues(
    spoken: str,
    speech_start_offset: float,
    speech_span_sec: float,
    fps: int,
) -> list[dict[str, Any]]:
    words = [w for w in spoken.split() if w.strip()]
    if not words:
        return []
    weights = []
    for w in words:
        clean = re.sub(r"[^A-Za-z0-9]", "", w)
        wt = max(2.0, float(len(clean)))
        if w.endswith((",", ";", "—", ":")):
            wt += 2.2
        elif w.endswith((".", "!", "?")):
            wt += 3.5
        weights.append(wt)
    total_w = float(sum(weights))
    cur = 0.0
    cues = []
    for w, wt in zip(words, weights):
        t = speech_start_offset + (cur / total_w) * max(0.05, speech_span_sec)
        cues.append({"w": w, "t": round(t, 3), "f": int(round(t * fps))})
        cur += wt
    return cues


def write_placeholder_wav(path: pathlib.Path, duration_sec: float, speaker_idx: int) -> None:
    """Write a soft, distinct-pitch vocal cadence tone when `--placeholder` is used for timing dry-runs."""
    sr = 48000
    n = max(1, int(round(duration_sec * sr)))
    base_hz = 135.0 + (speaker_idx % 5) * 42.0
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


def safe_work_dir(out_dir: pathlib.Path) -> pathlib.Path:
    """Ensure fish-s2-cli scratch work dir is NEVER under /tmp (RAM tmpfs)."""
    resolved = out_dir.resolve()
    if str(resolved).startswith("/tmp/"):
        wdir = pathlib.Path("/var/tmp/fish-s2-cuda-build/vc_voice_work")
    else:
        wdir = resolved / "_work"
    wdir.mkdir(parents=True, exist_ok=True)
    return wdir


def run_single_load_batch(
    lines_meta: list[dict[str, Any]],
    cast: dict[str, dict[str, Any]],
    model_dir: str,
    codec: str,
    cli_bin: str,
    ar_bin: str,
    dac_bin: str,
    work_dir: pathlib.Path,
    temp: float,
    top_p: float,
    top_k: int,
    rep_penalty: float,
    base_seed: int,
) -> None:
    """Single-load Fish S2 Pro pure-CUDA batch synthesis (loads 8.7 GiB AR weights ONCE)."""
    # 1. Encode each unique speaker reference WAV once via fish_s2_dac
    speaker_ref_codes: dict[str, pathlib.Path] = {}
    for sp, cfg in cast.items():
        ref_audio = cfg.get("ref_audio")
        if ref_audio and pathlib.Path(ref_audio).is_file():
            safe_sp = re.sub(r"[^A-Za-z0-9._-]", "_", sp) or "speaker"
            ref_codes = work_dir / f"ref_{safe_sp}.codes.bin"
            subprocess.run(
                [
                    dac_bin,
                    "--codec",
                    codec,
                    "--encode",
                    str(ref_audio),
                    "--out-codes",
                    str(ref_codes),
                ],
                check=True,
                stdout=sys.stderr,
            )
            speaker_ref_codes[sp] = ref_codes

    # 2. Pure-CPU C11 BPE tokenization of all lines -> FS2P prompt binaries + batch.tsv
    batch_rows: list[str] = []
    for idx, item in enumerate(lines_meta):
        lid = item["lid"]
        sp = item["speaker"]
        sp_cfg = cast.get(sp, {})
        prompt_path = work_dir / f"{lid}.fs2p"
        codes_path = work_dir / f"{lid}.codes.bin"
        item["codes_path"] = codes_path

        tok_cmd = [
            cli_bin,
            "--model-dir",
            model_dir,
            "--codec",
            codec,
            "--work-dir",
            str(work_dir),
            "--text",
            item["raw_text"],
            "--tokenize-only",
            str(prompt_path),
        ]
        if sp in speaker_ref_codes:
            tok_cmd.extend(["--ref-codes", str(speaker_ref_codes[sp])])
            if sp_cfg.get("ref_text"):
                tok_cmd.extend(["--ref-text", str(sp_cfg["ref_text"])])
        subprocess.run(tok_cmd, check=True, stdout=sys.stderr)

        est_words = max(1, len(item["spoken"].split()))
        # Fish S2 DAC runs at 21.53 frames/sec (~2.4 words/sec => ~9 frames/word + generous headroom)
        max_steps = int(item.get("max_steps") or max(140, min(960, int(est_words * 16 + 80))))
        seed = int(item.get("seed") or (base_seed + idx * 17))
        batch_rows.append(f"{prompt_path}\t{codes_path}\t{seed}\t{max_steps}")

    batch_tsv = work_dir / "batch.tsv"
    batch_tsv.write_text("\n".join(batch_rows) + "\n", encoding="utf-8")

    # 3. Single-load Dual-AR synthesis for EVERY line in one GPU pass
    ar_cmd = [
        ar_bin,
        "--model-dir",
        model_dir,
        "--batch",
        str(batch_tsv),
        "--max-seq-len",
        "2560",
        "--temp",
        f"{temp:.3f}",
        "--top-p",
        f"{top_p:.3f}",
        "--top-k",
        str(top_k),
        "--rep-penalty",
        f"{rep_penalty:.3f}",
    ]
    print(f"[voice_cast] Running single-load Fish S2 Pro batch AR ({len(lines_meta)} lines)...", file=sys.stderr)
    subprocess.run(ar_cmd, check=True, stdout=sys.stderr)

    # 4. Pure-CUDA DAC vocoder decode (39x realtime)
    for item in lines_meta:
        subprocess.run(
            [
                dac_bin,
                "--codec",
                codec,
                "--codes",
                str(item["codes_path"]),
                "--out",
                str(item["wav_path"]),
            ],
            check=True,
            stdout=sys.stderr,
        )


def main() -> int:
    ap = argparse.ArgumentParser(description="Multi-character Fish S2 Pro voice casting for Video Cortex")
    ap.add_argument("--script", required=True, help="Input cast script JSON")
    ap.add_argument("--out-dir", required=True, help="Output directory for WAV clips, voice_tracks.json, timeline.json")
    ap.add_argument("--model-dir", default="", help="Path to Fish Audio S2 Pro model weights (auto-detects FISH_S2_MODEL_DIR)")
    ap.add_argument("--codec", default="/var/tmp/fish-s2-cuda-build/codec_folded.safetensors")
    ap.add_argument("--cli-bin", default="/var/tmp/fish-s2-cuda-build/fish-s2-cli")
    ap.add_argument("--ar-bin", default="/var/tmp/fish-s2-cuda-build/fish_s2_ar")
    ap.add_argument("--dac-bin", default="/var/tmp/fish-s2-cuda-build/fish_s2_dac")
    ap.add_argument("--no-batch", action="store_true", help="Disable single-load AR --batch and call fish-s2-cli per line")
    ap.add_argument("--temp", type=float, default=0.72)
    ap.add_argument("--top-p", type=float, default=0.78)
    ap.add_argument("--top-k", type=int, default=35)
    ap.add_argument("--rep-penalty", type=float, default=1.16)
    ap.add_argument("--seed", type=int, default=1963)
    ap.add_argument("--placeholder", action="store_true", help="Synthesize timed placeholder stems (no GPU weights required)")
    ap.add_argument("--dry-run", action="store_true", help="Print planned commands and estimated timeline without synthesizing")
    ap.add_argument("--json", action="store_true", help="Emit machine-readable summary JSON to stdout")
    args = ap.parse_args()

    script_path = pathlib.Path(args.script)
    data = json.loads(script_path.read_text(encoding="utf-8"))
    fps = int(data.get("fps", 30))
    width = int(data.get("width", 1080))
    height = int(data.get("height", 1920))
    cast: dict[str, dict[str, Any]] = data.get("cast", {})
    lines: list[dict[str, Any]] = data.get("lines", [])

    out_dir = pathlib.Path(args.out_dir)
    clips_dir = out_dir / "clips"
    clips_dir.mkdir(parents=True, exist_ok=True)

    model_dir = resolve_model_dir(args.model_dir)
    speaker_order = list(cast.keys())

    lines_meta: list[dict[str, Any]] = []
    for idx, line in enumerate(lines):
        raw_lid = str(line.get("id") or f"line_{idx + 1:02d}")
        lid = re.sub(r"[^A-Za-z0-9._-]", "_", raw_lid).lstrip(".") or f"line_{idx + 1:02d}"
        raw_text = str(line.get("text", "")).strip()
        spoken = strip_prosody_tags(raw_text)
        lines_meta.append(
            {
                "idx": idx,
                "lid": lid,
                "scene_id": line.get("scene_id") or lid,
                "title": line.get("title") or line.get("scene_id") or lid,
                "speaker": line.get("speaker") or "narrator",
                "raw_text": raw_text,
                "spoken": spoken,
                "pause_after": float(line.get("pause_after_sec", 0.30)),
                "duration_override": line.get("duration_sec"),
                "start_sec_override": line.get("start_sec"),
                "max_steps": line.get("max_steps"),
                "seed": line.get("seed"),
                "wav_path": clips_dir / f"{lid}.wav",
            }
        )

    mode = "fish_s2_batch"
    if args.dry_run:
        mode = "dry_run"
    elif args.placeholder:
        mode = "placeholder"
        for item in lines_meta:
            est_dur = max(1.2, len(item["spoken"].split()) / 2.55)
            dur = float(item["duration_override"] or est_dur)
            sp = item["speaker"]
            sp_idx = speaker_order.index(sp) if sp in speaker_order else item["idx"]
            write_placeholder_wav(item["wav_path"], dur, sp_idx)
    else:
        if not model_dir or not pathlib.Path(model_dir).is_dir():
            print(
                "ERROR: Fish S2 Pro --model-dir not found (set --model-dir or FISH_S2_MODEL_DIR, or pass --placeholder)",
                file=sys.stderr,
            )
            return 2
        can_batch = (
            not args.no_batch
            and pathlib.Path(args.ar_bin).is_file()
            and pathlib.Path(args.dac_bin).is_file()
            and pathlib.Path(args.cli_bin).is_file()
        )
        if can_batch:
            work_dir = safe_work_dir(out_dir)
            run_single_load_batch(
                lines_meta=lines_meta,
                cast=cast,
                model_dir=model_dir,
                codec=args.codec,
                cli_bin=args.cli_bin,
                ar_bin=args.ar_bin,
                dac_bin=args.dac_bin,
                work_dir=work_dir,
                temp=args.temp,
                top_p=args.top_p,
                top_k=args.top_k,
                rep_penalty=args.rep_penalty,
                base_seed=args.seed,
            )
        else:
            mode = "fish_s2_cli"
            work_dir = safe_work_dir(out_dir)
            for item in lines_meta:
                sp_cfg = cast.get(item["speaker"], {})
                cmd = [
                    args.cli_bin,
                    "--model-dir",
                    model_dir,
                    "--codec",
                    args.codec,
                    "--work-dir",
                    str(work_dir),
                    "--text",
                    item["raw_text"],
                    "--out",
                    str(item["wav_path"]),
                ]
                if sp_cfg.get("ref_audio"):
                    cmd.extend(["--ref-audio", str(sp_cfg["ref_audio"])])
                if sp_cfg.get("ref_text"):
                    cmd.extend(["--ref-text", str(sp_cfg["ref_text"])])
                print(f"[fish-s2-cli] {item['lid']} ({item['speaker']}) -> {item['wav_path'].name}", file=sys.stderr)
                subprocess.run(cmd, check=True, stdout=sys.stderr)

    voice_tracks: list[dict[str, Any]] = []
    timeline_scenes: list[dict[str, Any]] = []
    cursor_sec = 0.0

    for item in lines_meta:
        sp = item["speaker"]
        sp_cfg = cast.get(sp, {})
        wav_path: pathlib.Path = item["wav_path"]
        est_dur = max(1.2, len(item["spoken"].split()) / 2.55)
        if args.dry_run:
            dur = float(item["duration_override"] or est_dur)
            onset_off, offset_off = 0.0, dur
        else:
            dur = wav_duration_sec(wav_path)
            onset_off, offset_off = detect_speech_bounds_sec(wav_path, dur)

        start_sec = float(item["start_sec_override"]) if item["start_sec_override"] is not None else cursor_sec
        voice_tracks.append(
            {
                "wav": str(wav_path.resolve()),
                "start_sec": round(start_sec, 4),
                "gain": float(sp_cfg.get("gain", 0.96)),
                "pan": float(sp_cfg.get("pan", 0.0)),
                "speaker": sp,
                "profile": sp_cfg.get("profile", "narrator_warm"),
            }
        )

        scene_dur = dur + item["pause_after"]
        start_f = int(round(start_sec * fps))
        dur_f = max(1, int(round(scene_dur * fps)))
        speech_start_s = start_sec + onset_off
        speech_end_s = start_sec + offset_off
        timeline_scenes.append(
            {
                "index": item["idx"],
                "id": item["scene_id"],
                "title": item["title"],
                "speaker": sp,
                "startSec": round(start_sec, 4),
                "speechStartSec": round(speech_start_s, 4),
                "speechEndSec": round(speech_end_s, 4),
                "endSec": round(start_sec + scene_dur, 4),
                "durationSec": round(scene_dur, 4),
                "wavDurationSec": round(dur, 4),
                "startFrame": start_f,
                "speechStartFrame": int(round(speech_start_s * fps)),
                "speechEndFrame": int(round(speech_end_s * fps)),
                "endFrame": start_f + dur_f,
                "durationInFrames": dur_f,
                "spokenText": item["spoken"],
                "words": estimate_word_cues(item["spoken"], onset_off, max(0.15, offset_off - onset_off), fps),
            }
        )
        cursor_sec = max(cursor_sec, start_sec + scene_dur)

    tracks_out = out_dir / "voice_tracks.json"
    timeline_out = out_dir / "timeline.json"
    tracks_out.write_text(json.dumps(voice_tracks, indent=2) + "\n", encoding="utf-8")
    timeline_out.write_text(
        json.dumps(
            {
                "fps": fps,
                "width": width,
                "height": height,
                "voice": f"Video Cortex Fish S2 Pro ({mode})",
                "totalSec": round(cursor_sec, 4),
                "totalFrames": int(round(cursor_sec * fps)),
                "scenes": timeline_scenes,
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )

    summary = {
        "ok": True,
        "mode": mode,
        "clips": len(voice_tracks),
        "total_sec": round(cursor_sec, 3),
        "voice_tracks": str(tracks_out.resolve()),
        "timeline": str(timeline_out.resolve()),
    }
    if args.json:
        print(json.dumps(summary, indent=2))
    else:
        print(f"voice_cast complete ({mode}): {len(voice_tracks)} clips ({cursor_sec:.2f}s total)")
        print(f"  voice_tracks: {tracks_out}")
        print(f"  timeline:     {timeline_out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
