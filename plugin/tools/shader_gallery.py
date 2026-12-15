#!/usr/bin/env python3
"""
shader_gallery.py — Searchable catalog library & CLI for Video Cortex's
1,001 standalone GLSL shaders (gokayfem/glsl-studies + shader-skills showcases)
and custom shader bundler (delegating to plugin/skills/shader-art-coding/scripts/glsl_tools.py).

Standard library only. Supports both Python library import and CLI with `--json`.

Examples:
  python3 plugin/tools/shader_gallery.py collections --json
  python3 plugin/tools/shader_gallery.py search "gear" --json
  python3 plugin/tools/shader_gallery.py search "ocean" --collection liquids --json
  python3 plugin/tools/shader_gallery.py inspect mechanical/02_involute_gear_pair --json
  python3 plugin/tools/shader_gallery.py bundle sketch.glsl -o bundled.glsl --json
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_GALLERY_DIR = REPO_ROOT / "shaders" / "gallery"
SKILL_DIR = REPO_ROOT / "plugin" / "skills" / "shader-art-coding"
GLSL_TOOLS_PATH = SKILL_DIR / "scripts" / "glsl_tools.py"

BUILTIN_UNIFORMS = frozenset(
    {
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
)

_UNIFORM_RE = re.compile(
    r"\buniform\s+(?:(?:lowp|mediump|highp)\s+)?([A-Za-z_]\w*)\s+([^;]+);",
)

_CATALOG_CACHE: dict[str, tuple[float, dict[str, Any]]] = {}


def get_gallery_dir() -> Path:
    """Resolve the active shaders/gallery directory (honors VIDEO_CORTEX_SHADERS_DIR)."""
    env_dir = os.environ.get("VIDEO_CORTEX_SHADERS_DIR")
    if env_dir:
        return Path(env_dir).expanduser().resolve()
    return DEFAULT_GALLERY_DIR


def get_catalog_path(catalog_path: str | Path | None = None) -> Path:
    if catalog_path is not None:
        return Path(catalog_path).expanduser().resolve()
    return get_gallery_dir() / "catalog.json"


def load_catalog(catalog_path: str | Path | None = None) -> dict[str, Any]:
    """Load and cache shaders/gallery/catalog.json (auto-reloads on mtime change)."""
    path = get_catalog_path(catalog_path)
    if not path.is_file():
        raise FileNotFoundError(f"Shader catalog not found: {path}")
    mtime = path.stat().st_mtime
    key = str(path)
    cached = _CATALOG_CACHE.get(key)
    if cached is not None and cached[0] == mtime:
        return cached[1]
    data = json.loads(path.read_text(encoding="utf-8"))
    _CATALOG_CACHE[key] = (mtime, data)
    return data


def list_collections(catalog: dict[str, Any] | None = None) -> list[dict[str, Any]]:
    """Return all collections with slug, title, count, and dialect."""
    cat = catalog if catalog is not None else load_catalog()
    collections = cat.get("collections")
    if isinstance(collections, list) and collections:
        return [dict(c) for c in collections]
    # Fallback derivation if a minimal catalog lacks precomputed collections
    counts: dict[str, dict[str, Any]] = {}
    for item in cat.get("shaders", []):
        slug = item.get("collection", "unknown")
        if slug not in counts:
            counts[slug] = {
                "slug": slug,
                "title": slug.replace("_", " ").title(),
                "count": 0,
                "dialect": item.get("dialect", "glsl_study"),
            }
        counts[slug]["count"] += 1
    return list(counts.values())


def _normalize_shader_id(shader_id: str) -> str:
    s = shader_id.strip()
    if s.startswith("shader://"):
        s = s[len("shader://") :]
    s = s.lstrip("/")
    if s.endswith(".glsl"):
        s = s[:-5]
    return s


def _validate_safe_relpath(rel_path: str, base_dir: Path) -> Path:
    """Resolve rel_path under base_dir and reject any path-traversal attempt."""
    if not rel_path or "\x00" in rel_path or rel_path.startswith("/") or "\\" in rel_path:
        raise ValueError(f"Unsafe shader path: {rel_path!r}")
    parts = Path(rel_path).parts
    if any(p in ("..", "") for p in parts):
        raise ValueError(f"Path traversal rejected: {rel_path!r}")
    base_resolved = base_dir.resolve()
    target = (base_resolved / rel_path).resolve()
    if not target.is_relative_to(base_resolved):
        raise ValueError(f"Path escapes gallery root: {rel_path!r}")
    return target


def analyze_glsl_source(source: str) -> dict[str, Any]:
    """Inspect a GLSL source string for dialect, custom uniforms, channel usage, and line count."""
    no_comments = re.sub(r"/\*.*?\*/", "", source, flags=re.S)
    no_comments = re.sub(r"//[^\n]*", "", no_comments)

    if re.search(r"\bmainImage\s*\(", no_comments) or re.search(r"\biResolution\b", no_comments):
        dialect = "shadertoy"
    elif "@fragment" in no_comments:
        dialect = "wgsl"
    else:
        dialect = "glsl_study"

    seen: set[str] = set()
    uniforms: list[dict[str, str]] = []
    for m in _UNIFORM_RE.finditer(no_comments):
        ty = m.group(1)
        for item in m.group(2).split(","):
            item = item.strip()
            if not item:
                continue
            name = re.split(r"[\s\[=]", item)[0]
            if not name or name in BUILTIN_UNIFORMS or name in seen:
                continue
            seen.add(name)
            uniforms.append({"name": name, "type": ty})

    body_no_decls = re.sub(r"\buniform\b[^;]*;", "", no_comments)
    uses_channels = bool(re.search(r"\biChannel[0-3]\b", body_no_decls))
    return {
        "dialect": dialect,
        "uniforms": uniforms,
        "uses_channels": uses_channels,
        "lines": len(source.splitlines()),
    }


def _score_shader(item: dict[str, Any], query_lower: str, tokens: list[str]) -> int:
    """Return a positive relevance score if all tokens match, or 0 if no match."""
    sid = item.get("id", "").lower()
    title = item.get("title", "").lower()
    col = item.get("collection", "").lower()
    subcol = item.get("subcollection", "").lower()
    tags = [t.lower() for t in item.get("tags", [])]
    uniform_names = [u.get("name", "").lower() for u in item.get("uniforms", [])]

    haystack = " ".join([sid, title, col, subcol, " ".join(tags), " ".join(uniform_names)])
    for tok in tokens:
        if tok not in haystack:
            return 0

    score = 1
    if query_lower == sid or query_lower == title:
        score += 100
    if query_lower in title:
        score += 40
    if query_lower in sid:
        score += 30
    if query_lower == col or query_lower == subcol:
        score += 25
    for tok in tokens:
        if tok in title:
            score += 15
        if tok in sid:
            score += 10
        if tok in tags:
            score += 8
        elif any(tok in t for t in tags):
            score += 4
        if tok == col or tok == subcol:
            score += 6
        if any(tok in u for u in uniform_names):
            score += 5
    return score


def search_shaders(
    query: str = "",
    collection: str | None = None,
    dialect: str | None = None,
    limit: int = 50,
    offset: int = 0,
    uses_channels: bool | None = None,
    catalog: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Filter and rank shaders by query, collection, dialect, and channel usage."""
    cat = catalog if catalog is not None else load_catalog()
    shaders = cat.get("shaders", [])

    col_filter = collection.strip().lower() if collection else None
    if col_filter in ("", "all", "*"):
        col_filter = None

    dialect_filter = dialect.strip().lower() if dialect else None
    if dialect_filter in ("", "all", "*"):
        dialect_filter = None

    q = (query or "").strip().lower()
    tokens = [t for t in re.split(r"[\s/,+]+", q) if t]

    matched: list[tuple[int, int, dict[str, Any]]] = []
    for idx, item in enumerate(shaders):
        if col_filter is not None:
            if item.get("collection", "").lower() != col_filter and item.get("subcollection", "").lower() != col_filter:
                continue
        if dialect_filter is not None and item.get("dialect", "").lower() != dialect_filter:
            continue
        if uses_channels is not None and bool(item.get("uses_channels", False)) != uses_channels:
            continue
        if tokens:
            score = _score_shader(item, q, tokens)
            if score <= 0:
                continue
            matched.append((score, -idx, item))
        else:
            matched.append((0, -idx, item))

    if tokens:
        matched.sort(key=lambda t: (t[0], t[1]), reverse=True)

    total = len(matched)
    safe_offset = max(0, int(offset))
    safe_limit = max(0, int(limit)) if limit is not None else total
    sliced = [t[2] for t in matched[safe_offset : safe_offset + safe_limit]]
    return {
        "total": total,
        "offset": safe_offset,
        "limit": safe_limit,
        "count": len(sliced),
        "items": sliced,
    }


def get_shader_entry(shader_id: str, catalog: dict[str, Any] | None = None) -> dict[str, Any]:
    """Look up a catalog entry by id (accepts 'collection/slug', 'shader://...', or '.glsl')."""
    norm = _normalize_shader_id(shader_id)
    cat = catalog if catalog is not None else load_catalog()
    for item in cat.get("shaders", []):
        if item.get("id") == norm:
            return dict(item)
    raise KeyError(f"Shader not found in catalog: {shader_id!r}")


def get_shader_source(shader_id: str, catalog: dict[str, Any] | None = None) -> str:
    """Safely load the standalone GLSL source for a catalog shader ID."""
    entry = get_shader_entry(shader_id, catalog=catalog)
    gallery_dir = get_gallery_dir()
    target = _validate_safe_relpath(entry["path"], gallery_dir)
    if not target.is_file():
        raise FileNotFoundError(f"Shader source file missing on disk: {target}")
    return target.read_text(encoding="utf-8")


def inspect_shader(
    shader_id: str,
    include_source: bool = False,
    catalog: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Return full metadata for a catalog shader, optionally including its GLSL source."""
    entry = get_shader_entry(shader_id, catalog=catalog)
    gallery_dir = get_gallery_dir()
    target = _validate_safe_relpath(entry["path"], gallery_dir)
    result = dict(entry)
    result["uri"] = f"shader://{entry['id']}"
    result["abs_path"] = str(target)
    result["exists"] = target.is_file()
    if include_source:
        result["source"] = get_shader_source(entry["id"], catalog=catalog)
    return result


def bundle_custom_shader(
    glsl_path_or_code: str | Path,
    out_path: str | Path | None = None,
    keep_docs: bool = True,
) -> dict[str, Any]:
    """
    Bundle a custom Shadertoy/GLSL shader against plugin/skills/shader-art-coding/glsl/
    by delegating to plugin/skills/shader-art-coding/scripts/glsl_tools.py.

    `glsl_path_or_code` may be either a Path/string pointing to an existing `.glsl` file
    or raw GLSL source code.
    """
    if not GLSL_TOOLS_PATH.is_file():
        raise FileNotFoundError(f"glsl_tools.py not found at {GLSL_TOOLS_PATH}")

    is_file = False
    input_path: Path | None = None
    if isinstance(glsl_path_or_code, Path):
        if not glsl_path_or_code.is_file():
            raise FileNotFoundError(f"Input shader file not found: {glsl_path_or_code}")
        is_file = True
        input_path = glsl_path_or_code.resolve()
    else:
        raw = str(glsl_path_or_code)
        # Treat as path only if single-line and exists on disk
        if "\n" not in raw and len(raw) < 4096:
            candidate = Path(raw).expanduser()
            if candidate.is_file():
                is_file = True
                input_path = candidate.resolve()

    tmp_in: Path | None = None
    try:
        if not is_file:
            fd, tmp_name = tempfile.mkstemp(prefix="vc_bundle_", suffix=".glsl")
            os.close(fd)
            tmp_in = Path(tmp_name)
            tmp_in.write_text(str(glsl_path_or_code), encoding="utf-8")
            src_arg = str(tmp_in)
        else:
            src_arg = str(input_path)

        cmd = [sys.executable, str(GLSL_TOOLS_PATH), "bundle", src_arg]
        if not keep_docs:
            cmd.append("--no-docs")

        proc = subprocess.run(
            cmd,
            cwd=str(SKILL_DIR),
            capture_output=True,
            text=True,
        )
        if proc.returncode != 0:
            raise RuntimeError(
                f"glsl_tools.py bundle failed (exit {proc.returncode}): "
                f"{proc.stderr.strip() or proc.stdout.strip()}"
            )
        bundled = proc.stdout
    finally:
        if tmp_in is not None and tmp_in.exists():
            tmp_in.unlink(missing_ok=True)

    resolved_out: str | None = None
    if out_path is not None:
        out_p = Path(out_path).expanduser().resolve()
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(bundled, encoding="utf-8")
        resolved_out = str(out_p)

    meta = analyze_glsl_source(bundled)
    return {
        "ok": True,
        "source_mode": "file" if is_file else "code",
        "input_path": str(input_path) if input_path is not None else None,
        "out_path": resolved_out,
        "bytes": len(bundled.encode("utf-8")),
        **meta,
        "bundled_source": bundled,
    }


def _cmd_collections(args: argparse.Namespace) -> int:
    cat = load_catalog()
    cols = list_collections(cat)
    if args.json:
        payload = {
            "total_collections": len(cols),
            "total_shaders": cat.get("total_shaders", sum(c["count"] for c in cols)),
            "collections": cols,
        }
        print(json.dumps(payload, indent=2, ensure_ascii=False))
    else:
        print(f"Collections ({len(cols)}, {cat.get('total_shaders', 0)} shaders total):")
        for c in cols:
            print(f"  {c['slug']:20s}  {c['count']:4d}  [{c['dialect']:10s}]  {c['title']}")
    return 0


def _cmd_search(args: argparse.Namespace) -> int:
    uses_channels: bool | None = False if args.no_channels else None
    res = search_shaders(
        query=args.query or "",
        collection=args.collection,
        dialect=args.dialect,
        limit=args.limit,
        offset=args.offset,
        uses_channels=uses_channels,
    )
    if args.json:
        print(json.dumps(res, indent=2, ensure_ascii=False))
    else:
        print(
            f"Found {res['total']} shader(s) "
            f"(showing {res['count']} from offset {res['offset']}):"
        )
        for item in res["items"]:
            uni = ", ".join(u["name"] for u in item.get("uniforms", [])[:4])
            uni_s = f" | uniforms: {uni}" if uni else ""
            print(f"  shader://{item['id']:48s} [{item['dialect']}] {item['title']}{uni_s}")
    return 0


def _cmd_inspect(args: argparse.Namespace) -> int:
    try:
        info = inspect_shader(args.shader_id, include_source=args.source)
    except KeyError as exc:
        if args.json:
            print(json.dumps({"ok": False, "error": str(exc)}))
        else:
            print(f"error: {exc}", file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps(info, indent=2, ensure_ascii=False))
    else:
        print(f"ID:          {info['id']}")
        print(f"URI:         {info['uri']}")
        print(f"Title:       {info['title']}")
        print(f"Collection:  {info['collection']}")
        if info.get("subcollection"):
            print(f"Subcategory: {info['subcollection']}")
        print(f"Dialect:     {info['dialect']}")
        print(f"Path:        {info['path']} ({info['lines']} lines)")
        print(f"Channels:    {info['uses_channels']}")
        print(f"Preview URL: {info.get('preview_url') or 'none'}")
        uniforms = info.get("uniforms", [])
        if uniforms:
            print("Uniforms:    " + ", ".join(f"{u['type']} {u['name']}" for u in uniforms))
        else:
            print("Uniforms:    (built-ins only)")
        print("Tags:        " + ", ".join(info.get("tags", [])))
        if args.source:
            print("\n--- SOURCE ---")
            print(info["source"])
    return 0


def _cmd_bundle(args: argparse.Namespace) -> int:
    if args.input == "-":
        raw_input: str | Path = sys.stdin.read()
    elif args.code:
        raw_input = args.input
    else:
        p = Path(args.input).expanduser()
        if not p.is_file():
            err = f"Input shader file not found: {args.input}"
            if args.json:
                print(json.dumps({"ok": False, "error": err}))
            else:
                print(f"error: {err}", file=sys.stderr)
            return 1
        raw_input = p

    try:
        result = bundle_custom_shader(
            raw_input,
            out_path=args.out,
            keep_docs=not args.no_docs,
        )
    except Exception as exc:
        if args.json:
            print(json.dumps({"ok": False, "error": str(exc)}))
        else:
            print(f"error: {exc}", file=sys.stderr)
        return 1

    if args.json:
        payload = dict(result)
        if not args.include_source and args.out:
            payload.pop("bundled_source", None)
        print(json.dumps(payload, indent=2, ensure_ascii=False))
    else:
        if args.out:
            print(
                f"Bundled {result['lines']} lines ({result['bytes']} bytes, "
                f"dialect={result['dialect']}) -> {result['out_path']}"
            )
        else:
            sys.stdout.write(result["bundled_source"])
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="shader_gallery.py",
        description="Search, inspect, and bundle Video Cortex GLSL shaders.",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_col = sub.add_parser("collections", help="List all 45 shader collections with counts")
    p_col.add_argument("--json", action="store_true", help="Emit machine-readable JSON")
    p_col.set_defaults(func=_cmd_collections)

    p_search = sub.add_parser("search", help="Search the 1,001-shader gallery catalog")
    p_search.add_argument("query", nargs="?", default="", help="Keywords (title, id, tag, uniform)")
    p_search.add_argument("--collection", "-c", default=None, help="Filter by collection or showcase subcategory")
    p_search.add_argument("--dialect", "-d", default=None, choices=["glsl_study", "shadertoy", "all"], help="Filter by shader dialect")
    p_search.add_argument("--limit", "-l", type=int, default=50, help="Max results to return (default 50)")
    p_search.add_argument("--offset", type=int, default=0, help="Pagination offset (default 0)")
    p_search.add_argument("--no-channels", action="store_true", help="Exclude shaders reading iChannel0..3")
    p_search.add_argument("--json", action="store_true", help="Emit machine-readable JSON")
    p_search.set_defaults(func=_cmd_search)

    p_inspect = sub.add_parser("inspect", help="Inspect metadata (and optionally source) of one shader")
    p_inspect.add_argument("shader_id", help="Shader ID or shader:// URI (e.g. mechanical/02_involute_gear_pair)")
    p_inspect.add_argument("--source", action="store_true", help="Include full standalone GLSL source")
    p_inspect.add_argument("--json", action="store_true", help="Emit machine-readable JSON")
    p_inspect.set_defaults(func=_cmd_inspect)

    p_bundle = sub.add_parser(
        "bundle",
        help="Bundle a custom shader against shader-art-coding's GLSL library via glsl_tools.py",
    )
    p_bundle.add_argument("input", help="Path to custom .glsl file, '-' for stdin, or raw GLSL with --code")
    p_bundle.add_argument("-o", "--out", default=None, help="Output file path for bundled standalone GLSL")
    p_bundle.add_argument("--code", action="store_true", help="Treat input argument as raw GLSL code string")
    p_bundle.add_argument("--no-docs", action="store_true", help="Strip /// doc comments from bundled library functions")
    p_bundle.add_argument("--include-source", action="store_true", help="Keep bundled_source in --json output even when --out is set")
    p_bundle.add_argument("--json", action="store_true", help="Emit machine-readable JSON")
    p_bundle.set_defaults(func=_cmd_bundle)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
