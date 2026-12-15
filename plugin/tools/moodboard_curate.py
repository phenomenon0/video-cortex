#!/usr/bin/env python3
"""
moodboard_curate.py — Multi-Source Visual Moodboard Curator & Pre-Production Studio for Video Cortex.

Curates visual inspiration across normal galleries, concept-art feeds, museum collections,
public Pinterest boards, and Reference Videos/Movies into 4 collaborative buckets:
  1. style_world      — Lighting, framing, atmosphere, color & texture references
  2. character_design — Optional character silhouettes, wardrobe, faces & casting tone
  3. set_design       — Optional architecture, workshops, interiors & hero props
  4. reference_videos — YouTube/Vimeo video essays, trailers & TMDB movie cinematography refs

Zero-key live sources (sanctioned APIs, official RSS/oEmbed & headless CDP — zero CAPTCHA/anti-bot bypass):
  openverse, deviantart, artstation, pinterest_board, cleveland, artic, wikimedia, ia, loc,
  youtube_oembed, vimeo_oembed, url (OpenGraph og:image), agents_browser (headless Chrome CDP)

API-key ready pro providers (activate automatically when env vars are set):
  unsplash (UNSPLASH_ACCESS_KEY), pexels (PEXELS_API_KEY), tmdb (TMDB_API_KEY),
  pinterest_api (PINTEREST_ACCESS_TOKEN)
"""
from __future__ import annotations

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor, as_completed
import html as html_lib
from io import BytesIO
import json
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import urllib.parse
import xml.etree.ElementTree as ET
from typing import Any

import requests
from PIL import Image, ImageDraw

USER_AGENT = "VideoCortexMoodboard/1.2 (https://github.com/phenomenon0/video-cortex)"
SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
MOODBOARD_HTML_TEMPLATE = SCRIPT_DIR / "moodboard_ui.html"
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))
try:
    import browser_source as _browser_source
except Exception:
    _browser_source = None

BUCKETS = ("style_world", "character_design", "set_design", "reference_videos")


def _get(url: str, params: dict[str, Any] | None = None, headers: dict[str, str] | None = None, timeout: int = 8) -> requests.Response:
    h = {"User-Agent": USER_AGENT}
    if headers:
        h.update(headers)
    r = requests.get(url, params=params, headers=h, timeout=timeout)
    r.raise_for_status()
    return r


def _strip_html(s: str) -> str:
    txt = re.sub(r"<[^>]+>", " ", s or "")
    return " ".join(html_lib.unescape(txt).split())


def provider_status() -> list[dict[str, Any]]:
    ab_info: dict[str, Any] = (
        _browser_source.agents_browser_available()
        if _browser_source is not None
        else {"available": False, "chrome_path": None, "cli_path": None, "version": None}
    )
    return [
        {"id": "polyhaven", "tier": "zero_key", "ready": True, "usage_tier": "cleared_for_render", "notes": "Poly Haven CC0 3D PBR Models (.glb packer with diffuse/normal/ARM maps)"},
        {"id": "openverse", "tier": "zero_key", "ready": True, "usage_tier": "cleared_for_render", "notes": "Flickr CC, Rawpixel, WordPress Photo Dir, Museums"},
        {"id": "deviantart", "tier": "zero_key", "ready": True, "usage_tier": "moodboard_reference", "notes": "Official RSS search — concept art, character & set design (noise-filtered)"},
        {"id": "artstation", "tier": "zero_key", "ready": True, "usage_tier": "moodboard_reference", "notes": "Official ArtStation artwork/channel RSS feeds"},
        {"id": "pinterest_board", "tier": "zero_key", "ready": True, "usage_tier": "moodboard_reference", "notes": "Official Pinterest public board RSS (<user>/<board>.rss)"},
        {"id": "cleveland", "tier": "zero_key", "ready": True, "usage_tier": "cleared_for_render", "notes": "Cleveland Museum of Art CC0 Open Access"},
        {"id": "artic", "tier": "zero_key", "ready": True, "usage_tier": "cleared_for_render", "notes": "Art Institute of Chicago CC0 IIIF"},
        {"id": "wikimedia", "tier": "zero_key", "ready": True, "usage_tier": "cleared_for_render", "notes": "Wikimedia Commons historical & technical archives"},
        {"id": "ia", "tier": "zero_key", "ready": True, "usage_tier": "moodboard_reference", "notes": "Internet Archive vintage magazines, brochures & film stills"},
        {"id": "loc", "tier": "zero_key", "ready": True, "usage_tier": "cleared_for_render", "notes": "U.S. Library of Congress (7s non-blocking timeout)"},
        {"id": "video_oembed", "tier": "zero_key", "ready": True, "usage_tier": "moodboard_reference", "notes": "YouTube & Vimeo official oEmbed for reference videos/trailers"},
        {"id": "url", "tier": "zero_key", "ready": True, "usage_tier": "moodboard_reference", "notes": "Any public gallery/portfolio URL via OpenGraph og:image"},
        {
            "id": "agents_browser",
            "tier": "zero_key",
            "ready": bool(ab_info.get("available")),
            "usage_tier": "moodboard_reference",
            "version": ab_info.get("version"),
            "chrome_path": ab_info.get("chrome_path"),
            "cli_path": ab_info.get("cli_path"),
            "notes": "Lolaplex/agents-browser headless Chrome CDP search & JS-rendered gallery extractor (zero API key, skips CAPTCHAs)",
        },
        {"id": "unsplash", "tier": "api_key", "env": "UNSPLASH_ACCESS_KEY", "ready": bool(os.environ.get("UNSPLASH_ACCESS_KEY")), "usage_tier": "cleared_for_render", "notes": "Unsplash Search API photography"},
        {"id": "pexels", "tier": "api_key", "env": "PEXELS_API_KEY", "ready": bool(os.environ.get("PEXELS_API_KEY")), "usage_tier": "cleared_for_render", "notes": "Pexels Photo & Video Search API"},
        {"id": "tmdb", "tier": "api_key", "env": "TMDB_API_KEY", "ready": bool(os.environ.get("TMDB_API_KEY")), "usage_tier": "moodboard_reference", "notes": "TMDB official movie cinematography backdrops & stills"},
        {"id": "pinterest_api", "tier": "api_key", "env": "PINTEREST_ACCESS_TOKEN", "ready": bool(os.environ.get("PINTEREST_ACCESS_TOKEN")), "usage_tier": "moodboard_reference", "notes": "Pinterest v5 official OAuth API"},
    ]


# ---------------------------------------------------------------------------
# Gallery, Concept-Art, Pinterest RSS, OpenGraph & Movie Reference Providers
# ---------------------------------------------------------------------------

def search_openverse(query: str, limit: int = 6) -> list[dict[str, Any]]:
    data = _get("https://api.openverse.org/v1/images/", params={"q": query, "page_size": min(limit * 2, 20)}).json()
    out: list[dict[str, Any]] = []
    for item in (data.get("results") or []):
        url = item.get("thumbnail") or item.get("url")
        if not url:
            continue
        out.append({
            "source": f"openverse:{item.get('source', 'cc')}",
            "title": (item.get("title") or "Openverse Reference")[:110],
            "image_url": url,
            "full_url": item.get("url") or url,
            "source_url": item.get("foreign_landing_url") or url,
            "license": f"{str(item.get('license', 'CC')).upper()} {item.get('license_version', '')}".strip(),
            "creator": str(item.get("creator") or "")[:90],
            "usage_tier": "cleared_for_render",
            "media_kind": "image",
        })
        if len(out) >= limit:
            break
    return out


def search_deviantart_rss(query: str, limit: int = 6) -> list[dict[str, Any]]:
    r = _get("https://backend.deviantart.com/rss.xml", params={"q": query, "type": "deviation"}, timeout=10)
    root = ET.fromstring(r.content)
    ns = {"media": "http://search.yahoo.com/mrss/"}
    out: list[dict[str, Any]] = []
    for item in root.findall("./channel/item"):
        title = (item.findtext("title") or "DeviantArt Concept").strip()
        link = (item.findtext("link") or "").strip()
        thumbs = item.findall("media:thumbnail", ns)
        contents = item.findall("media:content", ns)
        img_url = None
        for t in reversed(thumbs):
            if t.attrib.get("url"):
                img_url = t.attrib["url"]
                break
        if not img_url and contents:
            img_url = contents[0].attrib.get("url")
        if not img_url:
            continue
        creator = item.findtext("media:credit", default="", namespaces=ns) or ""
        out.append({
            "source": "deviantart",
            "title": title[:110],
            "image_url": img_url,
            "full_url": contents[0].attrib.get("url", img_url) if contents else img_url,
            "source_url": link or img_url,
            "license": "Gallery Reference (Moodboard Only)",
            "creator": creator[:90],
            "usage_tier": "moodboard_reference",
            "media_kind": "image",
        })
        if len(out) >= limit:
            break
    return out


def search_artstation_rss(query: str, limit: int = 6) -> list[dict[str, Any]]:
    # ArtStation exposes official artwork RSS (and per-channel RSS) cleanly without anti-bot bypass.
    r = _get("https://www.artstation.com/artwork.rss", timeout=9)
    root = ET.fromstring(r.content)
    tokens = [t.lower() for t in re.split(r"\W+", query) if len(t) >= 3]
    matched: list[dict[str, Any]] = []
    fallback: list[dict[str, Any]] = []
    for item in root.findall("./channel/item"):
        title = (item.findtext("title") or "ArtStation Artwork").strip()
        link = (item.findtext("link") or "").strip()
        desc = item.findtext("description") or ""
        m = re.search(r'<img[^>]+src="([^"]+)"', desc)
        if not m:
            continue
        img_url = html_lib.unescape(m.group(1))
        hay = f"{title} {_strip_html(desc)}".lower()
        row = {
            "source": "artstation",
            "title": title[:110],
            "image_url": img_url,
            "full_url": img_url,
            "source_url": link or img_url,
            "license": "ArtStation Gallery Reference (Moodboard Only)",
            "creator": "",
            "usage_tier": "moodboard_reference",
            "media_kind": "image",
        }
        if any(tok in hay for tok in tokens):
            matched.append(row)
        elif len(fallback) < limit:
            fallback.append(row)
    return (matched[:limit] if matched else fallback[: min(limit, 3)])


def fetch_pinterest_board_rss(board_spec: str, limit: int = 8) -> list[dict[str, Any]]:
    s = board_spec.strip().rstrip("/")
    if s.startswith("http"):
        rss_url = s if s.endswith(".rss") else f"{s}.rss"
    else:
        rss_url = f"https://www.pinterest.com/{s.lstrip('/')}.rss"
    r = _get(rss_url, timeout=9)
    root = ET.fromstring(r.content)
    out: list[dict[str, Any]] = []
    for item in root.findall("./channel/item"):
        title = (item.findtext("title") or "Pinterest Pin").strip()
        link = (item.findtext("link") or rss_url).strip()
        desc = item.findtext("description") or ""
        m = re.search(r'<img[^>]+src="([^"]+)"', desc)
        if not m:
            continue
        img_url = html_lib.unescape(m.group(1)).replace("/236x/", "/736x/")
        out.append({
            "source": "pinterest",
            "title": title[:110] or "Pinterest Board Pin",
            "image_url": img_url,
            "full_url": img_url,
            "source_url": link,
            "license": "Pinterest Board Reference (Moodboard Only)",
            "creator": "",
            "usage_tier": "moodboard_reference",
            "media_kind": "image",
        })
        if len(out) >= limit:
            break
    return out


def search_cleveland(query: str, limit: int = 6) -> list[dict[str, Any]]:
    data = _get(
        "https://openaccess-api.clevelandart.org/api/artworks/",
        params={"q": query, "has_image": 1, "cc0": 1, "limit": limit},
    ).json()
    out: list[dict[str, Any]] = []
    for item in (data.get("data") or [])[:limit]:
        web = ((item.get("images") or {}).get("web")) or {}
        img_url = web.get("url")
        if not img_url:
            continue
        creators = [c.get("description", "") for c in (item.get("creators") or []) if isinstance(c, dict)]
        out.append({
            "source": "cleveland",
            "title": (item.get("title") or "Cleveland Museum")[:110],
            "image_url": img_url,
            "full_url": img_url,
            "source_url": item.get("url") or img_url,
            "license": "CC0 Public Domain",
            "creator": ", ".join([c for c in creators if c])[:90],
            "usage_tier": "cleared_for_render",
            "media_kind": "image",
        })
    return out


def search_artic(query: str, limit: int = 6) -> list[dict[str, Any]]:
    data = _get(
        "https://api.artic.edu/api/v1/artworks/search",
        params={"q": query, "limit": limit, "fields": "id,title,image_id,artist_display,is_public_domain"},
    ).json()
    iiif = ((data.get("config") or {}).get("iiif_url")) or "https://www.artic.edu/iiif/2"
    out: list[dict[str, Any]] = []
    for item in (data.get("data") or [])[:limit]:
        img_id = item.get("image_id")
        if not img_id:
            continue
        is_pd = bool(item.get("is_public_domain"))
        out.append({
            "source": "artic",
            "title": (item.get("title") or "Art Institute")[:110],
            "image_url": f"{iiif}/{img_id}/full/843,/0/default.jpg",
            "full_url": f"{iiif}/{img_id}/full/1686,/0/default.jpg",
            "source_url": f"https://www.artic.edu/artworks/{item.get('id')}",
            "license": "CC0 Public Domain" if is_pd else "Museum Reference (Moodboard Only)",
            "creator": str(item.get("artist_display") or "")[:90],
            "usage_tier": "cleared_for_render" if is_pd else "moodboard_reference",
            "media_kind": "image",
        })
    return out


def search_wikimedia(query: str, limit: int = 6) -> list[dict[str, Any]]:
    data = _get(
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
            "iiurlwidth": 1080,
        },
    ).json()
    pages = (data.get("query") or {}).get("pages") or {}
    out: list[dict[str, Any]] = []
    for _, page in sorted(pages.items(), key=lambda kv: kv[1].get("index", 9999)):
        infos = page.get("imageinfo") or []
        if not infos or not str(infos[0].get("mime", "")).startswith("image/"):
            continue
        info = infos[0]
        meta = info.get("extmetadata") or {}
        lic = (meta.get("LicenseShortName") or {}).get("value") or "Wikimedia CC/PD"
        out.append({
            "source": "wikimedia",
            "title": page.get("title", "").removeprefix("File:")[:110],
            "image_url": info.get("thumburl") or info.get("url"),
            "full_url": info.get("url"),
            "source_url": info.get("descriptionurl") or "",
            "license": lic,
            "creator": _strip_html((meta.get("Artist") or {}).get("value") or "")[:90],
            "usage_tier": "cleared_for_render",
            "media_kind": "image",
        })
    return out


def search_ia(query: str, limit: int = 6) -> list[dict[str, Any]]:
    data = _get(
        "https://archive.org/advancedsearch.php",
        params={"q": f"({query}) AND mediatype:image", "fl[]": ["identifier", "title", "creator", "licenseurl"], "rows": limit, "output": "json"},
    ).json()
    out: list[dict[str, Any]] = []
    for d in ((data.get("response") or {}).get("docs")) or []:
        ident = d.get("identifier")
        if not ident:
            continue
        out.append({
            "source": "ia",
            "title": str(d.get("title") or ident)[:110],
            "image_url": f"https://archive.org/services/img/{urllib.parse.quote(ident)}",
            "full_url": f"https://archive.org/details/{urllib.parse.quote(ident)}",
            "source_url": f"https://archive.org/details/{urllib.parse.quote(ident)}",
            "license": str(d.get("licenseurl") or "Internet Archive (verify rights)"),
            "creator": str(d.get("creator") or "")[:90],
            "usage_tier": "moodboard_reference",
            "media_kind": "image",
        })
    return out


def search_unsplash(query: str, limit: int = 6) -> list[dict[str, Any]]:
    key = os.environ.get("UNSPLASH_ACCESS_KEY")
    if not key:
        return []
    data = _get(
        "https://api.unsplash.com/search/photos",
        params={"query": query, "per_page": limit},
        headers={"Authorization": f"Client-ID {key}"},
    ).json()
    out: list[dict[str, Any]] = []
    for item in (data.get("results") or [])[:limit]:
        urls = item.get("urls") or {}
        out.append({
            "source": "unsplash",
            "title": (item.get("alt_description") or item.get("description") or "Unsplash Photo")[:110],
            "image_url": urls.get("regular") or urls.get("small"),
            "full_url": urls.get("full") or urls.get("regular"),
            "source_url": ((item.get("links") or {}).get("html")) or "",
            "license": "Unsplash License",
            "creator": ((item.get("user") or {}).get("name") or "")[:90],
            "usage_tier": "cleared_for_render",
            "media_kind": "image",
        })
    return out


def search_pexels(query: str, limit: int = 6, videos: bool = False) -> list[dict[str, Any]]:
    key = os.environ.get("PEXELS_API_KEY")
    if not key:
        return []
    if videos:
        data = _get(
            "https://api.pexels.com/videos/search",
            params={"query": query, "per_page": limit},
            headers={"Authorization": key},
        ).json()
        return [
            {
                "source": "pexels_video",
                "title": f"Pexels Video #{v.get('id')} ({v.get('duration', 0)}s)",
                "image_url": v.get("image") or "",
                "full_url": v.get("url") or "",
                "source_url": v.get("url") or "",
                "license": "Pexels Free Video License",
                "creator": ((v.get("user") or {}).get("name") or "")[:90],
                "usage_tier": "cleared_for_render",
                "media_kind": "video",
            }
            for v in (data.get("videos") or [])[:limit]
            if v.get("image")
        ]
    data = _get(
        "https://api.pexels.com/v1/search",
        params={"query": query, "per_page": limit},
        headers={"Authorization": key},
    ).json()
    return [
        {
            "source": "pexels",
            "title": (p.get("alt") or f"Pexels Photo #{p.get('id')}")[:110],
            "image_url": (p.get("src") or {}).get("large") or "",
            "full_url": (p.get("src") or {}).get("original") or "",
            "source_url": p.get("url") or "",
            "license": "Pexels Free Photo License",
            "creator": str(p.get("photographer") or "")[:90],
            "usage_tier": "cleared_for_render",
            "media_kind": "image",
        }
        for p in (data.get("photos") or [])[:limit]
        if (p.get("src") or {}).get("large")
    ]


def search_tmdb_movies(query: str, limit: int = 6) -> list[dict[str, Any]]:
    key = os.environ.get("TMDB_API_KEY")
    if not key:
        return []
    data = _get(
        "https://api.themoviedb.org/3/search/movie",
        params={"api_key": key, "query": query},
    ).json()
    out: list[dict[str, Any]] = []
    for m in (data.get("results") or [])[:limit]:
        path = m.get("backdrop_path") or m.get("poster_path")
        if not path:
            continue
        yr = str(m.get("release_date") or "")[:4]
        out.append({
            "source": "tmdb",
            "title": f"{m.get('title', 'Movie')} ({yr})" if yr else str(m.get("title", "Movie")),
            "image_url": f"https://image.tmdb.org/t/p/w780{path}",
            "full_url": f"https://image.tmdb.org/t/p/original{path}",
            "source_url": f"https://www.themoviedb.org/movie/{m.get('id')}",
            "license": "Film Cinematography Reference (Moodboard Only)",
            "creator": "TMDB Film Reference",
            "usage_tier": "moodboard_reference",
            "media_kind": "movie",
            "notes": (m.get("overview") or "")[:180],
        })
    return out


def fetch_video_oembed(url: str) -> dict[str, Any] | None:
    u = url.strip()
    if "youtube.com" in u or "youtu.be" in u:
        data = _get("https://www.youtube.com/oembed", params={"url": u, "format": "json"}).json()
        return {
            "source": "youtube",
            "title": str(data.get("title") or u)[:110],
            "image_url": str(data.get("thumbnail_url") or ""),
            "full_url": u,
            "source_url": u,
            "license": "Video Reference (Moodboard Only)",
            "creator": str(data.get("author_name") or "")[:90],
            "usage_tier": "moodboard_reference",
            "media_kind": "video",
            "notes": "Add timestamp & pacing/lighting takeaway notes here.",
        }
    if "vimeo.com" in u:
        data = _get("https://vimeo.com/api/oembed.json", params={"url": u}).json()
        return {
            "source": "vimeo",
            "title": str(data.get("title") or u)[:110],
            "image_url": str(data.get("thumbnail_url") or ""),
            "full_url": u,
            "source_url": u,
            "license": "Video Reference (Moodboard Only)",
            "creator": str(data.get("author_name") or "")[:90],
            "usage_tier": "moodboard_reference",
            "media_kind": "video",
            "notes": "Add timestamp & cinematography takeaway notes here.",
        }
    return fetch_opengraph_url(u, media_kind="video")


def fetch_opengraph_url(url: str, media_kind: str = "image") -> dict[str, Any] | None:
    u = url.strip()
    parsed = urllib.parse.urlparse(u)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return None
    # Direct image URL
    if re.search(r"\.(png|jpe?g|webp|gif)(\?.*)?$", parsed.path, re.I):
        return {
            "source": parsed.netloc.removeprefix("www."),
            "title": pathlib.Path(parsed.path).stem.replace("_", " ").replace("-", " ")[:110] or parsed.netloc,
            "image_url": u,
            "full_url": u,
            "source_url": u,
            "license": "Web Reference (Moodboard Only)",
            "creator": parsed.netloc.removeprefix("www."),
            "usage_tier": "moodboard_reference",
            "media_kind": media_kind,
        }
    r = _get(u, timeout=8)
    ct = r.headers.get("Content-Type", "")
    if ct.startswith("image/"):
        return {
            "source": parsed.netloc.removeprefix("www."),
            "title": parsed.netloc,
            "image_url": u,
            "full_url": u,
            "source_url": u,
            "license": "Web Reference (Moodboard Only)",
            "creator": parsed.netloc,
            "usage_tier": "moodboard_reference",
            "media_kind": media_kind,
        }
    text = r.text[:120_000]
    og_img = re.search(r'<meta[^>]+property=["\']og:image["\'][^>]+content=["\']([^"\']+)["\']', text, re.I) \
        or re.search(r'<meta[^>]+content=["\']([^"\']+)["\'][^>]+property=["\']og:image["\']', text, re.I) \
        or re.search(r'<meta[^>]+name=["\']twitter:image["\'][^>]+content=["\']([^"\']+)["\']', text, re.I)
    og_title = re.search(r'<meta[^>]+property=["\']og:title["\'][^>]+content=["\']([^"\']+)["\']', text, re.I) \
        or re.search(r"<title[^>]*>(.*?)</title>", text, re.I | re.S)
    if not og_img:
        return None
    img_url = urllib.parse.urljoin(u, html_lib.unescape(og_img.group(1)))
    title = _strip_html(og_title.group(1))[:110] if og_title else parsed.netloc
    return {
        "source": parsed.netloc.removeprefix("www."),
        "title": title,
        "image_url": img_url,
        "full_url": img_url,
        "source_url": u,
        "license": "Gallery / Web Reference (Moodboard Only)",
        "creator": parsed.netloc.removeprefix("www."),
        "usage_tier": "moodboard_reference",
        "media_kind": media_kind,
    }


def search_polyhaven_models(query: str, limit: int = 6) -> list[dict[str, Any]]:
    data = _get("https://api.polyhaven.com/assets", params={"t": "models"}, timeout=10).json()
    q_tokens = [t for t in re.findall(r"[a-z0-9]{3,}", query.lower()) if t not in ("the", "and", "with", "for", "from")]
    scored: list[tuple[int, str, dict[str, Any]]] = []
    for slug, meta in data.items():
        hay = " ".join([
            slug.replace("_", " "),
            str(meta.get("name") or ""),
            " ".join(meta.get("categories") or []),
            " ".join(meta.get("tags") or []),
        ]).lower()
        score = sum(3 if t in slug.lower() else (2 if t in hay else 0) for t in q_tokens)
        if score > 0:
            scored.append((score, slug, meta))
    scored.sort(key=lambda x: (-x[0], -int(x[2].get("download_count") or 0)))
    out: list[dict[str, Any]] = []
    for _, slug, meta in scored[:limit]:
        out.append({
            "source": "polyhaven_3d",
            "title": f"{meta.get('name', slug)} (3D CC0 .glb)",
            "image_url": f"https://cdn.polyhaven.com/asset_img/thumbs/{slug}.png?width=512",
            "full_url": f"https://polyhaven.com/a/{slug}",
            "source_url": f"https://polyhaven.com/a/{slug}",
            "license": "CC0 1.0 Public Domain (3D PBR Model)",
            "creator": ", ".join((meta.get("authors") or {}).keys())[:90] or "Poly Haven",
            "usage_tier": "cleared_for_render",
            "media_kind": "model3d",
            "model_slug": slug,
            "notes": f"Fetch as self-contained .glb: moodboard_curate.py fetch-glb {slug} --out {slug}.glb",
        })
    return out


def fetch_polyhaven_glb(slug: str, out_glb: pathlib.Path, res: str = "1k") -> dict[str, Any]:
    """Download a Poly Haven CC0 glTF + .bin + PBR textures and pack into a single self-contained .glb."""
    fdata = _get(f"https://api.polyhaven.com/files/{slug}", timeout=12).json()
    gltf_res = (fdata.get("gltf") or {})
    if res not in gltf_res:
        res = next(iter(gltf_res.keys()), "1k")
    entry = gltf_res[res]["gltf"]
    gltf_doc = _get(entry["url"], timeout=15).json()
    includes = entry.get("include") or {}

    # Pack BIN chunk: start with original geometry .bin buffer(s), then append each texture as a bufferView
    bin_buf = bytearray()
    def pad4(buf: bytearray) -> None:
        rem = len(buf) % 4
        if rem:
            buf.extend(b"\x00" * (4 - rem))

    # Map original buffer URI -> byte offset in unified BIN
    buf_offsets: list[int] = []
    for b in gltf_doc.get("buffers") or []:
        uri = b.get("uri")
        raw = b""
        if uri and uri in includes:
            raw = _get(includes[uri]["url"], timeout=25).content
        elif uri:
            raw = _get(urllib.parse.urljoin(entry["url"], uri), timeout=25).content
        pad4(bin_buf)
        buf_offsets.append(len(bin_buf))
        bin_buf.extend(raw)

    # Adjust bufferViews to reference buffer 0 with accumulated offsets
    bvs = gltf_doc.setdefault("bufferViews", [])
    for bv in bvs:
        bi = int(bv.get("buffer", 0))
        off = buf_offsets[bi] if bi < len(buf_offsets) else 0
        bv["buffer"] = 0
        bv["byteOffset"] = int(bv.get("byteOffset", 0)) + off

    # Embed external image URIs directly into BIN bufferViews
    for img in gltf_doc.get("images") or []:
        uri = img.pop("uri", None)
        if not uri:
            continue
        if uri in includes:
            img_bytes = _get(includes[uri]["url"], timeout=25).content
        else:
            img_bytes = _get(urllib.parse.urljoin(entry["url"], uri), timeout=25).content
        pad4(bin_buf)
        bv_off = len(bin_buf)
        bin_buf.extend(img_bytes)
        bv_idx = len(bvs)
        bvs.append({"buffer": 0, "byteOffset": bv_off, "byteLength": len(img_bytes)})
        img["bufferView"] = bv_idx
        if uri.lower().endswith(".png"):
            img["mimeType"] = "image/png"
        elif uri.lower().endswith(".webp"):
            img["mimeType"] = "image/webp"
        else:
            img["mimeType"] = "image/jpeg"

    pad4(bin_buf)
    gltf_doc["buffers"] = [{"byteLength": len(bin_buf)}]
    json_bytes = bytearray(json.dumps(gltf_doc, separators=(",", ":")).encode("utf-8"))
    while len(json_bytes) % 4 != 0:
        json_bytes.extend(b" ")

    total_len = 12 + 8 + len(json_bytes) + 8 + len(bin_buf)
    out_glb.parent.mkdir(parents=True, exist_ok=True)
    with open(out_glb, "wb") as f:
        f.write(b"glTF")
        f.write(struct.pack("<II", 2, total_len))
        f.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
        f.write(json_bytes)
        f.write(struct.pack("<II", len(bin_buf), 0x004E4942))
        f.write(bin_buf)

    return {
        "ok": True,
        "slug": slug,
        "resolution": res,
        "out": str(out_glb),
        "bytes": total_len,
        "images_embedded": len(gltf_doc.get("images") or []),
        "license": "CC0 1.0 Public Domain",
        "source_url": f"https://polyhaven.com/a/{slug}",
    }


NOISE_TOKENS = {
    "anime", "waifu", "hentai", "nsfw", "furry", "chibi", "fanart", "cosplay",
    "adoptable", "oc", "commission", "bikini", "lingerie", "pinup", "pin-up",
    "manga", "vtuber", "pony", "mlp", "sonic", "pokemon", "minecraft", "roblox",
}


def filter_and_rank_results(query: str, items: list[dict[str, Any]], max_keep: int) -> list[dict[str, Any]]:
    q_low = query.lower()
    q_tokens = {t for t in re.findall(r"[a-z0-9]{3,}", q_low) if t not in ("the", "and", "with", "for", "from", "into")}
    allow_stylized = any(w in q_low for w in ("anime", "manga", "cartoon", "comic", "illustration", "concept art", "fantasy"))
    scored: list[tuple[float, dict[str, Any]]] = []
    for it in items:
        text = f"{it.get('title', '')} {it.get('creator', '')} {it.get('source_url', '')}".lower()
        # Reject off-topic anime/pinup/fanart noise unless query asks for stylized art
        if not allow_stylized and any(tok in text for tok in NOISE_TOKENS):
            continue
        # Reject generic book-cover/blank texture scans from IA/Wikimedia unless relevant
        if "popular science monthly" in text and "magazine" not in q_low:
            continue
        overlap = sum(1 for t in q_tokens if t in text)
        src = str(it.get("source", ""))
        src_bonus = 1.5 if src.startswith(("polyhaven", "openverse", "wikimedia", "cleveland", "unsplash", "pexels")) else (
            1.1 if src == "agents_browser" else (
                0.4 if src in ("deviantart", "artstation") else 0.8
            )
        )
        # For noisy RSS feeds (DeviantArt), require at least 1 query keyword match in title/url
        if src == "deviantart" and overlap == 0:
            continue
        scored.append((overlap * 2.0 + src_bonus, it))
    scored.sort(key=lambda x: -x[0])
    return [it for _, it in scored[:max_keep]]


def search_agents_browser(query: str, limit: int = 6) -> list[dict[str, Any]]:
    if _browser_source is None:
        print("[warn] moodboard source `agents_browser` unavailable: browser_source module not found", file=sys.stderr)
        return []
    status = _browser_source.agents_browser_available()
    if not status.get("available"):
        issues = "; ".join(status.get("issues") or ["agents-browser unavailable"])
        print(f"[warn] moodboard source `agents_browser` unavailable: {issues}", file=sys.stderr)
        return []
    return _browser_source.search_web_images_and_pages(query, limit=limit)


def fetch_browser_gallery_url(spec: str, limit: int = 8) -> tuple[str, list[dict[str, Any]]]:
    """Parse `[<bucket>:]<url>` (or `<bucket>=<url>`) and scrape a JS-rendered gallery via agents-browser."""
    raw = (spec or "").strip()
    bucket = "style_world"
    url = raw
    for bkt in BUCKETS:
        for sep in (":", "="):
            prefix = f"{bkt}{sep}"
            if raw.startswith(prefix) and raw[len(prefix):].strip().startswith(("http://", "https://")):
                bucket = bkt
                url = raw[len(prefix):].strip()
                break
        if url != raw:
            break
    if _browser_source is None:
        print(f"[warn] browser url `{url}` skipped: browser_source module not found", file=sys.stderr)
        return bucket, []
    return bucket, _browser_source.extract_gallery_images(url, limit=limit)


def search_multi_source(query: str, sources: list[str], limit_per_source: int = 3) -> list[dict[str, Any]]:
    dispatch = {
        "polyhaven": search_polyhaven_models,
        "openverse": search_openverse,
        "deviantart": search_deviantart_rss,
        "artstation": search_artstation_rss,
        "cleveland": search_cleveland,
        "artic": search_artic,
        "wikimedia": search_wikimedia,
        "ia": search_ia,
        "unsplash": search_unsplash,
        "pexels": search_pexels,
        "tmdb": search_tmdb_movies,
        "agents_browser": search_agents_browser,
    }
    out: list[dict[str, Any]] = []
    with ThreadPoolExecutor(max_workers=min(8, max(1, len(sources)))) as pool:
        futs = {pool.submit(dispatch[s], query, limit_per_source + 2): s for s in sources if s in dispatch}
        for fut in as_completed(futs):
            sname = futs[fut]
            try:
                out.extend(fut.result())
            except Exception as exc:
                print(f"[warn] moodboard source `{sname}` failed: {exc}", file=sys.stderr)
    return filter_and_rank_results(query, out, max_keep=max(limit_per_source * 3, 6))


# ---------------------------------------------------------------------------
# Palette Extraction, Thumbnail Download, GPU Look Specimens & Studio Build
# ---------------------------------------------------------------------------

def download_thumb(url: str, dest: pathlib.Path, max_dim: int = 560) -> tuple[Image.Image, str] | None:
    try:
        r = _get(url, timeout=12)
        if len(r.content) > 25 * 1024 * 1024:
            return None
        img = Image.open(BytesIO(r.content)).convert("RGB")
        if min(img.size) < 160:
            return None
        if max(img.size) > max_dim:
            img.thumbnail((max_dim, max_dim), Image.Resampling.LANCZOS)
        dest.parent.mkdir(parents=True, exist_ok=True)
        buf = BytesIO()
        img.save(buf, format="JPEG", quality=86)
        raw = buf.getvalue()
        dest.write_bytes(raw)
        data_uri = "data:image/jpeg;base64," + base64.b64encode(raw).decode("ascii")
        return img, data_uri
    except Exception as exc:
        print(f"[warn] thumb fetch skipped ({url[:60]}): {exc}", file=sys.stderr)
        return None


def extract_palette(images: list[Image.Image], count: int = 5) -> list[str]:
    if not images:
        return ["#1C1917", "#7C4A2D", "#D6A86E", "#A63D2F", "#EAE4D8"]
    # Sample pixels while ignoring pure-black studio/3D cutout backdrops & blown-out white borders
    pixels: list[tuple[int, int, int]] = []
    for im in images:
        small = im.resize((72, 72), Image.Resampling.BILINEAR)
        for r, g, b in small.getdata():
            luma = 0.299 * r + 0.587 * g + 0.114 * b
            if 16.0 <= luma <= 246.0:
                pixels.append((r, g, b))
    if len(pixels) < 32:
        for im in images:
            small = im.resize((48, 48), Image.Resampling.BILINEAR)
            pixels.extend(small.getdata())
    # Quantize filtered pixels into candidate buckets and score by frequency + slight chromatic boost
    side = max(8, int(len(pixels) ** 0.5))
    canvas = Image.new("RGB", (side, (len(pixels) + side - 1) // side))
    canvas.putdata(pixels[: canvas.width * canvas.height])
    quant = canvas.quantize(colors=max(count * 4, 16), method=Image.Quantize.MEDIANCUT)
    pal = quant.getpalette() or []
    raw_counts = quant.getcolors() or []
    total_px = max(sum(c for c, _ in raw_counts), 1)

    scored: list[tuple[float, tuple[int, int, int]]] = []
    for cnt, idx in raw_counts:
        r, g, b = pal[idx * 3], pal[idx * 3 + 1], pal[idx * 3 + 2]
        luma = 0.299 * r + 0.587 * g + 0.114 * b
        if luma < 14.0 or luma > 248.0:
            continue
        sat = (max(r, g, b) - min(r, g, b)) / 255.0
        freq = cnt / total_px
        # Favor representative tones while giving genuine chromatic accents (crimson, brass, steel) fair voice
        score = freq * (1.0 + sat * 1.85)
        scored.append((score, (r, g, b)))
    scored.sort(key=lambda x: -x[0])

    hexes: list[str] = []
    for _, rgb in scored:
        hx = f"#{rgb[0]:02X}{rgb[1]:02X}{rgb[2]:02X}"
        if all(
            abs(rgb[0] - int(h[1:3], 16)) + abs(rgb[1] - int(h[3:5], 16)) + abs(rgb[2] - int(h[5:7], 16)) > 56
            for h in hexes
        ):
            hexes.append(hx)
        if len(hexes) >= count:
            break
    return hexes or ["#2B211B", "#7C4A2D", "#C89552", "#A63D2F", "#DCD4C6"]


def build_contact_sheet(images: list[tuple[str, Image.Image]], out_png: pathlib.Path) -> None:
    if not images:
        return
    tw, th = 320, 220
    cols = min(4, len(images))
    rows = (len(images) + cols - 1) // cols
    pad = 14
    sheet = Image.new("RGB", (pad + cols * (tw + pad), pad + rows * (th + 24 + pad)), (22, 23, 27))
    draw = ImageDraw.Draw(sheet)
    for idx, (label, im) in enumerate(images):
        c, r = idx % cols, idx // cols
        ox, oy = pad + c * (tw + pad), pad + r * (th + 24 + pad)
        # Center-crop to tile aspect
        src_a = im.width / max(im.height, 1)
        dst_a = tw / th
        if src_a > dst_a:
            nw = int(im.height * dst_a)
            x0 = (im.width - nw) // 2
            crop = im.crop((x0, 0, x0 + nw, im.height)).resize((tw, th), Image.Resampling.LANCZOS)
        else:
            nh = int(im.width / dst_a)
            y0 = (im.height - nh) // 2
            crop = im.crop((0, y0, im.width, y0 + nh)).resize((tw, th), Image.Resampling.LANCZOS)
        sheet.paste(crop, (ox, oy))
        draw.rectangle([ox, oy + th, ox + tw, oy + th + 24], fill=(32, 34, 40))
        draw.text((ox + 8, oy + th + 6), label[:38], fill=(232, 230, 224))
    out_png.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_png)


def run_gpu_look_specimens(hero_path: pathlib.Path, out_png: pathlib.Path, looks_csv: str) -> str | None:
    bin_path = shutil.which("video-cortex") or "/var/tmp/video-cortex-target/release/video-cortex"
    if not pathlib.Path(bin_path).exists():
        return None
    try:
        subprocess.run(
            [
                bin_path,
                "preview-looks",
                "--image",
                str(hero_path),
                "--out",
                str(out_png),
                "--looks",
                looks_csv,
                "--tile-width",
                "260",
            ],
            check=True,
            capture_output=True,
            text=True,
        )
        if out_png.exists():
            return "data:image/png;base64," + base64.b64encode(out_png.read_bytes()).decode("ascii")
    except Exception as exc:
        print(f"[warn] GPU look specimen generation skipped: {exc}", file=sys.stderr)
    return None


def load_catalog_summary() -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    bin_path = shutil.which("video-cortex") or "/var/tmp/video-cortex-target/release/video-cortex"
    if pathlib.Path(bin_path).exists():
        try:
            r = subprocess.run([bin_path, "catalog", "--json"], check=True, capture_output=True, text=True)
            cat = json.loads(r.stdout)
            looks = [{"id": l["id"], "name": l["name"], "category": l["category"], "summary": l["summary"]} for l in cat.get("looks", [])]
            trans = [{"id": t["id"], "name": t["name"], "category": t["category"], "summary": t["summary"]} for t in cat.get("transitions", [])]
            return looks, trans
        except Exception:
            pass
    return (
        [{"id": "kodak_500t", "name": "Kodak Vision3 500T + 2383", "category": "film", "summary": ""}],
        [{"id": "luma_fade", "name": "Luma Fade", "category": "editorial", "summary": ""}],
    )


def main() -> int:
    ap = argparse.ArgumentParser(description="Video Cortex Multi-Source Moodboard Curator & Pre-Production Studio")
    sub = ap.add_subparsers(dest="cmd", required=True)

    pp = sub.add_parser("providers", help="Show all zero-key and API-key curation providers and readiness status")
    pp.add_argument("--json", action="store_true", help="Emit JSON output (default)")

    gp = sub.add_parser("fetch-glb", help="Download a Poly Haven CC0 3D model and pack textures into a single self-contained .glb")
    gp.add_argument("slug", help="Poly Haven model slug (e.g. bench_vice_01, tool_cart, small_oil_can_01, Lantern_01)")
    gp.add_argument("--out", required=True, help="Output .glb path")
    gp.add_argument("--res", default="1k", help="Texture resolution tier (1k, 2k, 4k; default 1k)")

    cp = sub.add_parser("curate", help="Curate a multi-bucket Visual Moodboard (Style, Character, Set, Reference Videos/Movies)")
    cp.add_argument("--title", required=True, help="Project / film title")
    cp.add_argument("--out-dir", required=True, help="Output directory for index.html, moodboard.json, moodboard_sheet.png, look_specimens.png")
    cp.add_argument("--style-query", default="", help="Search query for Style & World lighting/framing/texture references")
    cp.add_argument("--character-query", default="", help="Optional search query for Character Design / Wardrobe / Cast references")
    cp.add_argument("--set-query", default="", help="Optional search query for Set, Architecture & Prop Design references")
    cp.add_argument("--movie-query", default="", help="Optional movie/cinematography search query (uses TMDB if TMDB_API_KEY set, else IA/Openverse)")
    cp.add_argument("--pinterest-board", action="append", default=[], help="Public Pinterest board URL or <user>/<board> (repeatable)")
    cp.add_argument("--ref-url", action="append", default=[], help="Direct gallery/portfolio/still URL to pin via OpenGraph (repeatable)")
    cp.add_argument("--browser-url", action="append", default=[], help="JS-rendered gallery/museum/portfolio URL to scrape via headless agents-browser (repeatable; optional '<bucket>:<url>' prefix)")
    cp.add_argument("--pin-local", action="append", default=[], help="Pin a curated local image as <bucket>:<title>:<path> (repeatable)")
    cp.add_argument("--video-url", action="append", default=[], help="Reference YouTube/Vimeo video or movie trailer URL (repeatable)")
    cp.add_argument("--sources", default="openverse,wikimedia,polyhaven,cleveland,artstation,deviantart", help="Comma-separated gallery sources")
    cp.add_argument("--limit", type=int, default=3, help="Max results per source per query (default 3)")
    cp.add_argument("--looks", default="original,agx_clean,kodak_500t,barry_lyndon,noir_35mm,archival_16mm,bleach_bypass,anamorphic_teal_amber", help="Looks to preview on the hero reference photo")
    cp.add_argument("--skip-gpu-looks", action="store_true", help="Skip GPU look specimen rendering")

    args = ap.parse_args()

    if args.cmd == "providers":
        print(json.dumps(provider_status(), indent=2))
        return 0
    if args.cmd == "fetch-glb":
        res = fetch_polyhaven_glb(args.slug, pathlib.Path(args.out).resolve(), res=args.res)
        print(json.dumps(res, indent=2))
        return 0

    out_dir = pathlib.Path(args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)
    thumbs_dir = out_dir / "refs"
    thumbs_dir.mkdir(exist_ok=True)

    sources = [s.strip().lower() for s in args.sources.split(",") if s.strip()]
    if os.environ.get("UNSPLASH_ACCESS_KEY") and "unsplash" not in sources:
        sources.insert(0, "unsplash")
    if os.environ.get("PEXELS_API_KEY") and "pexels" not in sources:
        sources.insert(0, "pexels")

    raw_items: list[dict[str, Any]] = []

    if args.style_query:
        for it in search_multi_source(args.style_query, sources, args.limit):
            it["bucket"] = "style_world"
            raw_items.append(it)
    if args.character_query:
        char_sources = [s for s in sources if s in ("deviantart", "artstation", "openverse", "cleveland", "artic", "unsplash", "pexels", "wikimedia", "agents_browser")] or sources
        for it in search_multi_source(args.character_query, char_sources, args.limit):
            it["bucket"] = "character_design"
            raw_items.append(it)
    if args.set_query:
        set_sources = [s for s in sources if s in ("polyhaven", "openverse", "wikimedia", "deviantart", "artstation", "unsplash", "pexels", "agents_browser")] or sources
        for it in search_multi_source(args.set_query, set_sources, args.limit):
            it["bucket"] = "set_design"
            raw_items.append(it)
    if args.movie_query:
        movie_hits = search_tmdb_movies(args.movie_query, args.limit) if os.environ.get("TMDB_API_KEY") else []
        if not movie_hits:
            movie_hits = search_multi_source(f"{args.movie_query} film still cinema", ["ia", "openverse", "wikimedia"], max(2, args.limit))
        for it in movie_hits:
            it["bucket"] = "reference_videos"
            it["media_kind"] = it.get("media_kind", "movie")
            raw_items.append(it)

    for pb in args.pinterest_board:
        try:
            for it in fetch_pinterest_board_rss(pb, limit=args.limit * 2):
                it["bucket"] = "style_world"
                raw_items.append(it)
        except Exception as exc:
            print(f"[warn] pinterest board `{pb}` failed: {exc}", file=sys.stderr)

    for ru in args.ref_url:
        try:
            it = fetch_opengraph_url(ru)
            if it:
                it["bucket"] = "style_world"
                raw_items.append(it)
        except Exception as exc:
            print(f"[warn] ref url `{ru}` failed: {exc}", file=sys.stderr)

    for bu in args.browser_url:
        try:
            bkt, items = fetch_browser_gallery_url(bu, limit=max(args.limit * 2, 6))
            for it in items:
                it["bucket"] = bkt
                raw_items.append(it)
        except Exception as exc:
            print(f"[warn] browser url `{bu}` failed: {exc}", file=sys.stderr)

    for vu in args.video_url:
        try:
            it = fetch_video_oembed(vu)
            if it:
                it["bucket"] = "reference_videos"
                raw_items.append(it)
        except Exception as exc:
            print(f"[warn] video url `{vu}` failed: {exc}", file=sys.stderr)

    for spec in args.pin_local:
        parts = spec.split(":", 2)
        if len(parts) == 3:
            bkt, ttl, lpath = parts[0].strip(), parts[1].strip(), pathlib.Path(parts[2].strip())
            if lpath.exists() and bkt in BUCKETS:
                raw_items.insert(0, {
                    "bucket": bkt,
                    "source": "curated_plate",
                    "title": ttl,
                    "image_url": f"file://{lpath.resolve()}",
                    "full_url": str(lpath.resolve()),
                    "source_url": str(lpath.resolve()),
                    "license": "Curated Production Plate",
                    "creator": "Video Cortex Director",
                    "usage_tier": "cleared_for_render",
                    "media_kind": "image",
                    "local_src": str(lpath.resolve()),
                })

    # Deduplicate by image_url and download thumbnails in parallel
    seen: set[str] = set()
    deduped: list[dict[str, Any]] = []
    for it in raw_items:
        u = it.get("image_url") or ""
        if not u or u in seen:
            continue
        seen.add(u)
        deduped.append(it)

    curated: list[dict[str, Any]] = []
    loaded_images: list[tuple[str, Image.Image]] = []
    hero_path: pathlib.Path | None = None

    def fetch_or_load(it: dict[str, Any], dest: pathlib.Path) -> tuple[Image.Image, str] | None:
        if it.get("local_src"):
            try:
                img = Image.open(it["local_src"]).convert("RGB")
                if max(img.size) > 720:
                    img.thumbnail((720, 720), Image.Resampling.LANCZOS)
                dest.parent.mkdir(parents=True, exist_ok=True)
                buf = BytesIO()
                img.save(buf, format="JPEG", quality=88)
                raw = buf.getvalue()
                dest.write_bytes(raw)
                return img, "data:image/jpeg;base64," + base64.b64encode(raw).decode("ascii")
            except Exception as exc:
                print(f"[warn] local pin skipped ({it['local_src']}): {exc}", file=sys.stderr)
                return None
        return download_thumb(it["image_url"], dest)

    with ThreadPoolExecutor(max_workers=8) as pool:
        futs = {}
        for idx, it in enumerate(deduped[:28]):
            dest = thumbs_dir / f"ref_{idx + 1:02d}.jpg"
            futs[pool.submit(fetch_or_load, it, dest)] = (idx, it, dest)
        ordered: list[tuple[int, dict[str, Any], pathlib.Path, tuple[Image.Image, str]]] = []
        for fut in as_completed(futs):
            idx, it, dest = futs[fut]
            res = fut.result()
            if res is not None:
                ordered.append((idx, it, dest, res))
        ordered.sort(key=lambda x: x[0])

    bucket_tags = {
        "style_world": "STYLE",
        "character_design": "CHAR",
        "set_design": "SET",
        "reference_videos": "VIDEO",
    }
    for idx, it, dest, (im, data_uri) in ordered:
        pin_id = f"pin_{len(curated) + 1:02d}"
        is_hero = hero_path is None and it.get("bucket") in ("style_world", "set_design", "character_design")
        if is_hero:
            hero_path = dest
        tag = bucket_tags.get(it["bucket"], it["bucket"][:5].upper())
        loaded_images.append((f"[{tag}] {it['title']}", im))
        curated.append({
            "id": pin_id,
            "bucket": it["bucket"],
            "status": "hero" if is_hero else "keep",
            "title": it["title"],
            "source": it["source"],
            "source_url": it["source_url"],
            "image_url": it["image_url"],
            "local_file": str(dest.relative_to(out_dir)),
            "data_uri": data_uri,
            "pin_palette": extract_palette([im], count=3),
            "license": it["license"],
            "creator": it["creator"],
            "usage_tier": it["usage_tier"],
            "media_kind": it.get("media_kind", "image"),
            "notes": it.get("notes", ""),
        })

    if hero_path is None and curated:
        hero_path = out_dir / curated[0]["local_file"]
        curated[0]["status"] = "hero"

    palette = extract_palette([im for _, im in loaded_images[:12]], count=5)
    sheet_path = out_dir / "moodboard_sheet.png"
    build_contact_sheet(loaded_images[:16], sheet_path)

    look_sheet_path = out_dir / "look_specimens.png"
    look_sheet_uri = None
    if hero_path and not args.skip_gpu_looks:
        look_sheet_uri = run_gpu_look_specimens(hero_path, look_sheet_path, args.looks)

    available_looks, available_transitions = load_catalog_summary()

    manifest = {
        "version": 1,
        "title": args.title,
        "palette": palette,
        "selected_look": "kodak_500t",
        "selected_transitions": ["luma_fade", "whip_pan_left", "film_burn"],
        "selected_score_mood": "tense_documentary",
        "collaboration_notes": {
            "style_world": "",
            "character_design": "",
            "set_design": "",
            "reference_videos": "",
        },
        "hero_ref_file": str(hero_path.relative_to(out_dir)) if hero_path else None,
        "look_specimens_file": "look_specimens.png" if look_sheet_uri else None,
        "look_specimens_data_uri": look_sheet_uri,
        "available_looks": available_looks,
        "available_transitions": available_transitions,
        "providers": provider_status(),
        "items": curated,
    }

    manifest_path = out_dir / "moodboard.json"
    # Keep data URIs out of exported moodboard.json? Keep a slim JSON without giant base64 strings!
    slim_manifest = dict(manifest)
    slim_manifest.pop("look_specimens_data_uri", None)
    slim_manifest["items"] = [{k: v for k, v in it.items() if k != "data_uri"} for it in curated]
    manifest_path.write_text(json.dumps(slim_manifest, indent=2) + "\n")

    html_path = out_dir / "index.html"
    if MOODBOARD_HTML_TEMPLATE.exists():
        safe_json = (
            json.dumps(manifest)
            .replace("</", "<\\/")
            .replace("<!--", "<\\!--")
            .replace("\u2028", "\\u2028")
            .replace("\u2029", "\\u2029")
        )
        html_path.write_text(MOODBOARD_HTML_TEMPLATE.read_text().replace("__MOODBOARD_JSON_PAYLOAD__", safe_json))

    print(json.dumps({
        "ok": True,
        "title": args.title,
        "items_curated": len(curated),
        "palette": palette,
        "html": str(html_path),
        "sheet": str(sheet_path),
        "look_specimens": str(look_sheet_path) if look_sheet_uri else None,
        "manifest": str(manifest_path),
    }, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
