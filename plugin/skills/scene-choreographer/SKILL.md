---
name: video-cortex-scene-choreographer
description: Choreograph 2.5D/3D PBR cinema scenes, optical rack-focus DoF, 3D mechanical cutaways, archival cutouts, crisp Vello 2D callouts, and physics-synthesized modal Foley in Video Cortex FilmIr / JSX.
---

# Scene Choreographer Skill

**First step (Discovery):** Run `video-cortex catalog --json` to inspect all **16 curated looks**, **11 Vizvim photochemical film stocks**, **21 GPU transitions**, **cinema audio transition DSP**, and **16 procedural Foley SFX**. To visually audition looks on a scene frame, run `video-cortex preview-looks --ir <film.json> --out /var/tmp/looks_sheet.png`.

Design every scene around **five coordinated layers** rendered in a single headless Vulkan pass:

1. **Procedural GLSL / Shadertoy Layer (`scene.shader`) — Inspo-First, Bespoke-by-Default**
   - Video Cortex runs both GLSL ES 3.00 (`glsl-studies`) and Shadertoy (`mainImage` / `iResolution`) fragment shaders (plus native WGSL) natively in headless Vulkan (`wgpu` + `naga`), painting into the HDR framebuffer right before `scene.cinema` 3D objects, Vizvim film grading, GPU transitions, and Vello 2D overlays.
   - **Inspo-First, Bespoke-by-Default Rule:** Use the 1,001-shader `shaders/gallery/` catalog (45 collections: `mechanical`, `metals`, `optics`, `fluids`, `thermal`, `astronomy`, `terrain`, `volumes`, `vfx_*`, `showcases`, etc.) primarily as an **inspiration and study library** — search it (`python3 plugin/tools/shader_gallery.py search "<topic>" --json` or `video-cortex shader list`) to study SDF, lighting, material, and motion idioms, then **author or fork & remix a bespoke shader** (saved to `<project>/shaders/<slug>.glsl`, or built with `plugin/skills/shader-art-coding/` + `glsl_tools.py` / `shader_gallery.py bundle`) tailored to your film's story, color palette, caption safe zones, and Vizvim film look. Only attach a gallery `shader://<collection>/<slug>` study verbatim when it is already an **exact thematic and visual match**.
   - **Fields on `scene.shader`:**
     - `src`: bespoke project path (`<project>/shaders/custom.glsl`), `asset://<name>`, or exact-match gallery URI (`shader://mechanical/02_involute_gear_pair`, `shader://showcases/examples/example-alpine-valley`). Optional `inline` embeds raw GLSL/WGSL directly in `FilmIr`.
     - `time_offset`, `speed` (`AnimValue`), `opacity` (`AnimValue`), `blend_mode` (`replace`, `alpha`, `add`, `screen`, `multiply`), `y_flip` (default `true`), `mouse` (`[AnimValue; 4]`), `channels` (`[Option<String>; 4]` for `iChannel0..3` textures/B-roll).
     - `uniforms`: map of **any** reflected custom uniform (`uOpen`, `uSlide`, `uCamMode`, `uLightMode`, `uLightAzimuth`, etc.) to an animated `AnimValue` (`Constant`, `Keyframes`, `Interpolate`, `Spring`) so geometry/lighting responds directly to narration beats!
   - **Composing with Vizvim Film Grade + Vello Typography:**
     ```json
     {
       "shader": {
         "src": "shader://mechanical/01_mating_screw_threads",
         "speed": 1.0,
         "blend_mode": "replace",
         "uniforms": {
           "uLightMode": 0,
           "uCamMode": { "keyframes": [{ "t": 0.0, "v": 0 }, { "t": 2.4, "v": 1 }] },
           "uOpen": { "interpolate": { "from": 0.0, "to": 1.0, "start": 0.4, "end": 2.8, "easing": "ease_in_out" } }
         }
       },
       "grade": { "preset": "kodak_500t", "halation": 0.35, "grain": 0.18 },
       "nodes": [
         { "kind": "text", "text": "BRONZE THREAD COUPLING", "x": 96, "y": 820 }
       ]
     }
     ```
     *(Replace `shader://...` with your remixed `<project>/shaders/<slug>.glsl` fork unless the study is an exact shot match; iterate live in Production Studio **Shader Lab** or via `video-cortex shader preview`.)*

2. **2.5D / 3D Cinema World (`scene.cinema`)**
   - `camera`: Animated `position`, `target`, `fov_deg`, `roll_deg`, `focus_distance` (rack-focus!), `aperture` (`0.0` sharp → `0.75` shallow bokeh), and `shake_amp`.
   - `lights`: Up to 4 key/rim/fill/neon lights (`position`, `color`, `intensity`, `directional`).
   - `objects`:
     - `plane3d` — 2.5D archival photo cutouts (`texture: "asset://..."` or `"procedural://topo_map"` / `"procedural://window_grid"` / `"procedural://blueprint_grid"` / `"procedural://wood_desk"`), optional `polaroid_border: true`, `rim_color` + `rim_strength` for dramatic silhouette separation.
     - `disc3d` — slotted metallic clutch plate with real hollow apertures (fly camera `position[2]` right through `z = 0` for seamless match-cut transitions!).
     - `door_pair3d` — sliding weathered steel factory doors (`open: 1.0 -> 0.0` synced to `DoorSlam` Foley).
     - `gear3d`, `cylinder3d`, `box3d` — procedural PBR metallic assemblies.
     - `spark_emitter3d` — HDR glowing friction sparks that automatically catch GPU Bloom.
     - `gltf_mesh` — arbitrary binary `.glb` 3D models (`asset://model.glb` or local path).
   - `post_fx`: `dof_enabled`, `dof_max_blur`, `motion_blur_shutter`, `bloom_threshold`, `bloom_intensity`, `vignette`, `film_grain`, `warmth`, `contrast`, `saturation`, `chromatic_aberration`.

3. **Crisp 2D Vello Overlay (`scene.nodes`)**
   - Rendered transparently over the graded shader + 3D cinema plate so kinetic captions (`Text`, `RichText`, `HighlighterSpan`), technical bracket callouts (`[ CLUTCH SLIPPING ]`), leader lines (`Path`, `Connector`), `StampSlam`, `LogPlot`, `Diagram`, and 2D `Image` Polaroids stay razor-sharp.

4. **True Cinematic Color Grading & Vizvim Photochemical Film (`film.grade` / `scene.grade`)**
   - Works identically on **2D, procedural shader, and 3D scenes** (scene grade overrides film grade).
   - One-line presets via `Look.*` in `bridge/dsl.mjs`: `kodak_500t`, `kodak_250d`, `barry_lyndon`, `noir_35mm`, `archival_16mm`, `faded_70s`, `bleach_bypass`, `ektachrome`, `anamorphic_teal_amber`, `two_strip_vintage`, `vhs_98`, `newsroom_crt`, `chiaroscuro_portrait`, `banknote_engraving`, `agx_clean`, `opendrt_doc`.
   - Fine-grained overrides: `tone_mapper` (`agx`, `open_drt`, `aces`, `linear`), `film_stock` (11 Kodak/Eastman/Ektachrome/Noir/Aerochrome/Two-Strip/Bleach/Agfa emulsions), `film_gauge` (`super8`, `mm16`, `super35`, `mm65`), quarter-res energy-conserving red-layer `halation`, `diffusion`, `anamorphic_flare`, `light_leak`, `grain`, `gate_weave`, `lamp_flicker`, `film_age`, ASC CDL (`lift`/`gamma`/`gain`), `shadow_tint`/`highlight_tint`, tetrahedral `.cube` `lut_path`, and `aspect_matte` (`scope_239`, `widescreen_185`, `academy_137`, `square_11`).

5. **GPU Transitions & Physics-Synthesized Sound (`scene.transition`, `scene.audio_transition`, `film.audio_map`)**
   - **GPU Video Transitions (`Transition.*`)**: `luma_fade`, `luma_fade_bright`, `whip_pan_left/right/up/down`, `optical_cross_zoom`, `film_burn`, `anamorphic_streak_wipe`, `aperture_iris`, `film_splice_jump`, `dip_to_white`, `fade_to_black`, `slide_push_left/right`, `tape_drop`, `glitch_split`, `directional_warp`, `crossfade`, `wipe_left`, `cut`.
   - **Cinema Audio Transitions (`audioTransition(...)`)**: equal-power crossfades (default), `j_cut_sec` / `l_cut_sec` editorial lead/lag, 2-pole SVF `filter_sweep` (`low_pass_open/close`, `high_pass_open/close`), `reverse_reverb` pre-swell, `tape_stop` spin-down, and `audio_map.auto_transition_sfx: true` (automatically binds stereo-panned `WhipWhoosh`, `SparkCrackle`, `SubDrop`, `TapeStop`, etc. to cuts).
   - Combine `voice_tracks` (multi-speaker), `music_stems` or `procedural_score` (`tense_documentary`, `warm_archival`, `mechanical_drive`, `minimal_pulse`), `reverb_mix` (`0.12–0.22`), and timed `sfx`:
     - `door_slam`, `metallic_impact` (`steel|brass|aluminum|iron`), `coin_drop`, `mechanical_ratchet`, `whip_whoosh` (with `pan_start`/`pan_end`), `engine_rev`, `tension_riser`, `sub_drop`, `paper_snap`, `spark_crackle`.

6. **Always Attach `scene.meta`**
   - Populate `title`, `beat`, `speaker`, `narration`, `camera_notes`, `status`, and `sources` so `video-cortex storyboard` immediately produces a rich, directable Visual Storyboard (including Look, Transition & Audio DSP controls in the Side-Peek Drawer) before final render.
