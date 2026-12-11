---
name: video-cortex-archive-researcher
description: Curate Pre-Production Moodboards (Openverse, DeviantArt, ArtStation, public Pinterest boards, Cleveland Museum, Art Institute of Chicago, Wikimedia, YouTube/Vimeo reference videos, optional Unsplash/Pexels/TMDB API keys) and fetch verified render-cleared archival plates & cutouts for Video Cortex 2.5D/3D documentary staging.
---

# Archive Researcher & Moodboard Curator Skill

Separate **Pre-Production Moodboard Inspiration** (`usage_tier: "moodboard_reference"`) from **Final-Render Archival Plates** (`usage_tier: "cleared_for_render"`) so creative exploration is rich while every rendered frame carries honest licensing metadata.

## 1. Stage 1 — Pre-Production Moodboard Studio (`plugin/tools/moodboard_curate.py` or MCP `vc_curate_moodboard`)

Start every project with a collaborative visual moodboard covering **Style & World**, **Character Design**, **Set & Location Design**, and **Reference Videos & Movies** — plus live GPU Vizvim Film Look Specimens graded directly onto the hero reference image!

```bash
# Check configured zero-key & API-key providers (UNSPLASH_ACCESS_KEY, PEXELS_API_KEY, TMDB_API_KEY, PINTEREST_ACCESS_TOKEN)
python3 plugin/tools/moodboard_curate.py providers --json

# Curate multi-source moodboard + extract 5-color palette + GPU film look specimens + Notion-calm HTML studio
python3 plugin/tools/moodboard_curate.py curate \
  --title "Film Pre-Production Moodboard" \
  --out-dir out/moodboard \
  --style-query "vintage italian automotive workshop tungsten lighting" \
  --character-query "1960s mechanic portrait wool coat" \
  --set-query "industrial machine shop steel workbench" \
  --pinterest-board "https://www.pinterest.com/<user>/<board>/" \
  --video-url "https://www.youtube.com/watch?v=..." \
  --limit 4
```

Outputs `out/moodboard/index.html` (interactive Light/Dark Moodboard Studio), `moodboard.json`, `moodboard_sheet.png`, and `look_specimens.png`.

## 2. Stage 2 — Render-Cleared Archival Plates & Cutouts (`plugin/tools/archive_fetch.py` or MCP `vc_archive_search` / `vc_archive_fetch`)

```bash
# 1. Search verified public-domain / CC archives in parallel (fast 8s timeout per source)
python3 plugin/tools/archive_fetch.py search "Ferruccio Lamborghini 1963" \
  --sources openverse,wikimedia,cleveland,artic,ia,loc \
  --limit 8 \
  --json

# 2. Download plate + write attribution sidecar + generate alpha cutout & archival grade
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

## Rules
- **Render-cleared plates only in final `FilmIr`**: Only embed `cleared_for_render` (Public Domain, CC0, CC-BY, CC-BY-SA) assets into rendered scenes; keep `moodboard_reference` pins (DeviantArt, ArtStation, Pinterest, TMDB stills) strictly for visual direction, palette, lighting, and look locking unless you clear rights separately.
- Check `cutout_warning` on `archive_fetch.py fetch --cutout`: flood-fill cutouts work best on studio/plain backdrops; if `< 5%` of the frame is cleared, use a full archival plate (`polaroid: true` or framed `plane3d`) or supply a pre-matted PNG.
- Embed every downloaded render plate into the `.cowrie` bundle via `--asset <name>=<path>` and reference it as `asset://<name>` so portable bundles stay self-contained.
