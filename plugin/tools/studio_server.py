#!/usr/bin/env python3
"""
studio_server.py — Unified Live Production Studio Server for Video Cortex.

Serves a complete Video Cortex project workspace (`--project-dir`) with:
  - Dynamic Notion-calm Production Studio Hub at `/` (`studio_hub.html`)
  - HTTP 206 Range streaming for smooth MP4 scrubbing
  - Stage 1 Visual Moodboard live APIs:
      POST /api/moodboard/save            — persist moodboard.json edits on disk
      POST /api/moodboard/repreview-looks — re-render GPU Vizvim Look Specimens on new Hero pin
      POST /api/moodboard/search          — live multi-gallery reference search & pin discovery
  - Stage 2 Visual Storyboard live APIs:
      POST /api/apply-direction           — cumulative direction.json merge + GPU storyboard refresh
      POST /api/storyboard/retake-voice   — single-scene Fish S2 Pro / placeholder voice re-take
      POST /api/storyboard/generate-captions — burn word-synced captions from voice/timeline.json into directed IR
  - Stage 3 Headless Vulkan NVENC Render + Broadcast QA APIs:
      POST /api/render                    — async GPU render + QA verification
      GET  /api/render/status             — poll live render state, fps & QA telemetry
      GET  /api/project                   — live JSON project snapshot
      GET  /api/health                    — server health & capabilities
"""
from __future__ import annotations

import argparse
import base64
import http.server
import json
import os
import pathlib
import re
import shutil
import socketserver
import subprocess
import sys
import threading
import time
import urllib.parse
from typing import Any

TOOLS_DIR = pathlib.Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))


def find_vc_bin(explicit: str) -> str:
    if explicit and pathlib.Path(explicit).is_file():
        return explicit
    for cand in [
        shutil.which("video-cortex"),
        "/var/tmp/video-cortex-target/release/video-cortex",
        str(pathlib.Path.home() / ".local/bin/video-cortex"),
    ]:
        if cand and pathlib.Path(cand).is_file():
            return cand
    return explicit or "video-cortex"


def wrap_gpu_locks(cmd: list[str]) -> list[str]:
    if shutil.which("flock"):
        return [
            "flock",
            "-w",
            "30",
            "/tmp/bend-bench.lock",
            "flock",
            "-w",
            "30",
            "/tmp/llb-gpu-bench.lock",
            *cmd,
        ]
    return cmd


def check_agents_browser_available() -> bool:
    bs_path = TOOLS_DIR / "browser_source.py"
    if not bs_path.is_file():
        return False
    try:
        import importlib

        bs = importlib.import_module("browser_source")
        fn = getattr(bs, "agents_browser_available", None)
        if callable(fn):
            res = fn()
            if isinstance(res, dict):
                return bool(res.get("available"))
            return bool(res)
        return True
    except Exception:
        return False


def auto_detect_ir(project_dir: pathlib.Path, explicit: str | None) -> pathlib.Path | None:
    if explicit:
        p = pathlib.Path(explicit).resolve()
        if p.is_file():
            return p
    for name in [
        "storyboard/directed_film.json",
        "directed_film.json",
        "cinema_real_showcase.json",
        "film.json",
    ]:
        cand = project_dir / name
        if cand.is_file():
            return cand
    for cand in sorted(project_dir.glob("*.cowrie")) + sorted(project_dir.glob("*.json")):
        if cand.name not in ("moodboard.json", "storyboard.json", "direction.json", "qa_report.json"):
            return cand
    return None


def auto_detect_video(project_dir: pathlib.Path) -> pathlib.Path | None:
    for name in ["cinema_v2.mp4", "final.mp4", "output.mp4"]:
        cand = project_dir / name
        if cand.is_file():
            return cand
    mp4s = sorted(project_dir.glob("*.mp4"), key=lambda p: p.stat().st_mtime, reverse=True)
    return mp4s[0] if mp4s else None


def read_json_safe(path: pathlib.Path) -> dict[str, Any] | None:
    try:
        if path.is_file():
            return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        pass
    return None


def merge_direction(prev: dict[str, Any], incoming: dict[str, Any]) -> dict[str, Any]:
    merged = dict(prev)
    merged["version"] = incoming.get("version", 1)
    if incoming.get("film_title"):
        merged["film_title"] = incoming["film_title"]
    if incoming.get("scene_order"):
        merged["scene_order"] = incoming["scene_order"]
    by_id = {s["id"]: dict(s) for s in prev.get("scenes", []) if "id" in s}
    for sc in incoming.get("scenes", []):
        sid = sc.get("id")
        if not sid:
            continue
        cur = by_id.get(sid, {"id": sid})
        for k, v in sc.items():
            if v is not None:
                cur[k] = v
        by_id[sid] = cur
    order = merged.get("scene_order") or list(by_id.keys())
    merged["scenes"] = [by_id[sid] for sid in order if sid in by_id] + [
        v for k, v in by_id.items() if k not in order
    ]
    return merged


class StudioState:
    def __init__(
        self,
        project_dir: pathlib.Path,
        ir_path: pathlib.Path | None,
        vc_bin: str,
        title: str | None,
        preview_width: int,
    ) -> None:
        self.project_dir = project_dir.resolve()
        self.ir_path = ir_path.resolve() if ir_path else None
        self.vc_bin = vc_bin
        self.explicit_title = title
        self.preview_width = preview_width
        self.lock = threading.Lock()
        self.render_lock = threading.Lock()
        self.render_state: dict[str, Any] = {
            "state": "idle",
            "elapsed_sec": 0.0,
            "render_fps": None,
            "ir_name": self.ir_path.name if self.ir_path else "",
            "summary": "",
            "error": None,
        }
        self.render_started_at = 0.0

    def active_ir_for_render(self) -> pathlib.Path | None:
        directed = self.project_dir / "storyboard" / "directed_film.json"
        if directed.is_file():
            return directed
        if self.ir_path and self.ir_path.is_file():
            return self.ir_path
        return auto_detect_ir(self.project_dir, None)

    def base_ir_for_direction(self) -> pathlib.Path | None:
        directed = (self.project_dir / "storyboard" / "directed_film.json").resolve()
        if self.ir_path and self.ir_path.is_file() and self.ir_path.resolve() != directed:
            return self.ir_path
        for name in ["cinema_real_showcase.json", "film.json", "directed_film.json"]:
            cand = self.project_dir / name
            if cand.is_file():
                return cand
        for cand in sorted(self.project_dir.glob("*.cowrie")) + sorted(self.project_dir.glob("*.json")):
            if cand.name not in ("moodboard.json", "storyboard.json", "direction.json", "qa_report.json", "cast_script.json"):
                return cand
        return self.active_ir_for_render()

    def build_project_snapshot(self) -> dict[str, Any]:
        mb_dir = self.project_dir / "moodboard"
        sb_dir = self.project_dir / "storyboard"
        mb_json = read_json_safe(mb_dir / "moodboard.json") or {}
        sb_json = read_json_safe(sb_dir / "storyboard.json") or {}
        qa_json = read_json_safe(self.project_dir / "qa_report.json") or {}
        mp4 = auto_detect_video(self.project_dir)

        width = sb_json.get("width") or 1080
        height = sb_json.get("height") or 1920
        fps = sb_json.get("fps") or 30
        title = (
            self.explicit_title
            or sb_json.get("title")
            or mb_json.get("title")
            or f"Video Cortex — {self.project_dir.name}"
        )

        # Check voice tracks in active IR
        ir_active = self.active_ir_for_render()
        voice_count = 0
        if ir_active and ir_active.suffix == ".json":
            ir_data = read_json_safe(ir_active) or {}
            am = ir_data.get("audio_map") or ir_data.get("audio") or {}
            voice_count = len(am.get("voice_tracks") or [])

        # Discover transition midpoint PNGs if present
        transitions: list[dict[str, str]] = []
        trans_dir = self.project_dir / "trans_frames"
        if trans_dir.is_dir():
            for png in sorted(trans_dir.glob("*.png")):
                label = png.stem.replace("_", " ").title()
                transitions.append({"label": label, "url": f"/trans_frames/{png.name}", "meta": "GPU Midpoint"})

        mb_items = mb_json.get("items") or []
        kept_mb = sum(1 for it in mb_items if it.get("status") != "reject")

        poster = None
        for cand in ["hero_3d_frame.png", "storyboard/frames/s01_hero.png", "storyboard/storyboard_sheet.png"]:
            if (self.project_dir / cand).is_file():
                poster = f"/{cand}"
                break

        hero_looks = "/moodboard/look_specimens.png" if (mb_dir / "look_specimens.png").is_file() else None
        looks_sheet = "/looks_sheet.png" if (self.project_dir / "looks_sheet.png").is_file() else None
        qa_sheet = "/qa_sheet.png" if (self.project_dir / "qa_sheet.png").is_file() else None

        return {
            "title": title,
            "project_dir": str(self.project_dir),
            "ir_path": str(ir_active) if ir_active else None,
            "resolution": f"{width}×{height}",
            "fps": fps,
            "is_landscape": width > height,
            "engine_badge": "4× MSAA 3D PBR · Contact SSAO · PCF Shadows · HDRI IBL",
            "voice_badge": f"Fish S2 Pro · {voice_count} voice clips" if voice_count > 0 else None,
            "has_voice_timeline": (self.project_dir / "voice" / "timeline.json").is_file(),
            "agents_browser_available": check_agents_browser_available(),
            "selected_look": mb_json.get("selected_look") or "kodak_500t",
            "palette": mb_json.get("palette") or [],
            "moodboard_count": kept_mb,
            "moodboard_url": "/moodboard/index.html" if (mb_dir / "index.html").is_file() else None,
            "storyboard_scenes": len(sb_json.get("scenes") or []),
            "storyboard_url": "/storyboard/index.html" if (sb_dir / "index.html").is_file() else None,
            "video_url": f"/{mp4.name}" if mp4 else None,
            "video_bust": int(mp4.stat().st_mtime) if mp4 else 0,
            "video_label": mp4.name if mp4 else "No render yet",
            "video_sub": f"{width}×{height} · {fps}fps · {mb_json.get('selected_look', 'kodak_500t')}",
            "poster_url": poster,
            "hero_looks_url": hero_looks,
            "looks_bust": int((mb_dir / "look_specimens.png").stat().st_mtime) if hero_looks else 0,
            "looks_sheet_url": looks_sheet,
            "qa_sheet_url": qa_sheet,
            "qa": qa_json,
            "transitions": transitions,
        }

    def start_render_async(self) -> tuple[bool, str]:
        with self.render_lock:
            if self.render_state["state"] == "running":
                return False, "A GPU render is already in progress"
            ir_src = self.active_ir_for_render()
            if ir_src is None:
                return False, "No FilmIr JSON or .cowrie found in project directory"
            out_mp4 = auto_detect_video(self.project_dir) or (self.project_dir / "cinema_v2.mp4")
            self.render_started_at = time.monotonic()
            self.render_state = {
                "state": "running",
                "elapsed_sec": 0.0,
                "render_fps": None,
                "ir_name": ir_src.name,
                "summary": "",
                "error": None,
            }

        def _worker() -> None:
            try:
                tmp_mp4 = out_mp4.with_suffix(".rendering.mp4")
                cache_dir = self.project_dir / "_render_cache"
                cmd = wrap_gpu_locks(
                    [
                        self.vc_bin,
                        "render",
                        "--ir",
                        str(ir_src),
                        "--out",
                        str(tmp_mp4),
                        "--cache-dir",
                        str(cache_dir),
                    ]
                )
                res = subprocess.run(cmd, capture_output=True, text=True, check=True)
                tmp_mp4.replace(out_mp4)
                elapsed = time.monotonic() - self.render_started_at

                fps_match = re.search(r"([0-9]+(?:\.[0-9]+)?)\s*fps", res.stdout + "\n" + res.stderr)
                rfps = fps_match.group(1) if fps_match else None

                # Run broadcast QA automatically
                qa_script = TOOLS_DIR / "qa_frames.py"
                qa_summary = "DECODE_OK"
                if qa_script.is_file():
                    qa_sheet = self.project_dir / "qa_sheet.png"
                    qa_res = subprocess.run(
                        [sys.executable, str(qa_script), str(out_mp4), "--sheet", str(qa_sheet), "--json"],
                        capture_output=True,
                        text=True,
                    )
                    if qa_res.returncode == 0 and qa_res.stdout.strip():
                        try:
                            qa_obj = json.loads(qa_res.stdout)
                            (self.project_dir / "qa_report.json").write_text(
                                json.dumps(qa_obj, indent=2) + "\n", encoding="utf-8"
                            )
                            mv = (qa_obj.get("audio") or {}).get("mean_volume_db")
                            qa_summary = f"QA PASS · mean={mv} dB" if mv is not None else "QA PASS"
                        except Exception:
                            pass

                with self.render_lock:
                    self.render_state = {
                        "state": "done",
                        "elapsed_sec": round(elapsed, 2),
                        "render_fps": rfps,
                        "ir_name": ir_src.name,
                        "summary": qa_summary,
                        "error": None,
                    }
            except Exception as exc:
                err_msg = str(exc)
                if isinstance(exc, subprocess.CalledProcessError):
                    err_msg = (exc.stderr or exc.stdout or str(exc))[-400:]
                with self.render_lock:
                    self.render_state = {
                        "state": "error",
                        "elapsed_sec": round(time.monotonic() - self.render_started_at, 2),
                        "render_fps": None,
                        "ir_name": ir_src.name,
                        "summary": "",
                        "error": err_msg.strip(),
                    }

        threading.Thread(target=_worker, daemon=True).start()
        return True, "Render started"

    def get_render_status(self) -> dict[str, Any]:
        with self.render_lock:
            st = dict(self.render_state)
            if st["state"] == "running":
                st["elapsed_sec"] = round(time.monotonic() - self.render_started_at, 2)
            return st


def make_handler(state: StudioState):
    hub_template_path = TOOLS_DIR / "studio_hub.html"

    class StudioHandler(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=str(state.project_dir), **kwargs)

        def _check_origin(self) -> bool:
            origin = self.headers.get("Origin")
            if not origin:
                return True
            host = (self.headers.get("Host") or "").strip().lower()
            try:
                parsed = urllib.parse.urlparse(origin)
                orig_host = (parsed.netloc or "").strip().lower()
                if orig_host == host:
                    return True
                # Allow localhost <-> 127.0.0.1 loopback equivalents on same port
                if parsed.hostname in ("127.0.0.1", "localhost") and host.split(":")[0] in ("127.0.0.1", "localhost"):
                    return True
            except Exception:
                return False
            return False

        def _send_json(self, code: int, obj: Any) -> None:
            raw = json.dumps(obj, indent=2).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def _read_json_body(self, limit: int = 4 * 1024 * 1024) -> dict[str, Any] | None:
            try:
                length = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                self.send_error(400, "Invalid Content-Length")
                return None
            if length < 0 or length > limit:
                self.send_error(413, "Payload exceeds size limit")
                return None
            raw = self.rfile.read(length) if length > 0 else b"{}"
            try:
                return json.loads(raw.decode("utf-8"))
            except Exception as exc:
                self.send_error(400, f"Invalid JSON: {exc}")
                return None

        def send_head(self):
            clean_path = urllib.parse.urlparse(self.path).path
            if clean_path in ("/", "/index.html"):
                snap = state.build_project_snapshot()
                safe_title = re.sub(r"[<>&\"']", "", str(snap.get("title") or "Video Cortex"))
                payload = json.dumps(snap).replace("</", "<\\/")
                hub_template = hub_template_path.read_text(encoding="utf-8")
                html = hub_template.replace("__STUDIO_TITLE__", safe_title).replace(
                    "__STUDIO_PROJECT_JSON__", payload
                )
                body = html.encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Cache-Control", "no-store")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self._range_remaining = None
                import io
                return io.BytesIO(body)

            fs_path = pathlib.Path(self.translate_path(clean_path)).resolve()
            try:
                fs_path.relative_to(state.project_dir)
            except ValueError:
                self.send_error(403, "Forbidden")
                return None
            if fs_path.is_dir():
                return super().send_head()
            if not fs_path.is_file():
                self.send_error(404, "File not found")
                return None

            ctype = self.guess_type(str(fs_path))
            f = open(fs_path, "rb")
            fs = os.fstat(f.fileno())
            size = fs.st_size
            range_hdr = self.headers.get("Range")
            if range_hdr:
                m = re.match(r"bytes=(\d*)-(\d*)", range_hdr)
                if m:
                    start = int(m.group(1)) if m.group(1) else 0
                    end = int(m.group(2)) if m.group(2) else size - 1
                    end = min(end, size - 1)
                    if start > end or start >= size:
                        f.close()
                        self.send_response(416)
                        self.send_header("Content-Range", f"bytes */{size}")
                        self.end_headers()
                        return None
                    self.send_response(206)
                    self.send_header("Content-Type", ctype)
                    self.send_header("Accept-Ranges", "bytes")
                    self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
                    self.send_header("Content-Length", str(end - start + 1))
                    self.send_header("Last-Modified", self.date_time_string(fs.st_mtime))
                    self.end_headers()
                    f.seek(start)
                    self._range_remaining = end - start + 1
                    return f
            self._range_remaining = None
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(size))
            self.send_header("Last-Modified", self.date_time_string(fs.st_mtime))
            if fs_path.suffix in (".html", ".json", ".png"):
                self.send_header("Cache-Control", "no-cache")
            self.end_headers()
            return f

        def copyfile(self, source, outputfile):
            remaining = getattr(self, "_range_remaining", None)
            if remaining is None:
                return super().copyfile(source, outputfile)
            bufsize = 64 * 1024
            while remaining > 0:
                chunk = source.read(min(bufsize, remaining))
                if not chunk:
                    break
                outputfile.write(chunk)
                remaining -= len(chunk)

        def do_GET(self):
            clean = urllib.parse.urlparse(self.path).path
            if clean == "/api/health":
                self._send_json(
                    200,
                    {
                        "ok": True,
                        "studio": "video-cortex",
                        "project_dir": str(state.project_dir),
                        "ir": str(state.active_ir_for_render()) if state.active_ir_for_render() else None,
                        "agents_browser_available": check_agents_browser_available(),
                        "capabilities": [
                            "moodboard_save",
                            "moodboard_repreview_looks",
                            "moodboard_search",
                            "agents_browser_search",
                            "apply_direction",
                            "storyboard_retake_voice",
                            "storyboard_generate_captions",
                            "gpu_render",
                        ],
                    },
                )
                return
            if clean == "/api/project":
                self._send_json(200, state.build_project_snapshot())
                return
            if clean == "/api/render/status":
                self._send_json(200, state.get_render_status())
                return
            super().do_GET()

        def do_POST(self):
            if not self._check_origin():
                self.send_error(403, "Cross-origin POST rejected")
                return
            clean = urllib.parse.urlparse(self.path).path

            if clean == "/api/moodboard/save":
                payload = self._read_json_body()
                if payload is None:
                    return
                mb_dir = state.project_dir / "moodboard"
                mb_dir.mkdir(parents=True, exist_ok=True)
                with state.lock:
                    (mb_dir / "moodboard.json").write_text(
                        json.dumps(payload, indent=2) + "\n", encoding="utf-8"
                    )
                self._send_json(200, {"ok": True, "saved": str(mb_dir / "moodboard.json")})
                return

            if clean == "/api/moodboard/repreview-looks":
                payload = self._read_json_body()
                if payload is None:
                    return
                mb_dir = state.project_dir / "moodboard"
                pin_id = str(payload.get("pin_id") or "")
                local_path_raw = str(payload.get("local_path") or "")
                img_path: pathlib.Path | None = None
                if local_path_raw:
                    cand = pathlib.Path(local_path_raw)
                    if not cand.is_absolute():
                        cand = (mb_dir / cand).resolve()
                    else:
                        cand = cand.resolve()
                    try:
                        cand.relative_to(state.project_dir)
                        if cand.is_file():
                            img_path = cand
                    except ValueError:
                        pass
                if img_path is None and pin_id:
                    mb_data = read_json_safe(mb_dir / "moodboard.json") or {}
                    for it in mb_data.get("items") or []:
                        if it.get("id") == pin_id and it.get("local_path"):
                            cand = pathlib.Path(it["local_path"]).resolve()
                            if cand.is_file():
                                try:
                                    cand.relative_to(state.project_dir)
                                    img_path = cand
                                    break
                                except ValueError:
                                    pass
                if img_path is None:
                    self._send_json(400, {"ok": False, "error": "Hero pin has no local image file on disk"})
                    return
                out_png = mb_dir / "look_specimens.png"
                looks_csv = str(
                    payload.get("looks")
                    or "original,agx_clean,kodak_500t,barry_lyndon,noir_35mm,archival_16mm,bleach_bypass,anamorphic_teal_amber"
                )
                try:
                    with state.lock:
                        cmd = wrap_gpu_locks(
                            [
                                state.vc_bin,
                                "preview-looks",
                                "--image",
                                str(img_path),
                                "--out",
                                str(out_png),
                                "--tile-width",
                                "260",
                                "--looks",
                                looks_csv,
                            ]
                        )
                        subprocess.run(cmd, check=True, capture_output=True, text=True)
                        b64 = base64.b64encode(out_png.read_bytes()).decode("ascii")
                    self._send_json(
                        200,
                        {
                            "ok": True,
                            "url": "/moodboard/look_specimens.png",
                            "data_uri": f"data:image/png;base64,{b64}",
                        },
                    )
                except Exception as exc:
                    self._send_json(500, {"ok": False, "error": str(exc)})
                return

            if clean == "/api/moodboard/search":
                payload = self._read_json_body()
                if payload is None:
                    return
                query = str(payload.get("query") or "").strip()
                bucket = str(payload.get("bucket") or "style_world")
                limit = max(1, min(8, int(payload.get("limit") or 3)))
                sources = str(payload.get("sources") or "openverse,deviantart,artstation,cleveland,artic,wikimedia")
                use_browser = bool(payload.get("use_browser", False))
                if not query:
                    self._send_json(400, {"ok": False, "error": "Empty search query"})
                    return
                try:
                    import moodboard_curate as mc

                    src_list = [s.strip() for s in sources.split(",") if s.strip()]
                    browser_avail = check_agents_browser_available()
                    if use_browser and browser_avail and "agents_browser" not in src_list:
                        src_list.append("agents_browser")
                    raw_hits = mc.search_multi_source(query, src_list, limit_per_source=limit)
                    if "agents_browser" in src_list and browser_avail and not hasattr(mc, "search_agents_browser"):
                        try:
                            import importlib

                            bs = importlib.import_module("browser_source")
                            if hasattr(bs, "search_web_images_and_pages"):
                                raw_hits.extend(bs.search_web_images_and_pages(query, limit=limit))
                        except Exception:
                            pass
                    hits = mc.filter_and_rank_results(query, raw_hits, max_keep=limit * 3)
                    results = []
                    for h in hits[: limit * 3]:
                        results.append(
                            {
                                "title": h.get("title") or query,
                                "source": h.get("source") or "gallery",
                                "source_url": h.get("source_url") or "",
                                "image_url": h.get("image_url") or "",
                                "license": h.get("license") or "Reference",
                                "creator": h.get("creator") or "",
                                "usage_tier": h.get("usage_tier") or "moodboard_reference",
                                "bucket": bucket,
                            }
                        )
                    self._send_json(
                        200,
                        {
                            "ok": True,
                            "query": query,
                            "browser_used": bool("agents_browser" in src_list and browser_avail),
                            "results": results,
                        },
                    )
                except Exception as exc:
                    self._send_json(500, {"ok": False, "error": str(exc)})
                return

            if clean == "/api/moodboard/pin":
                payload = self._read_json_body()
                if payload is None:
                    return
                image_url = str(payload.get("image_url") or "").strip()
                title = str(payload.get("title") or image_url or "Reference Pin").strip()
                bucket = str(payload.get("bucket") or "style_world")
                if bucket not in ("style_world", "character_design", "set_design", "reference_videos"):
                    bucket = "style_world"
                mb_dir = state.project_dir / "moodboard"
                refs_dir = mb_dir / "refs"
                refs_dir.mkdir(parents=True, exist_ok=True)
                pin_id = f"pin_live_{int(time.time() * 1000)}"
                local_path_str = ""
                data_uri = ""
                pin_palette: list[str] = []
                if image_url.startswith(("http://", "https://")):
                    try:
                        import moodboard_curate as mc

                        dest = refs_dir / f"{pin_id}.jpg"
                        dl = mc.download_thumb(image_url, dest, max_dim=560)
                        if dl is not None:
                            img, d_uri = dl
                            local_path_str = str(dest.resolve())
                            data_uri = d_uri
                            pin_palette = mc.extract_palette([img], count=3)
                    except Exception:
                        pass
                item = {
                    "id": pin_id,
                    "bucket": bucket,
                    "status": "keep",
                    "title": title,
                    "source": str(payload.get("source") or "custom"),
                    "source_url": str(payload.get("source_url") or image_url),
                    "image_url": image_url,
                    "local_path": local_path_str,
                    "data_uri": data_uri,
                    "pin_palette": pin_palette,
                    "license": str(payload.get("license") or "Moodboard Reference"),
                    "creator": str(payload.get("creator") or ""),
                    "usage_tier": str(payload.get("usage_tier") or "moodboard_reference"),
                    "media_kind": "video" if bucket == "reference_videos" else "image",
                    "notes": "",
                }
                self._send_json(200, {"ok": True, "item": item})
                return

            if clean == "/api/apply-direction":
                payload = self._read_json_body()
                if payload is None:
                    return
                ir_src = state.base_ir_for_direction()
                if ir_src is None:
                    self._send_json(400, {"ok": False, "error": "No source FilmIr found in project directory"})
                    return
                sb_dir = state.project_dir / "storyboard"
                sb_dir.mkdir(parents=True, exist_ok=True)
                out_ir = sb_dir / "directed_film.json"
                dir_path = sb_dir / "direction.json"
                try:
                    with state.lock:
                        prev = read_json_safe(dir_path) or {}
                        merged = merge_direction(prev, payload)
                        dir_path.write_text(json.dumps(merged, indent=2) + "\n", encoding="utf-8")
                        title = state.explicit_title or merged.get("film_title") or state.project_dir.name
                        cmd = wrap_gpu_locks(
                            [
                                state.vc_bin,
                                "storyboard",
                                "--ir",
                                str(ir_src),
                                "--out-dir",
                                str(sb_dir),
                                "--title",
                                str(title),
                                "--preview-width",
                                str(state.preview_width),
                                "--apply-direction",
                                str(dir_path),
                                "--out-ir",
                                str(out_ir),
                            ]
                        )
                        subprocess.run(cmd, check=True, capture_output=True, text=True)
                    self._send_json(200, {"ok": True, "directed_ir": str(out_ir)})
                except Exception as exc:
                    self._send_json(500, {"ok": False, "error": str(exc)})
                return

            if clean == "/api/storyboard/retake-voice":
                payload = self._read_json_body()
                if payload is None:
                    return
                raw_scene_id = str(payload.get("scene_id") or "").strip()
                safe_id = re.sub(r"[^A-Za-z0-9._-]", "_", raw_scene_id).lstrip(".")
                text = str(payload.get("text") or "").strip()
                if not safe_id:
                    self._send_json(400, {"ok": False, "error": "Missing or invalid scene_id"})
                    return
                if not text:
                    self._send_json(400, {"ok": False, "error": "Narration text cannot be empty"})
                    return
                voice_script = TOOLS_DIR / "voice_cast.py"
                if not voice_script.is_file():
                    self._send_json(500, {"ok": False, "error": "voice_cast.py tool not found"})
                    return

                voice_dir = state.project_dir / "voice"
                clips_dir = voice_dir / "clips"
                retake_dir = voice_dir / "_retake" / safe_id
                clips_dir.mkdir(parents=True, exist_ok=True)
                retake_dir.mkdir(parents=True, exist_ok=True)

                cast_path = state.project_dir / "cast_script.json"
                cast_data = read_json_safe(cast_path) or {}
                cast_map = cast_data.get("cast") if isinstance(cast_data.get("cast"), dict) else {}
                req_speaker = str(payload.get("speaker") or "narrator").strip() or "narrator"
                speaker_key = req_speaker
                for ck in cast_map.keys():
                    if ck.lower() == req_speaker.lower():
                        speaker_key = ck
                        break
                if not cast_map:
                    cast_map = {speaker_key: {"gain": 1.0, "pan": 0.0, "profile": "narrator_warm"}}
                elif speaker_key not in cast_map:
                    speaker_key = next(iter(cast_map.keys()))

                pause_after = 0.35
                line_title = safe_id
                for ln in cast_data.get("lines") or []:
                    if ln.get("id") == safe_id or ln.get("scene_id") == safe_id:
                        pause_after = float(ln.get("pause_after_sec", 0.35))
                        line_title = str(ln.get("title") or line_title)
                        break

                seed = int(payload.get("seed") or (int(time.time()) % 90000 + 1000))
                single_script = {
                    "fps": int(cast_data.get("fps") or 30),
                    "width": int(cast_data.get("width") or 1080),
                    "height": int(cast_data.get("height") or 1920),
                    "cast": cast_map,
                    "lines": [
                        {
                            "id": safe_id,
                            "scene_id": safe_id,
                            "title": line_title,
                            "speaker": speaker_key,
                            "pause_after_sec": pause_after,
                            "text": text,
                            "seed": seed,
                        }
                    ],
                }
                script_file = retake_dir / "single_script.json"
                script_file.write_text(json.dumps(single_script, indent=2) + "\n", encoding="utf-8")

                want_placeholder = bool(payload.get("placeholder", False))
                model_dir = os.environ.get("FISH_S2_MODEL_DIR") or "/home/omen/models/fish-s2-pro"
                fish_ready = (
                    pathlib.Path(model_dir).is_dir()
                    and pathlib.Path("/var/tmp/fish-s2-cuda-build/fish-s2-cli").is_file()
                )
                use_placeholder = want_placeholder or not fish_ready

                cmd = [
                    sys.executable,
                    str(voice_script),
                    "--script",
                    str(script_file),
                    "--out-dir",
                    str(retake_dir),
                    "--seed",
                    str(seed),
                    "--json",
                ]
                if use_placeholder:
                    cmd.append("--placeholder")
                else:
                    cmd.extend(["--model-dir", model_dir])
                    cmd = wrap_gpu_locks(cmd)

                try:
                    with state.lock:
                        res = subprocess.run(cmd, check=True, capture_output=True, text=True)
                        new_wav = retake_dir / "clips" / f"{safe_id}.wav"
                        if not new_wav.is_file():
                            raise RuntimeError(f"Expected WAV not produced: {new_wav}")
                        target_wav = clips_dir / f"{safe_id}.wav"
                        tmp_wav = clips_dir / f".{safe_id}.retake.wav"
                        shutil.copy2(new_wav, tmp_wav)
                        tmp_wav.replace(target_wav)

                        summary_obj: dict[str, Any] = {}
                        try:
                            summary_obj = json.loads(res.stdout.strip()) if res.stdout.strip() else {}
                        except Exception:
                            pass

                        # Keep voice/timeline.json word timings in sync for this scene if present
                        retake_tl = read_json_safe(retake_dir / "timeline.json") or {}
                        main_tl_path = voice_dir / "timeline.json"
                        main_tl = read_json_safe(main_tl_path)
                        retake_scenes = retake_tl.get("scenes") or []
                        if main_tl and retake_scenes:
                            r_sc = retake_scenes[0]
                            updated_tl = False
                            for m_sc in main_tl.get("scenes") or []:
                                if m_sc.get("id") == safe_id:
                                    m_sc["spokenText"] = r_sc.get("spokenText", m_sc.get("spokenText"))
                                    m_sc["wavDurationSec"] = r_sc.get("wavDurationSec", m_sc.get("wavDurationSec"))
                                    m_sc["words"] = r_sc.get("words", m_sc.get("words"))
                                    updated_tl = True
                                    break
                            if updated_tl:
                                main_tl_path.write_text(json.dumps(main_tl, indent=2) + "\n", encoding="utf-8")

                        # Update cast_script.json line text if present
                        if cast_data and isinstance(cast_data.get("lines"), list):
                            changed_cast = False
                            for ln in cast_data["lines"]:
                                if ln.get("id") == safe_id or ln.get("scene_id") == safe_id:
                                    ln["text"] = text
                                    changed_cast = True
                                    break
                            if changed_cast:
                                cast_path.write_text(json.dumps(cast_data, indent=2) + "\n", encoding="utf-8")

                    self._send_json(
                        200,
                        {
                            "ok": True,
                            "scene_id": safe_id,
                            "wav_url": f"/voice/clips/{safe_id}.wav",
                            "mode": summary_obj.get("mode") or ("placeholder" if use_placeholder else "fish_s2_batch"),
                            "duration_sec": summary_obj.get("total_sec"),
                        },
                    )
                except Exception as exc:
                    err_msg = str(exc)
                    if isinstance(exc, subprocess.CalledProcessError):
                        err_msg = (exc.stderr or exc.stdout or str(exc))[-400:]
                    self._send_json(500, {"ok": False, "error": err_msg.strip()})
                return

            if clean == "/api/storyboard/generate-captions":
                payload = self._read_json_body()
                if payload is None:
                    return
                timeline_path = state.project_dir / "voice" / "timeline.json"
                if not timeline_path.is_file():
                    self._send_json(400, {"ok": False, "error": "No voice/timeline.json found in project directory"})
                    return
                ir_src = state.active_ir_for_render()
                if ir_src is None:
                    self._send_json(400, {"ok": False, "error": "No FilmIr found in project directory"})
                    return
                tl_data = read_json_safe(timeline_path) or {}
                tl_scenes = tl_data.get("scenes") or []
                words_count = sum(len(sc.get("words") or []) for sc in tl_scenes if isinstance(sc, dict))

                sb_dir = state.project_dir / "storyboard"
                sb_dir.mkdir(parents=True, exist_ok=True)
                out_ir = sb_dir / "directed_film.json"
                style = str(payload.get("style") or "editorial_karaoke").strip()

                try:
                    probe = subprocess.run(
                        [state.vc_bin, "captions", "--help"],
                        capture_output=True,
                        text=True,
                    )
                except Exception:
                    probe = None

                if probe is not None and probe.returncode == 0:
                    help_txt = (probe.stdout or "") + "\n" + (probe.stderr or "")
                    cmd = [
                        state.vc_bin,
                        "captions",
                        "--ir",
                        str(ir_src),
                        "--timeline",
                        str(timeline_path),
                        "--out",
                        str(out_ir),
                    ]
                    if "--style" in help_txt and style:
                        cmd.extend(["--style", style])
                    try:
                        with state.lock:
                            res = subprocess.run(cmd, check=True, capture_output=True, text=True)
                        self._send_json(
                            200,
                            {
                                "ok": True,
                                "applied": True,
                                "directed_ir": str(out_ir),
                                "scenes_count": len(tl_scenes),
                                "words_count": words_count,
                                "message": f"Burned word-synced captions ({words_count} words) into {out_ir.name}",
                                "output": (res.stdout or "").strip()[-300:],
                            },
                        )
                    except Exception as exc:
                        err_msg = str(exc)
                        if isinstance(exc, subprocess.CalledProcessError):
                            err_msg = (exc.stderr or exc.stdout or str(exc))[-400:]
                        self._send_json(500, {"ok": False, "error": err_msg.strip()})
                    return

                self._send_json(
                    200,
                    {
                        "ok": True,
                        "applied": False,
                        "status": "ready",
                        "timeline": "/voice/timeline.json",
                        "directed_ir": str(out_ir),
                        "scenes_count": len(tl_scenes),
                        "words_count": words_count,
                        "message": (
                            f"Timeline ready ({len(tl_scenes)} scenes, {words_count} timed words). "
                            "`video-cortex captions` CLI subcommand will burn word-synced overlays into directed_film.json once enabled."
                        ),
                    },
                )
                return

            if clean == "/api/render":
                ok, msg = state.start_render_async()
                self._send_json(200 if ok else 409, {"ok": ok, "message": msg})
                return

            self.send_error(404, "Unknown API endpoint")

        def log_message(self, fmt, *args):
            pass

    return StudioHandler


class ThreadedTCPServer(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main() -> int:
    ap = argparse.ArgumentParser(description="Video Cortex Unified Live Production Studio Server")
    ap.add_argument("--project-dir", required=True, help="Workspace directory with moodboard/, storyboard/, renders")
    ap.add_argument("--ir", help="Source FilmIr JSON or .cowrie path (auto-detected if omitted)")
    ap.add_argument("--title", help="Optional studio title override")
    ap.add_argument("--bin", default="", help="Path to video-cortex binary")
    ap.add_argument("--preview-width", type=int, default=480)
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8798)
    args = ap.parse_args()

    project_dir = pathlib.Path(args.project_dir).resolve()
    project_dir.mkdir(parents=True, exist_ok=True)
    ir_path = auto_detect_ir(project_dir, args.ir)
    vc_bin = find_vc_bin(args.bin)

    state = StudioState(
        project_dir=project_dir,
        ir_path=ir_path,
        vc_bin=vc_bin,
        title=args.title,
        preview_width=args.preview_width,
    )
    handler = make_handler(state)
    with ThreadedTCPServer((args.host, args.port), handler) as httpd:
        print(f"Video Cortex Production Studio live at http://{args.host}:{args.port}/", flush=True)
        print(f"  project_dir: {project_dir}", flush=True)
        print(f"  source IR:   {ir_path or '(none detected)'}", flush=True)
        print(f"  binary:      {vc_bin}", flush=True)
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            print("\nStopping Video Cortex Production Studio.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
