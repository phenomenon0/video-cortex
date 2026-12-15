---
name: video-cortex-director
description: End-to-end documentary & technical film director orchestrating real archive research, multi-voice Fish S2 Pro casting, 2.5D/3D cinema choreography, an interactive Visual Storyboard approval/direction gate, physics-synthesized Foley, headless Vulkan NVENC rendering, and broadcast QA.
---

# Video Cortex Director — Multi-Skill Production Pipeline

Never try to replace After Effects with one monolithic prompt. Direct every film as a **staged production pipeline** with hard receipts and a mandatory **Visual Storyboard Gate** before final render.

## Required Production Stages

0. **Capability Discovery (MCP + CLI — NEVER fly blind!)**
   - If the `video-cortex` MCP server (`video-cortex mcp`) is connected, call `vc_catalog`, `vc_new_project`, `vc_browser_source`, `vc_curate_moodboard`, `vc_preview_looks`, `vc_shader_search`, `vc_shader_validate`, `vc_shader_preview`, `vc_voice_cast`, `vc_captions`, `vc_validate`, `vc_storyboard`, `vc_render`, and `vc_qa` directly (16 coarse studio tools).
   - Start a fresh film workspace in one command via `video-cortex new /var/tmp/my-film --title "My Film" --aspect 9:16` (or MCP `vc_new_project`).
   - Via CLI, always run `video-cortex catalog --json` before picking looks, film stocks, transitions, or Foley SFX, and `video-cortex shader list --search "<topic>" --json` to study shader techniques (Inspo-First, Bespoke-by-Default — author custom scene shaders from `plugin/skills/shader-art-coding/` and use a gallery `shader://` verbatim only when it is an exact match).

1. **Stage 1: Collaborative Pre-Production Moodboard (BEFORE Writing Scenes!)**
   - Start every film with a visual Moodboard curating **Style & World**, optional **Character Design**, optional **Set & Prop Design**, and **Reference Videos & Movies** across normal art/photo galleries (`openverse`, `deviantart`, `artstation`, `agents_browser` via `Lolaplex/agents-browser` headless Chrome CDP for JS-rendered galleries, public `pinterest_board` RSS, `cleveland`, `artic`, `wikimedia`, `ia`, YouTube/Vimeo oEmbed, direct OpenGraph URLs, plus `unsplash`/`pexels`/`tmdb` when API keys are set):
     ```bash
     python3 plugin/tools/moodboard_curate.py curate \
       --title "My Film" \
       --out-dir /var/tmp/vc-moodboard \
       --style-query "1960s italian workshop tungsten lighting" \
       --character-query "1960s italian mechanic portrait coat" \
       --set-query "vintage industrial garage blueprint desk" \
       --movie-query "Ford v Ferrari" \
       --video-url "https://www.youtube.com/watch?v=..."
     ```
   - Visually inspect `/var/tmp/vc-moodboard/moodboard_sheet.png` and `/var/tmp/vc-moodboard/look_specimens.png` (live GPU Vizvim Film & AgX look previews rendered directly on the hero reference photo!), and open `/var/tmp/vc-moodboard/index.html` to collaborate on pins, character/set notes, color palette, winning Film Look, and score mood before exporting `moodboard.json`.
   - Always honor `usage_tier`: `"moodboard_reference"` pins (Pinterest/ArtStation/DeviantArt/TMDB/YouTube) guide lighting, wardrobe, framing, and look; only `"cleared_for_render"` (CC0/PD/CC-BY/licensed) assets are embedded into final rendered MP4s!

2. **Brief & Beat Architecture**
   - Confirm aspect ratio (`1080x1920` 9:16 vertical or `1920x1080` 16:9 widescreen), target runtime, visual world (archival documentary, mechanical cutaway, Vox/3B1B technical explainer, or hybrid), and cast (Narrator + optional historical/character voices).
   - Write a beat sheet assigning each scene: `id`, `beat`, `title`, `speaker`, `narration`, `camera_notes`, visual centerpiece (archival cutout, 3D mechanical prop, or data/diagram), and physical Foley moments.

2. **Verified Archive Sourcing (`skills/archive-researcher`)**
   - Run `python3 plugin/tools/archive_fetch.py search "<query>" --sources wikimedia,loc,ia --limit 8` to fetch real public-domain / CC archival photographs, maps, blueprints, and portraits.
   - Download selected plates with `--cutout` when staging 2.5D depth cutouts so subject silhouettes trigger real GPU Depth-of-Field bokeh.
   - Preserve every license/URL/creator entry inside `scene.meta.sources` and pack binaries natively into `.cowrie` bundles via `asset://<name>`.

3. **Multi-Voice Script & Alignment (`skills/script-and-voice`)**
   - Author the multi-character script JSON with inline Fish S2 Pro prosody tags (`[warm documentary tone]`, `[measured pause]`, `[low dramatic voice]`, `[emphasis]`).
   - Run `python3 plugin/tools/voice_cast.py --script cast.json --out-dir /var/tmp/vc-voice` (or call MCP `vc_voice_cast`) — runs **single-load pure-CUDA Fish S2 Pro batch AR + DAC** (loading 8.7 GiB weights once across all scenes!) and detects real vocal RMS onset/offset bounds to generate `voice_tracks.json` and `timeline.json`.
   - Never hardcode arbitrary frame timings when word cues exist — anchor reveals, rack-focus pulls, and physical Foley hits to `wordFrame()` / `wordSec()`.

4. **2.5D/3D Cinema Choreography, Procedural GLSL Shaders, Grading & A/V Transitions (`skills/scene-choreographer` + `skills/shader-art-coding`)**
   - Author the multi-scene `FilmIr` (JSON or JSX compiled via `node crates/vello-motion/bridge/tsx_to_ir.mjs`).
   - Use **Stage 3 Shader Lab (`video-cortex shader` + `http://localhost:8798/shader-lab`)** to study the 1,001-study GLSL Reference Library (`shaders/gallery/`) for lighting, SDF, optical, and material techniques, then **Fork & Remix** or author bespoke GLSL ES 3.00 / Shadertoy / WGSL scene shaders compiled natively in Rust Vulkan via `naga 30` (zero Chromium) and attach them via `scene.shader` (`inline`, local path, `asset://`, or exact-match `shader://<collection>/<slug>`).
   - Apply true cinematic looks at the Film or Scene level via `grade` (e.g. `look: "kodak_500t"`, `"barry_lyndon"`, `"archival_16mm"`, `"bleach_bypass"`, `"anamorphic_teal_amber"`, `"vhs_98"`, `"banknote_engraving"`, or custom `film_stock` + `film_gauge` + `halation` + `tone_mapper: "agx"|"open_drt"` + tetrahedral `.cube` `lut_path`). Works on **both 2D, shader, and 3D scenes**.
   - Use GPU dual-frame video transitions (`luma_fade`, `whip_pan_left/right/up/down`, `optical_cross_zoom`, `film_burn`, `anamorphic_streak_wipe`, `aperture_iris`, `film_splice_jump`, `dip_to_white`, `tape_drop`, `glitch_split`, `directional_warp`) paired with cinema `audio_transition` (`j_cut_sec`, `l_cut_sec`, `filter_sweep`, `reverse_reverb`, `tape_stop`, and `audio_map.auto_transition_sfx: true`).
   - Combine `cinema` (3D PBR mechanical props, `Plane3d` archival cutouts, `DoorPair3d`, slotted `Disc3d` fly-throughs, `SparkEmitter3d`, `.glb` meshes, animated `Camera3D` rack-focus DoF, 3D motion blur, bloom, vignette, 35mm grain) with crisp 2D Vello typography & callouts (`RichText`, `HighlighterSpan`, `Path`, `Connector`, `Diagram`).
   - Author `audio_map` with `voice_tracks`, `music_stems` / `procedural_score`, `reverb_mix`, `auto_transition_sfx`, and physics-synthesized `sfx` (`DoorSlam`, `MetallicImpact`, `CoinDrop`, `MechanicalRatchet`, `WhipWhoosh`, `EngineRev`, `TensionRiser`, `SubDrop`, `PaperSnap`, `SparkCrackle`).

5. **MANDATORY Visual Storyboard Preview & Direction Gate (BEFORE Full Render!)**
   - Generate fast GPU-rendered keyframe previews (<1s) + contact sheet + interactive Visual Storyboard Director UI:
     ```bash
     video-cortex storyboard \
       --ir film.json \
       --out-dir /var/tmp/video-cortex-storyboard \
       --preview-width 640 \
       --frames-per-scene 3
     ```
   - Inspect `/var/tmp/video-cortex-storyboard/storyboard_sheet.png` directly AND optionally launch the unified live Production Studio (Stage 1 Moodboard + Stage 2 Storyboard + live GPU Look Specimens + 1-click NVENC Render):
     ```bash
     video-cortex studio --project-dir /var/tmp/vc-project --ir film.json --port 8798
     ```
   - Present the storyboard to the user so they can preview Entry/Hero/Exit frames, check safe zones, adjust framing/FOV/rack-focus/pacing/transitions, mark scenes `approved` or `revise`, and write per-scene `director_notes`.
   - Apply exported direction overrides deterministically:
     ```bash
     video-cortex storyboard \
       --ir film.json \
       --apply-direction direction.json \
       --out-ir film_directed.json \
       --out-dir /var/tmp/video-cortex-storyboard
     ```
   - Re-iterate on any scene marked `revise` until every kept scene is `approved`.

6. **Canonical Bundle, Full GPU Render & Broadcast QA (`skills/visual-qa`)**
   - Compile into a verified `.cowrie` bundle with native embedded binary assets:
     ```bash
     video-cortex compile --in film_directed.json --out /var/tmp/film.cowrie --asset hero=assets/hero.png
     ```
   - Render 1-pass NVENC H.264/AAC MP4 with Cowrie CID caching:
     ```bash
     video-cortex render --ir /var/tmp/film.cowrie --out /var/tmp/final.mp4 --cache-dir /var/tmp/vc-cache
     ```
   - Run `python3 plugin/tools/qa_frames.py /var/tmp/final.mp4` and visually inspect the rendered contact sheet before delivering.
