---
name: video-cortex-archive-researcher
description: Curate Pre-Production Moodboards (Openverse, DeviantArt, ArtStation, public Pinterest boards, Cleveland Museum, Art Institute of Chicago, Wikimedia, YouTube/Vimeo reference videos, Lolaplex/agents-browser headless Chrome CDP galleries, optional Unsplash/Pexels/TMDB API keys) and fetch verified render-cleared archival plates & cutouts for Video Cortex 2.5D/3D documentary staging.
---

# Archive Researcher & Moodboard Curator Skill

Separate **Pre-Production Moodboard Inspiration** (`usage_tier: "moodboard_reference"`) from **Final-Render Archival Plates** (`usage_tier: "cleared_for_render"`) so creative exploration is rich while every rendered frame carries honest licensing metadata.

## 1. Stage 1 — Pre-Production Moodboard Studio (`plugin/tools/moodboard_curate.py` or MCP `vc_curate_moodboard`)

Start every project with a collaborative visual moodboard covering **Style & World**, **Character Design**, **Set & Location Design**, and **Reference Videos & Movies** — plus live GPU Vizvim Film Look Specimens graded directly onto the hero reference image!

```bash
# Check configured zero-key (including agents_browser) & API-key providers
python3 plugin/tools/moodboard_curate.py providers --json

# Curate multi-source moodboard + extract 5-color palette + GPU film look specimens + Notion-calm HTML studio
python3 plugin/tools/moodboard_curate.py curate \
  --title "Film Pre-Production Moodboard" \
  --out-dir out/moodboard \
  --style-query "vintage italian automotive workshop tungsten lighting" \
  --character-query "1960s mechanic portrait wool coat" \
  --set-query "industrial machine shop steel workbench" \
  --sources "openverse,wikimedia,polyhaven,cleveland,artstation,deviantart,agents_browser" \
  --browser-url "set_design:https://www.metmuseum.org/art/collection/search?q=italian+workshop" \
  --pinterest-board "https://www.pinterest.com/<user>/<board>/" \
  --video-url "https://www.youtube.com/watch?v=..." \
  --limit 4
```

- `--browser-url` is repeatable and scrapes JS-rendered museum, portfolio, or art gallery pages via headless `agents-browser`. Pass either a plain URL (routes to `style_world`) or `<bucket>:<url>` (`style_world`, `character_design`, `set_design`, `reference_videos`).
- Outputs `out/moodboard/index.html` (interactive Light/Dark Moodboard Studio), `moodboard.json`, `moodboard_sheet.png`, and `look_specimens.png`.

## 2. Headless CDP Web & Gallery Sourcing (`plugin/tools/browser_source.py` via `Lolaplex/agents-browser`)

When plain HTTP `requests.get()` misses JS-rendered art, photo, portfolio, or museum galleries, use `plugin/tools/browser_source.py` (backed by pure-Python zero-Node `agents-browser` + local Chrome `--headless=new`, zero API keys required). It auto-discovers `agents-browser` on `PATH`, `~/.local/bin`, or `/var/tmp/vc-browser-venv/bin` and runs on an isolated ephemeral loopback CDP port so it never disturbs an existing desktop Chrome session.

```bash
# 1. Verify agents-browser & local headless Chrome readiness (add --probe for live CDP check)
python3 plugin/tools/browser_source.py doctor --json

# 2. Search web pages & JS galleries (returns moodboard_reference items with source="agents_browser")
python3 plugin/tools/browser_source.py search "vintage italian racing car" --limit 6 --json

# 3. Extract images from a JS-rendered museum/portfolio/art gallery URL
python3 plugin/tools/browser_source.py scrape-gallery \
  "https://www.metmuseum.org/art/collection/search?q=italian+racing+car" \
  --limit 8 --json

# 4. Read a public reference article in clean Reader Mode + extract hero image metadata
python3 plugin/tools/browser_source.py read-url \
  "https://en.wikipedia.org/wiki/Lamborghini_Miura" --json
```

## 3. Stage 2 — Render-Cleared Archival Plates & Cutouts (`plugin/tools/archive_fetch.py` or MCP `vc_archive_search` / `vc_archive_fetch`)

```bash
# 1. Search verified public-domain / CC archives in parallel (fast 8s timeout per source)
#    Add `agents_browser` to --sources only when you also want moodboard_reference web leads.
python3 plugin/tools/archive_fetch.py search "Ferruccio Lamborghini 1963" \
  --sources openverse,wikimedia,cleveland,artic,ia,loc \
  --limit 8 \
  --json

# 2. Extract images from a museum/archive page with automatic headless agents-browser fallback
#    (keeps usage_tier="moodboard_reference" unless explicit CC0/Public Domain metadata is detected)
python3 plugin/tools/archive_fetch.py extract \
  "https://www.metmuseum.org/art/collection/search/436535" \
  --limit 6 --json

# 3. Download plate + write attribution sidecar + generate alpha cutout & archival grade
python3 plugin/tools/archive_fetch.py fetch "<image_url>" \
  --out assets/ferruccio_cutout.png \
  --title "Ferruccio Lamborghini Portrait" \
  --source-url "<page_url>" \
  --license "Public Domain" \
  --creator "Archive Author" \
  --cutout \
  --sepia 0.35 \
  --manifest assets/archive_credits.json
```

## Rules & Sourcing Ethics
- **Zero CAPTCHA / anti-bot / login-wall bypass**: NEVER attempt to solve, click through, wait out, spoof headers for, or bypass CAPTCHAs, Cloudflare Turnstile/bot verification challenges, or login walls. `browser_source.py` detects challenge/login pages immediately, skips that URL cleanly (`blocked: true`), and reports the reason without retrying or circumventing the gate.
- **Render-cleared plates only in final `FilmIr`**: Only embed `cleared_for_render` (Public Domain, CC0, CC-BY, CC-BY-SA) assets into rendered scenes; keep `moodboard_reference` pins (`agents_browser`, DeviantArt, ArtStation, Pinterest, TMDB stills) strictly for visual direction, palette, lighting, and look locking unless explicit CC0/Public Domain rights are verified separately.
- Check `cutout_warning` on `archive_fetch.py fetch --cutout`: flood-fill cutouts work best on studio/plain backdrops; if `< 5%` of the frame is cleared, use a full archival plate (`polaroid: true` or framed `plane3d`) or supply a pre-matted PNG.
- Embed every downloaded render plate into the `.cowrie` bundle via `--asset <name>=<path>` and reference it as `asset://<name>` so portable bundles stay self-contained.
