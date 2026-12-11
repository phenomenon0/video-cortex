---
name: video-cortex-scene-choreographer
description: Choreograph 2.5D/3D PBR cinema scenes, optical rack-focus DoF, 3D mechanical cutaways, archival cutouts, crisp Vello 2D callouts, and physics-synthesized modal Foley in Video Cortex FilmIr / JSX.
---

# Scene Choreographer Skill

**First step (Discovery):** Run `video-cortex catalog --json` to inspect all **16 curated looks**, **11 Vizvim photochemical film stocks**, **21 GPU transitions**, **cinema audio transition DSP**, and **16 procedural Foley SFX**. To visually audition looks on a scene frame, run `video-cortex preview-looks --ir <film.json> --out /var/tmp/looks_sheet.png`.

Design every scene around **four coordinated layers** rendered in a single headless Vulkan pass:

1. **2.5D / 3D Cinema World (`scene.cinema`)**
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

2. **Crisp 2D Vello Overlay (`scene.nodes`)**
   - Rendered transparently over the graded 3D cinema plate so kinetic captions (`Text`, `RichText`, `HighlighterSpan`), technical bracket callouts (`[ CLUTCH SLIPPING ]`), leader lines (`Path`, `Connector`), `StampSlam`, `LogPlot`, `Diagram`, and 2D `Image` Polaroids stay razor-sharp.

3. **True Cinematic Color Grading & Vizvim Photochemical Film (`film.grade` / `scene.grade`)**
   - Works identically on **both 2D and 3D scenes** (scene grade overrides film grade).
   - One-line presets via `Look.*` in `bridge/dsl.mjs`: `kodak_500t`, `kodak_250d`, `barry_lyndon`, `noir_35mm`, `archival_16mm`, `faded_70s`, `bleach_bypass`, `ektachrome`, `anamorphic_teal_amber`, `two_strip_vintage`, `vhs_98`, `newsroom_crt`, `chiaroscuro_portrait`, `banknote_engraving`, `agx_clean`, `opendrt_doc`.
   - Fine-grained overrides: `tone_mapper` (`agx`, `open_drt`, `aces`, `linear`), `film_stock` (11 Kodak/Eastman/Ektachrome/Noir/Aerochrome/Two-Strip/Bleach/Agfa emulsions), `film_gauge` (`super8`, `mm16`, `super35`, `mm65`), quarter-res energy-conserving red-layer `halation`, `diffusion`, `anamorphic_flare`, `light_leak`, `grain`, `gate_weave`, `lamp_flicker`, `film_age`, ASC CDL (`lift`/`gamma`/`gain`), `shadow_tint`/`highlight_tint`, tetrahedral `.cube` `lut_path`, and `aspect_matte` (`scope_239`, `widescreen_185`, `academy_137`, `square_11`).

4. **GPU Transitions & Physics-Synthesized Sound (`scene.transition`, `scene.audio_transition`, `film.audio_map`)**
   - **GPU Video Transitions (`Transition.*`)**: `luma_fade`, `luma_fade_bright`, `whip_pan_left/right/up/down`, `optical_cross_zoom`, `film_burn`, `anamorphic_streak_wipe`, `aperture_iris`, `film_splice_jump`, `dip_to_white`, `fade_to_black`, `slide_push_left/right`, `tape_drop`, `glitch_split`, `directional_warp`, `crossfade`, `wipe_left`, `cut`.
   - **Cinema Audio Transitions (`audioTransition(...)`)**: equal-power crossfades (default), `j_cut_sec` / `l_cut_sec` editorial lead/lag, 2-pole SVF `filter_sweep` (`low_pass_open/close`, `high_pass_open/close`), `reverse_reverb` pre-swell, `tape_stop` spin-down, and `audio_map.auto_transition_sfx: true` (automatically binds stereo-panned `WhipWhoosh`, `SparkCrackle`, `SubDrop`, `TapeStop`, etc. to cuts).
   - Combine `voice_tracks` (multi-speaker), `music_stems` or `procedural_score` (`tense_documentary`, `warm_archival`, `mechanical_drive`, `minimal_pulse`), `reverb_mix` (`0.12–0.22`), and timed `sfx`:
     - `door_slam`, `metallic_impact` (`steel|brass|aluminum|iron`), `coin_drop`, `mechanical_ratchet`, `whip_whoosh` (with `pan_start`/`pan_end`), `engine_rev`, `tension_riser`, `sub_drop`, `paper_snap`, `spark_crackle`.

5. **Always Attach `scene.meta`**
   - Populate `title`, `beat`, `speaker`, `narration`, `camera_notes`, `status`, and `sources` so `video-cortex storyboard` immediately produces a rich, directable Visual Storyboard (including Look, Transition & Audio DSP controls in the Side-Peek Drawer) before final render.
