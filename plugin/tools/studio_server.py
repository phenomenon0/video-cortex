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
  - Stage 3 Procedural Shader Lab live APIs:
      GET  /shader-lab                    — Notion-calm 1,000-Shader Gallery & Live Editor UI
      GET  /api/shaders/catalog           — filterable 1,000-shader gallery + project custom forks
      GET  /api/shaders/source            — safe path-checked GLSL/WGSL source & reflected uniforms
      POST /api/shaders/render-frame      — live headless Vulkan frame preview via `video-cortex shader preview`
      POST /api/shaders/save-custom       — save custom forked GLSL into `<project_dir>/shaders/<slug>.glsl`
      POST /api/shaders/apply-to-scene    — wire `scene.shader` into `storyboard/directed_film.json`
  - Stage 4 Headless Vulkan NVENC Render + Broadcast QA APIs:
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
REPO_ROOT = TOOLS_DIR.parent.parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

SHADER_BUILTIN_UNIFORMS = {
    "uResolution",
    "uTime",
    "iResolution",
    "iTime",
    "iTimeDelta",
    "iFrameRate",
    "iFrame",
    "iMouse",
    "iDate",
    "iChannelTime",
    "iChannelResolution",
    "iChannel0",
    "iChannel1",
    "iChannel2",
    "iChannel3",
}

ANSI_ESCAPE_RE = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")


def find_shaders_gallery_dir() -> pathlib.Path:
    env_dir = os.environ.get("VIDEO_CORTEX_SHADERS_DIR")
    for cand in [
        pathlib.Path(env_dir) if env_dir else None,
        REPO_ROOT / "shaders" / "gallery",
        pathlib.Path("/home/omen/video-cortex/shaders/gallery"),
    ]:
        if cand and cand.is_dir():
            return cand.resolve()
    return (REPO_ROOT / "shaders" / "gallery").resolve()


def reflect_glsl_uniforms(code: str) -> tuple[list[dict[str, str]], bool, str]:
    """Extract custom GLSL uniforms, channel usage, and shader dialect."""
    no_block = re.sub(r"/\*.*?\*/", "", code, flags=re.DOTALL)
    stripped = re.sub(r"//[^\n]*", "", no_block)

    if "@fragment" in stripped:
        dialect = "wgsl"
    elif re.search(r"\bvoid\s+mainImage\s*\(|\biResolution\b", stripped):
        dialect = "shadertoy"
    else:
        dialect = "glsl_study"

    uses_channels = bool(
        re.search(r"\biChannel[0-3]\b", stripped)
        or re.search(r"\buniform\s+(?:(?:highp|mediump|lowp)\s+)?sampler(?:2D|3D|Cube)\b", stripped)
    )

    uniforms: list[dict[str, str]] = []
    seen: set[str] = set()
    uni_re = re.compile(
        r"\buniform\s+(?:(?:highp|mediump|lowp)\s+)?"
        r"(float|int|uint|bool|vec2|vec3|vec4|ivec2|ivec3|ivec4|uvec2|uvec3|uvec4)\s+([^;]+);"
    )
    for m in uni_re.finditer(stripped):
        utype = m.group(1)
        decl_list = m.group(2)
        for part in decl_list.split(","):
            name = part.split("=", 1)[0].strip()
            name = re.sub(r"\[[^\]]*\]", "", name).strip()
            if not name or not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name):
                continue
            if name in SHADER_BUILTIN_UNIFORMS or name in seen:
                continue
            seen.add(name)
            uniforms.append({"name": name, "type": utype})
    return uniforms, uses_channels, dialect


def extract_shader_title(code: str, fallback_stem: str) -> str:
    skip_prefixes = (
        "hash adapted",
        "filmic curve",
        "credits:",
        "webgl2:",
        "mit ",
        "copyright",
        "spdx-",
        "license",
        "see third_party",
        "uniform",
    )
    for raw_line in code.splitlines()[:16]:
        line = raw_line.strip()
        if not line.startswith("//"):
            continue
        text = line.lstrip("/").strip()
        if not text or len(text) < 3:
            continue
        low = text.lower()
        if any(low.startswith(p) for p in skip_prefixes):
            continue
        if "|" in text:
            text = text.split("|", 1)[0].strip()
        if text:
            return text[:90]
    cleaned = re.sub(r"^\d+[_-]+", "", fallback_stem)
    cleaned = re.sub(r"[_-]+", " ", cleaned).strip()
    return cleaned.title() if cleaned else fallback_stem


def sanitize_shader_slug(raw: str) -> str:
    slug = re.sub(r"[^a-z0-9_-]+", "_", str(raw or "").strip().lower())
    slug = re.sub(r"_+", "_", slug).strip("_.-")
    return slug[:80]


def normalize_uniform_list(raw: Any) -> list[dict[str, str]]:
    out: list[dict[str, str]] = []
    if not isinstance(raw, list):
        return out
    for u in raw:
        if isinstance(u, dict) and u.get("name"):
            out.append({"name": str(u["name"]), "type": str(u.get("type") or "float")})
        elif isinstance(u, str) and u.strip():
            out.append({"name": u.strip(), "type": "float"})
    return out


def coerce_uniform_number(val: Any) -> float | int | None:
    if isinstance(val, bool):
        return 1 if val else 0
    if isinstance(val, int):
        return val
    if isinstance(val, float):
        return round(val, 6)
    if isinstance(val, str):
        s = val.strip().lower()
        if s in ("true", "yes", "on"):
            return 1
        if s in ("false", "no", "off"):
            return 0
        try:
            f = float(s)
            return int(f) if f.is_integer() and "." not in s else round(f, 6)
        except ValueError:
            return None
    return None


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
        self.gallery_dir = find_shaders_gallery_dir()
        self._catalog_cache_key: tuple[str, int] | None = None
        self._catalog_cache_items: list[dict[str, Any]] = []
        self._catalog_by_id: dict[str, dict[str, Any]] = {}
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
        scenes_list = self.list_project_scenes()
        gallery_items = self._load_gallery_items()
        custom_items = self._scan_custom_shaders()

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
            "storyboard_scenes": len(sb_json.get("scenes") or []) or len(scenes_list),
            "storyboard_url": "/storyboard/index.html" if (sb_dir / "index.html").is_file() else None,
            "shader_lab_url": "/shader-lab",
            "shader_count": len(gallery_items) + len(custom_items),
            "gallery_shader_count": len(gallery_items),
            "custom_shader_count": len(custom_items),
            "scenes": scenes_list,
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

    def list_project_scenes(self) -> list[dict[str, Any]]:
        ir_path = self.active_ir_for_render() or self.base_ir_for_direction()
        sb_json = read_json_safe(self.project_dir / "storyboard" / "storyboard.json") or {}
        sb_titles: dict[str, str] = {}
        for sc in sb_json.get("scenes") or []:
            if isinstance(sc, dict) and sc.get("id"):
                sb_titles[str(sc["id"])] = str(sc.get("title") or sc.get("name") or sc["id"])

        scenes: list[dict[str, Any]] = []
        if ir_path and ir_path.suffix == ".json":
            ir_data = read_json_safe(ir_path) or {}
            raw_scenes = ir_data.get("scenes")
            if isinstance(raw_scenes, list):
                for idx, entry in enumerate(raw_scenes, 1):
                    if not isinstance(entry, dict):
                        continue
                    sid = str(entry.get("id") or f"scene_{idx:02d}")
                    inner = entry.get("scene") if isinstance(entry.get("scene"), dict) else entry
                    meta = inner.get("meta") if isinstance(inner.get("meta"), dict) else {}
                    title = (
                        str(meta.get("title") or "").strip()
                        or sb_titles.get(sid)
                        or sid.replace("_", " ").title()
                    )
                    shader_cfg = inner.get("shader") if isinstance(inner.get("shader"), dict) else None
                    scenes.append(
                        {
                            "id": sid,
                            "index": idx,
                            "title": title,
                            "has_shader": bool(shader_cfg),
                            "shader_src": str(shader_cfg.get("src") or "") if shader_cfg else None,
                        }
                    )
        if not scenes and sb_titles:
            for idx, (sid, title) in enumerate(sb_titles.items(), 1):
                scenes.append(
                    {"id": sid, "index": idx, "title": title, "has_shader": False, "shader_src": None}
                )
        return scenes

    def _load_gallery_items(self) -> list[dict[str, Any]]:
        self.gallery_dir = find_shaders_gallery_dir()
        cat_path = self.gallery_dir / "catalog.json"
        if not cat_path.is_file():
            self._catalog_cache_key = None
            self._catalog_cache_items = []
            self._catalog_by_id = {}
            return []
        try:
            st = cat_path.stat()
            cache_key = (str(cat_path), st.st_mtime_ns)
            if self._catalog_cache_key == cache_key:
                return self._catalog_cache_items
            raw = json.loads(cat_path.read_text(encoding="utf-8"))
        except Exception:
            return self._catalog_cache_items

        if isinstance(raw, list):
            raw_items = raw
        elif isinstance(raw, dict):
            raw_items = raw.get("shaders") or raw.get("items") or []
        else:
            raw_items = []

        normalized: list[dict[str, Any]] = []
        by_id: dict[str, dict[str, Any]] = {}
        for it in raw_items:
            if not isinstance(it, dict):
                continue
            sid = str(it.get("id") or "").strip()
            rel_path = str(it.get("path") or "").strip()
            if not sid or not rel_path:
                continue
            collection = str(it.get("collection") or sid.split("/", 1)[0] or "general").strip()
            raw_dialect = str(it.get("dialect") or "glsl_study").strip().lower()
            if raw_dialect in ("shadertoy", "shadertoy_showcase", "st"):
                dialect = "shadertoy"
            elif raw_dialect == "wgsl":
                dialect = "wgsl"
            else:
                dialect = "glsl_study"
            tags_raw = it.get("tags")
            tags = [str(t) for t in tags_raw] if isinstance(tags_raw, list) else []
            item = {
                "id": sid,
                "title": str(it.get("title") or sid.split("/")[-1]).strip(),
                "collection": collection,
                "path": rel_path,
                "dialect": dialect,
                "is_custom": False,
                "src_uri": f"shader://{sid}",
                "uniforms": normalize_uniform_list(it.get("uniforms")),
                "uses_channels": bool(it.get("uses_channels", False)),
                "preview_url": str(it.get("preview_url") or "").strip(),
                "tags": tags,
                "lines": int(it.get("lines") or 0),
                "subcollection": str(it.get("subcollection") or "").strip(),
            }
            normalized.append(item)
            by_id[sid] = item

        self._catalog_cache_key = cache_key
        self._catalog_cache_items = normalized
        self._catalog_by_id = by_id
        return normalized

    def _scan_custom_shaders(self) -> list[dict[str, Any]]:
        custom_dir = self.project_dir / "shaders"
        if not custom_dir.is_dir():
            return []
        custom_root = custom_dir.resolve()
        items: list[dict[str, Any]] = []
        for p in sorted(custom_dir.iterdir(), key=lambda x: x.stat().st_mtime if x.is_file() else 0, reverse=True):
            if not p.is_file() or p.suffix.lower() not in (".glsl", ".frag", ".wgsl"):
                continue
            try:
                rp = p.resolve()
                rp.relative_to(custom_root)
                code = rp.read_text(encoding="utf-8", errors="replace")
            except Exception:
                continue
            uniforms, uses_channels, src_dialect = reflect_glsl_uniforms(code)
            stem = p.stem
            title = extract_shader_title(code, stem)
            items.append(
                {
                    "id": f"custom/{stem}",
                    "title": title,
                    "collection": "custom",
                    "path": f"shaders/{p.name}",
                    "dialect": "custom",
                    "source_dialect": src_dialect,
                    "is_custom": True,
                    "src_uri": f"shaders/{p.name}",
                    "uniforms": uniforms,
                    "uses_channels": uses_channels,
                    "preview_url": "",
                    "tags": ["custom", "fork", stem, src_dialect],
                    "lines": len(code.splitlines()),
                }
            )
        return items

    def query_shader_catalog(
        self,
        q: str = "",
        collection: str = "",
        dialect: str = "",
        offset: int = 0,
        limit: int = 48,
    ) -> dict[str, Any]:
        gallery_items = self._load_gallery_items()
        custom_items = self._scan_custom_shaders()
        all_items = custom_items + gallery_items

        dialect_counts = {
            "all": len(all_items),
            "glsl_study": sum(1 for it in all_items if it["dialect"] == "glsl_study"),
            "shadertoy": sum(1 for it in all_items if it["dialect"] == "shadertoy"),
            "custom": len(custom_items),
        }

        d_filter = dialect.strip().lower()
        if d_filter in ("", "all"):
            dialect_pool = all_items
        elif d_filter == "custom":
            dialect_pool = [it for it in all_items if it["is_custom"]]
        elif d_filter in ("glsl_study", "glsl_studies"):
            dialect_pool = [it for it in all_items if it["dialect"] == "glsl_study"]
        elif d_filter in ("shadertoy", "shadertoy_showcases"):
            dialect_pool = [it for it in all_items if it["dialect"] == "shadertoy"]
        else:
            dialect_pool = [it for it in all_items if it["dialect"] == d_filter]

        coll_counts: dict[str, int] = {}
        for it in dialect_pool:
            c = it["collection"]
            coll_counts[c] = coll_counts.get(c, 0) + 1

        collections_out: list[dict[str, Any]] = []
        if "custom" in coll_counts:
            collections_out.append({"name": "custom", "count": coll_counts["custom"]})
        for cname in sorted(k for k in coll_counts.keys() if k != "custom"):
            collections_out.append({"name": cname, "count": coll_counts[cname]})

        c_filter = collection.strip()
        if c_filter and c_filter.lower() != "all":
            filtered = [it for it in dialect_pool if it["collection"] == c_filter]
        else:
            filtered = dialect_pool

        tokens = [t.lower() for t in re.split(r"\s+", q.strip()) if t]
        if tokens:
            matched: list[dict[str, Any]] = []
            for it in filtered:
                hay = " ".join(
                    [
                        it["id"],
                        it["title"],
                        it["collection"],
                        it.get("subcollection") or "",
                        it["dialect"],
                        " ".join(it.get("tags") or []),
                        " ".join(u["name"] for u in (it.get("uniforms") or [])),
                    ]
                ).lower()
                if all(tok in hay for tok in tokens):
                    matched.append(it)
            filtered = matched

        safe_offset = max(0, int(offset))
        safe_limit = max(1, min(200, int(limit)))
        page = filtered[safe_offset : safe_offset + safe_limit]

        return {
            "ok": True,
            "gallery_ready": (self.gallery_dir / "catalog.json").is_file(),
            "total": len(all_items),
            "filtered": len(filtered),
            "offset": safe_offset,
            "limit": safe_limit,
            "has_more": (safe_offset + len(page)) < len(filtered),
            "collections": collections_out,
            "dialect_counts": dialect_counts,
            "items": page,
        }

    def resolve_shader_source(self, shader_id: str) -> tuple[dict[str, Any] | None, str | None]:
        sid = str(shader_id or "").strip()
        if not sid or "\x00" in sid or "\\" in sid or sid.startswith("/") or ".." in sid.split("/"):
            return None, "Invalid shader id"
        if "://" in sid:
            return None, "Invalid shader id"

        if sid.startswith("custom/"):
            slug = sid[len("custom/") :]
            if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,127}", slug):
                return None, "Invalid custom shader slug"
            custom_root = (self.project_dir / "shaders").resolve()
            if not custom_root.is_dir():
                return None, f"Custom shader not found: {sid}"
            candidates = [custom_root / slug]
            if not slug.lower().endswith((".glsl", ".frag", ".wgsl")):
                candidates.extend(
                    [custom_root / f"{slug}.glsl", custom_root / f"{slug}.frag", custom_root / f"{slug}.wgsl"]
                )
            target: pathlib.Path | None = None
            for cand in candidates:
                try:
                    rc = cand.resolve()
                    rc.relative_to(custom_root)
                    if rc.is_file():
                        target = rc
                        break
                except ValueError:
                    continue
            if target is None:
                return None, f"Custom shader not found: {sid}"
            code = target.read_text(encoding="utf-8", errors="replace")
            uniforms, uses_channels, src_dialect = reflect_glsl_uniforms(code)
            return (
                {
                    "ok": True,
                    "id": f"custom/{target.stem}",
                    "title": extract_shader_title(code, target.stem),
                    "collection": "custom",
                    "path": f"shaders/{target.name}",
                    "dialect": "custom",
                    "source_dialect": src_dialect,
                    "is_custom": True,
                    "src_uri": f"shaders/{target.name}",
                    "preview_url": "",
                    "uniforms": uniforms,
                    "uses_channels": uses_channels,
                    "tags": ["custom", "fork", target.stem, src_dialect],
                    "lines": len(code.splitlines()),
                    "source": code,
                },
                None,
            )

        self._load_gallery_items()
        entry = self._catalog_by_id.get(sid)
        if entry is None:
            return None, f"Shader not found in catalog: {sid}"
        rel_path = str(entry.get("path") or "")
        if not rel_path or rel_path.startswith("/") or "\\" in rel_path or ".." in pathlib.PurePosixPath(rel_path).parts:
            return None, "Invalid catalog shader path"
        gallery_root = self.gallery_dir.resolve()
        try:
            target = (gallery_root / rel_path).resolve()
            target.relative_to(gallery_root)
        except ValueError:
            return None, "Forbidden shader path outside gallery"
        if not target.is_file():
            return None, f"Shader source file missing on disk: {rel_path}"

        code = target.read_text(encoding="utf-8", errors="replace")
        reflected, uses_ch, _ = reflect_glsl_uniforms(code)
        result = dict(entry)
        result["ok"] = True
        result["source"] = code
        result["lines"] = len(code.splitlines())
        if not result.get("uniforms") and reflected:
            result["uniforms"] = reflected
        result["uses_channels"] = bool(result.get("uses_channels") or uses_ch)
        return result, None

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
    shader_lab_path = TOOLS_DIR / "shader_lab.html"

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

            if clean_path in ("/shader-lab", "/shader-lab/"):
                if not shader_lab_path.is_file():
                    self.send_error(404, "shader_lab.html not found")
                    return None
                body = shader_lab_path.read_bytes()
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
            parsed = urllib.parse.urlparse(self.path)
            clean = parsed.path
            qs = urllib.parse.parse_qs(parsed.query)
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
                            "shader_lab",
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
            if clean == "/api/shaders/catalog":
                q = (qs.get("q") or [""])[0]
                collection = (qs.get("collection") or [""])[0]
                dialect = (qs.get("dialect") or [""])[0]
                try:
                    offset = int((qs.get("offset") or ["0"])[0])
                except ValueError:
                    offset = 0
                try:
                    limit = int((qs.get("limit") or ["48"])[0])
                except ValueError:
                    limit = 48
                self._send_json(
                    200,
                    state.query_shader_catalog(
                        q=q, collection=collection, dialect=dialect, offset=offset, limit=limit
                    ),
                )
                return
            if clean == "/api/shaders/source":
                sid = (qs.get("id") or [""])[0]
                data, err = state.resolve_shader_source(sid)
                if err or data is None:
                    code = 403 if err and "Forbidden" in err else (400 if err and "Invalid" in err else 404)
                    self._send_json(code, {"ok": False, "error": err or "Shader not found"})
                    return
                self._send_json(200, data)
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

            if clean == "/api/shaders/render-frame":
                payload = self._read_json_body()
                if payload is None:
                    return
                source = payload.get("source")
                shader_id = str(payload.get("id") or "").strip()
                if (source is None or not str(source).strip()) and shader_id:
                    resolved, err = state.resolve_shader_source(shader_id)
                    if err or not resolved:
                        self._send_json(404, {"ok": False, "error": err or "Shader not found"})
                        return
                    source = resolved["source"]
                if not isinstance(source, str) or not source.strip():
                    self._send_json(400, {"ok": False, "error": "Shader source cannot be empty"})
                    return
                if len(source.encode("utf-8")) > 512 * 1024:
                    self._send_json(413, {"ok": False, "error": "Shader source exceeds 512 KB limit"})
                    return

                try:
                    time_sec = float(payload.get("time", 1.2))
                except (TypeError, ValueError):
                    time_sec = 1.2
                time_sec = max(-1000.0, min(10000.0, time_sec))

                try:
                    width = int(payload.get("width", 640))
                except (TypeError, ValueError):
                    width = 640
                try:
                    height = int(payload.get("height", 480))
                except (TypeError, ValueError):
                    height = 480
                width = max(64, min(1920, width))
                height = max(64, min(1920, height))

                look = str(payload.get("look") or "").strip()
                if look == "none" or not re.fullmatch(r"[a-z0-9_]{1,64}", look):
                    look = ""

                uniforms_in = payload.get("uniforms") if isinstance(payload.get("uniforms"), dict) else {}
                reflected, uses_channels, dialect = reflect_glsl_uniforms(source)

                preview_dir = state.project_dir / "_shader_preview"
                preview_dir.mkdir(parents=True, exist_ok=True)
                ext = ".wgsl" if dialect == "wgsl" else ".glsl"
                in_file = preview_dir / f"preview{ext}"
                out_png = preview_dir / "preview.png"

                cmd = [
                    state.vc_bin,
                    "shader",
                    "preview",
                    "--in",
                    str(in_file),
                    "--out",
                    str(out_png),
                    "--time",
                    f"{time_sec:.4f}",
                    "--width",
                    str(width),
                    "--height",
                    str(height),
                ]
                if look:
                    cmd.extend(["--look", look])
                for k, v in uniforms_in.items():
                    key = str(k).strip()
                    if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", key):
                        continue
                    num = coerce_uniform_number(v)
                    if num is not None:
                        cmd.extend(["--uniform", f"{key}={num}"])

                t0 = time.monotonic()
                try:
                    with state.lock:
                        in_file.write_text(source, encoding="utf-8")
                        if out_png.exists():
                            try:
                                out_png.unlink()
                            except OSError:
                                pass
                        res = subprocess.run(
                            wrap_gpu_locks(cmd),
                            capture_output=True,
                            text=True,
                            timeout=45,
                        )
                        elapsed_ms = round((time.monotonic() - t0) * 1000.0, 1)
                        if res.returncode == 0 and out_png.is_file():
                            b64 = base64.b64encode(out_png.read_bytes()).decode("ascii")
                            self._send_json(
                                200,
                                {
                                    "ok": True,
                                    "data_uri": f"data:image/png;base64,{b64}",
                                    "url": "/_shader_preview/preview.png",
                                    "elapsed_ms": elapsed_ms,
                                    "width": width,
                                    "height": height,
                                    "dialect": dialect,
                                    "uses_channels": uses_channels,
                                    "uniforms": reflected,
                                },
                            )
                            return
                        raw_err = ANSI_ESCAPE_RE.sub("", (res.stderr or res.stdout or "").strip())
                        low_err = raw_err.lower()
                        cli_missing = (
                            "unrecognized subcommand 'shader'" in low_err
                            or "unknown subcommand" in low_err
                            or "error: unrecognized subcommand" in low_err
                            or "no such file or directory" in low_err
                        )
                        if cli_missing:
                            msg = (
                                "GPU shader preview CLI (`video-cortex shader preview`) is not compiled in the active "
                                f"binary ({state.vc_bin}) yet. Build with the shader engine enabled for live RTX 3090 frames; "
                                "browsing, editing, forking, FilmIr snippets, and Apply to Scene work immediately."
                            )
                        else:
                            msg = raw_err[-1600:] if raw_err else f"Shader preview failed (exit {res.returncode})"
                        self._send_json(
                            200,
                            {
                                "ok": False,
                                "cli_missing": cli_missing,
                                "error": msg,
                                "elapsed_ms": elapsed_ms,
                                "dialect": dialect,
                                "uniforms": reflected,
                            },
                        )
                except FileNotFoundError:
                    elapsed_ms = round((time.monotonic() - t0) * 1000.0, 1)
                    self._send_json(
                        200,
                        {
                            "ok": False,
                            "cli_missing": True,
                            "error": (
                                f"Video Cortex binary not found ({state.vc_bin}). "
                                "Compile `video-cortex` with `shader preview` support for live RTX 3090 rendering."
                            ),
                            "elapsed_ms": elapsed_ms,
                            "dialect": dialect,
                            "uniforms": reflected,
                        },
                    )
                except subprocess.TimeoutExpired:
                    elapsed_ms = round((time.monotonic() - t0) * 1000.0, 1)
                    self._send_json(
                        200,
                        {
                            "ok": False,
                            "error": "GPU shader render timed out after 45s (check for infinite loops in shader code).",
                            "elapsed_ms": elapsed_ms,
                            "dialect": dialect,
                            "uniforms": reflected,
                        },
                    )
                except Exception as exc:
                    elapsed_ms = round((time.monotonic() - t0) * 1000.0, 1)
                    self._send_json(
                        500,
                        {
                            "ok": False,
                            "error": str(exc),
                            "elapsed_ms": elapsed_ms,
                            "uniforms": reflected,
                        },
                    )
                return

            if clean == "/api/shaders/save-custom":
                payload = self._read_json_body()
                if payload is None:
                    return
                source = payload.get("source")
                if not isinstance(source, str) or not source.strip():
                    self._send_json(400, {"ok": False, "error": "Shader source cannot be empty"})
                    return
                if len(source.encode("utf-8")) > 512 * 1024:
                    self._send_json(413, {"ok": False, "error": "Shader source exceeds 512 KB limit"})
                    return
                raw_slug = str(payload.get("slug") or payload.get("title") or "").strip()
                safe_slug = sanitize_shader_slug(raw_slug)
                if not safe_slug:
                    self._send_json(400, {"ok": False, "error": "Provide a valid slug or shader name"})
                    return

                shaders_dir = (state.project_dir / "shaders").resolve()
                shaders_dir.mkdir(parents=True, exist_ok=True)
                target = (shaders_dir / f"{safe_slug}.glsl").resolve()
                try:
                    target.relative_to(shaders_dir)
                except ValueError:
                    self._send_json(403, {"ok": False, "error": "Invalid shader save destination"})
                    return

                uniforms, uses_channels, src_dialect = reflect_glsl_uniforms(source)
                tmp_file = shaders_dir / f".{safe_slug}.tmp.glsl"
                try:
                    with state.lock:
                        tmp_file.write_text(source, encoding="utf-8")
                        tmp_file.replace(target)
                except Exception as exc:
                    self._send_json(500, {"ok": False, "error": f"Failed saving custom shader: {exc}"})
                    return

                self._send_json(
                    200,
                    {
                        "ok": True,
                        "id": f"custom/{safe_slug}",
                        "slug": safe_slug,
                        "title": extract_shader_title(source, safe_slug),
                        "path": f"shaders/{safe_slug}.glsl",
                        "src_uri": f"shaders/{safe_slug}.glsl",
                        "dialect": "custom",
                        "source_dialect": src_dialect,
                        "uses_channels": uses_channels,
                        "uniforms": uniforms,
                        "lines": len(source.splitlines()),
                    },
                )
                return

            if clean == "/api/shaders/apply-to-scene":
                payload = self._read_json_body()
                if payload is None:
                    return
                scene_id = str(payload.get("scene_id") or "").strip()
                src_uri = str(payload.get("src") or "").strip()
                inline_src = payload.get("inline")
                if not scene_id:
                    self._send_json(400, {"ok": False, "error": "Missing scene_id"})
                    return
                if not src_uri and not (isinstance(inline_src, str) and inline_src.strip()):
                    self._send_json(400, {"ok": False, "error": "Provide either shader src URI or inline GLSL"})
                    return

                sb_dir = state.project_dir / "storyboard"
                sb_dir.mkdir(parents=True, exist_ok=True)
                out_ir = sb_dir / "directed_film.json"

                src_ir: pathlib.Path | None = out_ir if out_ir.is_file() else None
                if src_ir is None:
                    cand = state.active_ir_for_render()
                    if cand and cand.suffix == ".json" and cand.is_file():
                        src_ir = cand
                if src_ir is None:
                    cand = state.base_ir_for_direction()
                    if cand and cand.suffix == ".json" and cand.is_file():
                        src_ir = cand
                if src_ir is None:
                    self._send_json(400, {"ok": False, "error": "No JSON FilmIr found in project directory"})
                    return

                ir_data = read_json_safe(src_ir)
                if not isinstance(ir_data, dict):
                    self._send_json(500, {"ok": False, "error": f"Failed parsing FilmIr JSON: {src_ir.name}"})
                    return

                uniforms_clean: dict[str, float | int] = {}
                raw_uniforms = payload.get("uniforms")
                if isinstance(raw_uniforms, dict):
                    for k, v in raw_uniforms.items():
                        key = str(k).strip()
                        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", key):
                            continue
                        num = coerce_uniform_number(v)
                        if num is not None:
                            uniforms_clean[key] = num

                shader_cfg: dict[str, Any] = {
                    "src": src_uri,
                    "y_flip": bool(payload.get("y_flip", True)),
                }
                if isinstance(inline_src, str) and inline_src.strip():
                    shader_cfg["inline"] = inline_src
                try:
                    t_off = float(payload.get("time_offset", 0.0))
                    if t_off != 0.0:
                        shader_cfg["time_offset"] = round(t_off, 4)
                except (TypeError, ValueError):
                    pass
                try:
                    spd = float(payload.get("speed", 1.0))
                    if spd != 1.0:
                        shader_cfg["speed"] = round(spd, 4)
                except (TypeError, ValueError):
                    pass
                try:
                    op = float(payload.get("opacity", 1.0))
                    if op != 1.0:
                        shader_cfg["opacity"] = max(0.0, min(1.0, round(op, 4)))
                except (TypeError, ValueError):
                    pass
                blend = str(payload.get("blend_mode") or "").strip()
                if blend and blend.lower() != "replace":
                    shader_cfg["blend_mode"] = blend
                if uniforms_clean:
                    shader_cfg["uniforms"] = uniforms_clean

                matched_scene = False
                scenes_arr = ir_data.get("scenes")
                if isinstance(scenes_arr, list):
                    for entry in scenes_arr:
                        if not isinstance(entry, dict):
                            continue
                        if str(entry.get("id") or "") == scene_id:
                            target_scene = entry.get("scene") if isinstance(entry.get("scene"), dict) else entry
                            target_scene["shader"] = shader_cfg
                            look = str(payload.get("look") or "").strip()
                            if bool(payload.get("apply_look", False)) and look and look != "none":
                                grade = target_scene.get("grade") if isinstance(target_scene.get("grade"), dict) else {}
                                grade["look"] = look
                                target_scene["grade"] = grade
                            matched_scene = True
                            break

                if not matched_scene:
                    self._send_json(404, {"ok": False, "error": f"Scene '{scene_id}' not found in {src_ir.name}"})
                    return

                refreshed = False
                refresh_warning: str | None = None
                tmp_ir = sb_dir / ".directed_film.tmp.json"
                try:
                    with state.lock:
                        tmp_ir.write_text(json.dumps(ir_data, indent=2) + "\n", encoding="utf-8")
                        tmp_ir.replace(out_ir)

                        if bool(payload.get("refresh_storyboard", False)):
                            title = state.explicit_title or state.project_dir.name
                            cmd = wrap_gpu_locks(
                                [
                                    state.vc_bin,
                                    "storyboard",
                                    "--ir",
                                    str(out_ir),
                                    "--out-dir",
                                    str(sb_dir),
                                    "--title",
                                    str(title),
                                    "--preview-width",
                                    str(state.preview_width),
                                ]
                            )
                            try:
                                r = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
                                if r.returncode == 0:
                                    refreshed = True
                                else:
                                    refresh_warning = ANSI_ESCAPE_RE.sub(
                                        "", (r.stderr or r.stdout or "").strip()
                                    )[-300:]
                            except Exception as exc:
                                refresh_warning = str(exc)
                except Exception as exc:
                    self._send_json(500, {"ok": False, "error": f"Failed writing {out_ir.name}: {exc}"})
                    return

                self._send_json(
                    200,
                    {
                        "ok": True,
                        "scene_id": scene_id,
                        "directed_ir": str(out_ir),
                        "shader": shader_cfg,
                        "storyboard_refreshed": refreshed,
                        "refresh_warning": refresh_warning,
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
