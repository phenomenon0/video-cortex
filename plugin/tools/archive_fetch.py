#!/usr/bin/env python3
"""
archive_fetch.py — Verified public-domain / Creative Commons archive search, download,
attribution manifest, and alpha cutout matting for Video Cortex documentaries.

Supported archives (zero API keys required):
  - openverse      : Openverse CC/PD image index
  - wikimedia      : Wikimedia Commons MediaWiki API
  - artic          : Art Institute of Chicago CC0 IIIF API
  - cleveland      : Cleveland Museum of Art CC0 Open Access API
  - loc            : U.S. Library of Congress Digital Collections JSON API
  - ia             : Internet Archive Advanced Search & Metadata API
  - agents_browser : Optional headless Chrome CDP web/gallery discovery via browser_source.py
                     (strictly labeled `moodboard_reference` unless explicit CC0/PD is detected)
"""
from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor, as_completed
import argparse
import collections
import html as html_lib
import json
import pathlib
import re
import sys
import urllib.parse
from typing import Any

import numpy as np
import requests
from PIL import Image, ImageEnhance, ImageFilter

USER_AGENT = "VideoCortexArchiveResearcher/1.2 (https://github.com/phenomenon0/video-cortex)"
ALLOWED_LICENSES = ("public domain", "cc0", "cc-by", "cc by", "pd", "no known restrictions")
SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))
try:
    import browser_source as _browser_source
except Exception:
    _browser_source = None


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


def _is_explicit_cc0_or_pd(license_text: str) -> bool:
    low = (license_text or "").lower()
    return any(
        tok in low
        for tok in (
            "cc0",
            "public domain mark",
            "public domain / open access",
            "creativecommons.org/publicdomain/zero",
            "creativecommons.org/publicdomain/mark",
        )
    )


def search_agents_browser(query: str, limit: int = 8) -> list[dict[str, Any]]:
    """Optional web/gallery discovery via headless agents-browser (strictly moodboard_reference unless CC0/PD)."""
    if _browser_source is None:
        print("[warn] agents_browser source unavailable: browser_source module not found", file=sys.stderr)
        return []
    status = _browser_source.agents_browser_available()
    if not status.get("available"):
        issues = "; ".join(status.get("issues") or ["agents-browser not ready"])
        print(f"[warn] agents_browser source unavailable: {issues}", file=sys.stderr)
        return []
    raw_items = _browser_source.search_web_images_and_pages(query, limit=limit)
    out: list[dict[str, Any]] = []
    for it in raw_items[:limit]:
        lic = str(it.get("license") or "Web Reference via agents-browser (Moodboard Only)")
        tier = "cleared_for_render" if _is_explicit_cc0_or_pd(lic) else "moodboard_reference"
        out.append(
            {
                "source": "agents_browser",
                "title": str(it.get("title") or "Web Reference")[:120],
                "image_url": str(it.get("image_url") or ""),
                "full_url": str(it.get("full_url") or it.get("image_url") or ""),
                "source_url": str(it.get("source_url") or ""),
                "width": int(it.get("width") or 0),
                "height": int(it.get("height") or 0),
                "license": lic,
                "creator": str(it.get("creator") or it.get("domain") or "")[:120],
                "usage_tier": tier,
            }
        )
    return out


def _extract_static_archive_html(url: str, limit: int = 8) -> dict[str, Any]:
    """Fast plain-HTTP OpenGraph + static <img> extraction before invoking headless browser fallback."""
    resp = requests.get(url, headers={"User-Agent": USER_AGENT}, timeout=10)
    resp.raise_for_status()
    ctype = (resp.headers.get("Content-Type") or "").lower()
    final_url = resp.url or url
    domain = urllib.parse.urlparse(final_url).netloc.lower().removeprefix("www.")
    if ctype.startswith("image/"):
        return {
            "ok": True,
            "blocked": False,
            "url": final_url,
            "title": pathlib.Path(urllib.parse.urlparse(final_url).path).name or domain,
            "results": [
                {
                    "source": domain or "web",
                    "title": pathlib.Path(urllib.parse.urlparse(final_url).path).stem or domain,
                    "image_url": final_url,
                    "full_url": final_url,
                    "source_url": final_url,
                    "width": 0,
                    "height": 0,
                    "license": f"Direct Image — {domain} (verify rights; moodboard_reference)",
                    "creator": domain,
                    "usage_tier": "moodboard_reference",
                }
            ],
        }

    text = resp.text[:250_000]
    title_m = re.search(r"<title[^>]*>(.*?)</title>", text, re.I | re.S)
    title = html_lib.unescape(_strip_html(title_m.group(1))) if title_m else domain
    plain_head = html_lib.unescape(_strip_html(text[:25_000]))[:3000]

    if _browser_source is not None:
        blocked, reason, detail = _browser_source.detect_blocked_page(
            title=title,
            url=final_url,
            body_text=plain_head,
            challenge_markers=[],
            has_password_input=bool(re.search(r'<input[^>]+type=["\']password["\']', text, re.I)),
            content_image_count=0,
        )
        if blocked:
            return {
                "ok": False,
                "blocked": True,
                "blocked_reason": reason,
                "blocked_detail": detail,
                "url": final_url,
                "title": title,
                "results": [],
            }

    # Conservative explicit CC0/PD check on static HTML (never blanket-clear search listing pages)
    parsed_final = urllib.parse.urlparse(final_url)
    is_search_listing = bool(
        re.search(r"(?:^|/)search/?$", parsed_final.path, re.I)
        or any(k in urllib.parse.parse_qs(parsed_final.query) for k in ("q", "query", "search"))
    )
    lic_label = f"Web Reference — {domain} (verify rights; moodboard_reference)"
    usage_tier = "moodboard_reference"
    if not is_search_listing:
        if re.search(r"creativecommons\.org/publicdomain/zero", text, re.I):
            lic_label = f"CC0 1.0 Public Domain (detected on {domain})"
            usage_tier = "cleared_for_render"
        elif re.search(r"creativecommons\.org/publicdomain/mark|rightsstatements\.org/vocab/noc", text, re.I):
            lic_label = f"Public Domain Mark (detected on {domain})"
            usage_tier = "cleared_for_render"

    skip_re = (
        _browser_source.SKIP_IMG_URL_RE
        if _browser_source is not None
        else re.compile(r"\.(?:svg|ico|cur|bmp)(?:$|\?)|favicon|sprite|spacer|logo|icon|avatar|badge|pixel|1x1", re.I)
    )
    img_urls: list[tuple[str, str]] = []
    seen: set[str] = set()

    def _add(raw_u: str, label: str) -> None:
        if not raw_u or raw_u.startswith(("data:", "blob:")):
            return
        full_u = urllib.parse.urljoin(final_url, html_lib.unescape(raw_u.strip()))
        p = urllib.parse.urlparse(full_u)
        if p.scheme not in ("http", "https") or not p.netloc:
            return
        if skip_re.search(full_u):
            return
        if full_u in seen:
            return
        seen.add(full_u)
        img_urls.append((full_u, label or title))

    for pat in (
        r'<meta[^>]+property=["\']og:image["\'][^>]+content=["\']([^"\']+)["\']',
        r'<meta[^>]+content=["\']([^"\']+)["\'][^>]+property=["\']og:image["\']',
        r'<meta[^>]+name=["\']twitter:image["\'][^>]+content=["\']([^"\']+)["\']',
    ):
        for m in re.finditer(pat, text, re.I):
            _add(m.group(1), title)

    for m in re.finditer(r"<img\b([^>]+)>", text, re.I):
        attrs = m.group(1)
        sm = re.search(r'\bsrc=["\']([^"\']+)["\']', attrs, re.I)
        if not sm:
            continue
        am = re.search(r'\balt=["\']([^"\']*)["\']', attrs, re.I)
        alt = html_lib.unescape(am.group(1)).strip() if am else ""
        _add(sm.group(1), alt or title)
        if len(img_urls) >= limit * 2:
            break

    items: list[dict[str, Any]] = []
    for img_u, ttl in img_urls[:limit]:
        items.append(
            {
                "source": domain or "static_html",
                "title": ttl[:120] or title[:120],
                "image_url": img_u,
                "full_url": img_u,
                "source_url": final_url,
                "width": 0,
                "height": 0,
                "license": lic_label,
                "creator": domain,
                "usage_tier": usage_tier,
            }
        )
    return {"ok": True, "blocked": False, "url": final_url, "title": title, "results": items}


def extract_archive_page(
    url: str,
    limit: int = 8,
    prefer_browser: bool = False,
    allow_browser_fallback: bool = True,
) -> dict[str, Any]:
    """Extract images from a museum/archive page, falling back to headless agents-browser for JS-rendered pages."""
    parsed = urllib.parse.urlparse((url or "").strip())
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return {"ok": False, "blocked": False, "url": url, "error": f"Invalid URL: {url}", "results": []}

    static_res: dict[str, Any] | None = None
    static_err: str | None = None
    if not prefer_browser:
        try:
            static_res = _extract_static_archive_html(url, limit=limit)
            if static_res.get("blocked"):
                return {
                    **static_res,
                    "method": "static_html",
                    "fallback_used": False,
                    "count": 0,
                }
        except Exception as exc:
            static_err = str(exc)

    static_items = (static_res or {}).get("results") or []
    # Trigger headless fallback when requested, when HTTP failed, or when a JS-rendered page yielded <2 usable images
    need_browser = prefer_browser or (allow_browser_fallback and len(static_items) < min(2, limit))

    if need_browser and _browser_source is not None and _browser_source.agents_browser_available().get("available"):
        bres = _browser_source.extract_gallery_images_detailed(url, limit=limit, detect_license=True)
        if bres.get("blocked"):
            return {
                "ok": False,
                "blocked": True,
                "blocked_reason": bres.get("blocked_reason"),
                "blocked_detail": bres.get("blocked_detail"),
                "url": bres.get("url") or url,
                "title": bres.get("title") or "",
                "method": "agents_browser",
                "fallback_used": not prefer_browser,
                "count": 0,
                "results": [],
            }
        b_items = bres.get("results") or []
        if b_items or not static_items:
            strict_items: list[dict[str, Any]] = []
            for it in b_items[:limit]:
                lic = str(it.get("license") or "Web Reference (verify rights; moodboard_reference)")
                tier = (
                    "cleared_for_render"
                    if (it.get("usage_tier") == "cleared_for_render" and _is_explicit_cc0_or_pd(lic))
                    else "moodboard_reference"
                )
                strict_items.append(
                    {
                        "source": "agents_browser",
                        "title": str(it.get("title") or "Archive Reference")[:120],
                        "image_url": str(it.get("image_url") or ""),
                        "full_url": str(it.get("full_url") or it.get("image_url") or ""),
                        "source_url": str(it.get("source_url") or url),
                        "width": int(it.get("width") or 0),
                        "height": int(it.get("height") or 0),
                        "license": lic,
                        "creator": str(it.get("creator") or it.get("domain") or "")[:120],
                        "usage_tier": tier,
                    }
                )
            return {
                "ok": bool(bres.get("ok")),
                "blocked": False,
                "url": bres.get("url") or url,
                "title": bres.get("title") or "",
                "method": "agents_browser",
                "fallback_used": not prefer_browser,
                "count": len(strict_items),
                "results": strict_items,
                **({"error": bres["error"]} if bres.get("error") else {}),
            }

    if static_res is not None:
        return {
            **static_res,
            "method": "static_html",
            "fallback_used": False,
            "count": len(static_items),
        }

    return {
        "ok": False,
        "blocked": False,
        "url": url,
        "method": "static_html",
        "fallback_used": False,
        "error": static_err or "Extraction failed and agents-browser is unavailable",
        "count": 0,
        "results": [],
    }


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

    sp = sub.add_parser(
        "search",
        help="Parallel search across Openverse, Wikimedia, Art Institute, Cleveland Art, Internet Archive, LoC & optional agents_browser",
    )
    sp.add_argument("query")
    sp.add_argument(
        "--sources",
        default="openverse,wikimedia,artic,cleveland,ia",
        help="Comma-separated sources (default: openverse,wikimedia,artic,cleveland,ia; optional: loc,agents_browser)",
    )
    sp.add_argument("--limit", type=int, default=6)
    sp.add_argument("--json", action="store_true")

    ep = sub.add_parser(
        "extract",
        help="Extract images from a museum/archive page URL with headless agents-browser fallback for JS-rendered galleries",
    )
    ep.add_argument("url", help="Museum, archive, or gallery page URL")
    ep.add_argument("--limit", type=int, default=8)
    ep.add_argument("--browser", action="store_true", help="Force headless agents-browser extraction directly")
    ep.add_argument("--no-browser", action="store_true", help="Disable headless agents-browser fallback (plain HTTP only)")
    ep.add_argument("--json", action="store_true")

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
            "agents_browser": search_agents_browser,
        }
        results: list[dict[str, Any]] = []
        with ThreadPoolExecutor(max_workers=min(7, max(1, len(sources)))) as pool:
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
                tier = r.get("usage_tier", "verify")
                print(f"{i:2d}. [{r['source']}|{tier}] {r['title']} ({r['license']})")
                print(f"    image:  {r['image_url']}")
                print(f"    source: {r['source_url']}")
        return 0

    if args.cmd == "extract":
        res = extract_archive_page(
            args.url,
            limit=args.limit,
            prefer_browser=bool(args.browser),
            allow_browser_fallback=not bool(args.no_browser),
        )
        if args.json:
            print(json.dumps(res, indent=2))
        else:
            if res.get("blocked"):
                print(
                    f"SKIPPED (blocked/challenge page): {res.get('blocked_reason')} — {res.get('blocked_detail')}"
                )
            else:
                print(f"Extracted via {res.get('method')} ({res.get('count', 0)} items): {res.get('title') or args.url}")
                for i, r in enumerate(res.get("results") or [], 1):
                    print(f"{i:2d}. [{r.get('source')}|{r.get('usage_tier')}] {r.get('title')} ({r.get('license')})")
                    print(f"    image:  {r.get('image_url')}")
                    print(f"    source: {r.get('source_url')}")
        return 0 if (res.get("ok") or res.get("blocked")) else 1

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
