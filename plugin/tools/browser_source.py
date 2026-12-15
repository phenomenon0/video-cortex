#!/usr/bin/env python3
"""
browser_source.py — First-class headless CDP web & gallery sourcing engine for Video Cortex,
backed by Lolaplex/agents-browser (pure Python, zero Node, local Chrome `--headless=new`).

Features:
  - Auto-discovers `agents-browser` on PATH, `~/.local/bin`, `/var/tmp/vc-browser-venv/bin`,
    `~/.local/share/uv/tools/agents-browser/bin`, or direct Python import.
  - Uses an isolated ephemeral loopback CDP port and scratch Chrome profile so it NEVER
    collides with or closes a user's existing Chrome session on port 9222.
  - Strictly ethical: detects CAPTCHAs, Cloudflare/bot verification gates, and login walls
    and immediately skips/reports them cleanly without any bypass, spoofing, or solving.
  - Reusable Python API:
      * agents_browser_available() -> dict
      * search_web_images_and_pages(query, limit=6) -> list[dict]
      * extract_gallery_images(url, limit=8, detect_license=False) -> list[dict]
      * read_url(url) -> dict
  - CLI subcommands: `doctor`, `search`, `scrape-gallery`, `read-url` (with `--json`).
"""
from __future__ import annotations

import argparse
import asyncio
import importlib.util
import json
import os
import pathlib
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.parse
import warnings
from typing import Any

# Suppress upstream invalid-escape SyntaxWarning in agents_browser/cdp.py on Python 3.12+
warnings.filterwarnings("ignore", category=SyntaxWarning, module=r"agents_browser(\..*)?")

DEFAULT_TIMEOUT_SEC = 55
_CHROME_VERSION_CACHE: dict[str, str | None] = {}

CHROME_CANDIDATE_NAMES = (
    "google-chrome",
    "google-chrome-stable",
    "chromium",
    "chromium-browser",
    "microsoft-edge",
    "brave-browser",
    "vivaldi",
)

CHROME_FALLBACK_PATHS = (
    "/usr/bin/google-chrome",
    "/usr/bin/google-chrome-stable",
    "/usr/bin/chromium",
    "/usr/bin/chromium-browser",
)

BLOCKED_TITLE_MARKERS = (
    "just a moment",
    "attention required",
    "access denied",
    "verify you are human",
    "are you a robot",
    "robot or human",
    "security check",
    "request verification",
    "bot check",
    "403 - forbidden",
    "403 forbidden",
    "pardon our interruption",
    "ddos-guard",
)

BLOCKED_BODY_MARKERS = (
    "unfortunately, bots use duckduckgo",
    "complete the following challenge to confirm this search was made by a human",
    "select all squares containing",
    "verifying you're not a bot",
    "switch to traditional captcha",
    "performing security verification",
    "checking if the site connection is secure",
    "verify you are human",
    "please confirm you are a human",
    "enable javascript and cookies to continue",
    "request verification",
    "please continue when verification is complete",
    "automated queries",
    "unusual traffic from your computer",
    "access to this page has been denied",
    "pardon our interruption",
    "press & hold",
    "prove you are human",
    "cloudflare turnstile",
    "this page isn’t working",
    "this page isn't working",
)

LOGIN_WALL_PHRASES = (
    "sign in to continue",
    "log in to continue",
    "log in to view",
    "sign in to view",
    "create an account to continue",
    "join to see more",
)

LOGIN_PATH_RE = re.compile(
    r"/(?:login|signin|sign-in|accounts/login|auth/login|checkpoint|challenge|sorry/index)(?:/|$|\?)",
    re.I,
)

SKIP_IMG_URL_RE = re.compile(
    r"(?:\.(?:svg|ico|cur|bmp)(?:$|\?)|"
    r"/wikipedia/donate/|"
    r"(?:^|[/._-])(?:favicon|sprite|spacer|blank|pixel|1x1|tracking|tracker|"
    r"emoji|avatar|badge|seal|charity-navigator|wikimediafoundation|"
    r"spinner|loader|loading|placeholder|doubleclick|adservice|"
    r"googlesyndication|google-analytics|facebook_sharing|wikimedia-button|"
    r"poweredby_mediawiki|oojs_ui|cc-zero|cc-by|creativecommons)(?:[/._-]|$))",
    re.I,
)

SKIP_SEARCH_DOMAINS = {
    "duckduckgo.com",
    "html.duckduckgo.com",
    "start.duckduckgo.com",
    "duck.ai",
    "insideduckduckgo.substack.com",
    "apps.apple.com",
    "play.google.com",
    "bing.com",
    "microsoft.com",
}

VERIFIED_MUSEUM_DOMAINS = {
    "metmuseum.org",
    "clevelandart.org",
    "artic.edu",
    "nga.gov",
    "rijksmuseum.nl",
    "si.edu",
    "commons.wikimedia.org",
    "loc.gov",
    "collections.vam.ac.uk",
}


# ---------------------------------------------------------------------------
# Discovery & Availability
# ---------------------------------------------------------------------------

def _find_chrome_executable() -> str | None:
    for env_key in ("AGENTS_BROWSER_BIN", "CHROME_PATH", "BROWSER_PATH"):
        val = (os.environ.get(env_key) or "").strip()
        if val and pathlib.Path(val).is_file():
            return str(pathlib.Path(val).resolve())
    for name in CHROME_CANDIDATE_NAMES:
        found = shutil.which(name)
        if found and pathlib.Path(found).is_file():
            return found
    for path in CHROME_FALLBACK_PATHS:
        if pathlib.Path(path).is_file():
            return path
    return None


def _get_chrome_version(chrome_path: str | None) -> str | None:
    if not chrome_path:
        return None
    if chrome_path in _CHROME_VERSION_CACHE:
        return _CHROME_VERSION_CACHE[chrome_path]
    ver: str | None = None
    try:
        res = subprocess.run(
            [chrome_path, "--version"],
            capture_output=True,
            text=True,
            timeout=3,
            check=False,
        )
        out = (res.stdout or res.stderr or "").strip()
        if out:
            ver = out.splitlines()[0].strip()
    except Exception:
        ver = None
    _CHROME_VERSION_CACHE[chrome_path] = ver
    return ver


def _read_shebang_python(cli_path: pathlib.Path) -> str | None:
    try:
        first_line = cli_path.read_bytes().splitlines()[0].decode("utf-8", errors="ignore").strip()
        if first_line.startswith("#!"):
            cand = first_line[2:].strip().split()[0]
            if cand and pathlib.Path(cand).is_file() and "python" in pathlib.Path(cand).name.lower():
                return cand
    except Exception:
        pass
    return None


def _find_agents_browser_version_in_venv(py_path: pathlib.Path) -> str | None:
    """Fast filesystem check for agents_browser.__version__ in a Python venv without spawning a subprocess."""
    venv_root = py_path.parent.parent
    for lib_dir in ("lib", "lib64"):
        base = venv_root / lib_dir
        if not base.is_dir():
            continue
        for init_py in base.glob("python*/site-packages/agents_browser/__init__.py"):
            try:
                txt = init_py.read_text(encoding="utf-8", errors="ignore")
                m = re.search(r'__version__\s*=\s*["\']([^"\']+)["\']', txt)
                return m.group(1) if m else "installed"
            except Exception:
                return "installed"
    return None


def _discover_agents_browser() -> dict[str, Any]:
    cli_candidates: list[pathlib.Path] = []
    env_cli = (os.environ.get("AGENTS_BROWSER_CLI") or "").strip()
    if env_cli:
        cli_candidates.append(pathlib.Path(env_cli).expanduser())
    which_cli = shutil.which("agents-browser")
    if which_cli:
        cli_candidates.append(pathlib.Path(which_cli))
    home = pathlib.Path.home()
    cli_candidates.extend(
        [
            home / ".local" / "bin" / "agents-browser",
            pathlib.Path("/var/tmp/vc-browser-venv/bin/agents-browser"),
            home / ".local" / "share" / "uv" / "tools" / "agents-browser" / "bin" / "agents-browser",
        ]
    )

    cli_path: str | None = None
    for cand in cli_candidates:
        if cand.is_file():
            cli_path = str(cand)
            break

    in_process_importable = importlib.util.find_spec("agents_browser") is not None
    python_path: str | None = None
    version: str | None = None

    if in_process_importable:
        python_path = sys.executable
        try:
            import agents_browser  # type: ignore

            version = str(getattr(agents_browser, "__version__", "installed"))
        except Exception:
            version = "installed"
    else:
        py_candidates: list[pathlib.Path] = []
        if cli_path:
            cp = pathlib.Path(cli_path)
            sb = _read_shebang_python(cp)
            if sb:
                py_candidates.append(pathlib.Path(sb))
            py_candidates.extend([cp.parent / "python", cp.parent / "python3"])
        py_candidates.extend(
            [
                pathlib.Path("/var/tmp/vc-browser-venv/bin/python"),
                pathlib.Path("/var/tmp/vc-browser-venv/bin/python3"),
                home / ".local" / "share" / "uv" / "tools" / "agents-browser" / "bin" / "python",
            ]
        )
        seen_py: set[str] = set()
        for py in py_candidates:
            s = str(py)
            if s in seen_py or not py.is_file():
                continue
            seen_py.add(s)
            ver = _find_agents_browser_version_in_venv(py)
            if ver:
                python_path = s
                version = ver
                break

    if not version and cli_path:
        try:
            r = subprocess.run(
                [cli_path, "--version"],
                capture_output=True,
                text=True,
                timeout=4,
                check=False,
            )
            m = re.search(r"agents-browser\s+([0-9][0-9A-Za-z._-]*)", (r.stdout or "") + " " + (r.stderr or ""))
            if m:
                version = m.group(1)
        except Exception:
            pass

    return {
        "cli_path": cli_path,
        "python_path": python_path,
        "in_process_importable": in_process_importable,
        "package_importable": bool(python_path),
        "version": version,
    }


def agents_browser_available() -> dict[str, Any]:
    """Check agents-browser CLI/package discovery and local Chrome availability."""
    disc = _discover_agents_browser()
    chrome_path = _find_chrome_executable()
    chrome_version = _get_chrome_version(chrome_path)

    issues: list[str] = []
    if not disc["package_importable"] and not disc["cli_path"]:
        issues.append(
            "agents-browser not found on PATH, ~/.local/bin, or /var/tmp/vc-browser-venv/bin. "
            "Install with: uv venv /var/tmp/vc-browser-venv && uv pip install --python /var/tmp/vc-browser-venv/bin/python agents-browser"
        )
    elif not disc["package_importable"]:
        issues.append("agents-browser CLI found but Python package environment could not be resolved.")
    if not chrome_path:
        issues.append("No Chrome/Chromium executable found (set AGENTS_BROWSER_BIN or CHROME_PATH).")

    available = bool(disc["package_importable"] and chrome_path)
    return {
        "available": available,
        "cli_path": disc["cli_path"],
        "python_path": disc["python_path"],
        "in_process_importable": disc["in_process_importable"],
        "package_importable": disc["package_importable"],
        "version": disc["version"],
        "chrome_path": chrome_path,
        "chrome_version": chrome_version,
        "headless_mode": "--headless=new",
        "zero_api_key": True,
        "issues": issues,
    }


# ---------------------------------------------------------------------------
# Pure-Python URL, CAPTCHA, License & Image Helpers
# ---------------------------------------------------------------------------

def _pick_free_port() -> int:
    env_port = (os.environ.get("AGENTS_BROWSER_PORT") or "").strip()
    if env_port.isdigit():
        p = int(env_port)
        if 1024 <= p <= 65535:
            return p
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return int(s.getsockname()[1])


def _normalize_domain(url: str) -> str:
    try:
        return urllib.parse.urlparse(url).netloc.lower().removeprefix("www.")
    except Exception:
        return ""


def _unwrap_redirect_url(raw_url: str) -> str:
    u = (raw_url or "").strip()
    if u.startswith("//"):
        u = "https:" + u
    try:
        parsed = urllib.parse.urlparse(u)
        if "duckduckgo.com" in parsed.netloc.lower() and parsed.path.startswith("/l/"):
            qs = urllib.parse.parse_qs(parsed.query)
            uddg = (qs.get("uddg") or [""])[0]
            if uddg:
                return urllib.parse.unquote(uddg)
    except Exception:
        pass
    return u


def detect_blocked_page(
    title: str,
    url: str,
    body_text: str,
    challenge_markers: list[str] | None = None,
    has_password_input: bool = False,
    content_image_count: int = 0,
) -> tuple[bool, str, str]:
    """Ethically detect CAPTCHAs, bot-verification gates, and login walls. Never bypasses."""
    t_low = (title or "").strip().lower()
    b_low = (body_text or "").lower()
    markers = challenge_markers or []

    for pat in BLOCKED_TITLE_MARKERS:
        if pat in t_low:
            return True, "captcha_or_bot_challenge", f"Blocked page title matched '{pat}'"

    for pat in BLOCKED_BODY_MARKERS:
        if pat in b_low:
            return True, "captcha_or_bot_challenge", f"Challenge text matched '{pat}'"

    if markers and (content_image_count == 0 or len(b_low.strip()) < 900):
        return True, "captcha_or_bot_challenge", f"Detected challenge DOM marker: {markers[0]}"

    parsed_path = urllib.parse.urlparse(url or "").path
    if LOGIN_PATH_RE.search(parsed_path) and content_image_count == 0:
        return True, "login_wall", f"Redirected to login/auth path '{parsed_path}'"

    if has_password_input and content_image_count < 2:
        for pat in LOGIN_WALL_PHRASES:
            if pat in b_low:
                return True, "login_wall", f"Login wall detected ('{pat}')"

    return False, "", ""


def _pick_best_srcset_url(srcset: str, base_url: str) -> str | None:
    if not srcset:
        return None
    best_url: str | None = None
    best_score = -1.0
    for part in srcset.split(","):
        tokens = part.strip().split()
        if not tokens:
            continue
        raw_u = tokens[0].strip()
        if not raw_u or raw_u.startswith(("data:", "blob:")):
            continue
        full_u = urllib.parse.urljoin(base_url, raw_u)
        if not _is_candidate_image_url(full_u):
            continue
        score = 1.0
        if len(tokens) > 1:
            desc = tokens[1].strip().lower()
            if desc.endswith("w") and desc[:-1].isdigit():
                w = int(desc[:-1])
                # Prefer crisp 600..1600px images without grabbing absurd 8000px TIFFs
                score = float(w) if w <= 1800 else 1800.0 - (w - 1800.0) * 0.05
            elif desc.endswith("x"):
                try:
                    score = float(desc[:-1]) * 400.0
                except ValueError:
                    score = 1.0
        if score > best_score:
            best_score = score
            best_url = full_u
    return best_url


def _is_candidate_image_url(url: str) -> bool:
    if not url:
        return False
    u = url.strip()
    parsed = urllib.parse.urlparse(u)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return False
    if SKIP_IMG_URL_RE.search(u):
        return False
    return True


def _image_dedupe_key(url: str) -> str:
    parsed = urllib.parse.urlparse(url)
    host = parsed.netloc.lower()
    path = urllib.parse.unquote(parsed.path)
    # Collapse thumb.wikimedia.org/wikipedia/commons/thumb/a/a7/Foo.jpg/1280px-Foo.jpg
    # and upload.wikimedia.org/wikipedia/commons/a/a7/Foo.jpg into one canonical key
    if host.endswith("wikimedia.org"):
        m = re.match(r"^/wikipedia/commons/(?:thumb/)?([0-9a-f]/[0-9a-f]{2}/[^/]+)", path, re.I)
        if m:
            return f"wikimedia:{m.group(1).lower()}"
    path = re.sub(r"/\d+px-", "/SIZEpx-", path)
    path = re.sub(r"/full/\d+,/0/", "/full/SIZE,/0/", path)
    return f"{host}{path}"


def _classify_page_license(
    page_url: str,
    license_signals: list[str],
    detect_license: bool,
) -> tuple[str, str]:
    domain = _normalize_domain(page_url)
    default_lic = f"Web Gallery Reference — {domain or 'web'} (Moodboard Only)"
    if not detect_license:
        return default_lic, "moodboard_reference"

    # Never blanket-clear multi-item search listing pages (mixed copyrighted & PD items)
    parsed = urllib.parse.urlparse(page_url or "")
    is_search_listing = bool(
        re.search(r"(?:^|/)search/?$", parsed.path, re.I)
        or any(k in urllib.parse.parse_qs(parsed.query) for k in ("q", "query", "search", "edan_q"))
    )

    joined = " | ".join(s.lower() for s in (license_signals or []) if s)
    if not is_search_listing:
        if (
            "creativecommons.org/publicdomain/zero" in joined
            or "cc0 1.0" in joined
            or "cc0 public domain" in joined
        ):
            return f"CC0 1.0 Public Domain (detected on {domain})", "cleared_for_render"
        if (
            "creativecommons.org/publicdomain/mark" in joined
            or "rightsstatements.org/vocab/noc" in joined
            or "public domain mark" in joined
        ):
            return f"Public Domain Mark (detected on {domain})", "cleared_for_render"
        if domain in VERIFIED_MUSEUM_DOMAINS and (
            "badge:public domain" in joined
            or "badge:cc0" in joined
            or ("badge:open access" in joined and "public domain" in joined)
        ):
            return f"Public Domain / Open Access (verified badge on {domain})", "cleared_for_render"

    return f"Web Reference — {domain or 'web'} (verify rights; moodboard_reference)", "moodboard_reference"


def _normalize_extracted_images(
    dom_payload: dict[str, Any],
    fallback_url: str,
    limit: int,
    detect_license: bool = False,
) -> list[dict[str, Any]]:
    page_url = str(dom_payload.get("url") or fallback_url)
    page_title = " ".join(str(dom_payload.get("title") or "").split())
    domain = _normalize_domain(page_url)
    page_author = " ".join(str(dom_payload.get("author") or "").split())[:90]
    license_signals = dom_payload.get("licenseSignals") or []
    lic_label, usage_tier = _classify_page_license(page_url, license_signals, detect_license=detect_license)

    candidates: list[tuple[float, dict[str, Any]]] = []
    seen_keys: set[str] = set()

    def _add_candidate(
        img_url: str,
        full_url: str,
        title: str,
        source_url: str,
        width: int,
        height: int,
        creator: str,
        priority_bonus: float,
        item_license_signals: list[str] | None = None,
    ) -> None:
        img_u = urllib.parse.urljoin(page_url, (img_url or "").strip())
        full_u = urllib.parse.urljoin(page_url, (full_url or img_u).strip())
        if not _is_candidate_image_url(img_u):
            return
        if not _is_candidate_image_url(full_u):
            full_u = img_u
        if width > 0 and height > 0:
            if width < 180 or height < 120:
                return
            ratio = width / max(height, 1)
            if ratio > 5.0 or ratio < 0.2:
                return
        dkey = _image_dedupe_key(full_u)
        if dkey in seen_keys:
            return
        seen_keys.add(dkey)

        item_lic, item_tier = lic_label, usage_tier
        if detect_license and item_license_signals:
            item_lic, item_tier = _classify_page_license(
                source_url or page_url,
                list(license_signals) + list(item_license_signals),
                detect_license=True,
            )

        clean_title = " ".join((title or "").split())[:110]
        if not clean_title or clean_title.lower() in ("image", "photo", "thumbnail", "picture"):
            clean_title = page_title[:110] or domain or "Web Gallery Reference"
        clean_creator = " ".join((creator or page_author or domain).split())[:90]

        area_score = min((width * height) / 250_000.0, 6.0) if (width > 0 and height > 0) else 1.2
        score = area_score + priority_bonus
        candidates.append(
            (
                score,
                {
                    "source": "agents_browser",
                    "title": clean_title,
                    "image_url": full_u,
                    "full_url": full_u,
                    "source_url": source_url or page_url,
                    "creator": clean_creator,
                    "domain": domain,
                    "width": int(width or 0),
                    "height": int(height or 0),
                    "license": item_lic,
                    "usage_tier": item_tier,
                    "media_kind": "image",
                },
            )
        )

    # Track whether this looks like a multi-item gallery listing vs a single artwork/article page
    parsed_page = urllib.parse.urlparse(page_url)
    is_listing_page = bool(
        re.search(r"(?:^|/)(?:search|gallery|collection|explore)/?$", parsed_page.path, re.I)
        or any(k in urllib.parse.parse_qs(parsed_page.query) for k in ("q", "query", "search"))
    )

    # 1. OpenGraph / Twitter / JSON-LD hero image (ranked first on single artwork/article pages)
    og_title = str(dom_payload.get("ogTitle") or page_title)
    og_bonus = 0.6 if is_listing_page else 6.0
    tw_bonus = 0.4 if is_listing_page else 5.2
    for meta_key, bonus in (("ogImage", og_bonus), ("twitterImage", tw_bonus)):
        mu = str(dom_payload.get(meta_key) or "").strip()
        if mu:
            _add_candidate(
                img_url=mu,
                full_url=mu,
                title=og_title,
                source_url=page_url,
                width=0,
                height=0,
                creator=page_author,
                priority_bonus=bonus,
            )

    for jimg in dom_payload.get("jsonLdImages") or []:
        if isinstance(jimg, dict) and jimg.get("url"):
            _add_candidate(
                img_url=str(jimg["url"]),
                full_url=str(jimg["url"]),
                title=str(jimg.get("title") or og_title),
                source_url=page_url,
                width=int(jimg.get("w") or 0),
                height=int(jimg.get("h") or 0),
                creator=str(jimg.get("creator") or page_author),
                priority_bonus=1.0 if is_listing_page else 5.0,
            )

    # 2. DOM <img> and <picture> elements (primary for JS-rendered galleries)
    for raw in dom_payload.get("images") or []:
        if not isinstance(raw, dict):
            continue
        w = int(raw.get("w") or 0)
        h = int(raw.get("h") or 0)
        srcset = str(raw.get("srcset") or "")
        best_ss = _pick_best_srcset_url(srcset, page_url)
        base_src = str(raw.get("src") or "").strip()
        img_u = best_ss or base_src
        if not img_u:
            continue
        href = str(raw.get("href") or "").strip()
        src_page = page_url
        if href and href.startswith(("http://", "https://")) and not SKIP_IMG_URL_RE.search(href):
            if not re.search(r"\.(?:jpg|jpeg|png|webp|gif)(?:\?.*)?$", href, re.I):
                src_page = href
        title = str(raw.get("title") or raw.get("alt") or "").strip()
        bonus = 1.5 if (is_listing_page and src_page != page_url) else (0.8 if not is_listing_page else 0.9)
        if raw.get("inMain"):
            bonus += 0.6
        if raw.get("isBg"):
            bonus -= 0.4
        _add_candidate(
            img_url=base_src or img_u,
            full_url=img_u,
            title=title,
            source_url=src_page,
            width=w,
            height=h,
            creator=str(raw.get("creator") or ""),
            priority_bonus=bonus,
            item_license_signals=raw.get("licenseSignals") or [],
        )

    candidates.sort(key=lambda x: -x[0])
    return [item for _, item in candidates[:limit]]


def _parse_markdown_links(md: str) -> list[dict[str, str]]:
    """Parse `[Title](url)` entries from `agents-browser search` / `snapshot` markdown."""
    out: list[dict[str, str]] = []
    seen: set[str] = set()
    # Pattern 1: markdown links [Title](https://...)
    for m in re.finditer(r"\[([^\]]{3,160})\]\(([^)\s]+)\)", md or ""):
        title = " ".join(m.group(1).strip("* ").split())
        url = _unwrap_redirect_url(m.group(2))
        if not url.startswith(("http://", "https://")):
            continue
        dom = _normalize_domain(url)
        if not dom or dom in SKIP_SEARCH_DOMAINS:
            continue
        if url in seen:
            continue
        seen.add(url)
        out.append({"title": title, "url": url})

    # Pattern 2: snapshot lines `Link: "Title" -> https://...`
    for m in re.finditer(r'Link:\s*"([^"]{3,160})"\s*->\s*(https?://\S+)', md or ""):
        title = " ".join(m.group(1).split())
        url = _unwrap_redirect_url(m.group(2))
        dom = _normalize_domain(url)
        if not dom or dom in SKIP_SEARCH_DOMAINS:
            continue
        if url in seen:
            continue
        seen.add(url)
        out.append({"title": title, "url": url})
    return out


# ---------------------------------------------------------------------------
# Async CDP Operations (runs in-process or inside agents-browser venv worker)
# ---------------------------------------------------------------------------

DOM_EXTRACT_JS = r"""
(() => {
    const getMeta = (sel) => {
        const el = document.querySelector(sel);
        return el ? (el.getAttribute('content') || '').trim() : '';
    };

    const challengeSelectors = [
        'iframe[src*="recaptcha"]',
        'iframe[src*="hcaptcha"]',
        'iframe[src*="challenges.cloudflare.com"]',
        '.cf-turnstile',
        '#challenge-form',
        '#cf-challenge-running',
        'form[action*="challenge"]'
    ];
    const challengeMarkers = [];
    for (const sel of challengeSelectors) {
        try {
            if (document.querySelector(sel)) challengeMarkers.push(sel);
        } catch (e) {}
    }

    const licenseSignals = [];
    document.querySelectorAll('link[rel="license"], a[href*="creativecommons.org/publicdomain/"], a[href*="rightsstatements.org/vocab/NoC"]').forEach(el => {
        const h = el.href || el.getAttribute('href') || '';
        const t = (el.innerText || el.title || '').trim();
        if (h) licenseSignals.push(h + (t ? ' ' + t : ''));
    });
    document.querySelectorAll('[data-testid*="open-access"], [class*="public-domain"], [class*="open-access"], [class*="license"]').forEach(el => {
        const t = (el.innerText || '').trim();
        if (t && t.length <= 80 && /public domain|cc0|open access/i.test(t)) {
            licenseSignals.push('badge:' + t);
        }
    });
    // Also detect clean unlabeled leaf badges such as <span>Public Domain</span> or <span>CC0 1.0</span> in main content
    const licScope = document.querySelector('main, article, [role="main"]') || document.body;
    if (licScope) {
        for (const el of licScope.querySelectorAll('span, p, div, a, dd')) {
            if (el.children.length > 0) continue;
            const t = (el.innerText || '').trim();
            if (/^(?:public domain|cc0(?:\s*1\.0)?|open access)$/i.test(t)) {
                licenseSignals.push('badge:' + t);
                if (licenseSignals.length >= 12) break;
            }
        }
    }

    const jsonLdImages = [];
    document.querySelectorAll('script[type="application/ld+json"]').forEach(s => {
        try {
            const parsed = JSON.parse(s.textContent || '{}');
            const stack = Array.isArray(parsed) ? [...parsed] : [parsed];
            while (stack.length > 0) {
                const node = stack.pop();
                if (!node || typeof node !== 'object') continue;
                if (Array.isArray(node['@graph'])) stack.push(...node['@graph']);
                if (typeof node.license === 'string') licenseSignals.push(node.license);
                const creator = typeof node.author === 'string' ? node.author :
                    (node.author && typeof node.author.name === 'string' ? node.author.name :
                    (typeof node.creator === 'string' ? node.creator :
                    (node.creator && typeof node.creator.name === 'string' ? node.creator.name : '')));
                const title = typeof node.name === 'string' ? node.name : (typeof node.headline === 'string' ? node.headline : '');
                const imgs = Array.isArray(node.image) ? node.image : (node.image ? [node.image] : []);
                for (const im of imgs) {
                    if (typeof im === 'string') {
                        jsonLdImages.push({url: im, title, creator, w: 0, h: 0});
                    } else if (im && typeof im === 'object' && typeof im.url === 'string') {
                        jsonLdImages.push({url: im.url, title: im.caption || title, creator, w: Number(im.width || 0), h: Number(im.height || 0)});
                    }
                }
            }
        } catch (e) {}
    });

    const mainRoot = document.querySelector('main, article, [role="main"], #mw-content-text, .gallery, .collection');
    const images = [];
    const seenSrc = new Set();

    for (const img of Array.from(document.images)) {
        const src = (img.currentSrc || img.src || img.getAttribute('data-src') || img.getAttribute('data-original') || '').trim();
        if (!src || src.startsWith('data:') || src.startsWith('blob:')) continue;
        if (seenSrc.has(src)) continue;

        // Skip hidden, unloaded, or nav/footer/fundraiser-chrome images
        const st = window.getComputedStyle(img);
        if (st.display === 'none' || st.visibility === 'hidden' || parseFloat(st.opacity || '1') === 0) continue;
        if (img.closest('nav, footer, [id*="fundrais"], [class*="fundrais"], [class*="donate"], [id*="centralNotice"], [class*="cn-fundraising"]')) continue;

        const w = img.naturalWidth || 0;
        const h = img.naturalHeight || 0;
        if (w < 160 || h < 110) continue;
        seenSrc.add(src);

        let srcset = img.getAttribute('srcset') || img.getAttribute('data-srcset') || '';
        const pic = img.closest('picture');
        if (pic) {
            const parts = [];
            pic.querySelectorAll('source[srcset]').forEach(s => {
                const st = (s.getAttribute('type') || '').toLowerCase();
                if (!st.includes('svg')) parts.push(s.getAttribute('srcset') || '');
            });
            if (srcset) parts.push(srcset);
            srcset = parts.filter(Boolean).join(', ');
        }

        const fig = img.closest('figure');
        const cap = fig ? (fig.querySelector('figcaption')?.innerText || '').trim() : '';
        const card = img.closest('article, li, [class*="card"], [class*="tile"], [class*="result"], [class*="item"]');
        const cardHead = card ? (card.querySelector('h1, h2, h3, h4, [class*="title"]')?.innerText || '').trim() : '';
        const a = img.closest('a[href]') || (card ? card.querySelector('a[href]') : null);
        const href = a ? (a.href || '') : '';
        const title = cap || cardHead || (img.alt || '').trim() || (img.title || '').trim();
        const inMain = !!(mainRoot && mainRoot.contains(img));

        const itemLic = [];
        if (card) {
            const cardText = (card.innerText || '').slice(0, 300);
            if (/\bpublic domain\b/i.test(cardText) && card.querySelector('[class*="open"], [class*="public"], [data-testid*="open"]')) {
                itemLic.push('badge:Public Domain');
            }
        }

        images.push({
            src,
            srcset,
            w,
            h,
            alt: (img.alt || '').trim(),
            title: title.slice(0, 140),
            href,
            inMain,
            isBg: false,
            licenseSignals: itemLic
        });
        if (images.length >= 60) break;
    }

    if (images.length < 4) {
        const bgEls = document.querySelectorAll('div, figure, section, a, li');
        for (const el of bgEls) {
            const st = window.getComputedStyle(el);
            const bg = st.backgroundImage || '';
            if (!bg || !bg.includes('url(')) continue;
            const rect = el.getBoundingClientRect();
            if (rect.width < 220 || rect.height < 150) continue;
            const m = bg.match(/url\(["']?([^"')]+)["']?\)/);
            if (!m || !m[1] || m[1].startsWith('data:')) continue;
            const src = m[1];
            if (seenSrc.has(src)) continue;
            seenSrc.add(src);
            const a = el.closest('a[href]') || el.querySelector('a[href]');
            const title = (el.getAttribute('aria-label') || el.innerText || '').trim().split('\n')[0] || '';
            images.push({
                src,
                srcset: '',
                w: Math.round(rect.width),
                h: Math.round(rect.height),
                alt: title,
                title: title.slice(0, 140),
                href: a ? (a.href || '') : '',
                inMain: !!(mainRoot && mainRoot.contains(el)),
                isBg: true,
                licenseSignals: []
            });
            if (images.length >= 24) break;
        }
    }

    const headings = [];
    document.querySelectorAll('h1, h2, h3').forEach(h => {
        const t = (h.innerText || '').trim();
        if (t && t.length < 140) headings.push(`${h.tagName}: ${t}`);
    });

    return {
        url: window.location.href,
        title: document.title || '',
        ogTitle: getMeta('meta[property="og:title"]') || getMeta('meta[name="twitter:title"]'),
        ogImage: getMeta('meta[property="og:image"]') || getMeta('meta[property="og:image:secure_url"]'),
        twitterImage: getMeta('meta[name="twitter:image"]') || getMeta('meta[name="twitter:image:src"]'),
        author: getMeta('meta[name="author"]') || getMeta('meta[property="article:author"]'),
        bodyTextHead: (document.body?.innerText || '').slice(0, 3500),
        hasPasswordInput: !!document.querySelector('input[type="password"]'),
        challengeMarkers,
        licenseSignals,
        jsonLdImages: jsonLdImages.slice(0, 12),
        headings: headings.slice(0, 15),
        images
    };
})()
"""


async def _shutdown_client(client: Any, profile_dir: str) -> None:
    proc = getattr(client, "proc", None)
    try:
        if getattr(client, "ws", None) is not None:
            try:
                await asyncio.wait_for(client.call("Browser.close"), timeout=2.0)
            except Exception:
                pass
        await client.close()
    except Exception:
        pass
    if proc is not None:
        try:
            proc.wait(timeout=2.5)
        except Exception:
            try:
                proc.kill()
                proc.wait(timeout=1.5)
            except Exception:
                pass
    shutil.rmtree(profile_dir, ignore_errors=True)


def _create_isolated_client() -> tuple[Any, str]:
    from agents_browser.cdp import CDPClient  # type: ignore

    port = _pick_free_port()
    profile_dir = tempfile.mkdtemp(prefix="vc-ab-", dir="/var/tmp")
    client = CDPClient(host="127.0.0.1", port=port, user_data_dir=profile_dir, headless=True)
    return client, profile_dir


async def _inspect_active_page(client: Any) -> dict[str, Any]:
    data = await client.evaluate(DOM_EXTRACT_JS)
    if isinstance(data, dict):
        return data
    return {
        "url": "",
        "title": "",
        "bodyTextHead": str(data or ""),
        "images": [],
        "challengeMarkers": [],
        "licenseSignals": [],
    }


async def _cdp_probe() -> dict[str, Any]:
    t0 = time.monotonic()
    client, profile_dir = _create_isolated_client()
    try:
        await client.open("about:blank")
        check = await client.evaluate("(() => { document.title = 'VC-Probe'; return document.title; })()")
        return {
            "ok": str(check) == "VC-Probe",
            "title": str(check),
            "elapsed_ms": round((time.monotonic() - t0) * 1000.0, 1),
        }
    finally:
        await _shutdown_client(client, profile_dir)


async def _cdp_extract_gallery(url: str, limit: int = 8, detect_license: bool = False) -> dict[str, Any]:
    client, profile_dir = _create_isolated_client()
    try:
        await client.open(url)
        await client.wait_stable(timeout_ms=5000, quiet_ms=450)
        dom = await _inspect_active_page(client)
        blocked, reason, detail = detect_blocked_page(
            title=dom.get("title", ""),
            url=dom.get("url", url),
            body_text=dom.get("bodyTextHead", ""),
            challenge_markers=dom.get("challengeMarkers") or [],
            has_password_input=bool(dom.get("hasPasswordInput")),
            content_image_count=len(dom.get("images") or []),
        )
        if blocked:
            return {
                "ok": False,
                "blocked": True,
                "blocked_reason": reason,
                "blocked_detail": detail,
                "url": dom.get("url") or url,
                "title": dom.get("title") or "",
                "results": [],
            }

        # Standard gentle scroll to allow lazy-loaded gallery images to populate
        if len(dom.get("images") or []) < limit:
            try:
                await client.scroll(direction="down", amount=900)
                await client.wait_stable(timeout_ms=2500, quiet_ms=350)
                dom = await _inspect_active_page(client)
            except Exception:
                pass

        items = _normalize_extracted_images(dom, fallback_url=url, limit=limit, detect_license=detect_license)
        return {
            "ok": True,
            "blocked": False,
            "url": dom.get("url") or url,
            "title": dom.get("title") or "",
            "count": len(items),
            "results": items,
        }
    finally:
        await _shutdown_client(client, profile_dir)


async def _cdp_read_url(url: str, detect_license: bool = True) -> dict[str, Any]:
    client, profile_dir = _create_isolated_client()
    try:
        await client.open(url)
        await client.wait_stable(timeout_ms=5000, quiet_ms=450)
        dom = await _inspect_active_page(client)
        blocked, reason, detail = detect_blocked_page(
            title=dom.get("title", ""),
            url=dom.get("url", url),
            body_text=dom.get("bodyTextHead", ""),
            challenge_markers=dom.get("challengeMarkers") or [],
            has_password_input=bool(dom.get("hasPasswordInput")),
            content_image_count=len(dom.get("images") or []),
        )
        if blocked:
            return {
                "ok": False,
                "blocked": True,
                "blocked_reason": reason,
                "blocked_detail": detail,
                "url": dom.get("url") or url,
                "title": dom.get("title") or "",
                "markdown": "",
                "images": [],
            }

        article_md = await client.read_article()
        items = _normalize_extracted_images(dom, fallback_url=url, limit=6, detect_license=detect_license)
        lic, tier = _classify_page_license(dom.get("url") or url, dom.get("licenseSignals") or [], detect_license=detect_license)
        return {
            "ok": True,
            "blocked": False,
            "url": dom.get("url") or url,
            "title": dom.get("title") or "",
            "domain": _normalize_domain(dom.get("url") or url),
            "og_image": dom.get("ogImage") or "",
            "headings": dom.get("headings") or [],
            "license": lic,
            "usage_tier": tier,
            "image_count": len(items),
            "images": items,
            "markdown": str(article_md or ""),
        }
    finally:
        await _shutdown_client(client, profile_dir)


async def _cdp_search_images_and_pages(query: str, limit: int = 6) -> dict[str, Any]:
    client, profile_dir = _create_isolated_client()
    skipped: list[dict[str, str]] = []
    engines_tried: list[str] = []
    collected: list[dict[str, Any]] = []
    seen_img_keys: set[str] = set()
    candidate_pages: list[dict[str, str]] = []
    seen_page_urls: set[str] = set()

    def _add_results(items: list[dict[str, Any]], discovery_note: str) -> None:
        for it in items:
            # Strict requirement: search_web_images_and_pages always marks moodboard_reference & agents_browser
            it = dict(it)
            it["source"] = "agents_browser"
            it["usage_tier"] = "moodboard_reference"
            if not it.get("license") or "cleared" in str(it.get("license", "")).lower():
                dom = it.get("domain") or _normalize_domain(it.get("source_url", "")) or "web"
                it["license"] = f"Web Reference — {dom} (Moodboard Only)"
            if discovery_note and not it.get("notes"):
                it["notes"] = discovery_note
            dkey = _image_dedupe_key(it.get("image_url", ""))
            if not dkey or dkey in seen_img_keys:
                continue
            seen_img_keys.add(dkey)
            collected.append(it)
            if len(collected) >= limit:
                return

    def _queue_page(title: str, url: str) -> None:
        u = _unwrap_redirect_url(url)
        if not u.startswith(("http://", "https://")) or u in seen_page_urls:
            return
        dom = _normalize_domain(u)
        if not dom or dom in SKIP_SEARCH_DOMAINS:
            return
        seen_page_urls.add(u)
        candidate_pages.append({"title": title, "url": u})

    try:
        # 1. Primary: native `agents-browser` search (`CDPClient.search`)
        engines_tried.append("agents_browser:duckduckgo")
        try:
            raw_md = await client.search(query)
            dom_after = await _inspect_active_page(client)
            blocked, reason, detail = detect_blocked_page(
                title=dom_after.get("title", ""),
                url=dom_after.get("url", ""),
                body_text=dom_after.get("bodyTextHead", ""),
                challenge_markers=dom_after.get("challengeMarkers") or [],
                has_password_input=bool(dom_after.get("hasPasswordInput")),
                content_image_count=0,
            )
            if blocked:
                skipped.append({"target": "duckduckgo", "reason": reason, "detail": detail})
            else:
                links = _parse_markdown_links(raw_md)
                if not links:
                    skipped.append(
                        {
                            "target": "duckduckgo",
                            "reason": "no_organic_results",
                            "detail": "DuckDuckGo returned no organic results in headless mode (not bypassed).",
                        }
                    )
                for lk in links[: max(limit, 6)]:
                    _queue_page(lk["title"], lk["url"])
        except Exception as exc:
            skipped.append({"target": "duckduckgo", "reason": "error", "detail": str(exc)[:180]})

        # 2. Optional user-configured SearXNG URL (only if explicitly provided via env)
        searx_base = (os.environ.get("SEARXNG_URL") or "").strip().rstrip("/")
        if searx_base and len(candidate_pages) < limit:
            engines_tried.append("searxng")
            try:
                sx_url = f"{searx_base}/search?q={urllib.parse.quote_plus(query)}"
                await client.open(sx_url)
                await client.wait_stable(timeout_ms=3500, quiet_ms=350)
                sx_links = await client.evaluate(
                    """(() => Array.from(document.querySelectorAll('article.result h3 a, .result h4 a, h3 a[href]'))
                        .map(a => ({title: (a.innerText||'').trim(), url: a.href}))
                        .filter(x => x.url && /^https?:/.test(x.url)).slice(0, 8))()"""
                )
                if isinstance(sx_links, list):
                    for lk in sx_links:
                        if isinstance(lk, dict):
                            _queue_page(str(lk.get("title") or ""), str(lk.get("url") or ""))
            except Exception as exc:
                skipped.append({"target": "searxng", "reason": "error", "detail": str(exc)[:180]})

        # 3. Non-CAPTCHA JS-rendered museum gallery discovery (The Met Collection) via agents-browser
        if len(collected) < limit:
            engines_tried.append("metmuseum_gallery")
            met_url = f"https://www.metmuseum.org/art/collection/search?q={urllib.parse.quote_plus(query)}"
            try:
                await client.open(met_url)
                await client.wait_stable(timeout_ms=4500, quiet_ms=450)
                dom_met = await _inspect_active_page(client)
                blocked, reason, detail = detect_blocked_page(
                    title=dom_met.get("title", ""),
                    url=dom_met.get("url", met_url),
                    body_text=dom_met.get("bodyTextHead", ""),
                    challenge_markers=dom_met.get("challengeMarkers") or [],
                    has_password_input=bool(dom_met.get("hasPasswordInput")),
                    content_image_count=len(dom_met.get("images") or []),
                )
                if blocked:
                    skipped.append({"target": met_url, "reason": reason, "detail": detail})
                else:
                    met_items = _normalize_extracted_images(
                        dom_met,
                        fallback_url=met_url,
                        limit=min(limit, max(3, (limit + 1) // 2)),
                        detect_license=False,
                    )
                    _add_results(met_items, "Discovered via headless agents-browser (The Met JS gallery)")
            except Exception as exc:
                skipped.append({"target": met_url, "reason": "error", "detail": str(exc)[:180]})

        # 4. Non-CAPTCHA public web article discovery (Wikipedia search -> page OG/gallery extraction)
        if len(collected) < limit and len(candidate_pages) < limit:
            engines_tried.append("wikipedia_search")
            wiki_search_url = (
                f"https://en.wikipedia.org/w/index.php?search={urllib.parse.quote_plus(query)}&ns0=1"
            )
            try:
                await client.open(wiki_search_url)
                await client.wait_stable(timeout_ms=4000, quiet_ms=350)
                dom_ws = await _inspect_active_page(client)
                blocked, reason, detail = detect_blocked_page(
                    title=dom_ws.get("title", ""),
                    url=dom_ws.get("url", wiki_search_url),
                    body_text=dom_ws.get("bodyTextHead", ""),
                    challenge_markers=dom_ws.get("challengeMarkers") or [],
                    has_password_input=bool(dom_ws.get("hasPasswordInput")),
                    content_image_count=len(dom_ws.get("images") or []),
                )
                if blocked:
                    skipped.append({"target": wiki_search_url, "reason": reason, "detail": detail})
                else:
                    # If Wikipedia jumped straight to an article page, extract it directly!
                    final_ws_url = str(dom_ws.get("url") or "")
                    if "/wiki/" in final_ws_url and "Special:Search" not in final_ws_url:
                        direct_items = _normalize_extracted_images(
                            dom_ws,
                            fallback_url=final_ws_url,
                            limit=max(2, limit - len(collected)),
                            detect_license=False,
                        )
                        _add_results(direct_items, "Discovered via headless agents-browser (Wikipedia article)")
                    else:
                        w_links = await client.evaluate(
                            """(() => Array.from(document.querySelectorAll('.mw-search-result-heading a[href]'))
                                .map(a => ({title: (a.innerText||'').trim(), url: a.href}))
                                .filter(x => x.url && /^https?:/.test(x.url)).slice(0, 6))()"""
                        )
                        if isinstance(w_links, list):
                            for lk in w_links:
                                if isinstance(lk, dict):
                                    _queue_page(str(lk.get("title") or ""), str(lk.get("url") or ""))
            except Exception as exc:
                skipped.append({"target": wiki_search_url, "reason": "error", "detail": str(exc)[:180]})

        # 5. Visit queued organic pages via headless CDP for OpenGraph & gallery image extraction
        pages_visited = 0
        for page in candidate_pages:
            if len(collected) >= limit or pages_visited >= max(limit, 5):
                break
            pages_visited += 1
            p_url = page["url"]
            try:
                await client.open(p_url)
                await client.wait_stable(timeout_ms=3500, quiet_ms=350)
                dom_p = await _inspect_active_page(client)
                blocked, reason, detail = detect_blocked_page(
                    title=dom_p.get("title", ""),
                    url=dom_p.get("url", p_url),
                    body_text=dom_p.get("bodyTextHead", ""),
                    challenge_markers=dom_p.get("challengeMarkers") or [],
                    has_password_input=bool(dom_p.get("hasPasswordInput")),
                    content_image_count=len(dom_p.get("images") or []),
                )
                if blocked:
                    skipped.append({"target": p_url, "reason": reason, "detail": detail})
                    continue
                per_page_cap = 2 if len(candidate_pages) > 1 else limit
                page_items = _normalize_extracted_images(
                    dom_p,
                    fallback_url=p_url,
                    limit=min(per_page_cap, limit - len(collected)),
                    detect_license=False,
                )
                _add_results(page_items, f"Extracted via headless agents-browser from {_normalize_domain(p_url)}")
            except Exception as exc:
                skipped.append({"target": p_url, "reason": "error", "detail": str(exc)[:180]})

        # 6. Secondary non-CAPTCHA JS museum fallback (V&A Collections) if still below limit
        if len(collected) < limit:
            engines_tried.append("vam_gallery")
            vam_url = (
                f"https://collections.vam.ac.uk/search/?q={urllib.parse.quote_plus(query)}&images_exist=true"
            )
            try:
                await client.open(vam_url)
                await client.wait_stable(timeout_ms=4500, quiet_ms=450)
                dom_vam = await _inspect_active_page(client)
                blocked, reason, detail = detect_blocked_page(
                    title=dom_vam.get("title", ""),
                    url=dom_vam.get("url", vam_url),
                    body_text=dom_vam.get("bodyTextHead", ""),
                    challenge_markers=dom_vam.get("challengeMarkers") or [],
                    has_password_input=bool(dom_vam.get("hasPasswordInput")),
                    content_image_count=len(dom_vam.get("images") or []),
                )
                if blocked:
                    skipped.append({"target": vam_url, "reason": reason, "detail": detail})
                else:
                    vam_items = _normalize_extracted_images(
                        dom_vam,
                        fallback_url=vam_url,
                        limit=limit - len(collected),
                        detect_license=False,
                    )
                    _add_results(vam_items, "Discovered via headless agents-browser (V&A JS gallery)")
            except Exception as exc:
                skipped.append({"target": vam_url, "reason": "error", "detail": str(exc)[:180]})

        return {
            "ok": True,
            "query": query,
            "count": len(collected),
            "engines_tried": engines_tried,
            "skipped": skipped,
            "results": collected[:limit],
        }
    finally:
        await _shutdown_client(client, profile_dir)


# ---------------------------------------------------------------------------
# Public Dispatch Layer (handles both in-process & dedicated venv seamlessly)
# ---------------------------------------------------------------------------

def _dispatch_worker_task(task: dict[str, Any], timeout: int = DEFAULT_TIMEOUT_SEC) -> dict[str, Any]:
    info = agents_browser_available()
    if not info["available"]:
        return {
            "ok": False,
            "error": "; ".join(info.get("issues") or ["agents-browser unavailable"]),
            "results": [],
        }

    if info["in_process_importable"]:
        return asyncio.run(_execute_worker_task_async(task))

    py_bin = info["python_path"]
    if not py_bin:
        return {"ok": False, "error": "No Python interpreter with agents-browser found", "results": []}

    cmd = [py_bin, "-W", "ignore::SyntaxWarning", str(pathlib.Path(__file__).resolve()), "_worker"]
    try:
        res = subprocess.run(
            cmd,
            input=json.dumps(task),
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "error": f"agents-browser worker timed out after {timeout}s", "results": []}

    stdout = (res.stdout or "").strip()
    if not stdout:
        err = (res.stderr or "").strip()[-400:] or f"Worker exited with code {res.returncode}"
        return {"ok": False, "error": err, "results": []}
    try:
        return json.loads(stdout)
    except Exception:
        # In case something wrote extra lines before the JSON payload, try the last JSON object line
        for line in reversed(stdout.splitlines()):
            line = line.strip()
            if line.startswith("{") and line.endswith("}"):
                try:
                    return json.loads(line)
                except Exception:
                    pass
        return {
            "ok": False,
            "error": f"Unparseable worker output (rc={res.returncode}): {(res.stderr or stdout)[-300:]}",
            "results": [],
        }


async def _execute_worker_task_async(task: dict[str, Any]) -> dict[str, Any]:
    op = str(task.get("op") or "")
    try:
        if op == "probe":
            return await _cdp_probe()
        if op == "search":
            return await _cdp_search_images_and_pages(
                query=str(task.get("query") or ""),
                limit=max(1, min(20, int(task.get("limit") or 6))),
            )
        if op == "scrape_gallery":
            return await _cdp_extract_gallery(
                url=str(task.get("url") or ""),
                limit=max(1, min(30, int(task.get("limit") or 8))),
                detect_license=bool(task.get("detect_license", False)),
            )
        if op == "read_url":
            return await _cdp_read_url(
                url=str(task.get("url") or ""),
                detect_license=bool(task.get("detect_license", True)),
            )
        return {"ok": False, "error": f"Unknown worker op: {op}"}
    except Exception as exc:
        return {"ok": False, "error": str(exc), "results": []}


# ---------------------------------------------------------------------------
# Public Reusable Python API
# ---------------------------------------------------------------------------

def search_web_images_and_pages_detailed(query: str, limit: int = 6) -> dict[str, Any]:
    q = (query or "").strip()
    if not q:
        return {"ok": False, "query": "", "count": 0, "results": [], "skipped": [], "error": "Empty query"}
    return _dispatch_worker_task({"op": "search", "query": q, "limit": limit})


def search_web_images_and_pages(query: str, limit: int = 6) -> list[dict[str, Any]]:
    """Search the web via headless agents-browser and extract clean OpenGraph/gallery image refs."""
    res = search_web_images_and_pages_detailed(query, limit=limit)
    if not res.get("ok") and res.get("error"):
        print(f"[warn] agents_browser search skipped: {res['error']}", file=sys.stderr)
    return list(res.get("results") or [])[:limit]


def extract_gallery_images_detailed(
    url: str,
    limit: int = 8,
    detect_license: bool = False,
) -> dict[str, Any]:
    u = (url or "").strip()
    parsed = urllib.parse.urlparse(u)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return {"ok": False, "blocked": False, "url": u, "error": f"Invalid URL: {u}", "results": []}
    return _dispatch_worker_task(
        {"op": "scrape_gallery", "url": u, "limit": limit, "detect_license": detect_license}
    )


def extract_gallery_images(
    url: str,
    limit: int = 8,
    detect_license: bool = False,
) -> list[dict[str, Any]]:
    """Extract images from a JS-rendered art/photo/museum/portfolio URL via headless agents-browser."""
    res = extract_gallery_images_detailed(url, limit=limit, detect_license=detect_license)
    if res.get("blocked"):
        print(
            f"[warn] agents_browser skipped blocked/challenge page ({url}): "
            f"{res.get('blocked_reason')} — {res.get('blocked_detail')}",
            file=sys.stderr,
        )
        return []
    if not res.get("ok") and res.get("error"):
        print(f"[warn] agents_browser gallery extract failed ({url}): {res['error']}", file=sys.stderr)
    return list(res.get("results") or [])[:limit]


def read_url(url: str, detect_license: bool = True) -> dict[str, Any]:
    """Open a URL in headless agents-browser and extract clean Reader-Mode markdown + image metadata."""
    u = (url or "").strip()
    parsed = urllib.parse.urlparse(u)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return {"ok": False, "blocked": False, "url": u, "error": f"Invalid URL: {u}", "markdown": "", "images": []}
    return _dispatch_worker_task({"op": "read_url", "url": u, "detect_license": detect_license})


# ---------------------------------------------------------------------------
# CLI Entrypoint
# ---------------------------------------------------------------------------

def _print_human_results(items: list[dict[str, Any]], header: str) -> None:
    print(header)
    if not items:
        print("  (no results)")
        return
    for i, it in enumerate(items, 1):
        dims = f" [{it.get('width', 0)}x{it.get('height', 0)}]" if it.get("width") else ""
        print(f"{i:2d}. [{it.get('usage_tier', 'moodboard_reference')}] {it.get('title', '')}{dims}")
        print(f"    image:  {it.get('image_url', '')}")
        print(f"    source: {it.get('source_url', '')}")
        if it.get("license"):
            print(f"    rights: {it.get('license')}")


def main(argv: list[str] | None = None) -> int:
    raw_argv = list(argv if argv is not None else sys.argv[1:])
    if raw_argv and raw_argv[0] == "_worker":
        try:
            payload = json.loads(sys.stdin.read() or "{}")
            out = asyncio.run(_execute_worker_task_async(payload))
        except Exception as exc:
            out = {"ok": False, "error": str(exc), "results": []}
        print(json.dumps(out))
        return 0

    ap = argparse.ArgumentParser(
        description="Video Cortex headless CDP sourcing engine backed by Lolaplex/agents-browser"
    )
    sub = ap.add_subparsers(dest="cmd", required=True)

    dp = sub.add_parser("doctor", help="Check agents-browser installation and local Chrome headless readiness")
    dp.add_argument("--probe", action="store_true", help="Launch a quick headless CDP round-trip probe")
    dp.add_argument("--json", action="store_true", help="Emit JSON output")

    sp = sub.add_parser("search", help="Search the web via headless agents-browser and extract visual references")
    sp.add_argument("query", help="Search query")
    sp.add_argument("--limit", type=int, default=6, help="Max visual references to return (default 6)")
    sp.add_argument("--json", action="store_true", help="Emit JSON output")

    gp = sub.add_parser("scrape-gallery", help="Extract images from a JS-rendered art/museum/portfolio gallery URL")
    gp.add_argument("url", help="Target gallery URL")
    gp.add_argument("--limit", type=int, default=8, help="Max images to extract (default 8)")
    gp.add_argument(
        "--detect-license",
        action="store_true",
        help="Upgrade usage_tier to cleared_for_render ONLY when explicit CC0/Public Domain metadata is present",
    )
    gp.add_argument("--json", action="store_true", help="Emit JSON output")

    rp = sub.add_parser("read-url", help="Read a public page in clean Reader Mode via headless agents-browser")
    rp.add_argument("url", help="Target page URL")
    rp.add_argument("--json", action="store_true", help="Emit JSON output")

    args = ap.parse_args(raw_argv)

    if args.cmd == "doctor":
        status = agents_browser_available()
        if args.probe and status["available"]:
            status["probe"] = _dispatch_worker_task({"op": "probe"}, timeout=20)
        if args.json:
            print(json.dumps(status, indent=2))
        else:
            state = "READY" if status["available"] else "UNAVAILABLE"
            print(f"agents-browser status: {state}")
            print(f"  cli_path:      {status.get('cli_path')}")
            print(f"  python_path:   {status.get('python_path')}")
            print(f"  version:       {status.get('version')}")
            print(f"  chrome_path:   {status.get('chrome_path')} ({status.get('chrome_version')})")
            print(f"  headless_mode: {status.get('headless_mode')}")
            if status.get("probe"):
                print(f"  live_probe:    {status['probe']}")
            for iss in status.get("issues") or []:
                print(f"  issue:         {iss}")
        return 0 if status["available"] else 1

    if args.cmd == "search":
        res = search_web_images_and_pages_detailed(args.query, limit=args.limit)
        if args.json:
            print(json.dumps(res, indent=2))
        else:
            _print_human_results(res.get("results") or [], f"agents-browser search: {args.query}")
            for sk in res.get("skipped") or []:
                print(f"  [skipped] {sk.get('target')}: {sk.get('reason')} ({sk.get('detail')})")
        return 0 if res.get("ok") else 1

    if args.cmd == "scrape-gallery":
        res = extract_gallery_images_detailed(
            args.url, limit=args.limit, detect_license=args.detect_license
        )
        if args.json:
            print(json.dumps(res, indent=2))
        else:
            if res.get("blocked"):
                print(
                    f"SKIPPED (blocked/challenge page): {res.get('blocked_reason')} — {res.get('blocked_detail')}"
                )
            else:
                _print_human_results(res.get("results") or [], f"Gallery extract: {res.get('title') or args.url}")
        return 0 if (res.get("ok") or res.get("blocked")) else 1

    if args.cmd == "read-url":
        res = read_url(args.url)
        if args.json:
            print(json.dumps(res, indent=2))
        else:
            if res.get("blocked"):
                print(
                    f"SKIPPED (blocked/challenge page): {res.get('blocked_reason')} — {res.get('blocked_detail')}"
                )
            else:
                print(res.get("markdown") or "")
        return 0 if (res.get("ok") or res.get("blocked")) else 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
