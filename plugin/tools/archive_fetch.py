#!/usr/bin/env python3
"""
archive_fetch.py — Verified public-domain / Creative Commons archive search, download,
attribution manifest, and alpha cutout matting for Video Cortex documentaries.

Supported archives (zero API keys required):
  - wikimedia : Wikimedia Commons MediaWiki API
  - loc       : U.S. Library of Congress Digital Collections JSON API
  - ia        : Internet Archive Advanced Search & Metadata API
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor, as_completed
import argparse
import collections
import json
import pathlib
import sys
import urllib.parse
from typing import Any

import numpy as np
import requests
from PIL import Image, ImageEnhance, ImageFilter

USER_AGENT = "VideoCortexArchiveResearcher/1.2 (https://github.com/phenomenon0/video-cortex)"
ALLOWED_LICENSES = ("public domain", "cc0", "cc-by", "cc by", "pd", "no known restrictions")


def _http_get_json(url: str, params: dict[str, Any] | None = None, timeout: int = 8) -> dict[str, Any]:
    r = requests.get(url, params=params, headers={"User-Agent": USER_AGENT}, timeout=timeout)
    r.raise_for_status()
    return r.json()


def search_openverse(query: str, limit: int = 8) -> list[dict[str, Any]]:
    data = _http_get_json(
        "https://api.openverse.org/v1/images/",
        params={"q": query, "page_size": min(limit, 20)},
    )
    out: list[dict[str, Any]] = []
    for item in (data.get("results") or [])[:limit]:
        img_url = item.get("url") or item.get("thumbnail")
        if not img_url:
            continue
        out.append(
            {
                "source": f"openverse:{item.get('source', 'cc')}",
                "title": item.get("title") or "Openverse Image",
                "image_url": item.get("thumbnail") or img_url,
                "full_url": img_url,
                "source_url": item.get("foreign_landing_url") or img_url,
                "width": item.get("width") or 0,
                "height": item.get("height") or 0,
                "license": f"{str(item.get('license', 'cc')).upper()} {item.get('license_version', '')}".strip(),
                "creator": str(item.get("creator") or "")[:120],
                "usage_tier": "cleared_for_render",
            }
        )
    return out


def search_artic(query: str, limit: int = 8) -> list[dict[str, Any]]:
    data = _http_get_json(
        "https://api.artic.edu/api/v1/artworks/search",
        params={"q": query, "limit": limit, "fields": "id,title,image_id,artist_display,is_public_domain"},
    )
    iiif = ((data.get("config") or {}).get("iiif_url")) or "https://www.artic.edu/iiif/2"
    out: list[dict[str, Any]] = []
    for item in (data.get("data") or [])[:limit]:
        img_id = item.get("image_id")
        if not img_id:
            continue
        is_pd = bool(item.get("is_public_domain"))
        out.append(
            {
                "source": "artic",
                "title": item.get("title") or f"Art Institute #{item.get('id')}",
                "image_url": f"{iiif}/{img_id}/full/843,/0/default.jpg",
                "full_url": f"{iiif}/{img_id}/full/1686,/0/default.jpg",
                "source_url": f"https://www.artic.edu/artworks/{item.get('id')}",
                "width": 0,
                "height": 0,
                "license": "CC0 Public Domain (Art Institute of Chicago)" if is_pd else "Art Institute Reference (verify rights)",
                "creator": str(item.get("artist_display") or "")[:120],
                "usage_tier": "cleared_for_render" if is_pd else "moodboard_reference",
            }
        )
    return out


def search_cleveland(query: str, limit: int = 8) -> list[dict[str, Any]]:
    data = _http_get_json(
        "https://openaccess-api.clevelandart.org/api/artworks/",
        params={"q": query, "has_image": 1, "cc0": 1, "limit": limit},
    )
    out: list[dict[str, Any]] = []
    for item in (data.get("data") or [])[:limit]:
        web = ((item.get("images") or {}).get("web")) or {}
        img_url = web.get("url")
        if not img_url:
            continue
        creators = [c.get("description", "") for c in (item.get("creators") or []) if isinstance(c, dict)]
        out.append(
            {
                "source": "cleveland",
                "title": item.get("title") or "Cleveland Museum Artwork",
                "image_url": img_url,
                "full_url": img_url,
                "source_url": item.get("url") or img_url,
                "width": int(web.get("width") or 0),
                "height": int(web.get("height") or 0),
                "license": "CC0 Public Domain (Cleveland Museum of Art)",
                "creator": ", ".join([c for c in creators if c])[:120],
                "usage_tier": "cleared_for_render",
            }
        )
    return out


def search_wikimedia(query: str, limit: int = 8) -> list[dict[str, Any]]:
    data = _http_get_json(
        "https://commons.wikimedia.org/w/api.php",
        params={
            "action": "query",
            "format": "json",
            "generator": "search",
            "gsrnamespace": 6,
            "gsrsearch": query,
            "gsrlimit": limit,
            "prop": "imageinfo",
            "iiprop": "url|size|mime|extmetadata",
            "iiurlwidth": 1280,
        },
    )
    pages = (data.get("query") or {}).get("pages") or {}
    out: list[dict[str, Any]] = []
    for _, page in sorted(pages.items(), key=lambda kv: kv[1].get("index", 9999)):
        infos = page.get("imageinfo") or []
        if not infos:
            continue
        info = infos[0]
        mime = str(info.get("mime", ""))
        if not mime.startswith("image/"):
            continue
        meta = info.get("extmetadata") or {}
        lic = (meta.get("LicenseShortName") or {}).get("value") or "Unknown"
        artist = (meta.get("Artist") or {}).get("value") or ""
        desc_url = info.get("descriptionurl") or ""
        out.append(
            {
                "source": "wikimedia",
                "title": page.get("title", "").removeprefix("File:"),
                "image_url": info.get("thumburl") or info.get("url"),
                "full_url": info.get("url"),
                "source_url": desc_url,
                "width": info.get("width", 0),
                "height": info.get("height", 0),
                "license": lic,
                "creator": _strip_html(artist)[:120],
            }
        )
    return out


def search_loc(query: str, limit: int = 8) -> list[dict[str, Any]]:
    data = _http_get_json(
        "https://www.loc.gov/photos/",
        params={"q": query, "fo": "json", "c": limit},
    )
    out: list[dict[str, Any]] = []
    for item in (data.get("results") or [])[:limit]:
        imgs = item.get("image_url") or []
        img_url = next((u for u in reversed(imgs) if isinstance(u, str) and u.startswith("http")), None)
        if not img_url:
            continue
        out.append(
            {
                "source": "loc",
                "title": item.get("title") or "Library of Congress Plate",
                "image_url": img_url,
                "full_url": img_url,
                "source_url": item.get("id") or item.get("url") or "",
                "width": 0,
                "height": 0,
                "license": "Library of Congress (check rights advisory)",
                "creator": ", ".join(item.get("contributor") or [])[:120],
            }
        )
    return out


def search_internet_archive(query: str, limit: int = 8) -> list[dict[str, Any]]:
    q = f"({query}) AND mediatype:image"
    data = _http_get_json(
        "https://archive.org/advancedsearch.php",
        params={
            "q": q,
            "fl[]": ["identifier", "title", "creator", "licenseurl"],
            "rows": limit,
            "output": "json",
        },
    )
    docs = ((data.get("response") or {}).get("docs")) or []
    out: list[dict[str, Any]] = []
    for d in docs:
        ident = d.get("identifier")
        if not ident:
            continue
        out.append(
            {
                "source": "ia",
                "title": d.get("title") or ident,
                "image_url": f"https://archive.org/services/img/{urllib.parse.quote(ident)}",
                "full_url": f"https://archive.org/details/{urllib.parse.quote(ident)}",
                "source_url": f"https://archive.org/details/{urllib.parse.quote(ident)}",
                "width": 0,
                "height": 0,
                "license": d.get("licenseurl") or "Internet Archive (verify rights)",
                "creator": str(d.get("creator") or "")[:120],
            }
        )
    return out


def _strip_html(s: str) -> str:
    out = []
    in_tag = False
    for ch in s:
        if ch == "<":
            in_tag = True
        elif ch == ">":
            in_tag = False
        elif not in_tag:
            out.append(ch)
    return " ".join("".join(out).split())


def make_cutout(img: Image.Image, tolerance: float = 34.0, feather: float = 1.6) -> Image.Image:
    """Create a subject alpha cutout using `rembg` when available, else border-connected
    color-distance flood-fill matting + feathered edge cleanup (pure PIL + NumPy)."""
    try:
        from rembg import remove  # type: ignore

        return remove(img.convert("RGBA"))
    except Exception:
        pass

    rgba = img.convert("RGBA")
    arr = np.array(rgba, dtype=np.float32)
    h, w, _ = arr.shape
    rgb = arr[:, :, :3]

    # Sample border pixels to estimate dominant background color
    border = np.concatenate(
        [rgb[0, :, :], rgb[-1, :, :], rgb[:, 0, :], rgb[:, -1, :]], axis=0
    )
    bg = np.median(border, axis=0)

    dist = np.linalg.norm(rgb - bg[None, None, :], axis=2)
    bg_candidate = dist < tolerance

    # BFS flood-fill from image border so interior matching highlights stay opaque!
    visited = np.zeros((h, w), dtype=bool)
    q: collections.deque[tuple[int, int]] = collections.deque()
    for x in range(w):
        if bg_candidate[0, x]:
            visited[0, x] = True
            q.append((0, x))
        if bg_candidate[h - 1, x]:
            visited[h - 1, x] = True
            q.append((h - 1, x))
    for y in range(h):
        if bg_candidate[y, 0] and not visited[y, 0]:
            visited[y, 0] = True
            q.append((y, 0))
        if bg_candidate[y, w - 1] and not visited[y, w - 1]:
            visited[y, w - 1] = True
            q.append((y, w - 1))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and bg_candidate[ny, nx]:
                visited[ny, nx] = True
                q.append((ny, nx))

    alpha = np.where(visited, 0, 255).astype(np.uint8)
    alpha_img = Image.fromarray(alpha)
    if feather > 0.2:
        alpha_img = alpha_img.filter(ImageFilter.GaussianBlur(radius=feather))
    out = rgba.copy()
    out.putalpha(alpha_img)
    return out


def grade_archival(img: Image.Image, sepia: float = 0.0, contrast: float = 1.06) -> Image.Image:
    rgba = img.convert("RGBA")
    rgb = ImageEnhance.Contrast(rgba.convert("RGB")).enhance(contrast)
    if sepia > 0.01:
        a = min(max(sepia, 0.0), 1.0)
        arr = np.array(rgb, dtype=np.float32)
        r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
        sr = np.clip(0.393 * r + 0.769 * g + 0.189 * b, 0, 255)
        sg = np.clip(0.349 * r + 0.686 * g + 0.168 * b, 0, 255)
        sb = np.clip(0.272 * r + 0.534 * g + 0.131 * b, 0, 255)
        arr[:, :, 0] = r + (sr - r) * a
        arr[:, :, 1] = g + (sg - g) * a
        arr[:, :, 2] = b + (sb - b) * a
        rgb = Image.fromarray(arr.astype(np.uint8))
    out = rgb.convert("RGBA")
    out.putalpha(rgba.getchannel("A"))
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description="Video Cortex verified archival media searcher & cutout processor")
    sub = ap.add_subparsers(dest="cmd", required=True)

    sp = sub.add_parser("search", help="Parallel search across Openverse, Wikimedia, Art Institute, Cleveland Art, Internet Archive & LoC")
    sp.add_argument("query")
    sp.add_argument("--sources", default="openverse,wikimedia,artic,cleveland,ia")
    sp.add_argument("--limit", type=int, default=6)
    sp.add_argument("--json", action="store_true")

    fp = sub.add_parser("fetch", help="Download a verified archive plate, optionally create cutout, and log provenance")
    fp.add_argument("url")
    fp.add_argument("--out", required=True)
    fp.add_argument("--title", default="")
    fp.add_argument("--source-url", default="")
    fp.add_argument("--license", default="Public Domain / Verify")
    fp.add_argument("--creator", default="")
    fp.add_argument("--cutout", action="store_true", help="Remove border background into clean alpha cutout PNG")
    fp.add_argument("--tolerance", type=float, default=34.0)
    fp.add_argument("--sepia", type=float, default=0.0)
    fp.add_argument("--contrast", type=float, default=1.06)
    fp.add_argument("--max-dim", type=int, default=1440)
    fp.add_argument("--manifest", help="Append attribution credit to this JSON manifest file")

    args = ap.parse_args()

    if args.cmd == "search":
        sources = [s.strip().lower() for s in args.sources.split(",") if s.strip()]
        dispatch = {
            "openverse": search_openverse,
            "wikimedia": search_wikimedia,
            "artic": search_artic,
            "cleveland": search_cleveland,
            "loc": search_loc,
            "ia": search_internet_archive,
        }
        results: list[dict[str, Any]] = []
        with ThreadPoolExecutor(max_workers=min(6, max(1, len(sources)))) as pool:
            futs = {
                pool.submit(dispatch[s], args.query, args.limit): s
                for s in sources
                if s in dispatch
            }
            for fut in as_completed(futs):
                sname = futs[fut]
                try:
                    results.extend(fut.result())
                except Exception as exc:
                    print(f"[warn] {sname} search failed: {exc}", file=sys.stderr)
        if args.json:
            print(json.dumps(results, indent=2))
        else:
            for i, r in enumerate(results, 1):
                print(f"{i:2d}. [{r['source']}] {r['title']} ({r['license']})")
                print(f"    image:  {r['image_url']}")
                print(f"    source: {r['source_url']}")
        return 0

    # fetch
    parsed_url = urllib.parse.urlparse(args.url)
    if parsed_url.scheme not in ("http", "https") or not parsed_url.netloc:
        print(f"ERROR: unsupported or invalid URL scheme: {args.url}", file=sys.stderr)
        return 2
    out_path = pathlib.Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    resp = requests.get(args.url, headers={"User-Agent": USER_AGENT}, timeout=30)
    resp.raise_for_status()
    if len(resp.content) > 50 * 1024 * 1024:
        print("ERROR: downloaded image exceeds 50 MiB safety limit", file=sys.stderr)
        return 2
    from io import BytesIO

    img = Image.open(BytesIO(resp.content)).convert("RGBA")
    if max(img.size) > args.max_dim:
        img.thumbnail((args.max_dim, args.max_dim), Image.Resampling.LANCZOS)
    cutout_removed_pct = 0.0
    cutout_warning: str | None = None
    if args.cutout:
        img = make_cutout(img, tolerance=args.tolerance)
        alpha_arr = np.array(img.getchannel("A"))
        cutout_removed_pct = round(float((alpha_arr < 16).mean() * 100.0), 1)
        if cutout_removed_pct < 5.0:
            cutout_warning = (
                f"Border flood-fill removed only {cutout_removed_pct}% pixels (likely busy/outdoor background). "
                "Use a studio/plain-background plate, install `rembg`, or display framed as a Polaroid instead of cutout."
            )
            print(f"[warn] {cutout_warning}", file=sys.stderr)
    if args.sepia > 0.0 or abs(args.contrast - 1.0) > 0.01:
        img = grade_archival(img, sepia=args.sepia, contrast=args.contrast)
    img.save(out_path, format="PNG")

    credit = {
        "title": args.title or out_path.stem,
        "asset": f"asset://{out_path.stem}",
        "file": str(out_path),
        "source_url": args.source_url or args.url,
        "license": args.license,
        "creator": args.creator,
        "width": img.width,
        "height": img.height,
        "cutout": bool(args.cutout),
        "cutout_removed_pct": cutout_removed_pct,
        **({"cutout_warning": cutout_warning} if cutout_warning else {}),
    }
    if args.manifest:
        mpath = pathlib.Path(args.manifest)
        existing = json.loads(mpath.read_text()) if mpath.exists() else []
        existing.append(credit)
        mpath.parent.mkdir(parents=True, exist_ok=True)
        mpath.write_text(json.dumps(existing, indent=2) + "\n")

    print(json.dumps(credit, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
